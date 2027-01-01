## Emits memory64 WebAssembly exclusively from the shared verified IR.
import
  std/bitops,
  common, context, wasmbinaries, wasmmodules,
  irs as ir, irchecks, ircontexts, irbranches, irorders, irprocedures, irwasmdots, irwasmsums,
  irwasmspans, irwasmcounters

type WasmContainerKind* = enum
  DispatchContainer, ClearLength, PopOwned, MoveOwned

type WasmContainer* = object
  ## Layout facts for a verified dynamic descriptor. The default dispatches.
  kind*: WasmContainerKind
  elementBytes*: int64

type IrWasmImage* = object
  bodies*: seq[string]
  types*: seq[WasmType]
  indirectTypes*: seq[WasmType]
  offsets*: seq[int]
  codeBytes*: int

type ControlPlan = object
  direct: bool
  opens: seq[seq[tuple[target: int, isLoop: bool]]]
  closes: seq[int]

proc emptyReturn(data: ir.IrBlock): bool {.inline.} =
  ## The implicit function label can stand in for this entire block.
  data.instructions.count == 0 and data.terminator.kind == ir.ReturnTerminator and
    data.terminator.arguments.count == 0

proc controlPlan(function: ir.IrFunction): ControlPlan {.raises: [].} =
  ## Plan nested WASM labels in layout order. A block exits at a forward
  ## target, a loop restarts at a backward target. Adjacent edges fall through.
  let count = function.blocks.len
  var
    firstSource = newSeq[int](count)
    loopEnd = newSeq[int](count)
    loops: seq[int]
    completed: seq[tuple[start, stop: int]]
  for source in firstSource.mitems:
    source = count
  for source, data in function.blocks:
    for index in data.terminator.edges.indices:
      let target = int(int32(function.edges[index].target))
      if function.blocks[target].emptyReturn():
        continue
      if target <= source:
        loopEnd[target] = source + 1
      elif target > source + 1:
        firstSource[target] = min(firstSource[target], source)

  result.opens.setLen(count)
  result.closes.setLen(count + 1)
  # Record scopes as they close. Reversing each list at emission opens
  # outer scopes first, even when a block and loop share both boundaries.
  for i in 0 .. count:
    while loops.len > 0 and loopEnd[loops[^1]] == i:
      let header = loops.pop()
      while completed.len > 0 and completed[^1].start >= header:
        discard completed.pop()
      completed.add((header, i))
      result.opens[header].add((header, true))
      inc result.closes[i]
    if i == count:
      break
    if firstSource[i] < count:
      # Widen the block to enclose any scopes crossed by this edge.
      # Each completed interval is pushed once and popped at most once.
      var start = firstSource[i]
      while completed.len > 0 and completed[^1].stop > start:
        start = min(start, completed.pop().start)
      if loops.len > 0 and start < loops[^1]:
        return # A forward edge enters the middle of a loop.
      completed.add((start, i))
      result.opens[start].add((i, false))
      inc result.closes[i]
    if loopEnd[i] > 0:
      if loops.len > 0 and loopEnd[i] > loopEnd[loops[^1]]:
        return # Crossing backward edges require the general dispatcher.
      loops.add(i)
  result.direct = true

proc wasmType(kind: ir.IrType): int {.raises: [].} =
  ## Keeps floating precision explicit and uses full-width integer carriers.
  case kind
  of ir.Float32Type: F32
  of ir.Float64Type: F64
  of ir.Float32x2Type: V128
  else: I64

proc vectorOp(code: var string, opcode: int) {.raises: [].} =
  ## Emits a SIMD opcode using the required unsigned LEB128 subopcode.
  code.op(0xfd)
  code.unsigned(opcode)

proc vectorConstant(code: var string, bits: uint64) {.raises: [].} =
  ## Stores two low float32 lanes with zero padding in a WASM v128 value.
  code.vectorOp(0x0c)
  for i in 0 ..< 8:
    code.op(int((bits shr (i * 8)) and 255))
  for i in 0 ..< 8:
    code.op(0)

proc emitDot(code: var string, dot: WasmDot, locations: seq[int],
    accumulator: int) {.raises: [].} =
  ## Consume eight signed pairs per vector and leave the scalar loop
  ## positioned at the tail. Its initial sum may be nonzero.
  let
    index = locations[dot.index]
    sum = locations[dot.sum]
    pairs = accumulator + 1
  code.vectorConstant(0)
  code.indexed(0x21, accumulator)
  code.op(0x03) # loop
  code.op(Empty)
  const Bias = 2'i64 * 32768 * 32767
  # Unroll by four when the vector prefix needs no extra cleanup loop.
  let groups = if dot.vectorBytes mod 64 == 0: 4 else: 1
  for group in 0 ..< groups:
    for source in dot.sources:
      code.indexed(0x20, locations[source.base])
      code.indexed(0x20, index)
      code.op(0x7c)
      if source.offset != 0:
        code.constant(source.offset)
        code.op(0x7c)
      code.vectorOp(0x00) # v128.load
      code.unsigned(0)
      code.unsigned(group * 16)
    code.vectorOp(0xba) # i32x4.dot_i16x8_s
    # A pair sum ranges from -2147418112 through +2147483648. The upper
    # endpoint wraps to int32.low. Bias modulo 2^32 before widening so the
    # entire range fits in uint32, then undo the bias once after reduction.
    code.constant(Bias, false)
    code.vectorOp(0x11) # i32x4.splat
    code.vectorOp(0xae) # i32x4.add
    code.indexed(0x22, pairs)
    code.vectorOp(0xc9) # i64x2.extend_low_i32x4_u
    code.indexed(0x20, pairs)
    code.vectorOp(0xca) # i64x2.extend_high_i32x4_u
    code.vectorOp(0xce) # i64x2.add
    code.indexed(0x20, accumulator)
    code.vectorOp(0xce)
    code.indexed(0x21, accumulator)
  code.indexed(0x20, index)
  code.constant(16 * groups)
  code.op(0x7c)
  code.indexed(0x22, index)
  code.constant(dot.vectorBytes)
  code.op(0x54) # i64.lt_u
  code.indexed(0x0d, 0)
  code.op(0x0b)
  code.indexed(0x20, sum)
  for lane in 0 .. 1:
    code.indexed(0x20, accumulator)
    code.vectorOp(0x1d) # i64x2.extract_lane
    code.op(lane)
    code.op(0x7c)
  code.constant(Bias * (dot.vectorBytes div 4))
  code.op(0x7d)
  code.indexed(0x21, sum)

proc emitWeightedSum(code: var string, reduction: WasmWeightedSum,
    locations: seq[int], accumulator: int) {.raises: [].} =
  ## Read exactly eight bytes per iteration. Zero out rejected bytes before
  ## multiplying by one-based positions. Resume the original loop for the tail.
  let
    index = locations[reduction.index]
    sum = locations[reduction.sum]
    weights = accumulator + 1
    values = accumulator + 2
  code.vectorConstant(0)
  code.indexed(0x21, accumulator)
  code.vectorOp(0x0c) # v128.const
  for i in 1 .. 8:
    code.op(i)
    code.op(0)
  code.indexed(0x21, weights)
  code.op(0x03) # loop
  code.op(Empty)
  code.indexed(0x20, locations[reduction.base])
  code.indexed(0x20, index)
  code.op(0x7c)
  code.vectorOp(0x02) # v128.load8x8_u
  code.unsigned(0)
  code.unsigned(0)
  code.indexed(0x22, values)
  code.indexed(0x20, values)
  code.constant(reduction.maxByte, false)
  code.vectorOp(0x10) # i16x8.splat
  code.vectorOp(0x33) # i16x8.le_s (both inputs are in 0..255)
  code.vectorOp(0x4e) # v128.and
  code.indexed(0x20, weights)
  code.vectorOp(0xba) # i32x4.dot_i16x8_s
  code.indexed(0x20, accumulator)
  code.vectorOp(0xae) # i32x4.add
  code.indexed(0x21, accumulator)
  code.indexed(0x20, weights)
  code.constant(8, false)
  code.vectorOp(0x10)
  code.vectorOp(0x8e) # i16x8.add
  code.indexed(0x21, weights)
  code.indexed(0x20, index)
  code.constant(8)
  code.op(0x7c)
  code.indexed(0x22, index)
  code.constant(reduction.vectorBytes)
  code.op(0x54) # i64.lt_u
  code.indexed(0x0d, 0)
  code.op(0x0b)
  code.indexed(0x20, sum)
  for lane in 0 .. 3:
    code.indexed(0x20, accumulator)
    code.vectorOp(0x1b) # i32x4.extract_lane
    code.op(lane)
    code.op(0xad) # i64.extend_i32_u
    code.op(0x7c)
  code.indexed(0x21, sum)

proc wasmSignature(data: ir.IrSignature): WasmType {.raises: [].} =
  ## Adds the private stack argument to each declared scalar IR signature.
  result.parameters = @[I64]
  for kind in data.parameters:
    result.parameters.add(wasmType(kind))
  for kind in data.returns:
    result.returns.add(wasmType(kind))
  result.bytes = signature(result.parameters, result.returns)

proc floating(kind: ir.IrType): bool {.raises: [].} =
  ## Identifies floating values without importing a target register allocator.
  kind in {ir.Float32Type, ir.Float64Type}

proc unsigned(kind: ir.IrType): bool {.raises: [].} =
  ## Selects unsigned integer division, comparison, and conversion semantics.
  kind in {ir.BoolType, ir.CharType, ir.UInt8Type, ir.UInt16Type,
    ir.UInt32Type, ir.UInt64Type, ir.AddressType}

proc normalize(code: var string, kind: ir.IrType) {.raises: [].} =
  ## Implements the IR's declared integer width on an i64 stack operand.
  case kind
  of ir.Int8Type: code.op(0xc2)
  of ir.Int16Type: code.op(0xc3)
  of ir.Int32Type: code.op(0xc4)
  of ir.BoolType, ir.CharType, ir.UInt8Type, ir.UInt16Type, ir.UInt32Type:
    code.constant(case kind
      of ir.BoolType: 1'i64
      of ir.CharType, ir.UInt8Type: 255'i64
      of ir.UInt16Type: 65535'i64
      else: 0xffffffff'i64)
    code.op(0x83)
  else:
    discard

const NoLiteral = int64.low

proc immediate(value: int64): bool =
  ## At most two signed LEB128 bytes, comparable to a local index.
  value in -8192'i64 .. 8191'i64

proc constantOperands(fn: ir.IrFunction, uses: seq[int32]):
    tuple[literals: seq[int64], inputs: seq[int32]] {.raises: [].} =
  ## Record normalized integer values for folding, reserving int64.low for
  ## unknowns. A nonzero input names the one-based instruction to emit at use.
  result.literals = newSeq[int64](fn.values.len)
  result.inputs = newSeq[int32](fn.values.len)
  for value in result.literals.mitems:
    value = NoLiteral
  var localUses: seq[int32]
  for data in fn.blocks:
    var counted = false
    for i in data.instructions.indices:
      let item = fn.instructions[i]
      if item.op == ir.ConstantOp and not item.volatile:
        let
          value = item.results.first
          kind = fn.values[value].valueType
          bits = cast[int64](item.bits)
        result.literals[value] = case kind
          of ir.BoolType: bits and 1
          of ir.CharType, ir.UInt8Type: bits and 255
          of ir.UInt16Type: bits and 65535
          of ir.UInt32Type: bits and 0xffffffff'i64
          of ir.Int8Type: bits shl 56 shr 56
          of ir.Int16Type: bits shl 48 shr 48
          of ir.Int32Type: bits shl 32 shr 32
          of ir.Int64Type, ir.UInt64Type: bits
          else: NoLiteral
        let literal = result.literals[value]
        if immediate(literal) or
            (uses[value] == 1 and (literal != NoLiteral or floating(kind))):
          result.inputs[value] = int32(i) + 1
        elif uses[value] == 2 and literal in -134_217_728'i64 .. 134_217_727'i64:
          # A second i64.const costs at most five bytes versus six for
          # a set and two gets before tee folding. Keep both uses in the
          # defining block to avoid moving a constant into a loop.
          if not counted:
            if localUses.len == 0:
              localUses.setLen(fn.values.len)
            for j in data.instructions.indices:
              let other = fn.instructions[j]
              if other.op == ir.ConstantOp:
                localUses[other.results.first] = 0
              for k in other.arguments.indices:
                inc localUses[int32(fn.operands[k])]
            counted = true
          if localUses[value] == 2:
            result.inputs[value] = int32(i) + 1

proc guardedDivision(fn: ir.IrFunction, item: ir.IrInstruction,
    literals: seq[int64]): bool {.raises: [].} =
  ## Only i64.low / -1 can overflow i64.div_s. Narrow operands are
  ## extended before division. NoLiteral also covers a literal i64.low.
  fn.values[item.results.first].valueType == ir.Int64Type and
    literals[int32(fn.operands[item.arguments.first])] == NoLiteral and
    literals[int32(fn.operands[item.arguments.first + 1])] == NoLiteral

type FrameAddress = object
  slot, offset: int32 # One-based slot (zero for unknown) and byte offset inside it.

proc directSlots(fn: ir.IrFunction, module: ir.IrModule,
    uses: seq[int32]): seq[FrameAddress] {.raises: [].} =
  ## Reconstruct fixed addresses from the immutable frame. Keep materialized
  ## pointers for indexing, repeated calls, escapes and edge copies.
  if fn.slots.len == 0:
    return
  result = newSeq[FrameAddress](fn.values.len)
  var remaining = uses
  for data in fn.blocks:
    for i in data.instructions.indices:
      let item = fn.instructions[i]
      case item.op
      of ir.SlotAddressOp:
        if not item.volatile:
          result[item.results.first].slot = item.target + 1
      of ir.FieldAddressOp:
        let
          source = int32(fn.operands[item.arguments.first])
          base = result[source]
        if base.slot != 0 and not item.volatile:
          let delta = int64(base.offset) +% module.fields[item.target].offset +% item.offset
          if delta >= 0 and delta < fn.slots[base.slot - 1].byteCount:
            result[item.results.first] = FrameAddress(slot: base.slot, offset: int32(delta))
            dec remaining[source]
      of ir.ConvertOp:
        let source = int32(fn.operands[item.arguments.first])
        if not item.volatile and item.conversion == ir.BitcastConversion and
            fn.values[item.results.first].valueType == ir.AddressType:
          result[item.results.first] = result[source]
          dec remaining[source]
      of ir.LoadOp, ir.StoreOp:
        dec remaining[int32(fn.operands[item.arguments.first])]
      of ir.CallOp:
        # Form an argument address at its last use. Keep the pointer
        # when a helper fills a result that the caller reads afterwards.
        for arg in item.arguments.indices:
          let value = int32(fn.operands[arg])
          if remaining[value] == 1:
            dec remaining[value]
      else:
        discard
  # Keep all definitions of an indexed or escaping slot on the same
  # lowering path. Rebuilding its address can cost more than reusing it.
  var materialized = newSeq[bool](fn.slots.len + 1)
  for i, count in remaining:
    if count != 0:
      materialized[result[i].slot] = true
  for address in result.mitems:
    if materialized[address.slot]:
      address = FrameAddress()

proc slotFor(direct: seq[FrameAddress], value: int32): int {.inline, raises: [].} =
  ## A negative index denotes an ordinary value.
  if direct.len == 0: -1 else: int(direct[value].slot) - 1

proc addressParameters(fn: ir.IrFunction, module: ir.IrModule,
    literals: seq[int64]): seq[int32] {.raises: [].} =
  ## Entry parameters have dedicated WASM locals and no incoming edges.
  ## Reuse the local through pointer operations that add exactly zero.
  result = newSeq[int32](fn.values.len)
  let entry = fn.blocks[0].parameters
  for i in entry.indices:
    if fn.values[i].valueType == ir.AddressType:
      result[i] = 1 + int32(i) - entry.first
  for data in fn.blocks:
    for i in data.instructions.indices:
      let item = fn.instructions[i]
      if item.op notin {ir.OffsetAddressOp, ir.FieldAddressOp, ir.ConvertOp}:
        continue
      let source = int32(fn.operands[item.arguments.first])
      if result[source] == 0:
        continue
      case item.op
      of ir.OffsetAddressOp:
        let offset = literals[int32(fn.operands[item.arguments.first + 1])]
        if not immediate(offset) or offset +% item.offset != 0:
          continue
      of ir.FieldAddressOp:
        if module.fields[item.target].offset +% item.offset != 0:
          continue
      of ir.ConvertOp:
        if item.conversion != ir.BitcastConversion or
            fn.values[item.results.first].valueType != ir.AddressType:
          continue
      else:
        discard
      result[item.results.first] = result[source]

proc frameArguments(module: ir.IrModule): seq[seq[int32]] {.raises: [].} =
  ## A private parameter can name a caller's frame slot. Intersect the
  ## known sizes across all call sites. Any other argument loses the proof.
  result.setLen(module.functions.len)
  for fn in module.functions:
    var sizes: seq[int32]
    for data in fn.blocks:
      for i in data.instructions.indices:
        let item = fn.instructions[i]
        if item.op == ir.SlotAddressOp:
          if sizes.len == 0:
            sizes.setLen(fn.values.len)
          sizes[item.results.first] = fn.slots[item.target].byteCount
        elif item.op == ir.CallOp and module.functions[item.target].directOnly:
          let first = result[item.target].len == 0
          if first:
            result[item.target].setLen(item.arguments.count)
          for j in 0 ..< item.arguments.count:
            let value = int32(fn.operands[item.arguments.first + j])
            let bytes = if sizes.len == 0: 0'i32 else: sizes[value]
            if first or bytes < result[item.target][j]:
              result[item.target][j] = bytes
        elif item.op == ir.IndirectCallOp:
          # Raw IR can call a table index, even for a private signature.
          return newSeq[seq[int32]](module.functions.len)

proc fitsSlot(bounds: seq[int32], parameter: int32, delta: int64): bool {.inline.} =
  ## Slot addresses lie in a checked frame. Adding an in-slot offset
  ## cannot wrap, so the memory instruction can carry it directly.
  parameter > 0 and parameter <= bounds.len and delta > 0 and delta < bounds[parameter - 1]

proc addressOffsets(fn: ir.IrFunction, module: ir.IrModule, uses: seq[int32],
    inputs: var seq[int32], literals: seq[int64], direct: seq[FrameAddress],
    parameters: var seq[int32], bounds: seq[int32]): seq[int64] =
  ## Combine the constant terms in a single-use address chain. For example,
  ## globals + arrayOffset + index * stride + fieldOffset needs just one
  ## constant addition. Keep every load and dynamic index in its original
  ## position and preserve the wrapping semantics of explicit pointer math.
  result = newSeq[int64](fn.instructions.len)
  var pending = newSeq[int32](fn.values.len) # One-based instruction with a constant.
  for data in fn.blocks:
    var
      loads = 0
      firstLoad = -1
      pair: array[2, int32]
    for i in data.instructions.indices:
      let item = fn.instructions[i]
      var offset = item.offset
      case item.op
      of ir.GlobalAddressOp:
        offset = module.globals[item.target].offset
      of ir.FieldAddressOp:
        offset = module.fields[item.target].offset +% offset
      of ir.OffsetAddressOp:
        let index = int32(fn.operands[item.arguments.first + 1])
        if inputs[index] != 0:
          offset = literals[index] +% offset
      of ir.LoadOp, ir.StoreOp:
        discard
      else:
        continue
      result[i] = offset
      let address = item.op notin {ir.LoadOp, ir.StoreOp}
      if address and (item.volatile or direct.slotFor(item.results.first) >= 0 or
          parameters[item.results.first] != 0):
        continue
      var previous = -1'i32
      if item.op != ir.GlobalAddressOp:
        previous = pending[int32(fn.operands[item.arguments.first])] - 1
      if previous < data.instructions.first or previous >= i:
        previous = -1
      elif not address:
        # Rebuild a fixed field of an immutable entry parameter at its
        # sole load or store. A dynamic index may have forwarded an
        # earlier displacement, so check the actual defining instruction.
        let field = fn.instructions[previous]
        let base = int32(fn.operands[item.arguments.first])
        if field.results.first == base and
            (field.op == ir.FieldAddressOp or (field.op == ir.OffsetAddressOp and
              inputs[int32(fn.operands[field.arguments.first + 1])] != 0)) and
            parameters[int32(fn.operands[field.arguments.first])] != 0:
          let
            parameter = parameters[int32(fn.operands[field.arguments.first])]
            delta = result[previous] +% offset
          if bounds.fitsSlot(parameter, delta):
            # Its sole access now reads the parameter and carries the
            # displacement. The field itself needs no instruction.
            parameters[base] = parameter
            result[i] = delta
            continue
          inputs[base] = previous + 1
          if item.op == ir.LoadOp:
            if loads == 0:
              firstLoad = i
            if loads < pair.len:
              pair[loads] = base
            inc loads
      if offset != 0:
        if previous >= 0:
          result[i] = result[previous] +% offset
          result[previous] = 0
        previous = int32(i)
      if address and uses[item.results.first] == 1:
        pending[item.results.first] = previous + 1
    # With just two precomputed fields, keep both addresses ahead of
    # the first load. Moving the second behind it can serialize the
    # bounds checks. Larger groups benefit from freeing more locals.
    if loads == 2 and inputs[pair[1]] - 1 < firstLoad:
      for base in pair:
        inputs[base] = 0

proc stackValues(fn: ir.IrFunction, contexts: seq[bool],
    uses: seq[int32], direct: seq[FrameAddress], parameters, inputs: seq[int32],
    literals: seq[int64], contextOffsets: bool):
    tuple[stacked: seq[bool], storeBases: seq[int32], teeStores: seq[bool]] {.raises: [].} =
  ## Keep single-use intermediate results on the operand stack within a block.
  ## Match operands in their consumption order, including parallel edge copies.
  ## In particular, never move a load or arithmetic operation past another one.
  result.stacked = newSeq[bool](fn.values.len)
  result.storeBases = newSeq[int32](fn.values.len)
  result.teeStores = newSeq[bool](fn.instructions.len)
  template canPrepare(base: int32, store: ir.IrInstruction): bool =
    store.offset == 0 or (contextOffsets and contexts[base] and
      store.offset in 1'i64 .. int32.high.int64)
  var pending: seq[tuple[value, start: int32]]
  for data in fn.blocks:
    pending.setLen(0)
    for i in data.instructions.indices:
      let item = fn.instructions[i]
      if item.results.count == 1 and (parameters[item.results.first] != 0 or
          direct.slotFor(item.results.first) >= 0):
        continue
      if item.results.count == 1 and inputs[item.results.first] != 0:
        continue
      var start = item.results.first
      template consume() =
        let top = pending.pop()
        result.stacked[top.value] = true
        start = top.start
      if pending.len > 0:
        let prefix = case item.op
          of ir.AddOp, ir.SubtractOp, ir.MultiplyOp, ir.RemainderOp,
              ir.AndOp, ir.OrOp, ir.XorOp, ir.ShiftLeftOp, ir.ArithmeticRightOp,
              ir.CompareOp, ir.OffsetAddressOp, ir.VectorAddOp, ir.VectorSubtractOp,
              ir.VectorMultiplyOp, ir.VectorDivideOp: 2
          of ir.DivideOp: (if fn.guardedDivision(item, literals): 0 else: 2)
          of ir.StoreOp: (if item.offset == 0: 2 else: 1)
          of ir.LoadOp, ir.FieldAddressOp, ir.FloorOp, ir.SqrtOp, ir.NotOp,
              ir.ExtractOp, ir.ShiftRightOp: 1
          of ir.ConvertOp:
            if fn.values[item.results.first].valueType == ir.Float32x2Type: 0 else: 1
          else: 0 # Other expansions can insert, reorder or reread operands.
        if prefix > 0:
          let first = int32(fn.operands[item.arguments.first])
          if prefix == 2 and pending.len >= 2 and pending[^2].value == first and
              pending[^1].value == int32(fn.operands[item.arguments.first + 1]):
            consume()
            consume()
          elif pending[^1].value == first:
            consume()
          elif item.op == ir.StoreOp and
              pending[^1].value == int32(fn.operands[item.arguments.first + 1]) and
              canPrepare(first, item):
            # A local read has no effects. Put the address below the entire
            # single-use expression without moving any loads, stores or calls.
            consume()
            result.storeBases[start] = first + 1
          elif item.op in {ir.AddOp, ir.MultiplyOp, ir.AndOp, ir.OrOp,
              ir.XorOp, ir.OffsetAddressOp, ir.CompareOp} and
              not floating(fn.values[first].valueType) and
              pending[^1].value == int32(fn.operands[item.arguments.first + 1]):
            # Swap a stacked right operand into the left position. Integer
            # comparisons reverse their relation. Leave the inputs available
            # for an adjacent select to put its choices below the predicate.
            if item.op != ir.CompareOp or i + 1 == data.instructions.first +
                data.instructions.count or fn.instructions[i + 1].op != ir.SelectOp:
              consume()
      if item.results.count == 1 and uses[item.results.first] == 1 and
          not contexts[item.results.first]:
        # Bound extra stack depth even for very wide generated expressions.
        if pending.len == 64:
          pending.setLen(0)
        pending.add((item.results.first, start))
      else:
        # A shared result still needs its local. Put the destination below
        # its expression so the immediately following store can use local.tee.
        if item.results.count == 1 and uses[item.results.first] > 1 and
            not contexts[item.results.first] and i < data.instructions.indices.b:
          let store = fn.instructions[i + 1]
          if store.op == ir.StoreOp:
            let base = int32(fn.operands[store.arguments.first])
            if base != item.results.first and canPrepare(base, store) and
                int32(fn.operands[store.arguments.first + 1]) == item.results.first:
              result.storeBases[start] = base + 1
              result.teeStores[i + 1] = true
        pending.setLen(0)
    if pending.len == 0:
      continue
    let terminal = data.terminator
    if terminal.kind == ir.JumpTerminator:
      # A jump takes exactly one edge. Match the top of the operand stack
      # against its arguments in reverse, skipping values read from locals.
      let
        edge = fn.edges[terminal.edges.first]
        target = fn.blocks[int32(edge.target)].parameters
      for i in countdown(edge.arguments.count - 1, 0):
        let value = int32(fn.operands[edge.arguments.first + i])
        if not contexts[target.first + i] and pending[^1].value == value:
          result.stacked[value] = true
          discard pending.pop()
          if pending.len == 0:
            break
    elif terminal.kind == ir.ReturnTerminator and terminal.arguments.count > 0:
      # Return values must be in signature order. Only the first one can
      # already be on top before the remaining operands are read.
      let first = int32(fn.operands[terminal.arguments.first])
      if pending[^1].value == first:
        result.stacked[first] = true

proc teeBranchInputs(fn: ir.IrFunction, branches: IrBranchPlan,
    stacked: seq[bool], uses: seq[int32]): seq[int32] =
  ## Keep a shared integer under the load chain feeding the other side
  ## of a branch. Record the exact comparison since later uses of the
  ## shared value still need to read its local.
  result = newSeq[int32](fn.values.len)
  for owner, index in branches.comparisons:
    let first = fn.blocks[owner].instructions.first
    if index < first + 2:
      continue
    let
      test = fn.instructions[index]
      left = int32(fn.operands[test.arguments.first])
      right = int32(fn.operands[test.arguments.first + 1])
    if stacked[left] == stacked[right] or floating(fn.values[left].valueType):
      continue
    let
      shared = if stacked[left]: right else: left
      loaded = if stacked[left]: left else: right
    if uses[shared] < 2:
      continue
    var i = index - 1
    if fn.instructions[i].op != ir.LoadOp or fn.instructions[i].results.first != loaded:
      continue
    # Depth checks load a limit directly. Peak checks first load a pointer,
    # then its counter. Each intermediate pointer may also have a later use.
    while i > first:
      let prev = fn.instructions[i - 1]
      if prev.results.count != 1:
        break
      if prev.results.first == shared:
        if prev.op in {ir.LoadOp, ir.AddOp}:
          result[shared] = test.results.first + 1
        break
      if prev.op != ir.LoadOp or prev.results.first !=
          int32(fn.operands[fn.instructions[i].arguments.first]):
        break
      dec i

proc threadShortCircuits(fn: ir.IrFunction, plan: var ControlPlan): ir.IrFunction =
  ## In a short-circuit AND/OR, the edge carrying the first test already
  ## knows which exit the Boolean join will take. Branch there directly.
  ## Keep the right-hand side on its original path, next to the final test.
  if not plan.direct:
    return
  var
    incoming: seq[int]
    uses: seq[int32]
    lastJoin = -1
  for h in 0 ..< fn.blocks.len - 2:
    let
      head = fn.blocks[h]
      tail = fn.blocks[h + 1]
      join = fn.blocks[h + 2]
    if h <= lastJoin or head.terminator.kind != ir.BranchTerminator or
        tail.terminator.kind != ir.JumpTerminator or tail.parameters.count != 0 or
        join.parameters.count != 1 or join.instructions.count != 0 or
        join.terminator.kind != ir.BranchTerminator or
        int32(fn.operands[join.terminator.arguments.first]) != join.parameters.first:
      continue
    let
      finish = fn.edges[tail.terminator.edges.first]
      start = head.terminator.edges.first
      arm = ord(int32(fn.edges[start].target) != h + 2)
      short = fn.edges[start + arm]
      exit = fn.edges[join.terminator.edges.first + arm]
    if int32(short.target) != h + 2 or int32(fn.edges[start + 1 - arm].target) != h + 1 or
        int32(finish.target) != h + 2 or tail.terminator.edges.first == start + arm or
        int32(exit.target) <= h + 2 or
        exit.arguments.count != 0 or int32(fn.operands[short.arguments.first]) !=
        int32(fn.operands[head.terminator.arguments.first]):
      continue
    # Leave possible bounds on the same value for the single unsigned test.
    if head.instructions.count > 0 and tail.instructions.count in 1 .. 2:
      let
        a = fn.instructions[head.instructions.first + head.instructions.count - 1]
        b = fn.instructions[tail.instructions.first + tail.instructions.count - 1]
      if a.op == ir.CompareOp and b.op == ir.CompareOp and
          a.comparison in {ir.LessComparison, ir.GreaterEqualComparison} and
          int32(fn.operands[a.arguments.first]) == int32(fn.operands[b.arguments.first]):
        continue
    if incoming.len == 0:
      incoming.setLen(fn.blocks.len)
      for data in fn.blocks:
        for e in data.terminator.edges.indices:
          inc incoming[int32(fn.edges[e].target)]
      uses = valueUseCounts(fn)
    if incoming[h + 1] != 1 or incoming[h + 2] != 2 or uses[join.parameters.first] != 1:
      continue
    if result.blocks.len == 0:
      result = fn
    result.edges[start + arm] = exit
    # Keep block IDs stable. The now empty middle block falls through.
    result.blocks[h + 2].instructions = tail.instructions
    result.blocks[h + 2].parameters.count = 0
    result.operands[join.terminator.arguments.first] = fn.operands[finish.arguments.first]
    result.blocks[h + 1].instructions.count = 0
    result.edges[tail.terminator.edges.first].arguments.count = 0
    lastJoin = h + 2
  if result.blocks.len > 0:
    let updated = controlPlan(result)
    if updated.direct:
      plan = updated
    else:
      result = default(ir.IrFunction)

type RangeBranch = object
  value: int32 # One-based, zero means no match.
  lower, width: int64
  outside: bool

proc rangeBranches(fn: ir.IrFunction, plan: var ControlPlan, uses: seq[int32],
    literals: seq[int64], conditions: var seq[bool]): seq[RangeBranch] =
  ## Fold x < lo or x > hi (and the complementary AND) at the final branch.
  ## Both comparisons must use the same signed SSA value. Only a private
  ## constant and the upper comparison may execute on the short-circuit path.
  if not plan.direct:
    return
  var incoming: seq[int]
  for h in 0 ..< fn.blocks.len - 2:
    let
      head = fn.blocks[h]
      tail = fn.blocks[h + 1]
      join = fn.blocks[h + 2]
    if head.terminator.kind != ir.BranchTerminator or head.instructions.count == 0 or
        tail.terminator.kind != ir.JumpTerminator or tail.parameters.count != 0 or
        tail.instructions.count notin 1 .. 2 or join.parameters.count != 1 or
        join.instructions.count != 0 or join.terminator.kind != ir.BranchTerminator:
      continue
    let
      a = fn.instructions[head.instructions.first + head.instructions.count - 1]
      b = fn.instructions[tail.instructions.first + tail.instructions.count - 1]
    if a.op != ir.CompareOp or b.op != ir.CompareOp or a.volatile or b.volatile or
        a.comparison notin {ir.LessComparison, ir.GreaterEqualComparison}:
      continue
    let
      outside = a.comparison == ir.LessComparison
      short = fn.edges[head.terminator.edges.first + ord(not outside)]
      full = fn.edges[head.terminator.edges.first + ord(outside)]
      finish = fn.edges[tail.terminator.edges.first]
      param = join.parameters.first
    template arg(item: untyped): int32 = int32(fn.operands[item.arguments.first])
    if int32(short.target) != h + 2 or int32(full.target) != h + 1 or
        int32(finish.target) != h + 2 or arg(head.terminator) != a.results.first or
        arg(short) != a.results.first or arg(finish) != b.results.first or
        arg(join.terminator) != param or uses[a.results.first] != 2 or
        uses[b.results.first] != 1 or uses[param] != 1:
      continue
    let
      x = arg(a)
      lower = literals[int32(fn.operands[a.arguments.first + 1])]
      upper = int32(fn.operands[b.arguments.first + 1])
      bound = literals[upper]
    if x != arg(b) or fn.values[x].valueType notin
        {ir.Int8Type, ir.Int16Type, ir.Int32Type, ir.Int64Type} or
        lower == NoLiteral or bound == NoLiteral:
      continue
    if tail.instructions.count == 2:
      let literal = fn.instructions[tail.instructions.first]
      if literal.op != ir.ConstantOp or literal.results.first != upper or uses[upper] != 1:
        continue
    let inclusive = b.comparison == (if outside: ir.GreaterComparison else: ir.LessEqualComparison)
    if not inclusive and b.comparison != (if outside: ir.GreaterEqualComparison else: ir.LessComparison):
      continue
    let high = if inclusive: bound else: bound - 1
    if high < lower:
      continue
    # No other edge may enter the second test or supply the joined Boolean.
    if incoming.len == 0:
      incoming.setLen(fn.blocks.len)
      for data in fn.blocks:
        for e in data.terminator.edges.indices:
          inc incoming[int32(fn.edges[e].target)]
    if incoming[h + 1] != 1 or incoming[h + 2] != 2:
      continue
    let scope = plan.opens[h].find((h + 2, false))
    if scope < 0:
      continue
    plan.opens[h].delete(scope)
    dec plan.closes[h + 2]
    for value in [a.results.first, b.results.first, param]:
      conditions[value] = true
    if result.len == 0:
      result.setLen(fn.blocks.len + 2)
    # A wrapping difference also handles intervals wider than int64.high.
    result[h + 2] = RangeBranch(value: x + 1, lower: lower,
      width: high -% lower, outside: outside)

proc predicateChains(fn: ir.IrFunction, plan: var ControlPlan,
    uses, inputs: seq[int32], ranges: seq[RangeBranch],
    conditions: var seq[bool]): seq[int] =
  ## Combine Boolean values on the i32 stack when the skipped path is
  ## just a comparison of available operands. A positive entry is the
  ## combining opcode. A negative one skips the folded right-hand block.
  if not plan.direct:
    return
  var incoming: seq[int]
  for h in 0 ..< fn.blocks.len - 2:
    let
      head = fn.blocks[h]
      tail = fn.blocks[h + 1]
      join = fn.blocks[h + 2]
    if head.terminator.kind != ir.BranchTerminator or
        tail.terminator.kind != ir.JumpTerminator or tail.parameters.count != 0 or
        tail.instructions.count notin 1 .. 3 or join.parameters.count != 1 or
        (ranges.len != 0 and ranges[h + 2].value != 0):
      continue
    let
      test = int32(fn.operands[head.terminator.arguments.first])
      start = head.terminator.edges.first
      arm = ord(int32(fn.edges[start].target) != h + 2)
      short = fn.edges[start + arm]
      finish = fn.edges[tail.terminator.edges.first]
    if int32(short.target) != h + 2 or int32(fn.edges[start + 1 - arm].target) != h + 1 or
        int32(finish.target) != h + 2 or int32(fn.operands[short.arguments.first]) != test or
        uses[test] != 2:
      continue
    if head.instructions.count == 0:
      # The previous pair leaves the next left operand on the stack.
      if h < 2 or result.len == 0 or result[h - 2] <= 0 or head.parameters.first != test:
        continue
    else:
      let left = fn.instructions[head.instructions.indices.b]
      if left.op != ir.CompareOp or left.results.first != test:
        continue
    let right = fn.instructions[tail.instructions.indices.b]
    if right.op != ir.CompareOp or uses[right.results.first] != 1 or
        int32(fn.operands[finish.arguments.first]) != right.results.first:
      continue
    # Never speculate a load, call, division or even a conversion. Only
    # constants already emitted at their use can precede this comparison.
    var pure = true
    for i in tail.instructions.first ..< tail.instructions.indices.b:
      let item = fn.instructions[i]
      if item.op != ir.ConstantOp or inputs[item.results.first] == 0:
        pure = false
    if not pure:
      continue
    if incoming.len == 0:
      incoming.setLen(fn.blocks.len)
      for data in fn.blocks:
        for e in data.terminator.edges.indices:
          inc incoming[int32(fn.edges[e].target)]
    if incoming[h + 1] != 1 or incoming[h + 2] != 2:
      continue
    let scope = plan.opens[h].find((h + 2, false))
    if scope < 0:
      continue
    plan.opens[h].delete(scope)
    dec plan.closes[h + 2]
    conditions[test] = true
    conditions[right.results.first] = true
    if result.len == 0:
      result.setLen(fn.blocks.len)
    result[h] = if arm == 0: 0x72 else: 0x71 # i32.or or i32.and
    result[h + 1] = -1

proc allocateLocals(fn: ir.IrFunction, valueBase: int,
    contexts, conditions, stacked: seq[bool], uses: seq[int32],
    direct: seq[FrameAddress], parameters, inputs: seq[int32]):
    tuple[locations, locals: seq[int]] {.raises: [].} =
  ## Allocate only active definitions. Keep parameters and values that can
  ## survive a block in dedicated locals, including across loop back edges.
  var
    locations = newSeq[int](fn.values.len)
    locals: seq[int]
    available: array[V128 .. I64, seq[int]]
    blockUses = newSeq[int32](fn.values.len)
    temporary = newSeq[bool](fn.values.len)
  proc allocate(i: int, reuse: bool) =
    ## Keep separate pools for integers, each float precision and vectors.
    if conditions[i] or stacked[i] or inputs[i] != 0 or direct.slotFor(int32(i)) >= 0:
      locations[i] = -1
    elif parameters[i] != 0:
      locations[i] = parameters[i]
    elif contexts[i]:
      locations[i] = 1
    else:
      let kind = wasmType(fn.values[i].valueType)
      temporary[i] = reuse
      if reuse and available[kind].len > 0:
        locations[i] = available[kind].pop()
      else:
        locations[i] = valueBase + locals.len
        locals.add(kind)
  proc release(i: int) =
    ## A temporary becomes available once its final operand has been read.
    if temporary[i] and blockUses[i] == 0:
      available[wasmType(fn.values[i].valueType)].add(locations[i])
  for b, data in fn.blocks:
    for i in data.parameters.indices:
      if b == 0:
        # Entry has no predecessors. Its parameters are already WASM locals.
        locations[i] = 1 + int(i) - int(data.parameters.first)
      else:
        allocate(i, false)
    # The second pass consumes every count, resetting them for the next block.
    for index in data.instructions.indices:
      for arg in fn.instructions[index].arguments.indices:
        inc blockUses[int32(fn.operands[arg])]
    for index in data.instructions.indices:
      let item = fn.instructions[index]
      # Lowering reads all operands before writing any result.
      for arg in item.arguments.indices:
        let i = int32(fn.operands[arg])
        dec blockUses[i]
        release(i)
      # Only share results entirely consumed by this block's instructions.
      # Terminators, edges and other blocks contribute to uses alone.
      for i in item.results.indices:
        allocate(i, blockUses[i] == uses[i])
      for i in item.results.indices:
        release(i)
  (move(locations), move(locals))

proc guardedLimits(fn: ir.IrFunction, branches: IrBranchPlan,
    literals: seq[int64]): seq[int64] {.raises: [].} =
  ## Find small counted loops whose body has a single optional update.
  ## Match H(i < limit) -> test -> [update] -> increment -> H(i + 1).
  result = newSeq[int64](fn.blocks.len)
  for h in 0 ..< fn.blocks.len - 3:
    let
      header = fn.blocks[h]
      test = fn.blocks[h + 1]
      update = fn.blocks[h + 2]
      advance = fn.blocks[h + 3]
    if header.parameters.count != 1 or header.instructions.count != 1 or
        branches.comparisons[h] < 0 or branches.comparisons[h + 1] < 0 or
        test.parameters.count != 0 or update.parameters.count != 0 or
        advance.parameters.count != 0 or advance.instructions.count != 1 or
        update.terminator.kind != ir.JumpTerminator or
        advance.terminator.kind != ir.JumpTerminator or
        test.instructions.count + update.instructions.count > 16:
      continue
    template edge(data, arm: untyped): ir.IrEdge =
      fn.edges[data.terminator.edges.first + arm]
    let back = edge(advance, 0)
    if int32(edge(header, 0).target) != h + 1 or int32(back.target) != h or
        int32(edge(test, 0).target) != h + 2 or int32(edge(test, 1).target) != h + 3 or
        int32(edge(update, 0).target) != h + 3:
      continue
    # Avoid duplicating calls, volatile accesses and expensive expansions.
    var small = true
    for part in [test, update]:
      for i in part.instructions.indices:
        let item = fn.instructions[i]
        if item.volatile or item.op notin {ir.ConstantOp, ir.CompareOp,
            ir.LoadOp, ir.StoreOp, ir.ConvertOp, ir.OffsetAddressOp,
            ir.FieldAddressOp, ir.AddOp, ir.SubtractOp, ir.MultiplyOp,
            ir.AndOp, ir.OrOp, ir.XorOp, ir.ShiftLeftOp, ir.ShiftRightOp}:
          small = false
    if not small:
      continue
    let
      index = header.parameters.first
      check = fn.instructions[header.instructions.first]
      add = fn.instructions[advance.instructions.first]
    template arg(item, n: untyped): int32 =
      int32(fn.operands[item.arguments.first + n])
    if fn.values[index].valueType != ir.Int64Type or check.volatile or add.volatile or
        check.comparison != ir.LessComparison or arg(check, 0) != index or
        add.op != ir.AddOp or arg(add, 0) != index or literals[arg(add, 1)] != 1 or
        int32(fn.operands[back.arguments.first]) != add.results.first:
      continue
    let bound = literals[arg(check, 1)]
    if bound >= 64:
      result[h] = bound

proc needsFrame(fn: ir.IrFunction): bool =
  ## Slot addresses and the hidden stack argument of Nifty calls are the
  ## only consumers of the frame base. Host calls use a separate ABI.
  for item in fn.instructions:
    if item.op in {ir.SlotAddressOp, ir.CallOp, ir.IndirectCallOp}:
      return true

proc forwardsContext(module: ir.IrModule): bool {.raises: [].} =
  ## The runtime passes a live context address to each entry. Only rely on
  ## this ABI inside the module if all calls forward that argument unchanged.
  ## Raw IR can pass an arbitrary address in the same position.
  for fn in module.functions:
    for data in fn.blocks:
      for i in data.instructions.indices:
        let item = fn.instructions[i]
        if item.op in {ir.CallOp, ir.IndirectCallOp}:
          let first = int32(item.op == ir.IndirectCallOp)
          if item.arguments.count <= first or
              int32(fn.operands[item.arguments.first + first]) != fn.blocks[0].parameters.first:
            return false
  true

proc emitWasmIr*(module: ir.IrModule, runtime: WasmModule,
    entryFunction: int, hostSymbols: seq[string],
    stackBytes = 4 * 1024 * 1024,
    maxBytes = 64 * 1024 * 1024,
    entryFunctions: seq[int] = @[],
    containers: seq[WasmContainer] = @[]): IrWasmImage {.raises: [BackendError].} =
  ## Selects WASM instructions after checking the complete portable IR module.
  verifyIr(module)
  verifyReturnAbi(module)
  let contextOffsets = module.forwardsContext()
  let entries = if entryFunctions.len > 0: entryFunctions else: @[entryFunction]
  if module.pointerBytes != 8 or module.functions.len == 0 or maxBytes < 1:
    error("WASM IR requires memory64, an entry, and a positive code limit")
  for fnIdx in entries:
    if fnIdx < 0 or fnIdx >= module.functions.len:
      error("WASM entry function is outside the IR module")
  if stackBytes < 1 or stackBytes > 4 * 1024 * 1024:
    error("WASM private stack exceeds its reserved runtime region")
  if hostSymbols.len != module.hosts.len:
    error("WASM host symbols must map every IR host")
  for function in module.functions:
    if function.failureMode != ir.NoFailCall:
      error("WASM does not support may-fail IR functions")
  for host in module.hosts:
    if host.failureMode != ir.NoFailCall:
      error("WASM does not support may-fail IR hosts")
  var hostFunctions: seq[int]
  for index, host in module.hosts:
    var expected: WasmType
    for kind in host.signature.parameters:
      expected.parameters.add(wasmType(kind))
    for kind in host.signature.returns:
      expected.returns.add(wasmType(kind))
    let target = runtime.symbol(hostSymbols[index], 0)
    runtime.requireSignature(target, expected.parameters, expected.returns,
      hostSymbols[index])
    hostFunctions.add(target)
  var entry = ""
  if runtime.sharedMemory:
    # Multi-threaded entry: (context=0, arena=1, entryIndex=2, stackTop=3, stackBase=4)
    entry.indexed(0x20, 4)
    entry.indexed(0x24, runtime.stackLimitGlobal)
    for fnIdx in entries:
      entry.indexed(0x20, 2)
      entry.constant(int64(fnIdx))
      entry.op(0x51) # i64.eq
      entry.op(0x04) # if
      entry.op(Empty)
      entry.indexed(0x20, 3) # stackTop
      entry.indexed(0x20, 0) # context
      entry.constant(0)
      entry.constant(0)
      entry.indexed(0x20, 1) # arena
      entry.indexed(0x10, runtime.functions.len + runtime.importedFunctions + fnIdx)
      entry.op(0x0f) # return
      entry.op(0x0b) # end
    entry.op(0x00) # unreachable
  else:
    entry.constant(runtime.stack + stackBytes + 64)
    entry.indexed(0x20, 0)
    for i in 0 ..< 2:
      entry.constant(0)
    entry.indexed(0x20, 1)
    entry.indexed(0x10, runtime.functions.len + runtime.importedFunctions +
      entryFunction)
  result.bodies.add(body(entry, []))
  result.codeBytes = result.bodies[0].len
  var
    types = runtime.types
    indirectTypes: seq[int]
    needsCounters = false
  for function in module.functions:
    let data = wasmSignature(function.signature)
    result.types.add(data)
    discard types.internType(data)
  for declared in module.signatures:
    let data = wasmSignature(declared)
    result.indirectTypes.add(data)
    indirectTypes.add(types.internType(data))
  let frameSizes = module.frameArguments()
  for index, original in module.functions:
    # Inlining can leave a helper after its continuation. Its return edge
    # then looks like a loop with a second entrance. Try a loop-contiguous
    # layout before falling back to a program counter for the whole function.
    var
      plan = controlPlan(original)
      ordered: ir.IrFunction
    if not plan.direct:
      ordered = original
      if ordered.orderBlocks():
        plan = controlPlan(ordered)
    let layout {.cursor.} =
      if plan.direct and ordered.blocks.len > 0: ordered else: original
    let threaded = threadShortCircuits(layout, plan)
    let function {.cursor.} = if threaded.blocks.len > 0: threaded else: layout
    let contexts = contextAliases(function, module.pointerBytes)
    let uses = valueUseCounts(function)
    var branches = branchComparisons(function, uses)
    var (literals, inputs) = constantOperands(function, uses)
    let ranges = rangeBranches(function, plan, uses, literals, branches.conditions)
    let predicates = predicateChains(function, plan, uses, inputs, ranges, branches.conditions)
    let direct = directSlots(function, module, uses)
    var parameters = addressParameters(function, module, literals)
    # The entry wrapper supplies its own arguments outside the IR.
    let bounds = if index == entryFunction or index in entries: @[] else: frameSizes[index]
    let offsets = addressOffsets(function, module, uses, inputs, literals, direct,
      parameters, bounds)
    let (stacked, storeBases, teeStores) = stackValues(function, contexts, uses, direct,
      parameters, inputs, literals, contextOffsets)
    let teeInputs = teeBranchInputs(function, branches, stacked, uses)
    let isEntry = index in entries
    if function.signature.parameters.len == 0 or
        function.signature.parameters[0] != ir.AddressType or
        (isEntry and function.signature.parameters !=
          @[ir.AddressType, ir.AddressType, ir.AddressType, ir.AddressType]) or
        (isEntry and function.signature.returns.len != 0):
        error("WASM IR requires a context argument and a storage entry ABI")
    let returnTypes = result.types[index].returns
    result.offsets.add(runtime.tableSize + index)
    if function.trapBody():
      let compiled = body("\x00", [])
      result.codeBytes += compiled.len
      if result.codeBytes > maxBytes:
        error("WASM code size exceeds limits")
      result.bodies.add(compiled)
      continue
    var
      slots: seq[int]
      frameBytes = 0
    for slot in function.slots:
      frameBytes = aligned(frameBytes, int(slot.alignment))
      slots.add(frameBytes)
      frameBytes += int(slot.byteCount)
    frameBytes = aligned(frameBytes + 16, 16)
    if frameBytes > MaxFrameBytes:
      error("IR WASM frame exceeds limits")
    # The extra stack parameter is a WASM calling convention detail.
    let ValueBase = 1 + function.signature.parameters.len
    var (locations, locals) = allocateLocals(function, ValueBase, contexts,
      branches.conditions, stacked, uses, direct, parameters, inputs)
    # Keep the frame in a dedicated local when its index fits in one byte.
    # For larger indices, reuse the hidden stack parameter after the check
    # to shorten every frame access. Its incoming value is dead by then.
    let
      needsBase = function.needsFrame()
      nextLocal = ValueBase + locals.len
      frame = if needsBase and nextLocal < 128: nextLocal else: 0
    if frame != 0:
      locals.add(I64)
    let dispatchLocal = ValueBase + locals.len
    var
      labelDepth: seq[int]
      dotAccumulator = -1
      weightedAccumulator = -1
      spanAddress = -1
      counterAddress = -1
      containerSlot = -1
    if plan.direct:
      labelDepth.setLen(function.blocks.len)
    else:
      locals.add(I32)
    var lastSet = (start: 0, stop: -1, index: -1)
    proc setLocal(code: var string, index: int) =
      ## Remember exact instruction boundaries, including multi-byte indices.
      let start = code.len
      code.indexed(0x21, index)
      lastSet = (start, code.len, index)
    proc addOffset(code: var string, offset: int64) =
      ## Pointer addition wraps at 64 bits, unlike a WASM memory immediate.
      if offset != 0:
        code.constant(offset)
        code.op(0x7c)
    proc read(code: var string, value: ir.ValueId) =
      ## A stacked operand is already in position. Immediate operands have no local.
      if stacked[int32(value)]:
        return
      let input = inputs[int32(value)]
      if input != 0:
        let kind = function.values[int32(value)].valueType
        if kind == ir.AddressType:
          let field = function.instructions[input - 1]
          let source = int32(function.operands[field.arguments.first])
          code.indexed(0x20, parameters[source])
          code.addOffset(offsets[input - 1])
        elif floating(kind):
          code.floatingBits(function.instructions[input - 1].bits, kind == ir.Float32Type)
        else:
          code.constant(literals[int32(value)])
        return
      let slot = direct.slotFor(int32(value))
      if slot >= 0:
        code.indexed(0x20, frame)
        code.addOffset(slots[slot] + int(direct[int32(value)].offset))
        return
      let index = locations[int32(value)]
      doAssert index >= 0
      if lastSet.stop == code.len and lastSet.index == index:
        # local.tee both saves the value and keeps it for this first read.
        code[lastSet.start] = char(0x22)
        lastSet.stop = -1
      else:
        code.indexed(0x20, index)
    proc writeResult(code: var string, value: int) =
      ## Keep the result on the stack only when its consumer expects it there.
      if teeInputs[value] != 0:
        code.indexed(0x22, locations[value]) # local.tee
      elif not stacked[value]:
        code.setLocal(locations[value])
    proc branchTo(code: var string, opcode, target, depth: int) =
      ## WASM counts labels outwards from the innermost active scope.
      if function.blocks[target].emptyReturn():
        if opcode == 0x0c:
          code.op(0x0f) # return
        else:
          code.indexed(0x0d, depth) # br_if to the function label
      else:
        doAssert labelDepth[target] in 1 .. depth
        code.indexed(opcode, depth - labelDepth[target])
    proc edge(code: var string, edgeIndex, source, depth: int) =
      ## Copies edge arguments in parallel using the WASM operand stack.
      let
        edge = function.edges[edgeIndex]
        target = int(int32(edge.target))
        parameters = function.blocks[target].parameters
      template argument(i: int32): int32 =
        int32(function.operands[edge.arguments.first + i])
      template transfer(i: int32): bool =
        not contexts[parameters.first + i] and argument(i) != parameters.first + i
      # Read every source before overwriting any loop parameter. Values
      # produced on the stack are below the locals and constants read here.
      var hasStacked = false
      for i in 0 ..< edge.arguments.count:
        if transfer(i):
          if stacked[argument(i)]:
            hasStacked = true
          else:
            code.read(ir.ValueId(argument(i)))
      for i in countdown(parameters.count - 1, 0):
        if transfer(i) and not stacked[argument(i)]:
          code.setLocal(locations[parameters.first + i])
      if hasStacked:
        for i in countdown(parameters.count - 1, 0):
          if transfer(i) and stacked[argument(i)]:
            code.setLocal(locations[parameters.first + i])
      # Vector reads may reorder the two streams. Use them only in private
      # memory, after the entry edge has installed the scalar initial values.
      if not runtime.sharedMemory and parameters.count == 2 and target > source:
        let dot = selectWasmDot(function, source)
        if dot.vectorBytes > 0:
          if dotAccumulator < 0:
            dotAccumulator = ValueBase + locals.len
            locals.add([V128, V128])
          code.emitDot(dot, locations, dotAccumulator)
        else:
          let reduction = selectWeightedSum(function, source, literals)
          if reduction.vectorBytes > 0:
            if weightedAccumulator < 0:
              weightedAccumulator = ValueBase + locals.len
              locals.add([V128, V128, V128])
            code.emitWeightedSum(reduction, locations, weightedAccumulator)
      if not runtime.sharedMemory and parameters.count == 1 and target > source:
        let counters = selectWasmCounters(function, source, literals)
        if counters.count > 0:
          if counterAddress < 0:
            counterAddress = ValueBase + locals.len
            locals.add(I64)
          needsCounters = true
          code.emitCounters(counters, locations, counterAddress,
            runtime.importedFunctions + runtime.functions.len + module.functions.len)
      if plan.direct:
        if target != source + 1:
          code.branchTo(0x0c, target, depth)
      else:
        code.constant(int32(edge.target), false)
        code.indexed(0x21, dispatchLocal)
    proc hostCall(code: var string, item: ir.IrInstruction, kind: ir.IrType) =
      ## Host arguments are never stacked, so both paths can read them by ID.
      template operand(i: int): ir.ValueId =
        function.operands[int(item.arguments.first) + i]
      template dispatch() =
        for i in 0 ..< int(item.arguments.count):
          code.read(operand(i))
        code.indexed(0x10, hostFunctions[item.target])
        if item.results.count > 0:
          code.normalize(kind)
      # Shared containers need the runtime's heap lock. For private memory
      # require the same context and constant host ID as the layout facts.
      if runtime.sharedMemory or item.volatile or item.target >= containers.len or
          containers[item.target].kind == DispatchContainer or
          hostSymbols[item.target] != "nifty_dispatch" or
          module.hosts[item.target].binding != item.target or
          item.arguments.count != 5 or item.results.count != 0 or
          not contexts[int32(operand(0))] or literals[int32(operand(1))] != item.target:
        dispatch()
        return
      let operation = containers[item.target]
      template receiver() = code.read(operand(2))
      template length() =
        receiver()
        code.memory(0x29)
      template endSlot() =
        receiver()
        code.memory(0x29, 16)
        length()
        code.constant(operation.elementBytes)
        code.op(0x7e)
        code.op(0x7c)
      template transfer() =
        # Copy the owner, then erase the source to avoid a second live owner.
        if containerSlot < 0:
          containerSlot = ValueBase + locals.len
          locals.add(I64)
        code.indexed(0x22, containerSlot)
        code.constant(operation.elementBytes)
        code.op(0xfc)
        code.unsigned(10) # memory.copy
        code.unsigned(0)
        code.unsigned(0)
        code.indexed(0x20, containerSlot)
        code.constant(0, false)
        code.constant(operation.elementBytes)
        code.op(0xfc)
        code.unsigned(11) # memory.fill
        code.unsigned(0)
      case operation.kind
      of ClearLength:
        receiver()
        code.constant(0)
        code.memory(0x37)
      of PopOwned:
        # The checker proves nonempty. Decrement first to address the old tail.
        receiver()
        length()
        code.constant(1)
        code.op(0x7d)
        code.memory(0x37)
        code.read(operand(4))
        endSlot()
        transfer()
      of MoveOwned:
        length()
        receiver()
        code.memory(0x29, 8)
        code.op(0x54) # i64.lt_u
        code.op(0x04)
        code.op(Empty)
        endSlot()
        code.read(operand(3))
        transfer()
        receiver()
        length()
        code.constant(1)
        code.op(0x7c)
        code.memory(0x37)
        code.read(operand(4))
        code.constant(1)
        code.memory(0x3c)
        code.op(0x05)
        dispatch() # Growth, allocation failure and cleanup stay together.
        code.op(0x0b)
      of DispatchContainer:
        discard
    proc comparison(code: var string, item: ir.IrInstruction, invert: bool) =
      ## Leave an i32 predicate. Only integer relations have exact complements
      ## in the presence of unordered floating-point operands.
      let
        left = function.operands[item.arguments.first]
        right = function.operands[item.arguments.first + 1]
        source = function.values[int32(left)].valueType
      if floating(source):
        code.read(left)
        code.read(right)
        code.op((if source == ir.Float32Type: 0x5b else: 0x61) +
          [0, 1, 2, 4, 3, 5][ord(item.comparison)])
        if invert:
          code.op(0x45) # i32.eqz
        return
      const opposite: array[ir.IrComparison, ir.IrComparison] = [
        ir.NotEqualComparison, ir.EqualComparison,
        ir.GreaterEqualComparison, ir.GreaterComparison,
        ir.LessEqualComparison, ir.LessComparison]
      const swapped: array[ir.IrComparison, ir.IrComparison] = [
        ir.EqualComparison, ir.NotEqualComparison,
        ir.GreaterComparison, ir.GreaterEqualComparison,
        ir.LessComparison, ir.LessEqualComparison]
      var predicate = if invert: opposite[item.comparison] else: item.comparison
      # A tee puts the shared input below the stacked load. Otherwise the
      # local read goes on top of it. Reverse the relation for right-first.
      let paired = teeInputs[int32(left)] == item.results.first + 1 or
        teeInputs[int32(right)] == item.results.first + 1
      if (stacked[int32(right)] and not stacked[int32(left)]) xor paired:
        predicate = swapped[predicate]
      if predicate in {ir.EqualComparison, ir.NotEqualComparison} and
          (literals[int32(left)] == 0 or literals[int32(right)] == 0):
        code.read(if literals[int32(left)] == 0: right else: left)
        code.op(0x50) # i64.eqz
        if predicate == ir.NotEqualComparison:
          code.op(0x45) # i32.eqz
        return
      if not paired:
        code.read(left)
        code.read(right)
      code.op(case predicate
        of ir.EqualComparison: 0x51
        of ir.NotEqualComparison: 0x52
        of ir.LessComparison: 0x53 + ord(unsigned(source))
        of ir.LessEqualComparison: 0x57 + ord(unsigned(source))
        of ir.GreaterComparison: 0x55 + ord(unsigned(source))
        of ir.GreaterEqualComparison: 0x59 + ord(unsigned(source)))

    proc instruction(code: var string, at: int, selectCompare = -1) =
      ## Encodes one portable scalar, memory, or call operation.
      let item = function.instructions[at]
      let kind = if item.results.count == 0: ir.UInt64Type
        else: function.values[item.results.first].valueType
      proc operand(i: int): ir.ValueId =
        ## Resolves the current instruction's explicit operand list.
        function.operands[int(item.arguments.first) + i]
      proc operandKind(i: int): ir.IrType =
        ## Reads the source type before choosing a typed WASM instruction.
        function.values[int32(operand(i))].valueType
      if item.results.count == 1:
        let value = item.results.first
        if inputs[value] != 0 or parameters[value] != 0 or direct.slotFor(value) >= 0:
          return
        if storeBases[value] != 0:
          let base = storeBases[value] - 1
          if direct.slotFor(base) >= 0:
            code.indexed(0x20, frame) # The store itself carries the displacement.
          else:
            code.read(ir.ValueId(base))
      case item.op
      of ir.ConstantOp, ir.FrameSizeOp:
        let literal = literals[item.results.first]
        if literal != NoLiteral:
          # Shared large integers are already extended at compile time.
          code.constant(literal)
          code.writeResult(item.results.first)
          return
        let bits = if item.op == ir.FrameSizeOp: uint64(frameBytes)
          else: item.bits
        if floating(kind):
          code.floatingBits(bits, kind == ir.Float32Type)
        elif kind == ir.Float32x2Type:
          code.vectorConstant(bits)
        else:
          code.constant(cast[int64](bits))
          code.normalize(kind)
      of ir.SlotAddressOp:
        code.indexed(0x20, frame)
        code.addOffset(slots[item.target])
      of ir.GlobalAddressOp:
        code.indexed(0x20, 1)
        code.memory(0x29, offsetOf(RuntimeContext, globals))
        code.addOffset(offsets[at])
      of ir.OffsetAddressOp, ir.FieldAddressOp:
        code.read(operand(0))
        if item.op == ir.OffsetAddressOp and inputs[int32(operand(1))] == 0:
          code.read(operand(1))
          code.op(0x7c)
        code.addOffset(offsets[at])
      of ir.MoveBytesOp, ir.ClearBytesOp:
        if item.byteCount == 0:
          return
        code.read(operand(0))
        if item.op == ir.MoveBytesOp:
          code.read(operand(1))
        else:
          code.constant(0, false)
        code.constant(item.byteCount)
        code.op(0xfc)
        code.unsigned(if item.op == ir.MoveBytesOp: 10 else: 11)
        code.unsigned(0)
        if item.op == ir.MoveBytesOp:
          code.unsigned(0)
      of ir.LoadOp, ir.StoreOp:
        # The frame and live context have non-wrapping field addresses.
        # Preserve wrapping addition for arbitrary pointers and displacements.
        let
          base = int32(operand(0))
          slot = direct.slotFor(base)
          # Both a stacked value and a tee have their destination underneath.
          needsBase = item.op == ir.LoadOp or
            (not teeStores[at] and not stacked[int32(operand(1))])
        var offset = 0
        if slot >= 0:
          if needsBase:
            code.indexed(0x20, frame)
          let delta = int64(slots[slot]) +% direct[base].offset +% item.offset
          if delta >= 0 and delta < frameBytes:
            offset = int(delta)
          else:
            code.addOffset(delta)
        else:
          if needsBase:
            code.read(operand(0))
          if bounds.fitsSlot(parameters[base], offsets[at]):
            offset = int(offsets[at])
          elif contextOffsets and contexts[base] and item.offset in 1'i64 .. int32.high.int64:
            offset = int(item.offset)
          else:
            code.addOffset(offsets[at])
        let stored = if item.op == ir.LoadOp: kind else: operandKind(1)
        if item.op == ir.StoreOp:
          code.read(operand(1))
        let opcode = case stored
          of ir.Int8Type: 0x30
          of ir.BoolType, ir.CharType, ir.UInt8Type: 0x31
          of ir.Int16Type: 0x32
          of ir.UInt16Type: 0x33
          of ir.Int32Type: 0x34
          of ir.UInt32Type: 0x35
          of ir.Float32Type: 0x2a
          of ir.Float64Type: 0x2b
          else: 0x29
        let store = case stored
          of ir.BoolType, ir.CharType, ir.UInt8Type, ir.Int8Type: 0x3c
          of ir.UInt16Type, ir.Int16Type: 0x3d
          of ir.UInt32Type, ir.Int32Type: 0x3e
          of ir.Float32Type: 0x38
          of ir.Float64Type: 0x39
          else: 0x37
        if stored == ir.Float32x2Type:
          code.vectorOp(if item.op == ir.LoadOp: 0x5d else: 0x5b)
          code.unsigned(0)
          code.unsigned(offset)
          if item.op == ir.StoreOp:
            code.op(0)
        else:
          code.memory((if item.op == ir.LoadOp: opcode else: store), offset)
        # Narrow loads already extend to i64. Only bool needs a bit mask.
        if item.op == ir.LoadOp and stored == ir.BoolType:
          code.normalize(stored)
      of ir.ConvertOp:
        if contexts[item.results.first] and contexts[int32(operand(0))]:
          return
        let source = operandKind(0)
        code.read(operand(0))
        case item.conversion
        of ir.IntegerFloatConversion:
          code.op((if kind == ir.Float32Type: 0xb4 else: 0xb9) +
            ord(unsigned(source)))
        of ir.FloatIntegerConversion:
          code.op((if source == ir.Float32Type: 0xae else: 0xb0) +
            ord(unsigned(kind)))
          code.normalize(kind)
        of ir.FloatWidthConversion:
          if source != kind:
            code.op(if kind == ir.Float32Type: 0xb6 else: 0xbb)
        else:
          if source == ir.Float32x2Type and kind != ir.Float32x2Type:
            code.vectorOp(0x1d)
            code.op(0)
          if kind == ir.Float32x2Type and source != ir.Float32x2Type:
            code.op(0x1a)
            code.vectorConstant(0)
            code.read(operand(0))
            code.vectorOp(0x1e)
            code.op(0)
          if floating(source):
            code.op(if source == ir.Float32Type: 0xbc else: 0xbd)
            if source == ir.Float32Type:
              code.op(0xad)
          if floating(kind):
            if kind == ir.Float32Type:
              code.op(0xa7)
            code.op(if kind == ir.Float32Type: 0xbe else: 0xbf)
          else:
            code.normalize(kind)
      of ir.CallOp, ir.IndirectCallOp:
        code.indexed(0x20, frame)
        let first = ord(item.op == ir.IndirectCallOp)
        for i in first ..< int(item.arguments.count):
          code.read(operand(i))
        if item.op == ir.CallOp:
          code.indexed(0x10, runtime.functions.len +
            runtime.importedFunctions + int(item.target))
        else:
          code.read(operand(0))
          code.op(0x11)
          code.unsigned(indirectTypes[item.target])
          code.unsigned(0)
      of ir.HostCallOp:
        code.hostCall(item, kind)
      of ir.PackOp:
        code.vectorConstant(0)
        code.read(operand(0))
        code.vectorOp(0x20)
        code.op(0)
        code.read(operand(1))
        code.vectorOp(0x20)
        code.op(1)
      of ir.VectorSumOp:
        for lane in 0 ..< 2:
          code.read(operand(0))
          code.vectorOp(0x1f)
          code.op(lane)
        code.op(0x92)
      of ir.ExtractOp:
        code.read(operand(0))
        code.vectorOp(0x1f)
        code.op(int(item.target))
      of ir.VectorAddOp, ir.VectorSubtractOp, ir.VectorMultiplyOp, ir.VectorDivideOp:
        code.read(operand(0))
        code.read(operand(1))
        code.vectorOp(case item.op
          of ir.VectorAddOp: 0xe4
          of ir.VectorSubtractOp: 0xe5
          of ir.VectorMultiplyOp: 0xe6
          else: 0xe7)
      of ir.SelectOp:
        if selectCompare >= 0:
          let
            test = function.instructions[selectCompare]
            left = int32(function.operands[test.arguments.first])
            right = int32(function.operands[test.arguments.first + 1])
            yes = int32(operand(1))
            no = int32(operand(2))
            # For integer min/max, select the bound on true. V8 can keep
            # the variable in the destination and conditionally move the
            # bound into it, even when the source wrote the opposite test.
            reverse = literals[no] != NoLiteral and literals[yes] == NoLiteral and
              test.comparison notin {ir.EqualComparison, ir.NotEqualComparison} and
              ((left == yes and right == no) or (left == no and right == yes))
          code.read(operand(1 + ord(reverse)))
          code.read(operand(2 - ord(reverse)))
          code.comparison(test, reverse)
        else:
          # Reverse the choices so one i64.eqz suffices, even for a value
          # with nonzero high bits. Both choices are already computed.
          code.read(operand(2))
          code.read(operand(1))
          code.read(operand(0))
          code.op(0x50) # i64.eqz
        if kind == ir.Float32x2Type:
          code.op(0x1c)
          code.unsigned(1)
          code.op(V128)
        else:
          code.op(0x1b)
      of ir.CompareOp:
        code.comparison(item, false)
        if branches.conditions[item.results.first]:
          return
        code.op(0xad)
      of ir.FloorOp:
        code.read(operand(0))
        code.op(if kind == ir.Float32Type: 0x8e else: 0x9c)
      of ir.RoundOp:
        # Round the fractional part, avoiding the double rounding of abs(x)+0.5.
        code.read(operand(0))
        code.op(0x8b + (if kind == ir.Float64Type: 14 else: 0))
        code.op(0x8f + (if kind == ir.Float64Type: 14 else: 0))
        code.read(operand(0))
        code.op(0x8b + (if kind == ir.Float64Type: 14 else: 0))
        code.read(operand(0))
        code.op(0x8b + (if kind == ir.Float64Type: 14 else: 0))
        code.op(0x8f + (if kind == ir.Float64Type: 14 else: 0))
        code.op(0x93 + (if kind == ir.Float64Type: 14 else: 0))
        code.floating(0.5, kind == ir.Float32Type)
        code.op(0x60 + (if kind == ir.Float64Type: 6 else: 0))
        code.op(0x04)
        code.op(wasmType(kind))
        code.floating(1.0, kind == ir.Float32Type)
        code.op(0x05)
        code.floating(0.0, kind == ir.Float32Type)
        code.op(0x0b)
        code.op(0x92 + (if kind == ir.Float64Type: 14 else: 0))
        code.read(operand(0))
        code.op(0x98 + (if kind == ir.Float64Type: 14 else: 0))
      of ir.MultiplyHighOp:
        # Portable limb expansion. Constant division only chooses this on
        # targets with a native high-product instruction, not on WASM.
        template limb(index: int, high: bool) =
          code.read(operand(index))
          code.constant(if high: 32 else: 0xffffffff'i64)
          code.op(if high: 0x88 else: 0x83)
        template middle() =
          limb(0, true)
          limb(1, false)
          code.op(0x7e)
          limb(0, false)
          limb(1, false)
          code.op(0x7e)
          code.constant(32)
          code.op(0x88)
          code.op(0x7c)
        limb(0, true)
        limb(1, true)
        code.op(0x7e)
        middle()
        code.constant(32)
        code.op(0x88)
        code.op(0x7c)
        limb(0, false)
        limb(1, true)
        code.op(0x7e)
        middle()
        code.constant(0xffffffff'i64)
        code.op(0x83)
        code.op(0x7c)
        code.constant(32)
        code.op(0x88)
        code.op(0x7c)
      of ir.AddOp, ir.SubtractOp, ir.MultiplyOp, ir.DivideOp,
          ir.RemainderOp, ir.AndOp, ir.OrOp, ir.XorOp, ir.NotOp,
          ir.NegateOp, ir.SqrtOp, ir.ShiftLeftOp, ir.ShiftRightOp,
          ir.ArithmeticRightOp:
        if item.op == ir.MultiplyOp and kind in {ir.Int64Type, ir.UInt64Type}:
          # A shift has the same wrapping semantics. In particular, a scaled
          # address need not reload the element size or use a general multiply.
          for side in 0 .. 1:
            let scale = literals[int32(operand(side))]
            if immediate(scale) and scale > 0 and (scale and (scale - 1)) == 0:
              code.read(operand(1 - side))
              if scale != 1:
                code.constant(countTrailingZeroBits(scale))
                code.op(0x86) # i64.shl
              code.writeResult(item.results.first)
              return
        let checkMinusOne = item.op == ir.DivideOp and
          function.guardedDivision(item, literals)
        if checkMinusOne:
          # Dividing by -1 is wrapping negation for every dividend.
          # Keep the ordinary division, including its zero trap, in the else.
          code.read(operand(1))
          code.constant(-1)
          code.op(0x51) # i64.eq
          code.op(0x04) # if
          code.op(I64)
          code.constant(0)
          code.read(operand(0))
          code.op(0x7d) # i64.sub
          code.op(0x05) # else
        if item.op == ir.NegateOp and not floating(kind):
          code.constant(0)
        code.read(operand(0))
        if item.op == ir.ShiftRightOp and
            kind in {ir.Int8Type, ir.Int16Type, ir.Int32Type}:
          # A logical shift consumes the narrow pattern, not its signed i64 view.
          code.constant((1'i64 shl (byteCount(kind, 8) * 8)) - 1)
          code.op(0x83)
        if item.arguments.count == 2:
          code.read(operand(1))
        if floating(kind):
          let opcode = case item.op
            of ir.AddOp: 0x92
            of ir.SubtractOp: 0x93
            of ir.MultiplyOp: 0x94
            of ir.DivideOp: 0x95
            of ir.NegateOp: 0x8c
            of ir.SqrtOp: 0x91
            else: raise newException(BackendError,
              "Unsupported floating WASM IR arithmetic")
          code.op(opcode + (if kind == ir.Float64Type: 14 else: 0))
        else:
          case item.op
          of ir.NotOp:
            code.constant(-1)
            code.op(0x85)
          of ir.DivideOp, ir.RemainderOp:
            if kind == ir.Int64Type and item.op == ir.DivideOp and
                literals[int32(operand(1))] == -1:
              code.op(0x7e) # i64.mul by -1 wraps and accepts stacked operands
            else:
              code.op((if item.op == ir.DivideOp: 0x7f else: 0x81) +
                ord(unsigned(kind)))
            if checkMinusOne:
              code.op(0x0b) # end
          else:
            code.op(case item.op
              of ir.AddOp: 0x7c
              of ir.SubtractOp, ir.NegateOp: 0x7d
              of ir.MultiplyOp: 0x7e
              of ir.AndOp: 0x83
              of ir.OrOp: 0x84
              of ir.XorOp: 0x85
              of ir.ShiftLeftOp: 0x86
              of ir.ShiftRightOp: 0x88
              of ir.ArithmeticRightOp: 0x87
              else: raise newException(BackendError,
                "Unsupported integer WASM IR arithmetic"))
          code.normalize(kind)
      for value in countdown(int(item.results.first + item.results.count) - 1,
          int(item.results.first)):
        code.writeResult(value)
    proc emitSpan(code: var string, span: WasmByteSpan, header, depth: int) =
      ## Leave both endpoints and every failed group to the scalar loop.
      ## The unsigned distance is valid even across zero once index < last.
      if spanAddress < 0:
        spanAddress = ValueBase + locals.len
        locals.add([I64, V128, I64])
      let
        index = locations[span.index]
        bytes = spanAddress + 1
        remaining = spanAddress + 2
      code.op(0x02) # block
      code.op(Empty)
      code.read(ir.ValueId(span.last))
      code.indexed(0x20, index)
      code.op(0x7d)
      code.indexed(0x22, remaining)
      code.constant(4)
      code.op(0x54) # i64.lt_u
      code.indexed(0x0d, 0)
      code.indexed(0x20, index)
      code.read(ir.ValueId(span.first))
      code.op(0x57) # i64.le_s
      code.indexed(0x20, index)
      code.read(ir.ValueId(span.last))
      code.op(0x59) # i64.ge_s
      code.op(0x72)
      code.indexed(0x0d, 0)
      for i in span.addressOps.indices:
        code.instruction(i)
      code.read(ir.ValueId(span.base))
      code.read(ir.ValueId(span.offset))
      code.op(0x7c)
      code.indexed(0x22, spanAddress)
      # Never speculate a trapping load past an earlier scalar exit.
      code.indexed(0x3f, 0) # memory.size
      code.constant(16)
      code.op(0x86)
      code.constant(16)
      code.op(0x7d)
      code.op(0x56) # i64.gt_u
      code.indexed(0x0d, 0)
      # Narrow loads zero the unused lanes. Store only the matching lane.
      for (width, load, store) in [(16, 0x00, 0x0b), (8, 0x5d, 0x5b), (4, 0x5c, 0x5a)]:
        let nested = ord(width > 4)
        if width > 4:
          code.indexed(0x20, remaining)
          code.constant(width)
          code.op(0x5a) # i64.ge_u
          code.op(0x04)
          code.op(Empty)
        code.indexed(0x20, spanAddress)
        code.vectorOp(load)
        code.unsigned(0)
        code.unsigned(0)
        code.indexed(0x22, bytes)
        code.constant(span.ceiling - span.increment, false)
        code.vectorOp(0x0f) # i8x16.splat
        code.vectorOp(0x28) # i8x16.gt_u
        code.vectorOp(0x53) # v128.any_true
        code.indexed(0x0d, nested)
        code.indexed(0x20, spanAddress)
        code.indexed(0x20, bytes)
        code.constant(span.increment, false)
        code.vectorOp(0x0f)
        code.vectorOp(0x6e) # i8x16.add
        code.vectorOp(store)
        code.unsigned(0)
        code.unsigned(0)
        if width < 16:
          code.op(0) # lane 0
        code.indexed(0x20, index)
        code.constant(width)
        code.op(0x7c)
        code.indexed(0x21, index)
        code.branchTo(0x0c, header, depth + 1 + nested)
        if width > 4:
          code.op(0x0b)
      code.op(0x0b)
    let limits = if plan.direct and not runtime.sharedMemory:
        guardedLimits(function, branches, literals) else: @[]
    proc zeroStore(code: var string, start, stop: int): int =
      ## Pack adjacent integer zeroes into one store in a checked private
      ## slot. Only exact widths qualify. Never write padding or overlap.
      let
        first = function.instructions[start]
        base = int32(function.operands[first.arguments.first])
        slot = direct.slotFor(base)
      if slot < 0 or first.offset < 0:
        return start
      let available = function.slots[slot].byteCount - direct[base].offset
      if first.offset >= available:
        return start
      var
        width = 0
        opcode = 0
      result = start
      for i in start ..< stop:
        let store = function.instructions[i]
        if store.op != ir.StoreOp or store.volatile or store.offset != first.offset + width or
            int32(function.operands[store.arguments.first]) != base:
          break
        let value = int32(function.operands[store.arguments.first + 1])
        if literals[value] != 0:
          break
        width += byteCount(function.values[value].valueType, 8)
        if width > 8 or first.offset + width > available:
          break
        if i > start and width in [2, 4, 8]:
          opcode = if width == 8: 0x37 elif width == 4: 0x3e else: 0x3d
          result = i + 1
        if width == 8:
          break
      if result > start:
        code.indexed(0x20, frame)
        code.constant(0)
        code.memory(opcode, slots[slot] + int(direct[base].offset) + int(first.offset))
    proc emitBlock(code: var string, first, depth: int) =
      ## Both control-flow layouts use identical SSA and terminator lowering.
      let data = function.blocks[first]
      # The first block emits the entire chain up to the final join.
      let predicate = if predicates.len == 0: 0 else: predicates[first]
      if predicate < 0 or (predicate > 0 and data.instructions.count == 0):
        return
      # The join emits the range test. Preserve the head's other instructions.
      if ranges.len != 0 and ranges[first + 1].value != 0:
        return
      if plan.direct and not runtime.sharedMemory and data.parameters.count == 1:
        let span = selectByteSpan(function, first, literals)
        if span.increment > 0:
          code.emitSpan(span, first, depth)
      if limits.len > 0 and limits[first] > 0:
        # Run a whole group only when all iterations are in range. Keep
        # the scalar loop for the final few iterations and its original exit.
        const group = 8
        let index = locations[data.parameters.first]
        code.indexed(0x20, index)
        code.constant(limits[first] - group)
        code.op(0x57) # i64.le_s
        code.op(0x04)
        code.op(Empty)
        for lane in 0 ..< group:
          for i in function.blocks[first + 1].instructions.indices:
            code.instruction(i)
          code.op(0x04)
          code.op(Empty)
          for i in function.blocks[first + 2].instructions.indices:
            code.instruction(i)
          code.op(0x0b)
          code.indexed(0x20, index)
          code.constant(1)
          code.op(0x7c)
          code.indexed(0x21, index)
        code.branchTo(0x0c, first, depth + 1)
        code.op(0x0b)
      let terminal = data.terminator
      if plan.direct and data.instructions.count == 1 and branches.comparisons[first] >= 0:
        # Both arms pass one already-computed value to the next block.
        # Select it directly without an if/else and two parameter transfers.
        let
          yes = function.edges[terminal.edges.first]
          no = function.edges[terminal.edges.first + 1]
        if int32(yes.target) == first + 1 and int32(no.target) == first + 1 and
            yes.arguments.count == 1:
          let param = function.blocks[first + 1].parameters.first
          if not contexts[param] and wasmType(function.values[param].valueType) != V128:
            code.read(function.operands[yes.arguments.first])
            code.read(function.operands[no.arguments.first])
            code.instruction(data.instructions.first)
            code.op(0x1b) # select
            code.writeResult(param)
            return
      # Defer an adjacent, single-use comparison until we know which arm
      # branches and which falls through.
      let rangeHead = ranges.len != 0 and ranges[first + 2].value != 0
      let branchCompare = if rangeHead: data.instructions.first + data.instructions.count - 1
        else: branches.comparisons[first]
      var selectCompare = -1
      var clearedUntil = -1
      for i in data.instructions.indices:
        if i == branchCompare or i < clearedUntil:
          continue
        let item = function.instructions[i]
        if item.op == ir.StoreOp and not runtime.sharedMemory:
          clearedUntil = code.zeroStore(i, data.instructions.first + data.instructions.count)
          if i < clearedUntil:
            continue
        if item.op == ir.CompareOp and i + 1 < data.instructions.first + data.instructions.count:
          # A select needs its choices below the i32 predicate. Delay an
          # adjacent compare only when neither input is on the stack.
          let next = function.instructions[i + 1]
          if next.op == ir.SelectOp and uses[item.results.first] == 1 and
              int32(function.operands[next.arguments.first]) == item.results.first and
              not stacked[int32(function.operands[item.arguments.first])] and
              not stacked[int32(function.operands[item.arguments.first + 1])]:
            selectCompare = int(i)
            continue
        code.instruction(i, selectCompare)
        selectCompare = -1
      if rangeHead:
        return
      if predicate > 0:
        # The last instruction left its comparison as i32. Combine each
        # private right-hand side and widen only the final Boolean.
        var h = first
        while true:
          let tail = function.blocks[h + 1]
          code.comparison(function.instructions[tail.instructions.indices.b], false)
          code.op(predicates[h])
          h += 2
          if predicates[h] <= 0 or function.blocks[h].instructions.count != 0:
            break
        code.op(0xad) # i64.extend_i32_u
        code.writeResult(function.blocks[h].parameters.first)
        return
      case terminal.kind
      of ir.JumpTerminator:
        code.edge(int(terminal.edges.first), first, depth)
      of ir.BranchTerminator:
        let test = function.operands[terminal.arguments.first]
        template condition(invert: bool, forward = -1) =
          if ranges.len != 0 and ranges[first].value != 0:
            let span = ranges[first]
            code.read(ir.ValueId(span.value - 1))
            if span.lower != 0:
              code.constant(span.lower)
              code.op(0x7d) # i64.sub
            code.constant(span.width)
            code.op(if span.outside xor invert: 0x56 else: 0x58) # i64.gt_u or i64.le_u
          elif branchCompare >= 0:
            code.comparison(function.instructions[branchCompare], invert)
          else:
            code.read(test)
            if forward >= 0:
              code.indexed(0x22, forward) # local.tee
            code.op(0xa7)
            if invert:
              code.op(0x45) # i32.eqz
        if plan.direct:
          # A branch without edge copies can consume the condition directly.
          # Emit the other arm inline, including any parameter transfers.
          for arm in 0 .. 1:
            let
              start = int(terminal.edges.first)
              taken = function.edges[start + arm]
              target = int(int32(taken.target))
            if target == first + 1:
              continue
            var forward = -1
            if taken.arguments.count != 0:
              # Short-circuit AND/OR passes the tested Boolean to a forward
              # join. Its dedicated parameter local is dead before the join.
              # Never overwrite a loop parameter on an untaken back edge.
              if target <= first or taken.arguments.count != 1 or
                  int32(function.operands[taken.arguments.first]) != int32(test):
                continue
              forward = locations[function.blocks[target].parameters.first]
            condition(arm == 1, forward)
            code.branchTo(0x0d, target, depth)
            code.edge(start + 1 - arm, first, depth)
            return
        condition(false)
        code.op(0x04)
        code.op(Empty)
        code.edge(int(terminal.edges.first), first, depth + 1)
        code.op(0x05)
        code.edge(int(terminal.edges.first) + 1, first, depth + 1)
        code.op(0x0b)
      of ir.UnreachableTerminator:
        code.op(0x00)
        return
      of ir.ReturnTerminator:
        for argument in terminal.arguments.indices:
          code.read(function.operands[argument])
        # A final void return falls through the remaining empty scopes.
        # The dispatcher must still exit its loop explicitly.
        if not plan.direct or first != function.blocks.high or returnTypes.len > 0:
          code.op(0x0f)
        return
      else:
        error("Unsupported complete WASM IR terminator")
      if not plan.direct:
        code.indexed(0x0c, depth)
    proc dispatch(code: var string, first, stop, depth: int) =
      ## Retain the balanced dispatcher for non-nested control flow.
      if stop - first == 1:
        code.emitBlock(first, depth)
        return
      let middle = (first + stop) div 2
      code.indexed(0x20, dispatchLocal)
      code.constant(middle, false)
      code.op(0x49)
      code.op(0x04)
      code.op(Empty)
      code.dispatch(first, middle, depth + 1)
      code.op(0x05)
      code.dispatch(middle, stop, depth + 1)
      code.op(0x0b)
    var code = ""
    # Check storage before subtracting the explicit linear-memory stack frame.
    code.indexed(0x20, 0)
    if runtime.sharedMemory:
      code.indexed(0x23, runtime.stackLimitGlobal)
      code.constant(frameBytes)
      code.op(0x7c) # i64.add
    else:
      code.constant(runtime.stack + frameBytes)
    code.op(0x54)
    code.op(0x04)
    code.op(Empty)
    code.indexed(0x10, runtime.symbol("nifty_stack_failure", 0))
    code.op(0x00)
    code.op(0x0b)
    if needsBase:
      code.indexed(0x20, 0)
      code.constant(frameBytes)
      code.op(0x7d)
      code.indexed(0x21, frame)
    if plan.direct:
      var depth = 0
      for i, closes in plan.closes:
        for j in 0 ..< closes:
          code.op(0x0b)
        depth -= closes
        if i == function.blocks.len:
          break
        for j in countdown(plan.opens[i].high, 0):
          let scope = plan.opens[i][j]
          code.op(if scope.isLoop: 0x03 else: 0x02)
          code.op(Empty)
          inc depth
          labelDepth[scope.target] = depth
        code.emitBlock(i, depth)
      doAssert depth == 0
    else:
      code.op(0x03)
      code.op(Empty)
      code.dispatch(0, function.blocks.len, 0)
      code.op(0x0b)
    if returnTypes.len > 0:
      code.op(0x00)
    let compiled = body(code, locals)
    result.codeBytes += compiled.len
    if result.codeBytes > maxBytes:
      error("WASM code size exceeds limits")
    result.bodies.add(compiled)
  if needsCounters:
    let compiled = counterBody()
    result.codeBytes += compiled.len
    if result.codeBytes > maxBytes:
      error("WASM code size exceeds limits")
    # This signature already exists for the private runtime entry. Appending
    # the helper cannot shift any of the indirect type indices above.
    result.types.add(WasmType(parameters: @[I64, I64], bytes: signature([I64, I64])))
    result.bodies.add(compiled)
