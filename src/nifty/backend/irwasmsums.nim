## Select guarded, position-weighted byte sums in verified IR.
import irs

type WasmWeightedSum* = object
  base*, index*, sum*: int32
  vectorBytes*, maxByte*: int64

proc selectWeightedSum*(fn: IrFunction, entry: int,
    literals: seq[int64]): WasmWeightedSum {.raises: [].} =
  ## Recognize a loop adding (index + 1) * byte when the byte and the
  ## updated sum pass upper bounds. Only vectorize a proven-safe prefix.
  template edge(data, arm: untyped): IrEdge =
    fn.edges[data.terminator.edges.first + arm]
  template arg(item, n: untyped): int32 =
    int32(fn.operands[item.arguments.first + n])
  template instr(data, n: untyped): IrInstruction =
    fn.instructions[data.instructions.first + n]
  template output(item: untyped): int32 =
    item.results.first

  proc matches(data: IrBlock, parameters: int, term: IrTerminatorKind,
      ops: openArray[IrOpcode]): bool =
    if data.parameters.count != parameters or data.terminator.kind != term or
        data.instructions.count != ops.len:
      return false
    for i, op in ops:
      let item = instr(data, i)
      if item.op != op or item.volatile:
        return false
    if term == BranchTerminator and
        arg(data.terminator, 0) != output(instr(data, ops.high)):
      return false
    true

  let pre = fn.blocks[entry]
  if pre.terminator.kind != JumpTerminator:
    return
  let
    initial = edge(pre, 0)
    h = int32(initial.target)
    header = fn.blocks[h]
  if not header.matches(2, BranchTerminator, [CompareOp]):
    return
  let
    check = instr(header, 0)
    index = arg(check, 0)
    slot = index - header.parameters.first
    count = literals[arg(check, 1)]
  if slot notin 0 .. 1 or check.comparison != LessComparison or
      fn.values[index].valueType != Int64Type or count notin 8 .. 32767 or
      literals[arg(initial, slot)] != 0:
    return
  let
    sum = header.parameters.first + 1 - slot
    seed = literals[arg(initial, 1 - slot)]
    test = fn.blocks[int32(edge(header, 0).target)]
  if fn.values[sum].valueType != Int64Type or seed < 0 or
      not test.matches(0, BranchTerminator,
        [OffsetAddressOp, LoadOp, ConvertOp, CompareOp]):
    return
  let
    address = instr(test, 0)
    load = instr(test, 1)
    extend = instr(test, 2)
    filter = instr(test, 3)
    maxByte = literals[arg(filter, 1)]
  if arg(address, 1) != index or address.offset != 0 or
      arg(load, 0) != output(address) or load.offset != 0 or
      fn.values[output(load)].valueType != UInt8Type or
      extend.conversion != ZeroExtendConversion or arg(extend, 0) != output(load) or
      fn.values[output(extend)].valueType != Int64Type or
      filter.comparison != LessEqualComparison or arg(filter, 0) != output(extend) or
      maxByte notin 0 .. 255:
    return

  let
    update = fn.blocks[int32(edge(test, 0).target)]
    skip = edge(test, 1)
    advance = fn.blocks[int32(skip.target)]
  if not update.matches(0, BranchTerminator,
      [ConvertOp, AddOp, MultiplyOp, AddOp, CompareOp]) or
      not advance.matches(1, JumpTerminator, [AddOp]):
    return
  let
    value = instr(update, 0)
    weight = instr(update, 1)
    product = instr(update, 2)
    add = instr(update, 3)
    guard = instr(update, 4)
    limit = literals[arg(guard, 1)]
    step = instr(advance, 0)
    back = edge(advance, 0)
  if value.conversion != ZeroExtendConversion or arg(value, 0) != output(load) or
      arg(weight, 0) != index or literals[arg(weight, 1)] != 1 or
      arg(product, 0) != output(value) or arg(product, 1) != output(weight) or
      arg(add, 0) != sum or arg(add, 1) != output(product) or
      guard.comparison != LessEqualComparison or arg(guard, 0) != output(add) or
      arg(skip, 0) != sum or int32(edge(update, 0).target) != int32(skip.target) or
      int32(edge(update, 1).target) != int32(skip.target) or
      arg(edge(update, 0), 0) != output(add) or
      arg(edge(update, 1), 0) != sum or arg(step, 0) != index or
      literals[arg(step, 1)] != 1 or int32(back.target) != h or
      arg(back, slot) != output(step) or arg(back, 1 - slot) != advance.parameters.first:
    return

  # Weights fit signed i16. Contributions are nonnegative, so bounding the
  # entire sum also proves every prefix passes the guard and each u32 lane
  # fits. Subtract the seed only after proving the subtraction cannot wrap.
  let maximum = maxByte * (count * (count + 1) div 2)
  if limit < seed or maximum > limit - seed or maximum > int64(uint32.high):
    return
  result = WasmWeightedSum(base: arg(address, 0), index: index, sum: sum,
    vectorBytes: count - count mod 8, maxByte: maxByte)
