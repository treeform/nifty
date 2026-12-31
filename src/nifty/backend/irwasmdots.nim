## Recognize pure signed 16-bit dot reductions in verified, byte-indexed IR.
import irs

type WasmDot* = object
  vectorBytes*: int64
  index*, sum*: int32
  sources*: array[2, tuple[base: int32, offset: int64]]

proc selectWasmDot*(fn: IrFunction, entry: int): WasmDot {.raises: [].} =
  ## Match an entry jump, a single loop test and a pure body. The scalar
  ## loop remains in place and resumes with updated block parameters.
  let pre = fn.blocks[entry]
  if pre.terminator.kind != JumpTerminator:
    return
  let
    initial = fn.edges[pre.terminator.edges.first]
    header = fn.blocks[int32(initial.target)]
  if header.parameters.count != 2 or header.instructions.count != 1 or
      header.terminator.kind != BranchTerminator:
    return
  let
    test = fn.instructions[header.instructions.first]
    yes = fn.edges[header.terminator.edges.first]
    body = fn.blocks[int32(yes.target)]
  if test.op != CompareOp or test.comparison != LessComparison or test.volatile or
      int32(fn.operands[header.terminator.arguments.first]) != test.results.first or
      body.parameters.count != 0 or body.instructions.count notin 8 .. 9 or
      body.terminator.kind != JumpTerminator:
    return
  let back = fn.edges[body.terminator.edges.first]
  if int32(back.target) != int32(initial.target):
    return

  proc arg(item: IrInstruction, n: int): int32 =
    int32(fn.operands[int(item.arguments.first) + n])
  proc literal(value: int32): int64 =
    ## Only accept constants available before entering the loop.
    for i in pre.instructions.indices:
      let instr = fn.instructions[i]
      if instr.op == ConstantOp and instr.results.first == value:
        return cast[int64](instr.bits)
    return -1

  let
    index = test.arg(0)
    slot = index - header.parameters.first
  if slot notin 0 .. 1 or fn.values[index].valueType != Int64Type:
    return
  let
    sum = header.parameters.first + 1 - slot
    limit = literal(test.arg(1))
  if fn.values[sum].valueType != Int64Type or
      literal(int32(fn.operands[initial.arguments.first + slot])) != 0 or
      limit < 16 or limit > int32.high or limit mod 2 != 0:
    return

  # Trace both recurrences back to their inputs. Account for every body
  # instruction so an extra memory access, trap or side effect cannot vanish.
  var matched: set[0 .. 8]
  proc definition(value: int32): IrInstruction =
    for i in body.instructions.indices:
      let item = fn.instructions[i]
      if item.results.count == 1 and item.results.first == value and
          not item.volatile:
        matched.incl(i - int(body.instructions.first))
        return item
  let
    advance = definition(int32(fn.operands[back.arguments.first + slot]))
    add = definition(int32(fn.operands[back.arguments.first + 1 - slot]))
  if advance.op != AddOp or advance.arg(0) != index or
      literal(advance.arg(1)) != 2 or add.op != AddOp or add.arg(0) != sum:
    return
  let product = definition(add.arg(1))
  if product.op != MultiplyOp:
    return
  for side in 0 .. 1:
    let extend = definition(product.arg(side))
    if extend.op != ConvertOp or extend.conversion != SignExtendConversion or
        fn.values[extend.arg(0)].valueType != Int16Type:
      return
    let load = definition(extend.arg(0))
    if load.op != LoadOp:
      return
    let address = definition(load.arg(0))
    if address.op != OffsetAddressOp or address.arg(1) != index or
        address.offset != 0:
      return
    for i in body.instructions.indices:
      if fn.instructions[i].results.first == address.arg(0):
        return # Both base addresses must be loop invariant.
    result.sources[side] = (address.arg(0), load.offset)
  if matched.card != body.instructions.count:
    return
  result.index = index
  result.sum = sum
  result.vectorBytes = limit - limit mod 16
