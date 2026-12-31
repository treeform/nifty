## Lowers checked Nifty syntax to explicit native SSA and storage.
import std/tables
import floatenv
import types, common, semantics, nativeplans, nativeirtypes, nativecontainers,
  echolowering, bulkloops, packing, mathbuiltins, constants, backend/irs

type
  Binding = object
    address: ValueId
    typ: Typ
    hasCachedLen: bool
    cachedLen: ValueId
    hasCachedData: bool
    cachedData: ValueId
  InlineFrame = object
    routine: Routine
    retAddr: ValueId
    exitBlock: int
    savedBindings: seq[tuple[id: BindingId, had: bool, old: Binding]]
  Lower = object
    plan: NativePlan
    source: Module
    optSpeed: bool
    rawFloatStorage: bool
    inlineStack: seq[InlineFrame]
    routines: Table[string, int]
    globals: Table[string, int]
    constants: Table[string, int64]
    layouts: Table[string, int]
    storageTypes: seq[int32]
    argumentTypes: seq[int32]
    bindings: Table[BindingId, Binding]
    fn, current, line: int
    routine: Routine
    arena, highArena: int
    frames: seq[int]
    calls: seq[seq[int]]
    patches: seq[int]
    breaks: seq[int]
    continues: seq[int]
    tempDrops: seq[tuple[typ: Typ, address: ValueId]]

proc aligned(n, a: int): int =
  ## Rounds storage to its concrete alignment.
  int(sizeAlign(n, a))

proc layout(g: var Lower, t: Typ): int =
  ## Registers the fixed native representation of a checked type.
  if t.isNil:
    return -1
  let key = $t & ":" & $t.width & ":" & $t.dynamic
  if key in g.layouts:
    return g.layouts[key]
  result = g.plan.layouts.len
  g.layouts[key] = result
  # Recursive sequence elements may refer back before registration finishes.
  g.plan.layouts.add(NativeLayout(bytes: typeSize(t), align: typeAlign(t),
    typeId: t.typeId))
  var l = NativeLayout(kind: t.kind, align: 8, capacity: t.len,
    elem: -1, key: -1, val: -1, okOffset: -1, display: enumSignature(if t.index != nil: t.index else: t),
    lower: t.rlo, upper: t.rhi, optional: t.opt,
    dynamic: t.dynamic, owned: hasOwned(t), typeId: t.typeId)
  if t.opt:
    let base = g.layout(deOpt(t))
    l = g.plan.layouts[base]
    l.optional = true
    l.okOffset = int(l.bytes)
    l.bytes = int64(aligned(int(l.bytes) + 1, int(l.align)))
  else:
    case t.kind
    of IntType, FloatType, OpaqueType:
      l.bytes = if t.width > 0: t.width else: 8
      l.align = l.bytes
    of BoolType:
      l.bytes = 1
      l.align = 1
    of LockType:
      l.bytes = 8
    of ArrayType:
      l.elem = g.layout(t.elem)
      l.align = g.plan.layouts[l.elem].align
      l.bytes = t.len * g.plan.layouts[l.elem].bytes
    of ObjectType:
      l.align = 1
      for f in t.fields:
        let ft = g.layout(f.typ)
        let fl = g.plan.layouts[ft]
        l.bytes = int64(aligned(int(l.bytes), int(fl.align)))
        l.fields.add(NativeField(name: f.name, typ: ft,
          offset: int(l.bytes)))
        l.bytes += fl.bytes
        l.align = max(l.align, fl.align)
      l.bytes = int64(aligned(int(l.bytes), int(l.align)))
      l.bytes = max(1'i64, l.bytes)
    of UnionType:
      l.align = typeAlign(t)
      l.bytes = typeSize(t)
      l.dataOffset = int(unionPayloadOffset(t))
      for member in t.members:
        l.members.add(g.layout(member))
    of CStringType:
      l.kind = StringType # Runtime owner descriptor; nominality is checked in the frontend.
      l.dynamic = true
      l.dataOffset = 16
      l.bytes = 24
    of StringType, StringLitType:
      if t.dynamic:
        l.dataOffset = 16
        l.bytes = 24
      else:
        l.dataOffset = 8
        l.bytes = int64(aligned(8 + int(t.len), 8))
    of SeqType, QueueType, ChannelType:
      l.elem = g.layout(t.elem)
      if t.dynamic:
        l.dataOffset = 16
        l.bytes = 24
      else:
        l.dataOffset = if t.kind in {QueueType, ChannelType}: 16 else: 8
        l.bytes = int64(aligned(l.dataOffset + int(t.len *
          g.plan.layouts[l.elem].bytes), 8))
    of SetType, DenseMapType:
      l.elem = g.layout(t.elem)
      l.lower = t.elem.rlo
      l.upper = t.elem.rhi
      l.dataOffset = 8
      l.bytes = 8 + (t.setSize + 63) div 64 * 8
      if t.kind == DenseMapType:
        l.val = g.layout(t.val)
        let vl = g.plan.layouts[l.val]
        l.valOffset = aligned(int(l.bytes), int(vl.align))
        l.bytes = int64(l.valOffset) + t.setSize * vl.bytes
      l.bytes = int64(aligned(int(l.bytes), 8))
    of SparseMapType:
      l.key = g.layout(t.elem)
      l.elem = l.key
      l.val = g.layout(t.val)
      l.keyOffset = 8
      l.valOffset = aligned(8 + int(t.len *
        g.plan.layouts[l.key].bytes), int(g.plan.layouts[l.val].align))
      l.bytes = int64(aligned(l.valOffset + int(t.len *
        g.plan.layouts[l.val].bytes), 8))
    of TypeVarType:
      raise newException(NiftyError,
        "Internal compiler error: uninstantiated native type " & $t)
  discard nativeSize(l.bytes, g.line)
  g.plan.layouts[result] = l

proc size(g: var Lower, t: Typ): int =
  ## Returns the fixed native byte count.
  int(g.plan.layouts[g.layout(t)].bytes)

proc storage(g: var Lower, t: Typ): int32 =
  ## Returns the complete concrete IR representation of a checked type.
  let index = g.layout(t)
  g.plan.layoutStorage(g.storageTypes, index)

proc scalar(t: Typ): IrType =
  ## Selects a concrete scalar storage type.
  case t.kind
  of BoolType: irs.BoolType
  of FloatType:
    if t.width == 4: Float32Type else: Float64Type
  else:
    case t.width
    of 1:
      if t.rlo < 0: Int8Type else: UInt8Type
    of 2:
      if t.rlo < 0: Int16Type else: UInt16Type
    of 4:
      if t.rlo < 0: Int32Type else: UInt32Type
    else: Int64Type

proc aggregate(t: Typ): bool =
  ## Reports values represented by a storage address.
  t != nil and (t.opt or
    t.kind notin {IntType, FloatType, OpaqueType, types.BoolType})

proc operands(g: var Lower, values: openArray[ValueId]): Span =
  ## Appends an explicit operand range.
  result = Span(first: int32(g.plan.module.functions[g.fn].operands.len),
    count: int32(values.len))
  g.plan.module.functions[g.fn].operands.add(values)

proc emit(g: var Lower, instruction: IrInstruction,
    values: openArray[ValueId], kind = Int64Type,
    storage = 0'i32): ValueId =
  ## Emits a typed instruction in the active basic block.
  var ins = instruction
  ins.arguments = g.operands(values)
  ins.location = LocationId(g.plan.module.locations.len)
  g.plan.module.locations.add(IrSource(file: int32(g.line.fileIndex),
    line: int32(g.line.lineNumber)))
  if ins.op notin {StoreOp, ClearBytesOp, MoveBytesOp, CallOp,
      HostCallOp} or ins.results.count > 0:
    result = ValueId(g.plan.module.functions[g.fn].values.len)
    ins.results = Span(first: int32(result), count: 1)
    g.plan.module.functions[g.fn].values.add(IrValue(valueType: kind, storage: storage))
  else:
    result = NoValue
  let index = g.plan.module.functions[g.fn].instructions.len
  if g.plan.module.functions[g.fn].blocks[g.current].instructions.count == 0:
    g.plan.module.functions[g.fn].blocks[g.current].instructions.first =
      int32(index)
  inc g.plan.module.functions[g.fn].blocks[g.current].instructions.count
  g.plan.module.functions[g.fn].instructions.add(ins)

proc constant(g: var Lower, n: int64, kind = Int64Type): ValueId =
  ## Defines a bit-exact scalar literal.
  g.emit(IrInstruction(op: ConstantOp, bits: cast[uint64](n)), [], kind)

proc offset(g: var Lower, p: ValueId, n: int): ValueId =
  ## Forms an interior byte address.
  if n == 0: p
  else: g.emit(IrInstruction(op: OffsetAddressOp, offset: int64(n)),
    [p, g.constant(0)], AddressType)

proc fieldAddress(g: var Lower, p: ValueId, name: string,
    fallback: int): ValueId =
  ## Preserves concrete field identities through aggregate address paths.
  let storage = g.plan.module.functions[g.fn].values[int32(p)].storage
  if storage > 0:
    let owner = g.plan.module.storageTypes[storage - 1]
    if owner.kind == StructStorage:
      for i in owner.fields.indices:
        let field = g.plan.module.fields[i]
        if field.name == name:
          return g.emit(IrInstruction(op: FieldAddressOp,
            target: int32(i)), [p], AddressType, field.storage)
  g.offset(p, fallback)

proc kind(g: Lower, v: ValueId): IrType =
  ## Reads one SSA scalar type.
  g.plan.module.functions[g.fn].values[int32(v)].valueType

proc convert(g: var Lower, v: ValueId, target: IrType): ValueId =
  ## Makes scalar widening and conversion explicit.
  let source = g.kind(v)
  if source == target:
    return v
  let conv =
    if target in {Float32Type, Float64Type}:
      if source in {Float32Type, Float64Type}: FloatWidthConversion
      else: IntegerFloatConversion
    elif source in {Float32Type, Float64Type}: FloatIntegerConversion
    elif target in {Int8Type, UInt8Type, Int16Type, UInt16Type,
        Int32Type, UInt32Type, irs.BoolType}: TruncateConversion
    elif source in {Int8Type, Int16Type, Int32Type}: SignExtendConversion
    elif source in {irs.BoolType, UInt8Type, UInt16Type, UInt32Type}:
      ZeroExtendConversion
    else: BitcastConversion
  g.emit(IrInstruction(op: ConvertOp, conversion: conv), [v], target)

proc binary(g: var Lower, op: IrOpcode, a, b: ValueId): ValueId =
  ## Defines arithmetic with explicitly matched operand types.
  g.emit(IrInstruction(op: op), [a, g.convert(b, g.kind(a))], g.kind(a))

proc compare(g: var Lower, op: IrComparison, a, b: ValueId): ValueId =
  ## Defines a normalized boolean comparison.
  g.emit(IrInstruction(op: CompareOp, comparison: op),
    [a, g.convert(b, g.kind(a))], irs.BoolType)

proc canonicalResult(g: var Lower, value: ValueId): ValueId =
  ## A typed select fixes both sign and payload, even on WASM engines that
  ## choose different NaNs. Do not touch the bits of either signed zero.
  let kind = g.kind(value)
  if kind notin {Float32Type, Float64Type}: return value
  let invalid = g.constant(
    if kind == Float32Type: 0x7FC00000'i64 else: 0x7FF8000000000000'i64, kind)
  g.emit(IrInstruction(op: SelectOp),
    [g.compare(EqualComparison, value, value), value, invalid], kind)

proc untyped(g: var Lower, p: ValueId): ValueId =
  ## Forms a byte view without changing the original pointer's storage type.
  g.emit(IrInstruction(op: OffsetAddressOp),
    [p, g.constant(0)], AddressType)

proc load(g: var Lower, p: ValueId, kind = Int64Type): ValueId =
  ## Loads scalar storage at its declared width.
  let storage = g.plan.module.functions[g.fn].values[int32(p)].storage
  var address = p
  if storage > 0:
    let data = g.plan.module.storageTypes[storage - 1]
    if data.kind != ScalarStorage or data.scalar != kind:
      address = g.untyped(p)
  g.emit(IrInstruction(op: LoadOp, alignment: 1), [address], kind)

proc store(g: var Lower, p, v: ValueId) =
  ## Stores a concrete scalar value.
  let storage = g.plan.module.functions[g.fn].values[int32(p)].storage
  var address = p
  if storage > 0:
    let data = g.plan.module.storageTypes[storage - 1]
    if data.kind != ScalarStorage or data.scalar != g.kind(v):
      address = g.untyped(p)
  let stored = if g.rawFloatStorage: g.canonicalResult(v) else: v
  discard g.emit(IrInstruction(op: StoreOp, alignment: 1), [address, stored])

proc allocate(g: var Lower, bytes: int, align = 8,
    storage = 0'i32): ValueId =
  ## Allocates bounded stack storage or a thread arena slice.
  if bytes > int(arenaThreshold):
    g.arena = aligned(g.arena, align)
    result = g.emit(IrInstruction(op: OffsetAddressOp,
      offset: int64(g.arena)), [ValueId(3), g.constant(0)], AddressType)
    g.plan.module.functions[g.fn].values[int32(result)].storage = storage
    g.arena = int(sizeAdd(g.arena, bytes, g.line))
    g.highArena = max(g.highArena, g.arena)
  else:
    let slot = g.plan.module.functions[g.fn].slots.len
    g.plan.module.functions[g.fn].slots.add(IrSlot(
      byteCount: int32(max(1, bytes)), alignment: int32(align),
      storage: storage))
    result = g.emit(IrInstruction(op: SlotAddressOp,
      target: int32(slot)), [], AddressType, storage)

proc allocType(g: var Lower, t: Typ): ValueId =
  ## Allocates one native value.
  let l = g.plan.layouts[g.layout(t)]
  g.allocate(int(l.bytes), int(l.align), g.storage(t))

proc clear(g: var Lower, p: ValueId, bytes: int) =
  ## Initializes all bytes including padding.
  discard g.emit(IrInstruction(op: ClearBytesOp,
    byteCount: int32(bytes),
    target: g.plan.module.functions[g.fn].values[int32(p)].storage), [p])

proc copy(g: var Lower, p, value: ValueId, t: Typ) =
  ## Writes an expression value into its destination representation.
  if aggregate(t):
    discard g.emit(IrInstruction(op: MoveBytesOp,
      byteCount: int32(g.size(t)), target: g.storage(t)), [p, value])
  else:
    g.store(p, g.convert(value, scalar(t)))

proc read(g: var Lower, p: ValueId, t: Typ): ValueId =
  ## Materializes scalar values while aggregates retain their address.
  if aggregate(t): p
  elif t.kind == IntType: g.convert(g.load(p, scalar(t)), Int64Type)
  else: g.load(p, scalar(t))

proc blockId(g: var Lower): int =
  ## Appends an empty control flow block.
  result = g.plan.module.functions[g.fn].blocks.len
  g.plan.module.functions[g.fn].blocks.add(IrBlock())

proc live(g: Lower): bool =
  ## Reports whether the current block needs a terminator.
  g.plan.module.functions[g.fn].blocks[g.current].terminator.kind ==
    UnsetTerminator

proc jump(g: var Lower, target: int, values: openArray[ValueId] = []) =
  ## Terminates the active path with a direct edge and optional SSA arguments.
  if not g.live: return
  let first = g.plan.module.functions[g.fn].edges.len
  g.plan.module.functions[g.fn].edges.add(IrEdge(target: BlockId(target),
    arguments: g.operands(values)))
  g.plan.module.functions[g.fn].blocks[g.current].terminator =
    IrTerminator(kind: JumpTerminator,
      edges: Span(first: int32(first), count: 1))

proc branch(g: var Lower, cond: ValueId, yes, no: int) =
  ## Terminates a conditional path with both explicit successors.
  let first = g.plan.module.functions[g.fn].edges.len
  g.plan.module.functions[g.fn].edges.add(IrEdge(target: BlockId(yes)))
  g.plan.module.functions[g.fn].edges.add(IrEdge(target: BlockId(no)))
  g.plan.module.functions[g.fn].blocks[g.current].terminator =
    IrTerminator(kind: BranchTerminator, arguments: g.operands([cond]),
      edges: Span(first: int32(first), count: 2))

proc expression(g: var Lower, e: Expr): ValueId
proc rangeCall(g: var Lower, e: Expr): ValueId
proc path(g: var Lower, e: Expr): ValueId
proc assignExpression(g: var Lower, dest: ValueId, e: Expr, t: Typ)

proc packed(g: var Lower, args: seq[Expr], host: var NativeHost): ValueId =
  ## Captures arguments in source order into a fixed storage frame.
  var bytes = 0
  for a in args:
    let t = if a.typ.kind == StringLitType:
        Typ(kind: StringType, len: int64(a.sval.len))
      else: a.typ
    let tid = g.layout(t)
    let l = g.plan.layouts[tid]
    bytes = aligned(bytes, int(l.align))
    host.paramTypes.add(tid)
    host.paramOffsets.add(bytes)
    bytes += int(l.bytes)
  result = g.allocate(bytes)
  for i, a in args:
    let value = g.expression(a)
    if a.typ.kind == StringLitType:
      discard g.emit(IrInstruction(op: MoveBytesOp,
        byteCount: int32(g.plan.layouts[host.paramTypes[i]].bytes)),
        [g.offset(result, host.paramOffsets[i]), value])
    else:
      g.copy(g.offset(result, host.paramOffsets[i]), value, a.typ)

proc hostCall(g: var Lower, host: NativeHost, receiver, args,
    output: ValueId) =
  ## Calls the runtime dispatcher with its stable metadata index.
  let id = g.plan.hosts.len
  g.plan.hosts.add(host)
  g.plan.module.hosts.add(IrHost(name: "nifty." & $id & "." &
    host.operation, binding: int32(id), failureMode: NoFailCall,
    resetFloatMode: host.kind == EmbeddedHost,
    signature: IrSignature(parameters: @[AddressType, Int64Type,
      AddressType, AddressType, AddressType])))
  discard g.emit(IrInstruction(op: HostCallOp, target: int32(id)),
    [ValueId(0), g.constant(int64(id)), receiver, args, output])

proc null(g: var Lower): ValueId =
  ## Defines a null address for absent ABI payloads.
  g.constant(0, AddressType)

proc markDropFloor(g: Lower): int =
  g.tempDrops.len

proc flushTempDrops(g: var Lower, floor = 0) =
  while g.tempDrops.len > floor:
    let item = g.tempDrops.pop()
    let host = NativeHost(kind: ContainerHost, operation: "drop",
      receiverType: g.layout(item.typ), resultType: -1)
    g.hostCall(host, item.address, g.null, g.null)

proc data(g: var Lower, base: ValueId, t: Typ): ValueId =
  ## Finds container elements in inline or heap storage.
  let layout = g.plan.layouts[g.layout(t)]
  if layout.dynamic:
    g.load(g.offset(base, layout.dataOffset), AddressType)
  else:
    g.offset(base, layout.dataOffset)

proc borrowedView(g: var Lower, source: ValueId, t: Typ): ValueId =
  ## Presents fixed string or sequence storage as a read-only growable view.
  let layout = g.plan.layouts[g.layout(t)]
  result = g.allocate(24)
  g.clear(result, 24)
  g.store(result, g.load(source))
  g.store(g.offset(result, 8), g.constant(layout.capacity))
  g.store(g.offset(result, 16), g.offset(source, layout.dataOffset))

proc methodCall(g: var Lower, e: Expr, discardResult = false): ValueId =
  ## Dispatches total bounded container operations over fixed layouts.
  let bt = e.kids[0].typ
  let receiver = g.path(e.kids[0])
  when not defined(nimkeyNoIrInlinePops):
    if bt.kind == SeqType and e.sval == "pop" and not hasOwned(bt.elem):
      # Checking proves a nonempty sequence before permitting pop.
      # Discarded nonowning payloads need no copy or element read.
      let index = g.binary(SubtractOp, g.load(receiver), g.constant(1))
      g.store(receiver, index)
      if discardResult:
        return NoValue
      let displacement = g.binary(MultiplyOp, index,
        g.constant(g.size(bt.elem)))
      let source = g.emit(IrInstruction(op: OffsetAddressOp),
        [g.data(receiver, bt), displacement], AddressType)
      let output = g.allocType(e.typ)
      g.copy(output, g.read(source, e.typ), e.typ)
      return g.read(output, e.typ)
  var host = NativeHost(kind: ContainerHost,
    operation: (if e.moveAppend: "pushMove" else: e.sval),
    receiverType: g.layout(bt), resultType: g.layout(e.typ))
  when not defined(nimkeyNoIrInlineAppends):
    let directByte = bt.kind == StringType and bt.dynamic and e.sval == "addByte"
    let directItem = bt.kind == SeqType and bt.dynamic and
      e.sval in ["add", "push"] and not hasOwned(bt.elem)
    if directByte or directItem:
      # Evaluate/capture once, before observing the receiver's capacity.
      # The ABI argument copy is needed only when growth calls the runtime.
      let value = g.expression(e.kids[1])
      # Reserved-capacity appends store the payload and update the length.
      # Keep the existing fallible runtime operation for growth/owned items.
      let count = g.load(receiver)
      let capacity = g.load(g.offset(receiver, 8))
      let fast = g.blockId
      let slow = g.blockId
      let done = g.blockId
      # The fast result stays scalar; only the runtime needs output storage.
      let success = ValueId(g.plan.module.functions[g.fn].values.len)
      g.plan.module.functions[g.fn].values.add(IrValue(valueType: BoolType))
      g.plan.module.functions[g.fn].blocks[done].parameters =
        Span(first: int32(success), count: 1)
      g.branch(g.compare(LessComparison, count, capacity), fast, slow)
      g.current = fast
      let displacement = if directByte: count else:
        g.binary(MultiplyOp, count, g.constant(g.size(bt.elem)))
      let destination = g.emit(IrInstruction(op: OffsetAddressOp),
        [g.data(receiver, bt), displacement], AddressType)
      if directByte:
        g.store(destination, g.convert(value, UInt8Type))
      else:
        g.copy(destination, value, bt.elem)
      g.store(receiver, g.emit(IrInstruction(op: AddOp),
        [count, g.constant(1)], Int64Type))
      g.jump(done, [g.constant(1, BoolType)])
      g.current = slow
      let argumentType = if e.kids[1].typ.kind == StringLitType:
          Typ(kind: StringType, len: int64(e.kids[1].sval.len))
        else: e.kids[1].typ
      host.paramTypes = @[g.layout(argumentType)]
      host.paramOffsets = @[0]
      let args = g.allocate(g.size(argumentType))
      g.copy(args, value, argumentType)
      let output = g.allocType(e.typ)
      g.hostCall(host, receiver, args, output)
      g.jump(done, [g.read(output, e.typ)])
      g.current = done
      return success
  let args = g.packed(e.kids[1 .. ^1], host)
  let output = if e.typ.isNil: g.null else: g.allocType(e.typ)
  g.hostCall(host, receiver, args, output)
  if producesHeapOwner(e) and not e.consumedOwner:
    g.tempDrops.add((e.typ, output))
  if e.typ.isNil: NoValue else: g.read(output, e.typ)

proc floatBits(g: var Lower, e: Expr): ValueId =
  ## Casts between equally wide floats and integers without converting.
  let
    single = e.sval in ["__float32Bits", "__bitsFloat32"]
    bits = if single: UInt32Type else: Int64Type
    value = g.expression(e.kids[0])
    toInteger = e.typ.kind == IntType
    source = g.convert(value, if toInteger: scalar(e.kids[0].typ) else: bits)
    target = if toInteger: bits elif single: Float32Type else: Float64Type
  result = g.emit(IrInstruction(op: ConvertOp, conversion: BitcastConversion),
    [source], target)
  if toInteger: result = g.convert(result, Int64Type)
  else: result = g.canonicalResult(result)

proc mathOperation(g: var Lower, name: string, value: ValueId): ValueId =
  ## Emits an exact IEEE operation. NaN signs differ between processors, so
  ## every NaN result becomes the positive quiet one.
  let kind = g.kind(value)
  case name
  of "bits":
    return g.emit(IrInstruction(op: ConvertOp, conversion: BitcastConversion),
      [g.canonicalResult(value)], Int64Type)
  of "fromBits":
    return g.emit(IrInstruction(op: ConvertOp, conversion: BitcastConversion),
      [value], Float64Type)
  else: discard
  let
    op = case name
      of "sqrt": SqrtOp
      of "floor": FloorOp
      else: RoundOp
    root = g.emit(IrInstruction(op: op), [value], kind)
  g.canonicalResult(root)

proc floatInt(g: var Lower, value: ValueId): ValueId =
  ## Implements saturating truncation including NaN and infinities.
  let v = g.convert(value, Float64Type)
  let output = g.allocate(8)
  let nanBlock = g.blockId
  let rangeBlock = g.blockId
  let highBlock = g.blockId
  let lowTest = g.blockId
  let lowBlock = g.blockId
  let castBlock = g.blockId
  let done = g.blockId
  g.branch(g.compare(NotEqualComparison, v, v), nanBlock, rangeBlock)
  g.current = nanBlock
  g.store(output, g.constant(0))
  g.jump(done)
  g.current = rangeBlock
  g.branch(g.compare(GreaterEqualComparison, v,
    g.constant(cast[int64](9223372036854775808.0), Float64Type)),
    highBlock, lowTest)
  g.current = highBlock
  g.store(output, g.constant(high(int64)))
  g.jump(done)
  g.current = lowTest
  g.branch(g.compare(LessEqualComparison, v,
    g.constant(cast[int64](-9223372036854775808.0), Float64Type)),
    lowBlock, castBlock)
  g.current = lowBlock
  g.store(output, g.constant(low(int64)))
  g.jump(done)
  g.current = castBlock
  g.store(output, g.convert(v, Int64Type))
  g.jump(done)
  g.current = done
  g.load(output)

proc addressParam(g: Lower, p: Param): bool =
  ## Selects native packet storage without redefining borrow semantics.
  # The checker protects readonly array borrows from writes through aliases
  # and later argument effects. Pass their storage just like other borrows;
  # copying it into the argument packet is unnecessary, even without inlining.
  g.source.mode(p.binding).isBorrow

proc foreignBuffer(g: var Lower, address: ValueId, p: Param): ValueId =
  ## Writable arguments retain their address. For a const array use a
  ## bounded snapshot so this cannot write to shared or read-only storage.
  let t = p.typ
  if t.kind == FloatType:
    g.store(address, g.canonicalResult(g.load(address, scalar(t))))
    return address
  result = if p.isVar: address else: g.allocType(t)
  let
    index = g.allocate(8)
    test = g.blockId()
    body = g.blockId()
    done = g.blockId()
  g.store(index, g.constant(0))
  g.jump(test)
  g.current = test
  let i = g.load(index)
  g.branch(g.compare(LessComparison, i, g.constant(t.len)), body, done)
  g.current = body
  let
    offset = g.binary(MultiplyOp, i, g.constant(t.elem.width))
    src = g.emit(IrInstruction(op: OffsetAddressOp), [address, offset], AddressType)
    dst = if p.isVar: src else:
      g.emit(IrInstruction(op: OffsetAddressOp), [result, offset], AddressType)
  g.store(dst, g.canonicalResult(g.load(src, scalar(t.elem))))
  g.store(index, g.binary(AddOp, i, g.constant(1)))
  g.jump(test)
  g.current = done

proc statements(g: var Lower, body: seq[Stmt], scope: int)

proc canInlineRoutine(g: Lower, r: Routine): bool =
  ## Selects small loop-free, drop-free routines for native call-site inlining.
  if r.isNil or g.inlineStack.len >= 2 or
      (g.routine != nil and r.name == g.routine.name):
    return false
  for fr in g.inlineStack:
    if fr.routine.name == r.name:
      return false
  if r.hostBinding or r.externLib != "" or r.generic or r.unionDispatcher or
      r.observer or r.kind notin {FuncRoutine, ProcRoutine}:
    return false
  if r.ret != nil and (aggregate(r.ret) or hasOwned(r.ret)):
    return false
  for p in r.params:
    if not g.addressParam(p) and (aggregate(p.typ) or hasOwned(p.typ)):
      return false
  if r.bodyScope >= 0 and r.bodyScope < g.source.semantics.scopes.len and
      g.source.semantics.scopes[r.bodyScope].drops.len > 0:
    return false
  var
    nodes = 0
    ok = true
  proc checkScope(scope: int) =
    if scope >= 0 and scope < g.source.semantics.scopes.len and
        g.source.semantics.scopes[scope].drops.len > 0:
      ok = false
  proc checkExpr(ex: Expr) =
    if ex.isNil or not ok:
      return
    inc nodes
    if nodes > 64 or ex.wrapOpt or ex.unwrapOpt or
        (ex.typ != nil and (ex.typ.opt or hasOwned(ex.typ))):
      ok = false
      return
    case ex.kind
    of IntExpr, BoolExpr, FloatExpr, IdentExpr:
      discard
    of NegExpr, NotExpr:
      checkExpr(ex.kids[0])
    of FieldExpr:
      if ex.isOptOk or ex.sval in ["toCString", "toInt"]:
        ok = false
        return
      checkExpr(ex.kids[0])
    of IndexExpr:
      if ex.kids[0].typ != nil and ex.kids[0].typ.kind == SparseMapType:
        ok = false
        return
      checkExpr(ex.kids[0])
      checkExpr(ex.kids[1])
    of BinExpr:
      if ex.kids[0].typ != nil and ex.kids[0].typ.kind in
          {StringType, StringLitType, SetType, SeqType, ArrayType,
           DenseMapType, SparseMapType}:
        ok = false
        return
      checkExpr(ex.kids[0])
      checkExpr(ex.kids[1])
    of CallExpr:
      if ex.sval notin g.routines and ex.sval[0] != '@':
        ok = false
        return
      for ch in ex.kids:
        checkExpr(ch)
    else:
      ok = false
  proc checkBody(list: seq[Stmt]) =
    for st in list:
      if not ok:
        return
      inc nodes
      if nodes > 64:
        ok = false
        return
      case st.kind
      of LetStmt, VarStmt:
        if st.typ.isNil or aggregate(st.typ) or hasOwned(st.typ):
          ok = false
          return
        checkExpr(st.init)
      of AssignStmt:
        if st.lhs.kind == IndexExpr and st.lhs.kids[0].typ != nil and
            st.lhs.kids[0].typ.kind in {DenseMapType, SparseMapType}:
          ok = false
          return
        if hasOwned(st.lhs.typ):
          ok = false
          return
        checkExpr(st.lhs)
        checkExpr(st.rhs)
      of IfStmt:
        for br in st.elifs:
          checkScope(br.scope)
          checkExpr(br.cond)
          checkBody(br.body)
        checkScope(st.elseScope)
        checkBody(st.elseBody)
      of BlockStmt:
        checkScope(st.bodyScope)
        checkBody(st.body)
      of ReturnStmt:
        if st.drops.len > 0:
          ok = false
          return
        checkExpr(st.value)
      of CallStmt, DiscardStmt:
        checkExpr(st.value)
      else:
        ok = false
  checkBody(r.body)
  ok

proc routineCall(g: var Lower, e: Expr, dest = NoValue): ValueId =
  ## Captures value and mutable arguments before calling a routine.
  let index = g.routines[e.sval]
  let r = g.source.routines[index - 1]
  # Skip the inline analysis before it captures the growing lowering state.
  # Embedded scripts keep calls separate for per-function code reuse.
  if g.optSpeed and g.canInlineRoutine(r):
    var paramBindings = newSeq[Binding](r.params.len)
    for i in e.argumentOrder:
      let a = e.kids[i]
      let p = r.params[i]
      if g.addressParam(p):
        let source = g.path(a)
        let address = if a.borrowedView:
            g.borrowedView(source, a.typ)
          else: source
        var bnd = Binding(address: address, typ: p.typ)
        if not a.borrowedView and a.kind == IdentExpr and not a.unwrapOpt and
            a.binding in g.bindings and
            g.source.mode(p.binding) == ReadBorrowMode:
          let callerBnd = g.bindings[a.binding]
          bnd.hasCachedLen = callerBnd.hasCachedLen
          bnd.cachedLen = callerBnd.cachedLen
          bnd.hasCachedData = callerBnd.hasCachedData
          bnd.cachedData = callerBnd.cachedData
        paramBindings[i] = bnd
      else:
        let slot = g.allocType(p.typ)
        g.assignExpression(slot, a, p.typ)
        paramBindings[i] = Binding(address: slot, typ: p.typ)
    var touchedIds: seq[BindingId]
    proc addTouched(id: BindingId) =
      if id > 0 and id notin touchedIds:
        touchedIds.add(id)
    for p in r.params:
      addTouched(p.binding)
    proc collectLocals(list: seq[Stmt]) =
      for st in list:
        if st.kind in {LetStmt, VarStmt}:
          addTouched(st.binding)
        collectLocals(st.body)
        for br in st.elifs:
          collectLocals(br.body)
        collectLocals(st.elseBody)
    collectLocals(r.body)
    var saved: seq[tuple[id: BindingId, had: bool, old: Binding]]
    for id in touchedIds:
      if id in g.bindings:
        saved.add((id, true, g.bindings[id]))
      else:
        saved.add((id, false, Binding()))
    for i, p in r.params:
      g.bindings[p.binding] = paramBindings[i]
    let
      output = if r.ret.isNil: g.null
        elif int32(dest) >= 0: dest
        else: g.allocType(r.ret)
      exitBlock = g.blockId
      savedArena = g.arena
      savedLine = g.line
    g.inlineStack.add(InlineFrame(
      routine: r,
      retAddr: output,
      exitBlock: exitBlock,
      savedBindings: saved
    ))
    g.statements(r.body, r.bodyScope)
    if g.live:
      g.jump(exitBlock)
    let frame = g.inlineStack.pop()
    for item in frame.savedBindings:
      if item.had:
        g.bindings[item.id] = item.old
      else:
        g.bindings.del(item.id)
    g.arena = savedArena
    g.line = savedLine
    g.current = exitBlock
    return if r.ret.isNil: NoValue else: g.read(output, r.ret)
  var offsets: seq[int]
  var bytes = 0
  for p in r.params:
    let borrowed = g.addressParam(p)
    bytes = aligned(bytes, if borrowed: 8 else:
      int(g.plan.layouts[g.layout(p.typ)].align))
    offsets.add(bytes)
    bytes = int(nativeSize(sizeAdd(bytes,
      (if borrowed: 8 else: g.size(p.typ))), g.line))
  let argumentType = g.argumentTypes[index]
  let argumentLayout = g.plan.module.storageTypes[argumentType - 1]
  let args = if bytes == 0: g.allocate(0)
    else: g.allocate(int(argumentLayout.byteCount),
      int(argumentLayout.alignment), argumentType)
  for i in e.argumentOrder:
    let a = e.kids[i]
    let p = r.params[i]
    let destination = g.fieldAddress(args, p.name, offsets[i])
    if g.addressParam(p):
      let source = g.path(a)
      let address = if a.borrowedView:
          g.borrowedView(source, a.typ)
        else: source
      g.store(destination, address)
    else:
      g.assignExpression(destination, a, p.typ)
  let output = if r.ret.isNil: g.null
    elif int32(dest) >= 0: dest
    else: g.allocType(r.ret)
  if r.hostBinding:
    if hasOwned(r.ret): g.clear(output, g.size(r.ret))
    var host = NativeHost(kind: EmbeddedHost, operation: r.cname,
      receiverType: -1, resultType: g.layout(r.ret),
      paramOffsets: offsets)
    for p in r.params:
      host.paramTypes.add(g.layout(p.typ))
      host.paramVars.add(g.addressParam(p))
    g.hostCall(host, g.null, args, output)
  elif r.externLib != "":
    var host = NativeHost(kind: ExternHost, operation: r.name,
      symbol: (if r.cname != "": r.cname else: r.name),
      library: r.externLib, resultType: g.layout(r.ret),
      receiverType: -1, paramOffsets: offsets)
    var values: seq[ValueId]
    var parameters: seq[IrType]
    for i, p in r.params:
      host.paramTypes.add(g.layout(p.typ))
      host.paramVars.add(g.source.mode(p.binding) == MutBorrowMode)
      var v: ValueId
      if g.addressParam(p):
        v = g.load(g.offset(args, offsets[i]), AddressType)
        if p.typ.kind in {StringType, CStringType}:
          v = g.data(v, p.typ)
      elif p.typ.kind in {StringType, CStringType}:
        v = g.data(g.offset(args, offsets[i]), p.typ)
      elif aggregate(p.typ):
        v = g.offset(args, offsets[i])
      else:
        v = g.load(g.offset(args, offsets[i]), scalar(p.typ))
      if not g.rawFloatStorage and (p.typ.floatBuffer or
          (p.typ.kind == FloatType and p.isVar)):
        v = g.foreignBuffer(v, p)
      values.add(g.canonicalResult(v))
      parameters.add(g.kind(v))
    let id = g.plan.hosts.len
    g.plan.hosts.add(host)
    let returns = if r.ret.isNil: newSeq[IrType]() else: @[scalar(r.ret)]
    g.plan.module.hosts.add(IrHost(name: host.symbol, binding: int32(id),
      failureMode: NoFailCall, resetFloatMode: true,
      signature: IrSignature(parameters: parameters, returns: returns)))
    let v = g.emit(IrInstruction(op: HostCallOp, target: int32(id),
      results: Span(count: int32(returns.len))), values,
      if r.ret.isNil: Int64Type else: scalar(r.ret))
    if not r.ret.isNil: g.copy(output, g.canonicalResult(v), r.ret)
  else:
    let zero = g.constant(0)
    g.patches.add(g.plan.module.functions[g.fn].instructions.len)
    let arena = g.emit(IrInstruction(op: OffsetAddressOp),
      [ValueId(3), zero], AddressType)
    let signature = g.plan.module.functions[index].signature
    var passed = @[ValueId(0), args, output, arena]
    for i, storage in signature.parameterStorage:
      if g.plan.module.functions[g.fn].values[int32(passed[i])].storage !=
          storage:
        passed[i] = g.untyped(passed[i])
        g.plan.module.functions[g.fn].values[int32(passed[i])].storage =
          storage
    discard g.emit(IrInstruction(op: CallOp, target: int32(index)), passed)
    g.calls[g.fn].add(index)
  if producesHeapOwner(e) and not e.consumedOwner:
    g.tempDrops.add((r.ret, output))
  if r.ret.isNil: NoValue else: g.read(output, r.ret)

proc path(g: var Lower, e: Expr): ValueId =
  ## Evaluates a storage path, including every index, left to right.
  case e.kind
  of UnionProjectExpr:
    result = g.offset(g.path(e.kids[0]),
      int(unionPayloadOffset(e.kids[0].typ)))
    g.plan.module.functions[g.fn].values[int32(result)].storage =
      g.storage(e.typ)
  of IdentExpr:
    if e.symKind == GlobalSym:
      # A proven optional has its base type here, but the global keeps its own.
      let target = g.globals[e.sval]
      result = g.emit(IrInstruction(op: GlobalAddressOp, target: int32(target)),
        [], AddressType, g.plan.module.globals[target].storage)
    else:
      result = g.bindings[e.binding].address
    if e.unwrapOpt:
      result = g.fieldAddress(result, "value", 0)
  of FieldExpr:
    if not e.isOptOk and e.kids[0].typ.kind != ObjectType:
      return g.expression(e)
    var p = g.path(e.kids[0])
    let l = g.plan.layouts[g.layout(e.kids[0].typ)]
    if e.isOptOk:
      return g.fieldAddress(p, "ok", l.okOffset)
    for f in l.fields:
      if f.name == e.sval:
        result = g.fieldAddress(p, f.name, f.offset)
        if e.unwrapOpt:
          result = g.fieldAddress(result, "value", 0)
        return result
    raise newException(NiftyError,
      "Internal compiler error: native field unavailable: " & e.sval)
  of IndexExpr:
    let base = g.path(e.kids[0])
    let index = g.expression(e.kids[1])
    let bt = e.kids[0].typ
    let l = g.plan.layouts[g.layout(bt)]
    if bt.kind == SparseMapType:
      var host = NativeHost(kind: ContainerHost, operation: "address",
        receiverType: g.layout(bt), resultType: -1)
      host.paramTypes = @[g.layout(e.kids[1].typ)]
      host.paramOffsets = @[0]
      let args = g.allocType(e.kids[1].typ)
      g.copy(args, index, e.kids[1].typ)
      let output = g.allocate(8)
      g.hostCall(host, base, args, output)
      return g.load(output, AddressType)
    let adjusted = if bt.kind == DenseMapType:
        g.binary(SubtractOp, index, g.constant(l.lower))
      else: index
    let stride = if bt.kind == StringType: 1
      elif bt.kind == DenseMapType: g.size(bt.val)
      else: g.size(bt.elem)
    let displacement = g.binary(MultiplyOp, adjusted,
      g.constant(int64(stride)))
    let start = if bt.kind == DenseMapType: l.valOffset
      elif bt.kind in {SeqType, StringType} and not bt.dynamic:
        l.dataOffset else: 0
    let storage =
      if bt.dynamic:
        if e.kids[0].kind == IdentExpr and not e.kids[0].unwrapOpt and
            e.kids[0].binding in g.bindings and
            g.bindings[e.kids[0].binding].hasCachedData:
          g.bindings[e.kids[0].binding].cachedData
        else:
          g.data(base, bt)
      else: base
    result = g.emit(IrInstruction(op: OffsetAddressOp,
      offset: int64(start)), [storage, displacement], AddressType)
  else:
    result = g.expression(e)

proc clearMovedLocals(g: var Lower, e: Expr) =
  if e == nil: return
  if e.kind == IdentExpr and e.movedLocal and e.symKind == LocalSym and e.binding > 0:
    let b = g.bindings[e.binding]
    g.clear(b.address, g.size(b.typ))
  elif e.kind == UnionWrapExpr and e.kids.len == 1:
    g.clearMovedLocals(e.kids[0])

proc expression(g: var Lower, e: Expr): ValueId =
  ## Evaluates one checked expression with source language sequencing.
  g.line = e.line
  if e.wrapOpt:
    let saved = e.typ
    let wasConsumed = e.consumedOwner
    e.typ = e.wrapSource
    e.wrapOpt = false
    e.consumedOwner = true
    let value = g.expression(e)
    e.typ = saved
    e.wrapOpt = true
    e.consumedOwner = wasConsumed
    let output = g.allocType(saved)
    g.clear(output, g.size(saved))
    g.copy(output, value, deOpt(saved))
    g.store(g.offset(output, g.plan.layouts[g.layout(saved)].okOffset),
      g.constant(1, irs.BoolType))
    if producesHeapOwner(e) and not wasConsumed:
      g.tempDrops.add((saved, output))
    return output
  case e.kind
  of ObjectExpr:
    result = g.allocType(e.typ)
    g.clear(result, g.size(e.typ))
    if e.kids.len < e.typ.fields.len and needsDefaultInit(e.typ):
      let host = NativeHost(kind: ContainerHost, operation: "initialize",
        receiverType: g.layout(e.typ), resultType: -1)
      g.hostCall(host, result, g.null, g.null)
    if e.kids.len > 0:
      let layout = g.plan.layouts[g.layout(e.typ)]
      for i, child in e.kids:
        let index = e.constructorField(i)
        let field = layout.fields[index]
        g.assignExpression(g.fieldAddress(result, field.name, field.offset),
          child, e.typ.fields[index].typ)
        g.clearMovedLocals(child)
    if producesHeapOwner(e) and not e.consumedOwner:
      g.tempDrops.add((e.typ, result))
  of ArrayExpr:
    result = g.allocType(e.typ)
    g.clear(result, g.size(e.typ))
    let elemSize = g.size(e.typ.elem)
    for i, child in e.kids:
      g.assignExpression(g.offset(result, i * elemSize), child, e.typ.elem)
    if producesHeapOwner(e) and not e.consumedOwner:
      g.tempDrops.add((e.typ, result))
  of IfExpr:
    let cond = g.expression(e.kids[0])
    let slot = g.allocType(e.typ)
    let thenBlock = g.blockId
    let elseBlock = g.blockId
    let doneBlock = g.blockId
    g.branch(cond, thenBlock, elseBlock)
    g.current = thenBlock
    g.assignExpression(slot, e.kids[1], e.typ)
    g.jump(doneBlock)
    g.current = elseBlock
    g.assignExpression(slot, e.kids[2], e.typ)
    g.jump(doneBlock)
    g.current = doneBlock
    result = if aggregate(e.typ): slot else: g.read(slot, e.typ)
  of UnionWrapExpr:
    result = g.allocType(e.typ)
    g.clear(result, g.size(e.typ))
    g.assignExpression(g.offset(result, int(unionPayloadOffset(e.typ))),
      e.kids[0], e.kids[0].typ)
    g.store(result, g.constant(e.kids[0].typ.typeId))
    if producesHeapOwner(e) and not e.consumedOwner:
      g.tempDrops.add((e.typ, result))
  of UnionProjectExpr:
    result = g.read(g.path(e), e.typ)
    if aggregate(e.typ):
      let captured = g.allocType(e.typ)
      g.copy(captured, result, e.typ)
      result = captured
  of TypeIdExpr:
    if e.ival > 0:
      if e.kids.len > 0:
        discard g.expression(e.kids[0])
      result = g.constant(e.ival)
    else:
      result = g.load(g.path(e.kids[0]))
  of NoneExpr:
    result = g.allocType(e.typ)
    g.clear(result, g.size(e.typ))
  of IntExpr:
    result = g.constant(e.ival)
  of FloatExpr:
    result = if e.typ.width == 4:
        g.constant(int64(cast[uint32](float32(canonicalFloat(e.fval)))), Float32Type)
      else: g.constant(cast[int64](canonicalFloat(e.fval)), Float64Type)
  of BoolExpr:
    result = g.constant(int64(e.bval), irs.BoolType)
  of StrExpr:
    let terminated = e.typ.kind == CStringType
    let fixed = e.typ.kind == StringLitType or e.typ.dynamic
    let t = if fixed:
        Typ(kind: StringType, len: int64(e.sval.len + ord(terminated))) else: e.typ
    let storage = g.allocType(t)
    let totalBytes = g.size(t)
    g.clear(storage, totalBytes)
    g.store(storage, g.constant(int64(e.sval.len + ord(terminated))))
    if totalBytes > 32:
      var pos = 0
      while pos < e.sval.len:
        var word = 0'u64
        let limit = min(8, e.sval.len - pos)
        for j in 0 ..< limit:
          word = word or (uint64(uint8(ord(e.sval[pos + j]))) shl (j * 8))
        g.store(g.offset(storage, 8 + pos),
          g.constant(cast[int64](word), UInt64Type))
        pos += 8
    else:
      for i, c in e.sval:
        g.store(g.offset(storage, 8 + i),
          g.constant(int64(ord(c)), UInt8Type))
    result = if e.typ.dynamic: g.borrowedView(storage, t) else: storage
  of IdentExpr:
    if e.symKind == ConstSym:
      return g.constant(g.constants[e.sval])
    result = g.read(g.path(e), e.typ)
    if e.unwrapOpt:
      result = g.read(g.path(e), deOpt(e.typ))
    if aggregate(e.typ) and e.typ.kind != ArrayType:
      let captured = g.allocType(e.typ)
      g.copy(captured, result, e.typ)
      result = captured
  of IndexExpr:
    let p = g.path(e)
    if e.kids[0].typ.kind == StringType:
      result = g.convert(g.load(p, UInt8Type), Int64Type)
    else:
      result = g.read(p, e.typ)
      if aggregate(e.typ) and e.typ.kind != ArrayType:
        let captured = g.allocType(e.typ)
        g.copy(captured, result, e.typ)
        result = captured
  of NegExpr:
    let value = g.expression(e.kids[0])
    result = g.emit(IrInstruction(op: NegateOp), [value], g.kind(value))
  of NotExpr:
    result = g.binary(XorOp, g.expression(e.kids[0]),
      g.constant(1, irs.BoolType))
  of BinExpr:
    if e.sval in ["==", "!=", "<", "<=", ">", ">="] and e.kids[0].typ != nil and
        e.kids[0].typ.kind in {StringType, StringLitType}:
      proc strAddr(g: var Lower, x: Expr): ValueId =
        if x.kind in {IdentExpr, FieldExpr, IndexExpr}: g.path(x)
        else: g.expression(x)
      proc strData(g: var Lower, base: ValueId, t: Typ): ValueId =
        if t.kind == StringLitType: g.offset(base, 8)
        else: g.data(base, t)
      let aAddr = strAddr(g, e.kids[0])
      let bAddr = strAddr(g, e.kids[1])
      let aLen = g.load(aAddr)
      let bLen = g.load(bAddr)
      let aData = strData(g, aAddr, e.kids[0].typ)
      let bData = strData(g, bAddr, e.kids[1].typ)
      let outSlot = g.allocate(1, 1)
      if e.sval in ["==", "!="]:
        let equalVal = g.constant(if e.sval == "==": 1 else: 0, irs.BoolType)
        let diffVal = g.constant(if e.sval == "==": 0 else: 1, irs.BoolType)
        g.store(outSlot, diffVal)
        let checkLoop = g.blockId
        let test = g.blockId
        let body = g.blockId
        let step = g.blockId
        let matched = g.blockId
        let done = g.blockId
        g.branch(g.compare(EqualComparison, aLen, bLen), checkLoop, done)
        g.current = checkLoop
        let idxSlot = g.allocate(8)
        g.store(idxSlot, g.constant(0))
        g.jump(test)
        g.current = test
        g.branch(g.compare(LessComparison, g.load(idxSlot), aLen), body, matched)
        g.current = body
        let idx = g.load(idxSlot)
        let aByte = g.load(g.emit(IrInstruction(op: OffsetAddressOp, offset: 0),
          [aData, idx], AddressType), UInt8Type)
        let bByte = g.load(g.emit(IrInstruction(op: OffsetAddressOp, offset: 0),
          [bData, idx], AddressType), UInt8Type)
        g.branch(g.compare(EqualComparison, aByte, bByte), step, done)
        g.current = step
        g.store(idxSlot, g.binary(AddOp, idx, g.constant(1)))
        g.jump(test)
        g.current = matched
        g.store(outSlot, equalVal)
        g.jump(done)
        g.current = done
        return g.load(outSlot, irs.BoolType)
      else:
        let cmpOp =
          case e.sval
          of "<": LessComparison
          of "<=": LessEqualComparison
          of ">": GreaterComparison
          else: GreaterEqualComparison
        let minSlot = g.allocate(8)
        let useA = g.blockId
        let useB = g.blockId
        let loopInit = g.blockId
        let test = g.blockId
        let body = g.blockId
        let diffBlock = g.blockId
        let step = g.blockId
        let tieBlock = g.blockId
        let done = g.blockId
        g.branch(g.compare(LessComparison, aLen, bLen), useA, useB)
        g.current = useA
        g.store(minSlot, aLen)
        g.jump(loopInit)
        g.current = useB
        g.store(minSlot, bLen)
        g.jump(loopInit)
        g.current = loopInit
        let minLen = g.load(minSlot)
        let idxSlot = g.allocate(8)
        g.store(idxSlot, g.constant(0))
        g.jump(test)
        g.current = test
        g.branch(g.compare(LessComparison, g.load(idxSlot), minLen), body, tieBlock)
        g.current = body
        let idx = g.load(idxSlot)
        let aByte = g.convert(g.load(g.emit(IrInstruction(op: OffsetAddressOp, offset: 0),
          [aData, idx], AddressType), UInt8Type), Int64Type)
        let bByte = g.convert(g.load(g.emit(IrInstruction(op: OffsetAddressOp, offset: 0),
          [bData, idx], AddressType), UInt8Type), Int64Type)
        g.branch(g.compare(EqualComparison, aByte, bByte), step, diffBlock)
        g.current = diffBlock
        g.store(outSlot, g.compare(cmpOp, aByte, bByte))
        g.jump(done)
        g.current = step
        g.store(idxSlot, g.binary(AddOp, idx, g.constant(1)))
        g.jump(test)
        g.current = tieBlock
        g.store(outSlot, g.compare(cmpOp, aLen, bLen))
        g.jump(done)
        g.current = done
        return g.load(outSlot, irs.BoolType)
    if e.sval in ["+", "*", "-", "==", "!=", "<", "<=", ">", ">="] and
        e.kids[0].typ != nil and e.kids[0].typ.kind == SetType:
      let st = e.kids[0].typ
      let aAddr =
        if e.kids[0].kind in {IdentExpr, FieldExpr, IndexExpr}: g.path(e.kids[0])
        else: g.expression(e.kids[0])
      if e.sval in ["<", "<=", ">", ">="]:
        let swapAB = e.sval in [">", ">="]
        let lhsE = if swapAB: e.kids[1] else: e.kids[0]
        let rhsE = if swapAB: e.kids[0] else: e.kids[1]
        let lhsAddr =
          if lhsE.kind in {IdentExpr, FieldExpr, IndexExpr}: g.path(lhsE)
          else: g.expression(lhsE)
        var host = NativeHost(kind: ContainerHost, operation: "subset",
          receiverType: g.layout(st), resultType: g.layout(e.typ))
        let args = g.packed(@[rhsE], host)
        let output = g.allocType(e.typ)
        g.hostCall(host, lhsAddr, args, output)
        let subVal = g.read(output, e.typ)
        if e.sval in ["<", ">"]:
          let rhsAddr =
            if rhsE.kind in {IdentExpr, FieldExpr, IndexExpr}: g.path(rhsE)
            else: g.expression(rhsE)
          let strictLen = g.compare(LessComparison, g.load(lhsAddr), g.load(rhsAddr))
          return g.binary(AndOp, subVal, strictLen)
        return subVal
      let opName =
        case e.sval
        of "+": "union"
        of "*": "inter"
        of "-": "diff"
        else: "eq"
      var host = NativeHost(kind: ContainerHost, operation: opName,
        receiverType: g.layout(st),
        resultType: g.layout(e.typ))
      let args = g.packed(@[e.kids[1]], host)
      let output = g.allocType(e.typ)
      g.hostCall(host, aAddr, args, output)
      if e.sval == "!=":
        let eqVal = g.read(output, e.typ)
        return g.binary(XorOp, eqVal, g.constant(1, irs.BoolType))
      return if aggregate(e.typ): output else: g.read(output, e.typ)
    if e.sval in ["==", "!="] and e.kids[0].typ != nil and
        e.kids[0].typ.kind in {SeqType, ArrayType, DenseMapType, SparseMapType}:
      let ct = e.kids[0].typ
      let aAddr =
        if e.kids[0].kind in {IdentExpr, FieldExpr, IndexExpr}: g.path(e.kids[0])
        else: g.expression(e.kids[0])
      var host = NativeHost(kind: ContainerHost, operation: "eq",
        receiverType: g.layout(ct), resultType: g.layout(e.typ))
      let args = g.packed(@[e.kids[1]], host)
      let output = g.allocType(e.typ)
      g.hostCall(host, aAddr, args, output)
      let eqVal = g.read(output, e.typ)
      if e.sval == "!=":
        return g.binary(XorOp, eqVal, g.constant(1, irs.BoolType))
      return eqVal
    let a = g.expression(e.kids[0])
    if e.sval in ["and", "or"]:
      let output = g.allocate(1, 1)
      g.store(output, a)
      let rhs = g.blockId
      let done = g.blockId
      if e.sval == "and": g.branch(a, rhs, done)
      else: g.branch(a, done, rhs)
      g.current = rhs
      let rhsFloor = g.markDropFloor()
      g.store(output, g.expression(e.kids[1]))
      g.flushTempDrops(rhsFloor)
      g.jump(done)
      g.current = done
      return g.load(output, irs.BoolType)
    let b = g.expression(e.kids[1])
    case e.sval
    of "==", "!=", "<", "<=", ">", ">=":
      let op = case e.sval
        of "==": EqualComparison
        of "!=": NotEqualComparison
        of "<": LessComparison
        of "<=": LessEqualComparison
        of ">": GreaterComparison
        else: GreaterEqualComparison
      result = g.compare(op, a, b)
    else:
      let op = case e.sval
        of "+": AddOp
        of "-": SubtractOp
        of "*": MultiplyOp
        of "/": DivideOp
        of "%": RemainderOp
        of "bitand": AndOp
        of "bitor": OrOp
        of "bitxor": XorOp
        of "shl": ShiftLeftOp
        of "shr": ShiftRightOp
        else:
          raise newException(NiftyError,
            "Internal compiler error: unsupported native operator " & e.sval)
      if e.pow2Divisor and op in {DivideOp, RemainderOp} and
          e.typ.kind == IntType and e.kids[0].typ.width == 0 and
          e.kids[1].typ.width == 0 and e.kids[0].rlo >= 0:
        let
          ua = g.convert(a, UInt64Type)
          ub = g.convert(b, UInt64Type)
        if op == RemainderOp:
          let mask = g.binary(SubtractOp, ub, g.constant(1, UInt64Type))
          result = g.convert(g.binary(AndOp, ua, mask), Int64Type)
        else:
          let zero64 = g.constant(0, UInt64Type)
          var shift = zero64
          const Masks = [
            (0xAAAAAAAAAAAAAAAA'u64, 1'i64),
            (0xCCCCCCCCCCCCCCCC'u64, 2'i64),
            (0xF0F0F0F0F0F0F0F0'u64, 4'i64),
            (0xFF00FF00FF00FF00'u64, 8'i64),
            (0xFFFF0000FFFF0000'u64, 16'i64),
            (0xFFFFFFFF00000000'u64, 32'i64)
          ]
          for pair in Masks:
            let
              masked = g.binary(AndOp, ub,
                g.constant(cast[int64](pair[0]), UInt64Type))
              nonZero = g.compare(NotEqualComparison, masked, zero64)
              bitVal = g.emit(IrInstruction(op: SelectOp),
                [nonZero, g.constant(pair[1], UInt64Type), zero64], UInt64Type)
            shift = g.binary(OrOp, shift, bitVal)
          result = g.convert(g.binary(ShiftRightOp, ua, shift), Int64Type)
      elif op in {DivideOp, RemainderOp} and e.typ.kind == IntType and
          g.kind(a) == Int64Type and g.kind(b) == Int64Type and
          e.kids[0].rlo >= 0 and e.kids[0].rhi >= e.kids[0].rlo and
          e.kids[1].rlo > 0 and e.kids[1].rhi >= e.kids[1].rlo:
        # Checked nonnegative operands have identical unsigned semantics.
        # Retain that proof in the IR instead of paying signed divide guards.
        result = g.convert(g.binary(op, g.convert(a, UInt64Type),
          g.convert(b, UInt64Type)), Int64Type)
      else:
        result = g.binary(op, a, b)
  of CallExpr:
    if e.sval in ["float32", "float64"]:
      result = g.convert(g.expression(e.kids[0]), scalar(e.typ))
    elif e.sval in FloatBits:
      result = g.floatBits(e)
    elif e.sval[0] == '@':
      result = g.rangeCall(e)
    elif e.sval == "swap" and e.sval notin g.routines:
      let
        left = g.path(e.kids[0])
        right = g.path(e.kids[1])
        t = e.kids[0].typ
      if e.kids[0].kind == IndexExpr and e.kids[0].kids[0].typ != nil and
          e.kids[0].kids[0].typ.kind == StringType:
        let
          lv = g.load(left, irs.UInt8Type)
          rv = g.load(right, irs.UInt8Type)
        g.store(left, rv)
        g.store(right, lv)
      elif aggregate(t):
        let tmp = g.allocType(t)
        g.copy(tmp, left, t)
        g.copy(left, right, t)
        g.copy(right, tmp, t)
      else:
        let
          lv = g.read(left, t)
          rv = g.read(right, t)
        # Registers are wider than small elements.
        g.copy(left, rv, t)
        g.copy(right, lv, t)
      result = ValueId(-1)
    elif e.sval.mathOperation != "":
      result = g.mathOperation(e.sval.mathOperation, g.expression(e.kids[0]))
    else:
      result = g.routineCall(e)
  of FieldExpr:
    let bt = e.kids[0].typ
    if bt.kind == OpaqueType and e.sval == "isNull":
      result = g.compare(EqualComparison, g.expression(e.kids[0]), g.constant(0))
    elif not bt.opt and bt.kind == FloatType:
      result = g.floatInt(g.expression(e.kids[0]))
    elif e.sval in ["toInt", "toCString"] and bt.kind == StringType:
      result = g.methodCall(e)
    elif e.sval == "cap" and bt.dynamic:
      result = g.load(g.offset(g.path(e.kids[0]), 8))
    elif not bt.opt and bt.kind in {SeqType, StringType, SetType,
        QueueType, DenseMapType, SparseMapType}:
      if e.kids[0].kind == IdentExpr and not e.kids[0].unwrapOpt and
          e.kids[0].binding in g.bindings and
          g.bindings[e.kids[0].binding].hasCachedLen:
        result = g.bindings[e.kids[0].binding].cachedLen
      else:
        result = g.load(g.path(e.kids[0]))
    else:
      result = g.read(g.path(e), if e.unwrapOpt: deOpt(e.typ) else: e.typ)
      if aggregate(e.typ) and e.typ.kind != ArrayType:
        let captured = g.allocType(e.typ)
        g.copy(captured, result, e.typ)
        result = captured
  of MethodExpr:
    let bt = e.kids[0].typ
    if bt.opt and e.sval == "or":
      let base = g.expression(e.kids[0])
      let fallback = g.expression(e.kids[1])
      let output = g.allocType(e.typ)
      let yes = g.blockId
      let no = g.blockId
      let done = g.blockId
      g.branch(g.load(g.offset(base,
        g.plan.layouts[g.layout(bt)].okOffset), irs.BoolType), yes, no)
      g.current = yes
      g.copy(output, g.read(base, deOpt(bt)), e.typ)
      g.jump(done)
      g.current = no
      g.copy(output, fallback, e.typ)
      g.jump(done)
      g.current = done
      return g.read(output, e.typ)
    if bt.kind == FloatType:
      return g.floatInt(g.expression(e.kids[0]))
    result = g.methodCall(e)

include lowering_ranges

proc cleanup(g: var Lower, drops: seq[BindingId]) =
  ## Emits the destruction order already established by semantic analysis.
  for id in drops:
    let owner = g.bindings[id]
    let host = NativeHost(kind: ContainerHost, operation: "drop",
      receiverType: g.layout(owner.typ), resultType: -1)
    g.hostCall(host, owner.address, g.null, g.null)

proc assignExpression(g: var Lower, dest: ValueId, e: Expr, t: Typ) =
  ## Forwards caller storage directly through native destination returns.
  if e.kind == CallExpr and e.sval in g.routines and not e.wrapOpt:
    let ret = g.source.routines[g.routines[e.sval] - 1].ret
    if g.size(ret) == g.size(t) and
        (aggregate(t) or scalar(ret) == scalar(t)):
      discard g.routineCall(e, dest)
      return
  if aggregate(t) and e.kind in
      {IdentExpr, FieldExpr, IndexExpr, UnionProjectExpr} and
      not e.wrapOpt and not e.unwrapOpt:
    g.copy(dest, g.path(e), t)
    return
  g.copy(dest, g.expression(e), t)

proc initialized(g: var Lower, body: seq[Stmt], index: int): bool =
  ## Proves consecutive writes initialize every byte before the first read.
  let declaration = body[index]
  if declaration.kind notin {VarStmt, LetStmt} or
      declaration.init != nil or declaration.typ.kind != ObjectType or
      declaration.typ.opt or hasOwned(declaration.typ):
    return false
  proc mentions(e: Expr): bool =
    ## Detects every direct reference to the not-yet-initialized local.
    if e.isNil:
      return false
    if e.kind == IdentExpr and e.sval == declaration.name:
      return true
    for child in e.kids:
      if mentions(child):
        return true
  proc destination(g: var Lower, e: Expr, offset: var int): bool =
    ## Accepts only fixed fields rooted at the newly declared local.
    if e.kind == IdentExpr:
      return e.sval == declaration.name
    if e.kind != FieldExpr or e.isOptOk or
        e.kids[0].typ.kind != ObjectType or
        not destination(g, e.kids[0], offset):
      return false
    let data = g.plan.layouts[g.layout(e.kids[0].typ)]
    for field in data.fields:
      if field.name == e.sval:
        offset += field.offset
        return true
  var ranges: seq[tuple[first, last: int]]
  let bytes = g.size(declaration.typ)
  for i in index + 1 ..< body.len:
    let assignment = body[i]
    if assignment.kind != AssignStmt or mentions(assignment.rhs):
      return false
    var offset = 0
    if not destination(g, assignment.lhs, offset):
      return false
    ranges.add((offset, offset + g.size(assignment.lhs.typ)))
    var cursor = 0
    for unused in 0 ..< ranges.len:
      let before = cursor
      for item in ranges:
        if item.first <= cursor:
          cursor = max(cursor, item.last)
      if cursor == before:
        break
    if cursor >= bytes:
      return true

proc atByte(g: var Lower, base, idx: ValueId): ValueId =
  g.emit(IrInstruction(op: OffsetAddressOp), [base, idx], AddressType)

proc rawLoad(g: var Lower, p: ValueId, off: int64, kind: IrType): ValueId =
  g.emit(IrInstruction(op: LoadOp, offset: off, alignment: 1), [p], kind)

proc rawStore(g: var Lower, p, v: ValueId, off: int64) =
  discard g.emit(IrInstruction(op: StoreOp, offset: off, alignment: 1),
    [p, v])

proc containerLen(g: var Lower, ident: Expr, addrVal: ValueId): ValueId =
  if ident.kind == IdentExpr and not ident.unwrapOpt and
      ident.binding in g.bindings and g.bindings[ident.binding].hasCachedLen:
    return g.bindings[ident.binding].cachedLen
  g.load(addrVal)

proc containerData(g: var Lower, ident: Expr, addrVal: ValueId): ValueId =
  let bt = ident.typ
  if bt.kind == ArrayType:
    return g.untyped(addrVal)
  if bt.dynamic and ident.kind == IdentExpr and not ident.unwrapOpt and
      ident.binding in g.bindings and g.bindings[ident.binding].hasCachedData:
    return g.untyped(g.bindings[ident.binding].cachedData)
  g.untyped(g.data(addrVal, bt))

proc statement(g: var Lower, s: Stmt, initialize = true) =
  ## Lowers statements to explicit mutation and structured branches.
  watchCompile()
  g.line = s.line
  let stmtFloor = g.markDropFloor()
  case s.kind
  of VarStmt, LetStmt:
    let p = g.allocType(s.typ)
    let retained = g.arena
    if s.init.isNil:
      if initialize:
        g.clear(p, g.size(s.typ))
        if needsDefaultInit(s.typ):
          if s.typ.kind == IntType and not s.typ.opt:
            g.store(p, g.constant(defaultInt(s.typ), scalar(s.typ)))
          else:
            let host = NativeHost(kind: ContainerHost, operation: "initialize",
              receiverType: g.layout(s.typ), resultType: -1)
            g.hostCall(host, p, g.null, g.null)
    else:
      g.assignExpression(p, s.init, s.typ)
    g.flushTempDrops(stmtFloor)
    g.arena = retained
    g.bindings[s.binding] = Binding(address: p, typ: s.typ)
  of AssignStmt:
    if s.lhs.kind == IndexExpr and
        s.lhs.kids[0].typ.kind in {DenseMapType, SparseMapType}:
      let receiver = g.path(s.lhs.kids[0])
      var host = NativeHost(kind: ContainerHost, operation: "put",
        receiverType: g.layout(s.lhs.kids[0].typ), resultType: -1)
      let args = g.packed(@[s.lhs.kids[1], s.rhs], host)
      g.hostCall(host, receiver, args, g.null)
    else:
      let p = g.path(s.lhs)
      if s.lhs.kind == IndexExpr and s.lhs.kids[0].typ.kind == StringType:
        g.store(p, g.convert(g.expression(s.rhs), UInt8Type))
      elif hasOwned(s.lhs.typ):
        let value = g.expression(s.rhs)
        let host = NativeHost(kind: ContainerHost, operation: "drop",
          receiverType: g.layout(s.lhs.typ), resultType: -1)
        g.hostCall(host, p, g.null, g.null)
        g.copy(p, value, s.lhs.typ)
      else:
        g.assignExpression(p, s.rhs, s.lhs.typ)
    g.flushTempDrops(stmtFloor)
  of IfStmt:
    let done = g.blockId
    for br in s.elifs:
      let yes = g.blockId
      let no = g.blockId
      let condFloor = g.markDropFloor()
      let cond = g.expression(br.cond)
      g.flushTempDrops(condFloor)
      g.branch(cond, yes, no)
      g.current = yes
      g.statements(br.body, br.scope)
      g.jump(done)
      g.current = no
    g.statements(s.elseBody, s.elseScope)
    g.jump(done)
    g.current = done
  of WhileStmt, LoopStmt:
    proc emitScalarWhileOrLoop(g: var Lower, s: Stmt) =
      let
        capped = s.maxTrips > 0 or (s.kind == WhileStmt and s.hi != nil)
        ctr = if capped: g.allocate(8) else: NoValue
        runtimeCap = if capped and s.maxTrips == 0: g.expression(s.hi)
          else: NoValue
      template belowCap(): ValueId =
        g.compare(LessComparison, g.load(ctr),
          (if s.maxTrips > 0: g.constant(s.maxTrips) else: runtimeCap))
      if capped:
        g.flushTempDrops(stmtFloor)
        g.store(ctr, g.constant(0))
      let test = g.blockId
      let run = g.blockId
      let cont = g.blockId
      let done = g.blockId
      g.jump(test)
      g.current = test
      if capped and s.elseBody.len == 0:
        let check = g.blockId
        g.branch(belowCap(), check, done)
        g.current = check
      if s.kind == WhileStmt:
        let condFloor = g.markDropFloor()
        let cond = g.expression(s.cond)
        g.flushTempDrops(condFloor)
        if s.elseBody.len == 0:
          g.branch(cond, run, done)
        else:
          # The condition also runs at the cap: only true leads to the else.
          let
            check = g.blockId
            atCap = g.blockId
          g.branch(cond, check, done)
          g.current = check
          g.branch(belowCap(), run, atCap)
          g.current = atCap
          g.statements(s.elseBody, s.elseScope)
          g.jump(done)
      else:
        g.jump(run)
      g.current = run
      g.breaks.add(done)
      g.continues.add(cont)
      g.statements(s.body, s.bodyScope)
      discard g.continues.pop()
      discard g.breaks.pop()
      g.jump(cont)
      g.current = cont
      if capped:
        g.store(ctr, g.binary(AddOp, g.load(ctr), g.constant(1)))
      g.jump(test)
      g.current = done

    let scan = if s.kind == WhileStmt: analyzeWordScanWhileLoop(g.source, s)
      else: WordScanWhilePlan()
    if not scan.valid:
      g.emitScalarWhileOrLoop(s)
    else:
      let
        idxSlot = g.path(scan.idxIdent)
        i0 = g.expression(scan.idxIdent)
        rawLim = g.expression(scan.limitExpr)
        hasWork = g.blockId
        afterAll = g.blockId
        enterCmp = if scan.limitInclusive: LessEqualComparison
          else: LessComparison
      g.branch(g.compare(enterCmp, i0, rawLim), hasWork, afterAll)
      g.current = hasWork
      let
        lim = if scan.limitInclusive: rawLim
          else: g.binary(SubtractOp, rawLim, g.constant(1))
        baseAVal = if scan.baseA.isNil: g.constant(0)
          else: g.expression(scan.baseA)
        baseBVal = if scan.baseB.isNil: g.constant(0)
          else: g.expression(scan.baseB)
        contAAddr = g.path(scan.containerA)
        contBAddr = g.path(scan.containerB)
        lenA = g.containerLen(scan.containerA, contAAddr)
        lenB = g.containerLen(scan.containerB, contBAddr)
        slowBlock = g.blockId
        fastBlock = g.blockId
        c1 = g.blockId
        c2 = g.blockId
        c3 = g.blockId
        c4 = g.blockId
        c5 = g.blockId
        c6 = g.blockId
        c7 = g.blockId
        c8 = g.blockId
        c9 = g.blockId
        c10 = g.blockId
      g.branch(g.compare(GreaterEqualComparison, i0, g.constant(0)), c1, slowBlock)
      g.current = c1
      g.branch(g.compare(LessEqualComparison, lim, g.constant(high(int64) - 8)),
        c2, slowBlock)
      g.current = c2
      g.branch(g.compare(GreaterEqualComparison, baseAVal, g.constant(0)),
        c3, slowBlock)
      g.current = c3
      g.branch(g.compare(GreaterEqualComparison, baseBVal, g.constant(0)),
        c4, slowBlock)
      g.current = c4
      g.branch(g.compare(GreaterEqualComparison, lenA, g.constant(4)),
        c5, slowBlock)
      g.current = c5
      g.branch(g.compare(GreaterEqualComparison, lenB, g.constant(4)),
        c6, slowBlock)
      g.current = c6
      let
        uLim = g.convert(lim, UInt64Type)
        endA = g.binary(AddOp, g.convert(baseAVal, UInt64Type), uLim)
        endB = g.binary(AddOp, g.convert(baseBVal, UInt64Type), uLim)
        capLenA = g.convert(g.binary(SubtractOp, lenA, g.constant(4)), UInt64Type)
        capLenB = g.convert(g.binary(SubtractOp, lenB, g.constant(4)), UInt64Type)
        maxPosU = g.constant(scan.maxPosBound, UInt64Type)
      g.branch(g.compare(LessEqualComparison, endA, capLenA), c7, slowBlock)
      g.current = c7
      g.branch(g.compare(LessEqualComparison, endB, capLenB), c8, slowBlock)
      g.current = c8
      g.branch(g.compare(LessEqualComparison, endA, maxPosU), c9, slowBlock)
      g.current = c9
      let nextAfterPos = if s.maxTrips > 0 or scan.hasIdxCap: c10 else: fastBlock
      g.branch(g.compare(LessEqualComparison, endB, maxPosU), nextAfterPos, slowBlock)
      if s.maxTrips > 0 or scan.hasIdxCap:
        g.current = c10
        if s.maxTrips > 0:
          let
            tripsNeeded = g.binary(ShiftRightOp,
              g.convert(g.binary(SubtractOp, lim, i0), UInt64Type),
              g.constant(2, UInt64Type))
            nextCap = if scan.hasIdxCap: g.blockId else: fastBlock
          g.branch(g.compare(LessComparison, tripsNeeded,
            g.constant(s.maxTrips, UInt64Type)), nextCap, slowBlock)
          if scan.hasIdxCap:
            g.current = nextCap
            g.branch(g.compare(LessEqualComparison, lim,
              g.constant(scan.maxAllowedIdx)), fastBlock, slowBlock)
        else:
          g.branch(g.compare(LessEqualComparison, lim,
            g.constant(scan.maxAllowedIdx)), fastBlock, slowBlock)

      g.current = fastBlock
      let
        ptrA = g.atByte(g.containerData(scan.containerA, contAAddr), baseAVal)
        ptrB = g.atByte(g.containerData(scan.containerB, contBAddr), baseBVal)
        curSlot = g.allocate(8)
        lim32 = g.binary(SubtractOp, lim, g.constant(28))
        lim8 = g.binary(SubtractOp, lim, g.constant(4))
        zero64 = g.constant(0, UInt64Type)
        zero32 = g.constant(0, UInt32Type)
        loop32Test = g.blockId
        loop32Body = g.blockId
        loop8Test = g.blockId
        loop8Body = g.blockId
        tail4Test = g.blockId
        tail4Check = g.blockId
        writeOut = g.blockId
      g.store(curSlot, i0)
      g.jump(loop32Test)

      g.current = loop32Test
      let idx32 = g.load(curSlot)
      g.branch(g.compare(LessEqualComparison, idx32, lim32),
        loop32Body, loop8Test)

      g.current = loop32Body
      block:
        let
          pa = g.atByte(ptrA, idx32)
          pb = g.atByte(ptrB, idx32)
        var stepCheck = g.current
        for lane in 0 ..< 4:
          g.current = stepCheck
          let
            byteOff = int64(lane * 8)
            diff = g.binary(XorOp, g.rawLoad(pa, byteOff, UInt64Type),
              g.rawLoad(pb, byteOff, UInt64Type))
            misBlock = g.blockId
            okBlock = g.blockId
          g.branch(g.compare(NotEqualComparison, diff, zero64), misBlock, okBlock)
          g.current = misBlock
          let
            lowMatch = g.compare(EqualComparison,
              g.convert(diff, UInt32Type), zero32)
            addAmt = g.emit(IrInstruction(op: SelectOp),
              [lowMatch, g.constant(byteOff + 4), g.constant(byteOff)], Int64Type)
          g.store(curSlot, g.binary(AddOp, idx32, addAmt))
          g.jump(writeOut)
          stepCheck = okBlock
        g.current = stepCheck
        g.store(curSlot, g.binary(AddOp, idx32, g.constant(32)))
        g.jump(loop32Test)

      g.current = loop8Test
      let idx8 = g.load(curSlot)
      g.branch(g.compare(LessEqualComparison, idx8, lim8),
        loop8Body, tail4Test)

      g.current = loop8Body
      block:
        let
          pa = g.atByte(ptrA, idx8)
          pb = g.atByte(ptrB, idx8)
          diff = g.binary(XorOp, g.rawLoad(pa, 0, UInt64Type),
            g.rawLoad(pb, 0, UInt64Type))
          mis8 = g.blockId
          ok8 = g.blockId
        g.branch(g.compare(NotEqualComparison, diff, zero64), mis8, ok8)
        g.current = mis8
        let
          lowMatch = g.compare(EqualComparison,
            g.convert(diff, UInt32Type), zero32)
          addAmt = g.emit(IrInstruction(op: SelectOp),
            [lowMatch, g.constant(4), g.constant(0)], Int64Type)
        g.store(curSlot, g.binary(AddOp, idx8, addAmt))
        g.jump(writeOut)
        g.current = ok8
        g.store(curSlot, g.binary(AddOp, idx8, g.constant(8)))
        g.jump(loop8Test)

      g.current = tail4Test
      let idx4 = g.load(curSlot)
      g.branch(g.compare(LessEqualComparison, idx4, lim), tail4Check, writeOut)

      g.current = tail4Check
      block:
        let
          wA = g.rawLoad(g.atByte(ptrA, idx4), 0, UInt32Type)
          wB = g.rawLoad(g.atByte(ptrB, idx4), 0, UInt32Type)
          eq4 = g.compare(EqualComparison, wA, wB)
          add4 = g.emit(IrInstruction(op: SelectOp),
            [eq4, g.constant(4), g.constant(0)], Int64Type)
        g.store(curSlot, g.binary(AddOp, idx4, add4))
        g.jump(writeOut)

      g.current = writeOut
      g.copy(idxSlot, g.load(curSlot), scan.idxIdent.typ)
      g.jump(afterAll)

      g.current = slowBlock
      g.emitScalarWhileOrLoop(s)
      g.jump(afterAll)

      g.current = afterAll
  of ForStmt:
    proc emitScalarFor(g: var Lower, s: Stmt, stmtFloor: int) =
      let p = g.allocate(8)
      let loVal = g.expression(s.lo)
      let hiVal = g.expression(s.hi)
      g.store(p, if s.descending: hiVal else: loVal)
      let bound = if s.descending: loVal else: hiVal
      g.flushTempDrops(stmtFloor)
      g.bindings[s.binding] = Binding(address: p, typ: intType())
      let test = g.blockId
      let run = g.blockId
      let cont = g.blockId
      let done = g.blockId
      g.jump(test)
      g.current = test
      let cmpKind =
        if s.descending: GreaterEqualComparison
        elif s.inclusive: LessEqualComparison
        else: LessComparison
      g.branch(g.compare(cmpKind, g.load(p), bound), run, done)
      g.current = run
      g.breaks.add(done)
      g.continues.add(cont)
      g.statements(s.body, s.bodyScope)
      discard g.continues.pop()
      discard g.breaks.pop()
      g.jump(cont)
      g.current = cont
      if s.inclusive or s.descending:
        let stepBlock = g.blockId
        g.branch(g.compare(EqualComparison, g.load(p), bound), done, stepBlock)
        g.current = stepBlock
      let stepOp = if s.descending: SubtractOp else: AddOp
      g.store(p, g.binary(stepOp, g.load(p), g.constant(1)))
      g.jump(test)
      g.current = done

    proc emitBulkCopy(g: var Lower, dstBase, srcBase, count: ValueId) =
      let
        le8 = g.blockId
        gt8 = g.blockId
        le32 = g.blockId
        gt32 = g.blockId
        b16 = g.blockId
        b32 = g.blockId
        b4 = g.blockId
        b1 = g.blockId
        done = g.blockId
      g.branch(g.compare(LessEqualComparison, count, g.constant(8)),
        le8, gt8)
      g.current = le8
      g.branch(g.compare(GreaterEqualComparison, count, g.constant(4)),
        b4, b1)
      g.current = b4
      block:
        let
          endOff = g.binary(SubtractOp, count, g.constant(4))
          w0 = g.rawLoad(srcBase, 0, UInt32Type)
          w1 = g.rawLoad(g.atByte(srcBase, endOff), 0, UInt32Type)
        g.rawStore(dstBase, w0, 0)
        g.rawStore(g.atByte(dstBase, endOff), w1, 0)
        g.jump(done)
      g.current = b1
      block:
        let
          midOff = g.convert(g.binary(ShiftRightOp,
            g.convert(count, UInt64Type), g.constant(1, UInt64Type)), Int64Type)
          endOff = g.binary(SubtractOp, count, g.constant(1))
          v0 = g.rawLoad(srcBase, 0, UInt8Type)
          v1 = g.rawLoad(g.atByte(srcBase, midOff), 0, UInt8Type)
          v2 = g.rawLoad(g.atByte(srcBase, endOff), 0, UInt8Type)
        g.rawStore(dstBase, v0, 0)
        g.rawStore(g.atByte(dstBase, midOff), v1, 0)
        g.rawStore(g.atByte(dstBase, endOff), v2, 0)
        g.jump(done)
      g.current = gt8
      g.branch(g.compare(LessEqualComparison, count, g.constant(32)),
        le32, gt32)
      g.current = le32
      g.branch(g.compare(LessEqualComparison, count, g.constant(16)),
        b16, b32)
      g.current = b16
      block:
        let
          endOff = g.binary(SubtractOp, count, g.constant(8))
          w0 = g.rawLoad(srcBase, 0, UInt64Type)
          w1 = g.rawLoad(g.atByte(srcBase, endOff), 0, UInt64Type)
        g.rawStore(dstBase, w0, 0)
        g.rawStore(g.atByte(dstBase, endOff), w1, 0)
        g.jump(done)
      g.current = b32
      block:
        let
          endOff = g.binary(SubtractOp, count, g.constant(16))
          spEnd = g.atByte(srcBase, endOff)
          dpEnd = g.atByte(dstBase, endOff)
          w0 = g.rawLoad(srcBase, 0, UInt64Type)
          w1 = g.rawLoad(srcBase, 8, UInt64Type)
          w2 = g.rawLoad(spEnd, 0, UInt64Type)
          w3 = g.rawLoad(spEnd, 8, UInt64Type)
        g.rawStore(dstBase, w0, 0)
        g.rawStore(dstBase, w1, 8)
        g.rawStore(dpEnd, w2, 0)
        g.rawStore(dpEnd, w3, 8)
        g.jump(done)
      g.current = gt32
      let
        limit32 = g.binary(SubtractOp, count, g.constant(32))
        idxSlot = g.allocate(8)
        loopTest = g.blockId
        loopBody = g.blockId
        tail32 = g.blockId
      g.store(idxSlot, g.constant(0))
      g.jump(loopTest)
      g.current = loopTest
      let curIdx = g.load(idxSlot)
      g.branch(g.compare(LessEqualComparison, curIdx, limit32),
        loopBody, tail32)
      g.current = loopBody
      block:
        let
          sp = g.atByte(srcBase, curIdx)
          dp = g.atByte(dstBase, curIdx)
          w0 = g.rawLoad(sp, 0, UInt64Type)
          w1 = g.rawLoad(sp, 8, UInt64Type)
          w2 = g.rawLoad(sp, 16, UInt64Type)
          w3 = g.rawLoad(sp, 24, UInt64Type)
        g.rawStore(dp, w0, 0)
        g.rawStore(dp, w1, 8)
        g.rawStore(dp, w2, 16)
        g.rawStore(dp, w3, 24)
        g.store(idxSlot, g.binary(AddOp, curIdx, g.constant(32)))
        g.jump(loopTest)
      g.current = tail32
      block:
        let
          sp = g.atByte(srcBase, limit32)
          dp = g.atByte(dstBase, limit32)
          w0 = g.rawLoad(sp, 0, UInt64Type)
          w1 = g.rawLoad(sp, 8, UInt64Type)
          w2 = g.rawLoad(sp, 16, UInt64Type)
          w3 = g.rawLoad(sp, 24, UInt64Type)
        g.rawStore(dp, w0, 0)
        g.rawStore(dp, w1, 8)
        g.rawStore(dp, w2, 16)
        g.rawStore(dp, w3, 24)
        g.jump(done)
      g.current = done

    proc emitBulkFill(g: var Lower, dstBase, word64, count: ValueId) =
      let
        ge32 = g.blockId
        lt32 = g.blockId
        done = g.blockId
      g.branch(g.compare(GreaterEqualComparison, count, g.constant(32)),
        ge32, lt32)
      g.current = ge32
      let
        limit32 = g.binary(SubtractOp, count, g.constant(32))
        idxSlot = g.allocate(8)
        loopTest = g.blockId
        loopBody = g.blockId
        tail32 = g.blockId
      g.store(idxSlot, g.constant(0))
      g.jump(loopTest)
      g.current = loopTest
      let curIdx = g.load(idxSlot)
      g.branch(g.compare(LessEqualComparison, curIdx, limit32),
        loopBody, tail32)
      g.current = loopBody
      block:
        let dp = g.atByte(dstBase, curIdx)
        g.rawStore(dp, word64, 0)
        g.rawStore(dp, word64, 8)
        g.rawStore(dp, word64, 16)
        g.rawStore(dp, word64, 24)
        g.store(idxSlot, g.binary(AddOp, curIdx, g.constant(32)))
        g.jump(loopTest)
      g.current = tail32
      block:
        let dp = g.atByte(dstBase, limit32)
        g.rawStore(dp, word64, 0)
        g.rawStore(dp, word64, 8)
        g.rawStore(dp, word64, 16)
        g.rawStore(dp, word64, 24)
        g.jump(done)
      g.current = lt32
      let
        ge8 = g.blockId
        lt8 = g.blockId
        b16 = g.blockId
        b8 = g.blockId
        b4 = g.blockId
        b1 = g.blockId
      g.branch(g.compare(GreaterEqualComparison, count, g.constant(8)),
        ge8, lt8)
      g.current = ge8
      g.branch(g.compare(GreaterEqualComparison, count, g.constant(16)),
        b16, b8)
      g.current = b16
      block:
        let
          endOff = g.binary(SubtractOp, count, g.constant(16))
          dpEnd = g.atByte(dstBase, endOff)
        g.rawStore(dstBase, word64, 0)
        g.rawStore(dstBase, word64, 8)
        g.rawStore(dpEnd, word64, 0)
        g.rawStore(dpEnd, word64, 8)
        g.jump(done)
      g.current = b8
      block:
        let endOff = g.binary(SubtractOp, count, g.constant(8))
        g.rawStore(dstBase, word64, 0)
        g.rawStore(g.atByte(dstBase, endOff), word64, 0)
        g.jump(done)
      g.current = lt8
      g.branch(g.compare(GreaterEqualComparison, count, g.constant(4)),
        b4, b1)
      g.current = b4
      block:
        let
          word32 = g.convert(word64, UInt32Type)
          endOff = g.binary(SubtractOp, count, g.constant(4))
        g.rawStore(dstBase, word32, 0)
        g.rawStore(g.atByte(dstBase, endOff), word32, 0)
        g.jump(done)
      g.current = b1
      block:
        let
          byte8 = g.convert(word64, UInt8Type)
          midOff = g.convert(g.binary(ShiftRightOp,
            g.convert(count, UInt64Type), g.constant(1, UInt64Type)), Int64Type)
          endOff = g.binary(SubtractOp, count, g.constant(1))
        g.rawStore(dstBase, byte8, 0)
        g.rawStore(g.atByte(dstBase, midOff), byte8, 0)
        g.rawStore(g.atByte(dstBase, endOff), byte8, 0)
        g.jump(done)
      g.current = done

    let bulk = analyzeBulkForLoop(g.source, s)
    if bulk.kind == NoBulkLoop:
      g.emitScalarFor(s, stmtFloor)
    else:
      let
        loVal = g.expression(s.lo)
        hiVal = g.expression(s.hi)
        nonEmpty = g.blockId
        afterAll = g.blockId
      g.flushTempDrops(stmtFloor)
      g.branch(g.compare(GreaterComparison, hiVal, loVal), nonEmpty, afterAll)
      g.current = nonEmpty
      let dstAddr = g.path(bulk.dst)
      case bulk.kind
      of BulkZeroFill:
        let
          count = g.binary(SubtractOp, hiVal, loVal)
          byteCount = if bulk.elemBytes == 1: count
            else: g.binary(MultiplyOp, count, g.constant(int64(bulk.elemBytes)))
          startByte = if bulk.elemBytes == 1: loVal
            else: g.binary(MultiplyOp, loVal, g.constant(int64(bulk.elemBytes)))
          dstPtr = g.atByte(g.containerData(bulk.dst, dstAddr), startByte)
        g.emitBulkFill(dstPtr, g.constant(0, UInt64Type), byteCount)
        g.jump(afterAll)
      of BulkCrossCopy:
        let
          srcAddr = g.path(bulk.src)
          un = g.binary(SubtractOp, g.convert(hiVal, UInt64Type),
            g.convert(loVal, UInt64Type))
          dstStart = case bulk.dstIndex.mode
            of LoopVarIndex: loVal
            of OffsetLoopVarIndex:
              g.binary(AddOp, g.expression(bulk.dstIndex.baseExpr), loVal)
            of SteppedCursorIndex: g.expression(bulk.dstIndex.cursorIdent)
          srcStart = case bulk.srcIndex.mode
            of LoopVarIndex: loVal
            of OffsetLoopVarIndex:
              g.binary(AddOp, g.expression(bulk.srcIndex.baseExpr), loVal)
            of SteppedCursorIndex: g.expression(bulk.srcIndex.cursorIdent)
          dstLen = g.containerLen(bulk.dst, dstAddr)
          srcLen = g.containerLen(bulk.src, srcAddr)
          fastBlock = g.blockId
          slowBlock = if bulk.hasExitGuards: g.blockId else: afterAll
          chk1 = g.blockId
          chk2 = g.blockId
          chk3 = g.blockId
        g.branch(g.compare(GreaterEqualComparison, dstStart, g.constant(0)),
          chk1, slowBlock)
        g.current = chk1
        g.branch(g.compare(LessEqualComparison, dstStart, dstLen),
          chk2, slowBlock)
        g.current = chk2
        let dstRem = g.convert(g.binary(SubtractOp, dstLen, dstStart), UInt64Type)
        let srcOk1 = g.blockId
        g.branch(g.compare(LessEqualComparison, un, dstRem), srcOk1, slowBlock)
        g.current = srcOk1
        g.branch(g.compare(GreaterEqualComparison, srcStart, g.constant(0)),
          chk3, slowBlock)
        g.current = chk3
        let srcOk2 = g.blockId
        g.branch(g.compare(LessEqualComparison, srcStart, srcLen),
          srcOk2, slowBlock)
        g.current = srcOk2
        let srcRem = g.convert(g.binary(SubtractOp, srcLen, srcStart), UInt64Type)
        g.branch(g.compare(LessEqualComparison, un, srcRem),
          fastBlock, slowBlock)
        g.current = fastBlock
        let
          n = g.convert(un, Int64Type)
          dstPtr = g.atByte(g.containerData(bulk.dst, dstAddr), dstStart)
          srcPtr = g.atByte(g.containerData(bulk.src, srcAddr), srcStart)
        g.emitBulkCopy(dstPtr, srcPtr, n)
        if bulk.dstIndex.mode == SteppedCursorIndex:
          g.store(g.path(bulk.dstIndex.cursorIdent),
            g.binary(AddOp, dstStart, n))
        if bulk.srcIndex.mode == SteppedCursorIndex:
          g.store(g.path(bulk.srcIndex.cursorIdent),
            g.binary(AddOp, srcStart, n))
        g.jump(afterAll)
        if bulk.hasExitGuards:
          g.current = slowBlock
          g.emitScalarFor(s, stmtFloor)
          g.jump(afterAll)
      of BulkSelfForwardCopy:
        let
          dstLen = g.containerLen(bulk.dst, dstAddr)
          dist = g.expression(bulk.distance)
          fastBlock = g.blockId
          slowBlock = if bulk.hasExitGuards: g.blockId else: afterAll
          chk1 = g.blockId
          chk2 = g.blockId
          chk3 = g.blockId
        g.branch(g.compare(GreaterEqualComparison, loVal, g.constant(0)),
          chk1, slowBlock)
        g.current = chk1
        g.branch(g.compare(LessEqualComparison, hiVal, dstLen),
          chk2, slowBlock)
        g.current = chk2
        g.branch(g.compare(GreaterComparison, dist, g.constant(0)),
          chk3, slowBlock)
        g.current = chk3
        g.branch(g.compare(LessEqualComparison, dist, loVal),
          fastBlock, slowBlock)
        g.current = fastBlock
        let
          n = g.binary(SubtractOp, hiVal, loVal)
          baseData = g.containerData(bulk.dst, dstAddr)
          dstPtr = g.atByte(baseData, loVal)
          srcPtr = g.atByte(baseData, g.binary(SubtractOp, loVal, dist))
          nonOverlap = g.blockId
          checkOne = g.blockId
          rleOne = g.blockId
          repeatSpan = g.blockId
          doneExpand = g.blockId
        g.branch(g.compare(GreaterEqualComparison, dist, n),
          nonOverlap, checkOne)
        g.current = nonOverlap
        g.emitBulkCopy(dstPtr, srcPtr, n)
        g.jump(doneExpand)
        g.current = checkOne
        g.branch(g.compare(EqualComparison, dist, g.constant(1)),
          rleOne, repeatSpan)
        g.current = rleOne
        let
          seedByte = g.convert(g.rawLoad(srcPtr, 0, UInt8Type), UInt64Type)
          word64 = g.binary(MultiplyOp, seedByte,
            g.constant(0x0101010101010101'i64, UInt64Type))
        g.emitBulkFill(dstPtr, word64, n)
        g.jump(doneExpand)
        g.current = repeatSpan
        g.emitBulkCopy(dstPtr, srcPtr, dist)
        let
          copiedSlot = g.allocate(8)
          dblTest = g.blockId
          dblBody = g.blockId
        g.store(copiedSlot, dist)
        g.jump(dblTest)
        g.current = dblTest
        let copied = g.load(copiedSlot)
        g.branch(g.compare(LessComparison, copied, n), dblBody, doneExpand)
        g.current = dblBody
        let
          rem = g.binary(SubtractOp, n, copied)
          useRem = g.compare(LessComparison, rem, copied)
          chunk = g.emit(IrInstruction(op: SelectOp),
            [useRem, rem, copied], Int64Type)
        g.emitBulkCopy(g.atByte(dstPtr, copied), dstPtr, chunk)
        g.store(copiedSlot, g.binary(AddOp, copied, chunk))
        g.jump(dblTest)
        g.current = doneExpand
        g.jump(afterAll)
        if bulk.hasExitGuards:
          g.current = slowBlock
          g.emitScalarFor(s, stmtFloor)
          g.jump(afterAll)
      of NoBulkLoop:
        discard
      g.current = afterAll
  of ReturnStmt:
    if g.inlineStack.len > 0:
      let top = g.inlineStack[^1]
      if s.value != nil:
        g.assignExpression(top.retAddr, s.value, top.routine.ret)
      g.flushTempDrops(stmtFloor)
      g.cleanup(s.drops)
      g.jump(top.exitBlock)
    else:
      if s.value != nil:
        g.assignExpression(ValueId(2), s.value, g.routine.ret)
      g.flushTempDrops(stmtFloor)
      g.cleanup(s.drops)
      g.plan.module.functions[g.fn].blocks[g.current].terminator =
        IrTerminator(kind: ReturnTerminator)
  of BreakStmt:
    g.cleanup(s.drops)
    g.jump(g.breaks[^1])
  of ContinueStmt:
    g.cleanup(s.drops)
    g.jump(g.continues[^1])
  of EchoStmt:
    raise newException(NiftyError, "echo must be expanded before native lowering")
  of DiscardStmt, CallStmt:
    if s.kind == DiscardStmt and s.value.kind == MethodExpr and
      s.value.sval == "pop":
        g.line = s.value.line
        discard g.methodCall(s.value, discardResult = true)
    else:
      discard g.expression(s.value)
    g.flushTempDrops(stmtFloor)
  of BlockStmt:
    let entry = g.arena
    g.statements(s.body, s.bodyScope)
    g.arena = entry
  of WithStmt:
    let receiver = if s.typ.kind != LockType and s.lhs != nil:
        g.path(s.lhs)
      else: g.emit(IrInstruction(op: GlobalAddressOp,
        target: int32(g.globals[s.name])), [], AddressType,
        g.storage(s.typ))
    if s.typ.kind == LockType:
      let host = NativeHost(kind: LockHost, operation: "lock",
        receiverType: g.layout(s.typ), resultType: -1)
      g.hostCall(host, receiver, g.null, g.null)
      g.statements(s.body, s.bodyScope)
      if g.live:
        var unlock = host
        unlock.operation = "unlock"
        g.hostCall(unlock, receiver, g.null, g.null)
    else:
      let hooks = s.resourceHooks
      let start = Expr(kind: CallExpr, sval: hooks[0], kids: @[s.lhs])
      discard g.routineCall(start)
      g.statements(s.body, s.bodyScope)
      if g.live:
        let finish = Expr(kind: CallExpr, sval: hooks[1], kids: @[s.lhs])
        discard g.routineCall(finish)
  of ForEachStmt:
    let receiver = g.path(s.value)
    let bt = s.value.typ
    let l = g.plan.layouts[g.layout(bt)]
    let p = g.allocate(8)
    g.store(p, g.constant(0))
    let bound = if bt.kind == ArrayType:
        g.constant(bt.len)
      elif bt.kind in {SetType, DenseMapType}:
        g.constant(l.upper - l.lower + 1) else: g.load(receiver)
    let borrowed = g.source.mode(s.binding).isBorrow
    let item = if borrowed: NoValue else: g.allocType(s.typ)
    g.bindings[s.binding] = Binding(address: item, typ: s.typ)
    var value = NoValue
    if s.name2 != "":
      value = g.allocType(s.typ2)
      g.bindings[s.binding2] = Binding(address: value, typ: s.typ2)
    let test = g.blockId
    let run = g.blockId
    let next = g.blockId
    let done = g.blockId
    g.jump(test)
    g.current = test
    g.branch(g.compare(LessComparison, g.load(p), bound), run, done)
    g.current = run
    var index = g.load(p)
    if bt.kind in {SetType, DenseMapType}:
      index = g.binary(AddOp, index, g.constant(l.lower))
      var host = NativeHost(kind: ContainerHost, operation: "contains",
        receiverType: g.layout(bt), resultType: g.layout(Typ(kind: types.BoolType)),
        paramTypes: @[g.layout(intType())], paramOffsets: @[0])
      let args = g.allocate(8)
      g.store(args, index)
      let output = g.allocate(1, 1)
      g.hostCall(host, receiver, args, output)
      let present = g.blockId
      g.branch(g.load(output, irs.BoolType), present, next)
      g.current = present
      g.copy(item, index, s.typ)
      if int32(value) >= 0:
        let displacement = g.binary(MultiplyOp, g.load(p),
          g.constant(int64(g.size(s.typ2))))
        let address = g.emit(IrInstruction(op: OffsetAddressOp,
          offset: int64(l.valOffset)), [receiver, displacement], AddressType)
        g.copy(value, g.read(address, s.typ2), s.typ2)
    else:
      if bt.kind == QueueType:
        index = g.binary(RemainderOp,
          g.binary(AddOp, g.load(g.offset(receiver, 8)), index),
          g.constant(bt.len))
      let stride = if bt.kind == StringType: 1 else: g.size(s.typ)
      let data = if bt.kind == ArrayType: 0
        elif bt.kind == SparseMapType: l.keyOffset
        elif bt.dynamic: 0 else: l.dataOffset
      let displacement = g.binary(MultiplyOp, index, g.constant(int64(stride)))
      let storage = if bt.dynamic: g.data(receiver, bt) else: receiver
      let address = g.emit(IrInstruction(op: OffsetAddressOp,
        offset: int64(data)), [storage, displacement], AddressType)
      if bt.kind == StringType:
        g.copy(item, g.convert(g.load(address, UInt8Type), Int64Type), s.typ)
      elif borrowed:
        g.bindings[s.binding] = Binding(address: address, typ: s.typ)
      else:
        g.copy(item, g.read(address, s.typ), s.typ)
      if int32(value) >= 0:
        let vd = g.binary(MultiplyOp, index,
          g.constant(int64(g.size(s.typ2))))
        let vp = g.emit(IrInstruction(op: OffsetAddressOp,
          offset: int64(l.valOffset)), [receiver, vd], AddressType)
        g.copy(value, g.read(vp, s.typ2), s.typ2)
    g.breaks.add(done)
    g.continues.add(next)
    g.statements(s.body, s.bodyScope)
    discard g.continues.pop()
    discard g.breaks.pop()
    g.jump(next)
    g.current = next
    g.store(p, g.binary(AddOp, g.load(p), g.constant(1)))
    g.jump(test)
    g.current = done

proc statements(g: var Lower, body: seq[Stmt], scope: int) =
  ## Lowers reachable statements and releases temporary arena slices.
  for i, s in body:
    if not g.live: break
    let entry = g.arena
    let initialize = not g.initialized(body, i)
    g.statement(s, initialize)
    if s.kind notin {VarStmt, LetStmt}:
      g.arena = entry
  if g.live:
    g.cleanup(g.source.semantics.scopes[scope].drops)

include lowering_static

proc lowerNative*(checked: Module, filename = "",
    portableIo = false, echoLibrary: Module = nil,
    optSpeed = false): NativePlan =
  ## Builds native IR, fixed layouts, and executable runtime metadata.
  scopeFloats()
  checked.requireChecked()
  let source = lowerEcho(checked, filename, portableIo, echoLibrary)
  var g = Lower(source: source, optSpeed: optSpeed,
    rawFloatStorage: source.exposesFloatStorage())
  g.plan.module.pointerBytes = 8
  g.plan.module.files = if srcFiles.len > 0: srcFiles else: @[filename]
  let signature = IrSignature(parameters:
    @[AddressType, AddressType, AddressType, AddressType],
    parameterStorage: @[0'i32, 0, 0, 0])
  g.plan.module.signatures = @[signature]
  g.plan.module.functions.add(IrFunction(name: "nifty.entry",
    signature: signature, failureMode: NoFailCall))
  for i, r in source.routines:
    g.routines[r.name] = i + 1
    g.plan.module.functions.add(IrFunction(name: r.name,
      signature: signature, failureMode: NoFailCall,
      directOnly: r.kind != ThreadRoutine and r.externLib == "",
      exclusiveReferences: r.aliases.len == 0))
  g.argumentTypes = newSeq[int32](g.plan.module.functions.len)
  for i, r in source.routines:
    var
      members: seq[IrField]
      bytes = 0
      alignment = 1
    for p in r.params:
      let storage = if g.addressParam(p):
          g.plan.addStorage(IrStorage(kind: PointerStorage,
            byteCount: 8, alignment: 8))
        else: g.storage(p.typ)
      let data = g.plan.module.storageTypes[storage - 1]
      bytes = aligned(bytes, int(data.alignment))
      members.add(IrField(name: p.name, storage: storage,
        offset: int32(bytes)))
      bytes = int(nativeSize(sizeAdd(bytes, data.byteCount), r.line))
      alignment = max(alignment, int(data.alignment))
    let arguments = g.plan.recordStorage("$args." & $i & "." & r.name,
      members, aligned(bytes, alignment), alignment)
    g.argumentTypes[i + 1] = arguments
    let returned = g.storage(r.ret)
    g.plan.module.functions[i + 1].signature.parameterStorage =
      @[0'i32, if bytes == 0: 0'i32 else: arguments, returned, 0'i32]
    g.plan.module.functions[i + 1].signature.passing = @[
      DirectPassing, if bytes == 0: DirectPassing else: ValuePassing,
      if returned == 0: DirectPassing else: MutablePassing, DirectPassing]
  g.frames = newSeq[int](g.plan.module.functions.len)
  g.calls = newSeq[seq[int]](g.frames.len)
  for c in source.consts: g.constants[c.name] = c.value
  for v in source.storedGlobals:
    let l = g.plan.layouts[g.layout(v.typ)]
    g.plan.globalBytes = aligned(g.plan.globalBytes, int(l.align))
    let off = g.plan.globalBytes
    g.globals[v.name] = g.plan.module.globals.len
    g.plan.module.globals.add(IrGlobal(name: v.name, offset: int64(off),
      bytes: Span(first: int32(off), count: int32(l.bytes)),
      alignment: int32(l.align), storage: g.storage(v.typ)))
    if v.typ.kind == LockType: g.plan.lockOffsets.add(off)
    if v.typ.kind == ChannelType: g.plan.channelOffsets.add(off)
    g.plan.globalBytes = int(nativeSize(
      sizeAdd(g.plan.globalBytes, l.bytes), v.line))
    if not v.constant: g.plan.constantOffset = g.plan.globalBytes
  # Runtime metadata keeps its declaration-order ABI and reverses at exit.
  for i in countdown(source.semantics.globalDrops.high, 0):
    let owner = source.semantics.bindings[source.semantics.globalDrops[i]]
    let global = g.plan.module.globals[g.globals[owner.name]]
    g.plan.ownedGlobals.add(OwnedGlobal(offset: int(global.offset),
      layout: g.layout(owner.typ)))
  g.plan.initialData = newSeq[byte](g.plan.globalBytes)
  for v in source.storedGlobals:
    let global = g.plan.module.globals[g.globals[v.name]]
    if v.init != nil:
      g.writeStatic(v.init, v.typ, g.layout(v.typ), int(global.offset))
    else:
      initializeValue(g.plan.layouts, g.layout(v.typ),
        addr g.plan.initialData[int(global.offset)])
  g.plan.module.data = g.plan.initialData
  for fn in 0 ..< g.plan.module.functions.len:
    g.fn = fn
    g.current = 0
    g.arena = 0
    g.highArena = 0
    g.patches.setLen(0)
    g.tempDrops.setLen(0)
    g.bindings.clear()
    for i in 0 ..< 4:
      g.plan.module.functions[fn].values.add(IrValue(valueType: AddressType,
        storage: g.plan.module.functions[fn].signature.parameterStorage[i]))
    g.plan.module.functions[fn].blocks.add(IrBlock(
      parameters: Span(first: 0, count: 4)))
    if fn > 0:
      g.routine = source.routines[fn - 1]
      var bytes = 0
      for p in g.routine.params:
        let borrowed = g.addressParam(p)
        bytes = aligned(bytes, if borrowed: 8 else:
          int(g.plan.layouts[g.layout(p.typ)].align))
        let address = g.fieldAddress(ValueId(1), p.name, bytes)
        let bound = if borrowed:
            g.untyped(g.load(address, AddressType))
          else: address
        if borrowed:
          g.plan.module.functions[g.fn].values[int32(bound)].storage =
            g.storage(p.typ)
        var entryBinding = Binding(typ: p.typ, address: bound)
        let paramBinding = p.binding
        if g.routine.externLib == "" and
            g.source.mode(paramBinding) == ReadBorrowMode and
            not p.typ.opt and p.typ.kind in {StringType, SeqType}:
          var usesLen, usesData = false
          proc scanExpr(e: Expr) =
            if e.isNil: return
            if e.kind == FieldExpr and e.sval == "len" and
                e.kids[0].kind == IdentExpr and e.kids[0].binding == paramBinding:
              usesLen = true
            elif e.kind == IndexExpr and e.kids[0].kind == IdentExpr and
                e.kids[0].binding == paramBinding:
              usesData = true
            elif e.kind == CallExpr and e.sval in g.routines:
              let callee = g.source.routines[g.routines[e.sval] - 1]
              for ai, arg in e.kids:
                if ai < callee.params.len and arg.kind == IdentExpr and
                    arg.binding == paramBinding and
                    g.source.mode(callee.params[ai].binding) == ReadBorrowMode:
                  usesLen = true
                  usesData = true
            for k in e.kids: scanExpr(k)
          proc exprMentionsParam(e: Expr): bool =
            if e.isNil: return false
            if e.kind == IdentExpr and e.binding == paramBinding: return true
            for k in e.kids:
              if exprMentionsParam(k): return true
            false
          proc stmtMentionsParam(st: Stmt): bool =
            for ex in [st.init, st.lhs, st.rhs, st.cond, st.lo, st.hi, st.value]:
              if exprMentionsParam(ex): return true
            for a in st.args:
              if exprMentionsParam(a): return true
            for inner in st.body:
              if stmtMentionsParam(inner): return true
            for br in st.elifs:
              if exprMentionsParam(br.cond): return true
              for inner in br.body:
                if stmtMentionsParam(inner): return true
            for inner in st.elseBody:
              if stmtMentionsParam(inner): return true
            false
          proc scanBody(list: seq[Stmt]) =
            for st in list:
              if st.kind == ForStmt and stmtMentionsParam(st):
                # Bulk loop lowering may read both len and data of ReadBorrowMode containers.
                usesLen = true
                usesData = true
              if st.kind == ForEachStmt and st.value != nil and
                  st.value.kind == IdentExpr and st.value.binding == paramBinding:
                usesLen = true
                usesData = true
              for ex in [st.init, st.lhs, st.rhs, st.cond, st.lo, st.hi, st.value]:
                scanExpr(ex)
              for a in st.args: scanExpr(a)
              scanBody(st.body)
              for br in st.elifs:
                scanExpr(br.cond)
                scanBody(br.body)
              scanBody(st.elseBody)
          scanBody(g.routine.body)
          if usesLen:
            entryBinding.hasCachedLen = true
            entryBinding.cachedLen = g.load(bound)
          if usesData and p.typ.dynamic:
            entryBinding.hasCachedData = true
            entryBinding.cachedData = g.data(bound, p.typ)
        g.bindings[p.binding] = entryBinding
        bytes = int(nativeSize(sizeAdd(bytes,
          (if borrowed: 8 else: g.size(p.typ))), g.line))
      if g.routine.externLib == "":
        g.statements(g.routine.body, g.routine.bodyScope)
    if g.live:
      g.plan.module.functions[fn].blocks[g.current].terminator =
        IrTerminator(kind: ReturnTerminator)
    g.frames[fn] = aligned(g.highArena, 8)
    for patch in g.patches:
      g.plan.module.functions[fn].instructions[patch].offset =
        int64(g.frames[fn])
  var
    totals = newSeq[int](g.frames.len)
    states = newSeq[uint8](g.frames.len)
  proc total(root: int): int =
    ## Computes the maximum arena path through the acyclic call graph.
    ## An explicit stack keeps long call chains off the host stack.
    if states[root] == 0:
      var stack = @[(fn: root, next: 0)]
      states[root] = 1
      while stack.len > 0:
        let
          top = stack.len - 1
          fn = stack[top].fn
        if stack[top].next < g.calls[fn].len:
          let callee = g.calls[fn][stack[top].next]
          inc stack[top].next
          case states[callee]
          of 0:
            states[callee] = 1
            stack.add (fn: callee, next: 0)
          of 1:
            raise newException(NiftyError,
              "Internal compiler error: recursive native arena call graph")
          else:
            discard
        else:
          var child = 0
          for callee in g.calls[fn]:
            child = max(child, totals[callee])
          totals[fn] = int(sizeAdd(g.frames[fn], child))
          states[fn] = 2
          stack.setLen(top)
    totals[root]
  for i, r in source.routines:
    if r.kind == ThreadRoutine:
      g.plan.threads.add(ThreadPlan(name: r.name, count: r.instances,
        functionIndex: i + 1, arenaBytes: total(i + 1)))
  result = g.plan
