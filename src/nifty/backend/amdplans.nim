## Plans AMD64 integer immediates before assigning registers and spill slots.
import irs

type AmdImmediatePlan* = object
  sides*: seq[int]
  bits*: seq[uint64]
  omitted*: seq[bool]

proc integerLiteral*(bits: uint64, kind: IrType): uint64 {.raises: [].} =
  ## Matches the canonical register representation, including narrow signs.
  let width = case kind
    of BoolType: 1
    of CharType, Int8Type, UInt8Type: 8
    of Int16Type, UInt16Type: 16
    of Int32Type, UInt32Type: 32
    else: 64
  result = bits
  if width < 64:
    let mask = (1'u64 shl width) - 1
    result = result and mask
    if kind in {Int8Type, Int16Type, Int32Type} and
        (result and (1'u64 shl (width - 1))) != 0:
      result = result or not mask

proc multiplicationScale*(bits: uint64): tuple[factor, shift: int] {.raises: [].} =
  ## Recognizes a power of two times 1, 3, 5, or 9, modulo 2^64.
  if bits == 0: return
  var factor = bits
  while (factor and 1) == 0:
    factor = factor shr 1
    inc result.shift
  if factor in [1'u64, 3, 5, 9]: result.factor = int(factor)

proc constantDivisionMagnitude*(bits: uint64, kind: IrType): uint64 {.raises: [].} =
  ## Selects nontrivial divisors for numerators bounded by signed-64 magnitude.
  ## Unsigned 64-bit division has a separate shared IR reduction.
  if kind notin {Int8Type, UInt8Type, Int16Type, UInt16Type,
      Int32Type, UInt32Type, Int64Type}: return
  let canonical = integerLiteral(bits, kind)
  result = if kind in {Int8Type, Int16Type, Int32Type, Int64Type} and
      cast[int64](canonical) < 0: 0'u64 - canonical else: canonical
  # Preserve zero, +/-1 and power-of-two handling, including MIN/-1 traps.
  if result <= 1 or (result and (result - 1)) == 0: result = 0

proc integerImmediates*(function: IrFunction): AmdImmediatePlan {.raises: [].} =
  ## Omits a literal only when every active use consumes an immediate.
  result.sides = newSeq[int](function.instructions.len)
  result.bits = newSeq[uint64](function.instructions.len)
  result.omitted = newSeq[bool](function.values.len)
  for side in result.sides.mitems: side = -1
  var
    known = newSeq[bool](function.values.len)
    literals = newSeq[uint64](function.values.len)
    uses = newSeq[int](function.values.len)
    selected = newSeq[int](function.values.len)
  template observe(span: Span) =
    ## Includes call arguments, returns, and values transferred between blocks.
    for index in span.indices:
      inc uses[int32(function.operands[index])]
  for data in function.blocks:
    for index in data.instructions.indices:
      let item = function.instructions[index]
      observe(item.arguments)
      if item.op == ConstantOp and item.results.count == 1 and
          not item.volatile and function.values[item.results.first].valueType in
            {BoolType, CharType, Int8Type, UInt8Type, Int16Type, UInt16Type,
             Int32Type, UInt32Type, Int64Type, UInt64Type}:
        known[item.results.first] = true
        literals[item.results.first] = integerLiteral(item.bits,
          function.values[item.results.first].valueType)
    observe(data.terminator.arguments)
    for index in data.terminator.edges.indices:
      observe(function.edges[index].arguments)
  for data in function.blocks:
    for index in data.instructions.indices:
      let item = function.instructions[index]
      if item.op notin {AddOp, SubtractOp, MultiplyOp, AndOp, OrOp, XorOp,
          CompareOp, ShiftLeftOp, ShiftRightOp, ArithmeticRightOp,
          DivideOp, RemainderOp}:
        continue
      when defined(nimkeyNoAmdConstantDivision):
        if item.op in {DivideOp, RemainderOp}: continue
      for side in countdown(1, 0):
        if side == 0 and item.op notin {AddOp, MultiplyOp, AndOp, OrOp, XorOp}:
          break
        let value = int32(function.operands[item.arguments.first + side])
        if not known[value]: continue
        let bits = literals[value]
        # Small odd factors use LEA plus a shift; powers of two need only the
        # shift. Other products use IMUL's sign-extended imm8/imm32 factor.
        let
          division = item.op in {DivideOp, RemainderOp}
          scaled = item.op == MultiplyOp and multiplicationScale(bits).factor != 0
        if division and constantDivisionMagnitude(bits,
            function.values[item.results.first].valueType) == 0:
          continue
        if not division and not scaled and item.op notin {ShiftLeftOp, ShiftRightOp, ArithmeticRightOp} and
            (cast[int64](bits) < int32.low or cast[int64](bits) > int32.high):
          # The 64-bit ALU sign-extends its imm8/imm32 encoding. For example,
          # uint32 0xffffffff cannot be substituted with the immediate -1.
          continue
        result.sides[index] = side
        result.bits[index] = bits
        inc selected[value]
        break
  for value in 0 ..< uses.len:
    result.omitted[value] = known[value] and uses[value] > 0 and
      uses[value] == selected[value]
