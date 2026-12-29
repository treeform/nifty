## Experimental SPMD lowering. Each UInt64 ABI value carries two float32 lanes.
## Deliberately separate from the default optimizer until legality and cost
## modelling cover real frontend loops. No floating reassociation is performed.
import std/algorithm
import irs, irchecks

proc `==`(a, b: ValueId): bool {.borrow.}

type
  PacketResult* = object
    accepted*: bool
    reason*: string
    entry*: int
    variants*: seq[int] ## Original function ID -> pair variant, or -1.
  PacketTail* = enum
    ScalarPacketTail, MaskedPacketTail

proc arguments(f: var IrFunction, values: openArray[ValueId]): Span =
  result = Span(first: int32(f.operands.len), count: int32(values.len))
  f.operands.add(values)

proc newBlock(f: var IrFunction, kinds: openArray[IrType] = []): seq[ValueId] =
  let first = int32(f.values.len)
  for kind in kinds:
    result.add(ValueId(f.values.len))
    f.values.add(IrValue(valueType: kind))
  f.blocks.add(IrBlock(parameters: Span(first: first, count: int32(kinds.len)),
    instructions: Span(first: int32(f.instructions.len))))

proc emit(f: var IrFunction, op: IrOpcode, inputs: openArray[ValueId],
    kind = UInt64Type, bits = 0'u64, target = 0'i32,
    offset = 0'i64, comparison = EqualComparison): ValueId =
  result = ValueId(f.values.len)
  let count = if op == StoreOp: 0'i32 else: 1'i32
  let args = f.arguments(inputs)
  if count > 0: f.values.add(IrValue(valueType: kind))
  f.instructions.add(IrInstruction(op: op, arguments: args,
    results: Span(first: int32(result), count: count), bits: bits,
    target: target, offset: offset, comparison: comparison,
    conversion: BitcastConversion, alignment: 1, location: NoLocation))
  inc f.blocks[^1].instructions.count

proc edge(f: var IrFunction, target: int,
    inputs: openArray[ValueId] = []): int32 =
  result = int32(f.edges.len)
  f.edges.add(IrEdge(target: BlockId(target), arguments: f.arguments(inputs)))

proc jump(f: var IrFunction, target: int, inputs: openArray[ValueId] = []) =
  f.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(first: f.edge(target, inputs), count: 1))

proc branch(f: var IrFunction, condition: ValueId, yes, no: int) =
  let first = f.edge(yes)
  discard f.edge(no)
  f.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
    arguments: f.arguments([condition]), edges: Span(first: first, count: 2))

proc finish(f: var IrFunction, inputs: openArray[ValueId] = []) =
  f.blocks[^1].terminator = IrTerminator(kind: ReturnTerminator,
    arguments: f.arguments(inputs))

proc packetizeFloatFunctions*(module: var IrModule, root: int): PacketResult =
  ## Clone pure float32 call graphs with lane-wise acyclic control flow.
  ## Both paths may execute; masks choose phi and return values independently.
  ## Memory, recursion, exceptions and CFG cycles are refused, never guessed.
  verifyIr(module)
  result.entry = -1
  let original = module
  var state = newSeq[int](original.functions.len)
  var schedules = newSeq[seq[int]](original.functions.len)
  var order: seq[int]
  var reason: string
  proc visit(index: int): bool =
    if index notin 0 ..< original.functions.len:
      reason = "invalid entry function"
      return false
    if state[index] == 2: return true
    if state[index] == 1:
      reason = "recursive call graph"
      return false
    let f = original.functions[index]
    template reject(message: string) =
      reason = f.name & ": " & message
      return false
    if f.failureMode != NoFailCall: reject("potential failure")
    if f.slots.len != 0: reject("local memory")
    if f.signature.returns != @[Float32Type]: reject("requires float32 return")
    if f.signature.parameters.len == 0 or f.signature.parameters[0] != AddressType:
      reject("requires uniform context argument")
    for i in 1 ..< f.signature.parameters.len:
      if f.signature.parameters[i] != Float32Type:
        reject("requires float32 arguments after context")
    state[index] = 1
    for owner, data in f.blocks:
      if data.terminator.kind notin {JumpTerminator, BranchTerminator,
          ReturnTerminator}: reject("unsupported terminator")
      if owner > 0:
        for parameter in data.parameters.indices:
          if f.values[parameter].valueType notin {Float32Type, BoolType}:
            reject("requires float32 or boolean block parameters")
      for i in data.instructions.indices:
        let item = f.instructions[i]
        if item.volatile: reject("volatile operation")
        if item.results.count != 1: reject("requires one result")
        let kind = f.values[item.results.first].valueType
        case item.op
        of ConstantOp, SelectOp:
          if kind notin {Float32Type, BoolType}: reject("unsupported value type")
        of CompareOp:
          let input = f.values[int(f.operands[item.arguments.first])].valueType
          if input notin {Float32Type, BoolType}: reject("unsupported comparison")
        of AndOp, OrOp, XorOp, NotOp:
          if kind != BoolType: reject("requires boolean logic")
        of AddOp, SubtractOp, MultiplyOp, DivideOp, NegateOp, CallOp:
          if kind != Float32Type: reject("requires float32 arithmetic")
        else: reject("unsupported operation " & $item.op)
        if item.op == CallOp and not visit(int(item.target)): return false
    # Topological order is independent of physical block order. Visit all
    # blocks to reject even unreachable cycles, but emit only reachable ones.
    var colors = newSeq[int](f.blocks.len)
    var schedule: seq[int]
    proc walk(owner: int): bool =
      if colors[owner] == 1: return false
      if colors[owner] == 2: return true
      colors[owner] = 1
      for e in f.blocks[owner].terminator.edges.indices:
        if not walk(int(f.edges[e].target)): return false
      colors[owner] = 2
      schedule.add(owner)
      true
    if not walk(0): reject("varying loops require a lane scheduler")
    schedule.reverse()
    schedules[index] = schedule
    for owner in 0 ..< f.blocks.len:
      if not walk(owner): reject("varying loops require a lane scheduler")
    state[index] = 2
    order.add(index)
    true
  if not visit(root):
    result.reason = reason
    return
  result.variants = newSeq[int](original.functions.len)
  for v in result.variants.mitems: v = -1
  var generated: seq[IrFunction]
  for index in order:
    result.variants[index] = original.functions.len + generated.len
    let old = original.functions[index]
    var f = IrFunction(name: old.name & "$packet2." & $result.variants[index], directOnly: true,
      failureMode: NoFailCall, signature: IrSignature(returns: @[UInt64Type]))
    f.signature.parameters.add(AddressType)
    for i in 1 ..< old.signature.parameters.len:
      f.signature.parameters.add(UInt64Type)
    let parameters = f.newBlock(f.signature.parameters)
    var mapped = newSeq[ValueId](old.values.len)
    var predicates = newSeq[array[2, ValueId]](old.values.len)
    for i, parameter in parameters:
      mapped[int(old.blocks[0].parameters.first) + i] =
        if i == 0: parameter
        else: f.emit(ConvertOp, [parameter], Float32x2Type)
    var masks = newSeq[array[2, ValueId]](old.blocks.len)
    var reached = newSeq[bool](old.blocks.len)
    var returned = NoValue
    if old.blocks.len > 1:
      let yes = f.emit(ConstantOp, [], BoolType, bits = 1)
      masks[0] = [yes, yes]
    reached[0] = true
    proc lane(value: int, index: int): ValueId =
      if old.values[value].valueType == BoolType: predicates[value][index]
      else: f.emit(ExtractOp, [mapped[value]], Float32Type, target = int32(index))
    proc blend(mask: array[2, ValueId], yes, no: ValueId): ValueId =
      var lanes: array[2, ValueId]
      for i in 0 .. 1:
        let
          a = f.emit(ExtractOp, [yes], Float32Type, target = int32(i))
          b = f.emit(ExtractOp, [no], Float32Type, target = int32(i))
        lanes[i] = f.emit(SelectOp, [mask[i], a, b], Float32Type)
      f.emit(PackOp, lanes, Float32x2Type)
    for owner in schedules[index]:
      let data = old.blocks[owner]
      for i in data.instructions.indices:
        let item = old.instructions[i]
        let output = int(item.results.first)
        var inputs: seq[ValueId]
        var scalarInputs: seq[int]
        for a in item.arguments.indices:
          let input = int(old.operands[a])
          inputs.add(mapped[input])
          scalarInputs.add(input)
        case item.op
        of ConstantOp:
          if old.values[output].valueType == BoolType:
            let value = f.emit(ConstantOp, [], BoolType, item.bits)
            predicates[output] = [value, value]
          else:
            let bits = item.bits and 0xffffffff'u64
            mapped[output] = f.emit(ConstantOp, [], Float32x2Type, bits or (bits shl 32))
        of CompareOp, AndOp, OrOp, XorOp, NotOp:
          for i in 0 .. 1:
            var values: seq[ValueId]
            for input in scalarInputs: values.add(lane(input, i))
            predicates[output][i] = f.emit(item.op, values, BoolType,
              comparison = item.comparison)
        of SelectOp:
          let condition = predicates[scalarInputs[0]]
          if old.values[output].valueType == BoolType:
            for i in 0 .. 1:
              predicates[output][i] = f.emit(SelectOp, [condition[i],
                predicates[scalarInputs[1]][i], predicates[scalarInputs[2]][i]], BoolType)
          else:
            mapped[output] = blend(condition, inputs[1], inputs[2])
        of NegateOp:
          let
            bits = f.emit(ConvertOp, [inputs[0]])
            sign = f.emit(ConstantOp, [], bits = 0x8000000080000000'u64)
            flipped = f.emit(XorOp, [bits, sign])
          mapped[output] = f.emit(ConvertOp, [flipped], Float32x2Type)
        of CallOp:
          for i in 1 ..< inputs.len: inputs[i] = f.emit(ConvertOp, [inputs[i]])
          let value = f.emit(CallOp, inputs, target = int32(result.variants[item.target]))
          mapped[output] = f.emit(ConvertOp, [value], Float32x2Type)
        else:
          let operation = case item.op
            of AddOp: VectorAddOp
            of SubtractOp: VectorSubtractOp
            of MultiplyOp: VectorMultiplyOp
            else: VectorDivideOp
          mapped[output] = f.emit(operation, inputs, Float32x2Type)
      let ending = data.terminator
      if ending.kind == ReturnTerminator:
        let value = mapped[int(old.operands[ending.arguments.first])]
        returned = if returned == NoValue: value
          else: blend(masks[owner], value, returned)
        continue
      for edgeIndex in ending.edges.indices:
        let position = edgeIndex - int(ending.edges.first)
        let edge = old.edges[edgeIndex]
        let target = int(edge.target)
        var mask = masks[owner]
        if ending.kind == BranchTerminator:
          let condition = predicates[int(old.operands[ending.arguments.first])]
          for i in 0 .. 1:
            let enabled = if position == 0: condition[i]
              else: f.emit(NotOp, [condition[i]], BoolType)
            mask[i] = f.emit(AndOp, [mask[i], enabled], BoolType)
        for column in 0 ..< int(edge.arguments.count):
          let
            input = int(old.operands[int(edge.arguments.first) + column])
            output = int(old.blocks[target].parameters.first) + column
          if old.values[output].valueType == BoolType:
            for i in 0 .. 1:
              predicates[output][i] = if not reached[target]: predicates[input][i]
                else: f.emit(SelectOp,
                  [mask[i], predicates[input][i], predicates[output][i]], BoolType)
          else:
            mapped[output] = if not reached[target]: mapped[input]
              else: blend(mask, mapped[input], mapped[output])
        for i in 0 .. 1:
          masks[target][i] = if not reached[target]: mask[i]
            else: f.emit(OrOp, [masks[target][i], mask[i]], BoolType)
        reached[target] = true
    let bits = f.emit(ConvertOp, [returned])
    f.finish([bits])
    generated.add(f)
  var candidate = original
  candidate.functions.add(generated)
  verifyIr(candidate)
  module = move(candidate)
  result.accepted = true
  result.entry = result.variants[root]

proc floatMap*(scalar: int, packet = -1,
    tail = ScalarPacketTail): IrFunction =
  ## Build an explicit independent unary array map, scalar or four-at-a-time.
  ## Public ABI: (context, float32 input*, float32 output*, uint64 count*).
  ## Input/output each cover count elements. Forward overlapping output falls
  ## back to scalar order. The pair kernel must be scalar's verified variant.
  ## Masked tails duplicate a valid lane, then store only active results.
  result = IrFunction(name: "floatMap", failureMode: NoFailCall,
    signature: IrSignature(parameters:
      @[AddressType, AddressType, AddressType, AddressType]))
  let p = result.newBlock(result.signature.parameters)
  let
    zero = result.emit(ConstantOp, [])
    one = result.emit(ConstantOp, [], bits = 1)
    two = result.emit(ConstantOp, [], bits = 2)
    four = result.emit(ConstantOp, [], bits = 4)
    count = result.emit(LoadOp, [p[3]])
  if packet < 0:
    result.jump(1, [zero])
    let i = result.newBlock([UInt64Type])[0]
    let condition = result.emit(CompareOp, [i, count], BoolType,
      comparison = LessComparison)
    result.branch(condition, 2, 3)
    discard result.newBlock()
    let
      offset = result.emit(MultiplyOp, [i, four])
      source = result.emit(OffsetAddressOp, [p[1], offset], AddressType)
      dest = result.emit(OffsetAddressOp, [p[2], offset], AddressType)
      input = result.emit(LoadOp, [source], Float32Type)
      output = result.emit(CallOp, [p[0], input], Float32Type, target = int32(scalar))
    discard result.emit(StoreOp, [dest, output])
    let next = result.emit(AddOp, [i, one])
    result.jump(1, [next])
    discard result.newBlock()
    result.finish()
    return
  # Version for potential cross-iteration memory dependence. Subtraction is
  # unsigned and cannot overflow. Equal pointers are safe in-place maps.
  let
    src = result.emit(ConvertOp, [p[1]])
    dst = result.emit(ConvertOp, [p[2]])
    delta = result.emit(SubtractOp, [dst, src])
    bytes = result.emit(MultiplyOp, [count, four])
    ahead = result.emit(CompareOp, [dst, src], BoolType,
      comparison = GreaterComparison)
    overlaps = result.emit(CompareOp, [delta, bytes], BoolType,
      comparison = LessComparison)
    unsafe = result.emit(AndOp, [ahead, overlaps], BoolType)
  result.branch(unsafe, 1, 2)
  discard result.newBlock() # 1: scalar fallback
  result.jump(6, [zero])
  discard result.newBlock() # 2: vector preheader
  result.jump(3, [zero])
  let i = result.newBlock([UInt64Type])[0] # 3: vector header
  let
    remaining = result.emit(SubtractOp, [count, i])
    enough = result.emit(CompareOp, [remaining, four], BoolType,
      comparison = GreaterEqualComparison)
  result.branch(enough, 4, 5)
  discard result.newBlock() # 4: four iterations, implemented with two pairs
  let
    offset = result.emit(MultiplyOp, [i, four])
    source = result.emit(OffsetAddressOp, [p[1], offset], AddressType)
    dest = result.emit(OffsetAddressOp, [p[2], offset], AddressType)
  for displacement in [0'i64, 8]:
    let
      input = result.emit(LoadOp, [source], offset = displacement)
      output = result.emit(CallOp, [p[0], input], target = int32(packet))
    discard result.emit(StoreOp, [dest, output], offset = displacement)
  let next = result.emit(AddOp, [i, four])
  result.jump(3, [next])
  discard result.newBlock() # 5: scalar tail or safe SIMD tail
  result.jump(if tail == ScalarPacketTail: 6 else: 8, [i])
  let scalarIndex = result.newBlock([UInt64Type])[0] # 6: scalar header
  let scalarMore = result.emit(CompareOp, [scalarIndex, count], BoolType,
    comparison = LessComparison)
  result.branch(scalarMore, 7, 12)
  discard result.newBlock() # 7: scalar body, also used for overlap
  let
    scalarOffset = result.emit(MultiplyOp, [scalarIndex, four])
    scalarSource = result.emit(OffsetAddressOp, [p[1], scalarOffset], AddressType)
    scalarDest = result.emit(OffsetAddressOp, [p[2], scalarOffset], AddressType)
    scalarInput = result.emit(LoadOp, [scalarSource], Float32Type)
    scalarOutput = result.emit(CallOp, [p[0], scalarInput], Float32Type,
      target = int32(scalar))
  discard result.emit(StoreOp, [scalarDest, scalarOutput])
  let scalarNext = result.emit(AddOp, [scalarIndex, one])
  result.jump(6, [scalarNext])
  let tailIndex = result.newBlock([UInt64Type])[0] # 8: SIMD tail header
  let
    tailCount = result.emit(SubtractOp, [count, tailIndex])
    tailPair = result.emit(CompareOp, [tailCount, two], BoolType,
      comparison = GreaterEqualComparison)
  result.branch(tailPair, 9, 10)
  discard result.newBlock() # 9: two active lanes
  let
    tailOffset = result.emit(MultiplyOp, [tailIndex, four])
    tailSource = result.emit(OffsetAddressOp, [p[1], tailOffset], AddressType)
    tailDest = result.emit(OffsetAddressOp, [p[2], tailOffset], AddressType)
    tailInput = result.emit(LoadOp, [tailSource])
    tailOutput = result.emit(CallOp, [p[0], tailInput], target = int32(packet))
  discard result.emit(StoreOp, [tailDest, tailOutput])
  let tailNext = result.emit(AddOp, [tailIndex, two])
  result.jump(8, [tailNext])
  discard result.newBlock() # 10: test before the last scalar-width load
  let last = result.emit(CompareOp, [tailCount, zero], BoolType,
    comparison = NotEqualComparison)
  result.branch(last, 11, 12)
  discard result.newBlock() # 11: one active lane, still SIMD arithmetic
  let
    lastOffset = result.emit(MultiplyOp, [tailIndex, four])
    lastSource = result.emit(OffsetAddressOp, [p[1], lastOffset], AddressType)
    lastDest = result.emit(OffsetAddressOp, [p[2], lastOffset], AddressType)
    lastInput = result.emit(LoadOp, [lastSource], Float32Type)
    packed = result.emit(PackOp, [lastInput, lastInput], Float32x2Type)
    bits = result.emit(ConvertOp, [packed])
    lastOutput = result.emit(CallOp, [p[0], bits], target = int32(packet))
    vector = result.emit(ConvertOp, [lastOutput], Float32x2Type)
    lane = result.emit(ExtractOp, [vector], Float32Type)
  discard result.emit(StoreOp, [lastDest, lane])
  result.jump(12)
  discard result.newBlock() # 12: return
  result.finish()

proc vectorizeFloatMap*(module: var IrModule, index: int,
    tail = ScalarPacketTail): PacketResult =
  ## Recognize a canonical scalar array loop by its complete def-use structure,
  ## then version it and widen its helper graph. This is an opt-in IR pass,
  ## not yet a recognizer for the frontend's general multi-block array loops.
  verifyIr(module)
  result.entry = -1
  result.reason = "requires canonical unary float32 map loop"
  if index notin 0 ..< module.functions.len: return
  let f = module.functions[index]
  if f.signature.parameters !=
      @[AddressType, AddressType, AddressType, AddressType] or
      f.signature.returns.len != 0 or f.slots.len != 0 or
      f.blocks.len != 4 or f.failureMode != NoFailCall: return
  let
    pre = f.blocks[0]
    header = f.blocks[1]
    body = f.blocks[2]
    exitBlock = f.blocks[3]
  if header.parameters.count != 1 or body.parameters.count != 0 or
      exitBlock.parameters.count != 0 or
      header.instructions.count != 1 or body.instructions.count != 7 or
      exitBlock.instructions.count != 0 or
      exitBlock.terminator.kind != ReturnTerminator: return
  let
    context = ValueId(pre.parameters.first)
    source = ValueId(pre.parameters.first + 1)
    dest = ValueId(pre.parameters.first + 2)
    countPtr = ValueId(pre.parameters.first + 3)
    induction = ValueId(header.parameters.first)
  if f.values[int(induction)].valueType != UInt64Type: return
  proc operands(span: Span): seq[ValueId] =
    for a in span.indices: result.add(f.operands[a])
  proc same(a, b: ValueId): bool = int(a) == int(b)
  proc resultOf(item: IrInstruction): ValueId = ValueId(item.results.first)
  var zero, one, four, count = NoValue
  for i in pre.instructions.indices:
    let item = f.instructions[i]
    if item.volatile or item.results.count != 1 or
        f.values[item.results.first].valueType != UInt64Type: return
    if item.op == ConstantOp:
      case item.bits
      of 0: zero = item.resultOf()
      of 1: one = item.resultOf()
      of 4: four = item.resultOf()
      else: discard # Unused literals are harmless; no effects are admitted.
    elif item.op == LoadOp and operands(item.arguments) == @[countPtr] and
        item.offset == 0 and same(count, NoValue):
      count = item.resultOf()
    else: return
  for value in [zero, one, four, count]:
    if same(value, NoValue): return
  proc transfer(ending: IrTerminator, target: int,
      args: openArray[ValueId]): bool =
    if ending.kind != JumpTerminator or ending.edges.count != 1: return false
    let edge = f.edges[ending.edges.first]
    int(edge.target) == target and operands(edge.arguments) == @args
  if not transfer(pre.terminator, 1, [zero]): return
  let comparison = f.instructions[header.instructions.first]
  if comparison.op != CompareOp or comparison.comparison != LessComparison or
      operands(comparison.arguments) != @[induction, count] or
      header.terminator.kind != BranchTerminator or
      operands(header.terminator.arguments) != @[comparison.resultOf()] or
      header.terminator.edges.count != 2: return
  for i, target in [2, 3]:
    let edge = f.edges[int(header.terminator.edges.first) + i]
    if int(edge.target) != target or edge.arguments.count != 0: return
  let start = int(body.instructions.first)
  proc matches(n: int, op: IrOpcode, args: openArray[ValueId],
      kind: IrType): bool =
    let item = f.instructions[start + n]
    not item.volatile and item.op == op and item.offset == 0 and
      operands(item.arguments) == @args and
      (if op == StoreOp: item.results.count == 0 else:
        item.results.count == 1 and f.values[item.results.first].valueType == kind)
  let
    offset = f.instructions[start].resultOf()
    readAddress = f.instructions[start + 1].resultOf()
    writeAddress = f.instructions[start + 2].resultOf()
    input = f.instructions[start + 3].resultOf()
    output = f.instructions[start + 4].resultOf()
    next = f.instructions[start + 6].resultOf()
  if not matches(0, MultiplyOp, [induction, four], UInt64Type) or
      not matches(1, OffsetAddressOp, [source, offset], AddressType) or
      not matches(2, OffsetAddressOp, [dest, offset], AddressType) or
      not matches(3, LoadOp, [readAddress], Float32Type) or
      not matches(4, CallOp, [context, input], Float32Type) or
      not matches(5, StoreOp, [writeAddress, output], Float32Type) or
      not matches(6, AddOp, [induction, one], UInt64Type) or
      not transfer(body.terminator, 1, [next]): return
  let scalar = int(f.instructions[start + 4].target)
  var candidate = module
  result = candidate.packetizeFloatFunctions(scalar)
  if not result.accepted: return
  var widened = floatMap(scalar, result.entry, tail)
  widened.name = f.name
  widened.directOnly = f.directOnly
  widened.exclusiveReferences = f.exclusiveReferences
  candidate.functions[index] = move(widened)
  verifyIr(candidate)
  module = move(candidate)
