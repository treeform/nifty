## Match checked byte increments over the interior of an inclusive range.
import irs, irwasmblocks

type WasmByteSpan* = object
  index*, first*, last*, base*, offset*: int32
  addressOps*: Span
  increment*, ceiling*: int64

proc selectByteSpan*(fn: IrFunction, h: int,
    literals: seq[int64]): WasmByteSpan {.raises: [].} =
  ## Follow only the successful path for first < index < last. Endpoints
  ## and rejected updates always execute the original scalar control flow.
  template edge(data, arm: untyped): IrEdge =
    fn.edges[data.terminator.edges.first + arm]
  template target(data, arm: untyped): IrBlock =
    fn.blocks[int32(edge(data, arm).target)]
  template arg(item, n: untyped): int32 =
    int32(fn.operands[item.arguments.first + n])
  template instr(data, n: untyped): IrInstruction =
    fn.instructions[data.instructions.first + n]
  template output(item: untyped): int32 =
    item.results.first

  let header = fn.blocks[h]
  if not fn.matches(header, 1, BranchTerminator, [CompareOp]):
    return
  let
    index = header.parameters.first
    check = instr(header, 0)
    last = arg(check, 1)
    left = target(header, 0)
  if fn.values[index].valueType != Int64Type or
      check.comparison != LessEqualComparison or arg(check, 0) != index or
      last == index or not fn.matches(left, 0, BranchTerminator, [CompareOp]):
    return
  let
    firstCheck = instr(left, 0)
    first = arg(firstCheck, 1)
    right = target(left, 1)
  if firstCheck.comparison != EqualComparison or arg(firstCheck, 0) != index or
      first == index or not fn.matches(right, 1, BranchTerminator, [CompareOp]):
    return
  let
    increment = literals[arg(edge(left, 1), 0)]
    lastCheck = instr(right, 0)
    body = target(right, 1)
  if increment notin 1 .. 255 or lastCheck.comparison != EqualComparison or
      arg(lastCheck, 0) != index or arg(lastCheck, 1) != last or
      body.parameters.count != 1 or body.instructions.count notin 2 .. 8 or
      body.terminator.kind != BranchTerminator or
      arg(edge(right, 1), 0) != right.parameters.first:
    return

  # Replay only pure integer operations computing an invariant displacement
  # plus the current index. Along this path the only varying inputs are
  # the index, the two block parameters and the three comparison results.
  let
    delta = body.parameters.first
    n = body.instructions.count - 2
    offset = instr(body, n)
    positive = instr(body, n + 1)
  if offset.op != AddOp or offset.volatile or arg(offset, 1) != index or
      positive.op != CompareOp or positive.volatile or
      positive.comparison != GreaterComparison or arg(positive, 0) != delta or
      literals[arg(positive, 1)] != 0 or
      arg(body.terminator, 0) != output(positive):
    return
  template varying(value: int32): bool =
    value in [index, right.parameters.first, delta, output(check),
      output(firstCheck), output(lastCheck)]
  if varying(arg(offset, 0)):
    return
  for i in 0 ..< n:
    let item = instr(body, i)
    if item.volatile or item.op notin {AddOp, SubtractOp, MultiplyOp, AndOp,
        OrOp, XorOp, ShiftLeftOp, ShiftRightOp, ArithmeticRightOp, ConvertOp} or
        fn.values[output(item)].valueType notin {Int64Type, UInt64Type} or
        (item.op == ConvertOp and item.conversion != BitcastConversion):
      return
    for j in item.arguments.indices:
      let value = int32(fn.operands[j])
      if varying(value) or fn.values[value].valueType notin {Int64Type, UInt64Type}:
        return

  let read = target(body, 0)
  if not fn.matches(read, 0, BranchTerminator,
      [OffsetAddressOp, LoadOp, ConvertOp, CompareOp]):
    return
  let
    address = instr(read, 0)
    load = instr(read, 1)
    extend = instr(read, 2)
    below = instr(read, 3)
    ceiling = literals[arg(below, 1)]
    add = target(read, 0)
  if address.offset != 0 or arg(address, 1) != output(offset) or
      load.offset != 0 or arg(load, 0) != output(address) or
      fn.values[output(load)].valueType != UInt8Type or
      extend.conversion != ZeroExtendConversion or arg(extend, 0) != output(load) or
      fn.values[output(extend)].valueType != Int64Type or
      below.comparison != LessComparison or arg(below, 0) != output(extend) or
      ceiling < increment or ceiling > 255 or
      not fn.matches(add, 0, BranchTerminator, [ConvertOp, AddOp, CompareOp]):
    return
  let
    value = instr(add, 0)
    updated = instr(add, 1)
    fits = instr(add, 2)
    write = target(add, 0)
  if value.conversion != ZeroExtendConversion or arg(value, 0) != output(load) or
      arg(updated, 0) != output(value) or arg(updated, 1) != delta or
      fits.comparison != LessEqualComparison or arg(fits, 0) != output(updated) or
      literals[arg(fits, 1)] != ceiling or
      not fn.matches(write, 0, JumpTerminator, [OffsetAddressOp, ConvertOp, StoreOp]):
    return
  let
    dest = instr(write, 0)
    narrow = instr(write, 1)
    store = instr(write, 2)
    done = target(write, 0)
  if dest.offset != 0 or arg(dest, 0) != arg(address, 0) or
      arg(dest, 1) != output(offset) or narrow.conversion != TruncateConversion or
      arg(narrow, 0) != output(updated) or fn.values[output(narrow)].valueType != UInt8Type or
      store.offset != 0 or arg(store, 0) != output(dest) or arg(store, 1) != output(narrow) or
      not fn.matches(done, 0, BranchTerminator, [CompareOp]):
    return
  let
    stop = instr(done, 0)
    advance = target(done, 1)
  if stop.comparison != EqualComparison or arg(stop, 0) != index or arg(stop, 1) != last or
      int32(edge(done, 1).target) <= h or not fn.matches(advance, 0, JumpTerminator, [AddOp]):
    return
  let step = instr(advance, 0)
  if arg(step, 0) != index or literals[arg(step, 1)] != 1 or
      int32(edge(advance, 0).target) != h or arg(edge(advance, 0), 0) != output(step):
    return
  result = WasmByteSpan(index: index, first: first, last: last,
    base: arg(address, 0), offset: output(offset), increment: increment,
    ceiling: ceiling, addressOps: Span(first: body.instructions.first, count: n + 1))
