## Integer immediates preserve flags, narrowing, products, and live constants.
import nifty/backend/[engine, memories, irchecks, amdplans, amds]

var encoding: XAssembler
encoding.testZero(Rax)
encoding.testZero(R10)
doAssert encoding.code == @[0x48'u8, 0x85, 0xc0, 0x4d, 0x85, 0xd2]
encoding = XAssembler()
encoding.integerImmediate(0, R10, -128)
encoding.integerImmediate(7, Rax, 128)
doAssert encoding.code == @[0x49'u8, 0x83, 0xc2, 0x80,
  0x48, 0x81, 0xf8, 0x80, 0, 0, 0]
encoding = XAssembler()
encoding.multiplyImmediate(R10, R13, -128)
encoding.multiplyImmediate(Rax, R9, 128)
encoding.scaledAddress(R10, R13, R13, 2, 0)
doAssert encoding.code == @[0x4d'u8, 0x6b, 0xd5, 0x80,
  0x49, 0x69, 0xc1, 0x80, 0, 0, 0, 0x4f, 0x8d, 0x54, 0x6d, 0]
encoding = XAssembler()
encoding.loadSized(R10, R13, 0, 1, signed = true)
encoding.loadSized(Rax, Rsp, 128, 2, signed = true)
encoding.loadSized(R15, R12, -129, 4, signed = true)
doAssert encoding.code == @[0x4d'u8, 0x0f, 0xbe, 0x55, 0x00,
  0x48, 0x0f, 0xbf, 0x84, 0x24, 0x80, 0, 0, 0,
  0x4d, 0x63, 0xbc, 0x24, 0x7f, 0xff, 0xff, 0xff]

proc emit(f: var IrFunction, op: IrOpcode, args: openArray[ValueId],
    kind = UInt64Type, bits = 0'u64, offset = 0'i64,
    comparison = EqualComparison): ValueId =
  result = ValueId(f.values.len)
  let count = if op == StoreOp: 0'i32 else: 1'i32
  let operands = Span(first: int32(f.operands.len), count: int32(args.len))
  f.operands.add(args)
  if count > 0: f.values.add(IrValue(valueType: kind))
  f.instructions.add(IrInstruction(op: op, bits: bits, offset: offset,
    comparison: comparison, alignment: 1, arguments: operands,
    results: Span(first: int32(result), count: count)))
  inc f.blocks[^1].instructions.count

proc routine(): IrFunction =
  result = IrFunction(name: "immediates", failureMode: NoFailCall,
    signature: IrSignature(parameters:
      @[AddressType, AddressType, AddressType, AddressType]))
  for i in 0 ..< 4: result.values.add(IrValue(valueType: AddressType))
  result.blocks.add(IrBlock(parameters: Span(first: 0, count: 4),
    terminator: IrTerminator(kind: ReturnTerminator)))

proc width(kind: IrType): int =
  if kind == BoolType: 1 else: int(byteCount(kind, 8)) * 8

proc canonical(bits: uint64, kind: IrType): uint64 =
  let size = width(kind)
  if size == 64: return bits
  let mask = (1'u64 shl size) - 1
  result = bits and mask
  if kind in {Int8Type, Int16Type, Int32Type} and
      (result and (1'u64 shl (size - 1))) != 0:
    result = result or not mask

const Ops = [AddOp, SubtractOp, MultiplyOp, AndOp, OrOp, XorOp]
type Fixture = tuple[kind: IrType, bits: uint64]
var module = IrModule(pointerBytes: 8)
var fixtures: seq[Fixture]
var constants = @[0'u64, 1, 3, 5, 7, 10, 24, 56, 1000,
  127, 128, 255, 256, 32767, 32768, 65535,
  0x7fffffff'u64, 0x80000000'u64, 0xffffffff'u64, 0x100000000'u64,
  0x7fffffffffffffff'u64, 0x8000000000000000'u64,
  uint64.high - 128, uint64.high - 127, uint64.high,
  cast[uint64](int64(int32.low))]
for shift in 0 .. 63:
  for factor in [1'u64, 3, 5, 9]:
    let bits = factor shl shift
    if bits notin constants: constants.add(bits)
for kind in [BoolType, CharType, Int8Type, UInt8Type, Int16Type, UInt16Type,
    Int32Type, UInt32Type, Int64Type, UInt64Type]:
  for bits in constants:
    var f = routine()
    let input = f.emit(LoadOp, [ValueId(1)], kind)
    let constant = f.emit(ConstantOp, [], kind, bits)
    var outputs: seq[ValueId]
    for op in Ops:
      outputs.add(f.emit(op, [input, constant], kind))
      outputs.add(f.emit(op, [constant, input], kind))
    for comparison in IrComparison:
      outputs.add(f.emit(CompareOp, [input, constant], BoolType, comparison = comparison))
      outputs.add(f.emit(CompareOp, [constant, input], BoolType, comparison = comparison))
    # A second, immediate-only definition must lose its register/spill slot.
    let only = f.emit(ConstantOp, [], kind, bits)
    outputs.add(f.emit(AddOp, [input, only], kind))
    let shiftOnly = f.emit(ConstantOp, [], kind, bits)
    outputs.add(f.emit(ShiftRightOp, [input, shiftOnly], kind))
    outputs.add(constant)
    outputs.add(input)
    let productOnly = f.emit(ConstantOp, [], kind, bits)
    let productIndex = f.instructions.len
    outputs.add(f.emit(MultiplyOp, [input, productOnly], kind))
    outputs.add(f.emit(MultiplyOp, [productOnly, input], kind))
    for i, value in outputs:
      let sourceKind = f.values[int32(value)].valueType
      var widened = value
      if width(sourceKind) < 64:
        let signed = sourceKind in {Int8Type, Int16Type, Int32Type}
        widened = f.emit(ConvertOp, [value], if signed: Int64Type else: UInt64Type)
        f.instructions[^1].conversion =
          if signed: SignExtendConversion else: ZeroExtendConversion
      discard f.emit(StoreOp, [ValueId(2), widened], offset = int64(i * 8))
    let plan = integerImmediates(f)
    let literal = cast[int64](canonical(bits, kind))
    doAssert plan.omitted[int32(only)] == (literal >= int32.low and literal <= int32.high)
    doAssert plan.omitted[int32(shiftOnly)]
    doAssert not plan.omitted[int32(constant)]
    let factor = canonical(bits, kind)
    var odd = factor
    while odd != 0 and (odd and 1) == 0: odd = odd shr 1
    let immediateProduct = odd in [1'u64, 3, 5, 9] or
      literal in int32.low.int64 .. int32.high.int64
    doAssert plan.omitted[int32(productOnly)] == immediateProduct
    doAssert plan.sides[productIndex] == (if immediateProduct: 1 else: -1)
    doAssert plan.sides[productIndex + 1] == (if immediateProduct: 0 else: -1)
    fixtures.add((kind, bits))
    module.functions.add(f)

# Explicit edge, terminator, and host-call uses must keep their constants.
block:
  var f = routine()
  let input = f.emit(LoadOp, [ValueId(1)])
  let value = f.emit(ConstantOp, [], UInt64Type, 7)
  discard f.emit(AddOp, [input, value])
  doAssert integerImmediates(f).omitted[int32(value)]
  f.instructions[1].volatile = true
  doAssert not integerImmediates(f).omitted[int32(value)]
  f.instructions[1].volatile = false
  f.operands.add(value)
  # Unreferenced operand storage does not represent a live use.
  doAssert integerImmediates(f).omitted[int32(value)]
  let span = Span(first: int32(f.operands.high), count: 1)
  f.blocks[0].terminator.arguments = span
  doAssert not integerImmediates(f).omitted[int32(value)]
  f.blocks[0].terminator.arguments = Span()
  f.blocks[0].terminator.edges = Span(first: 0, count: 1)
  f.edges.add(IrEdge(target: BlockId(0), arguments: span))
  doAssert not integerImmediates(f).omitted[int32(value)]
  f.blocks[0].terminator.edges = Span()
  discard f.emit(HostCallOp, [value])
  doAssert not integerImmediates(f).omitted[int32(value)]

let image = emitNative(module, Amd64Target)
when defined(amd64):
  type Entry = proc(context, arguments, returned, reserved: pointer) {.cdecl.}
  var memory = initCodeBuffer(image.bytes)
  var checks = 0
  for index, fixture in fixtures:
    let entry = cast[Entry](cast[uint](memory.entry()) + uint(image.offsets[index]))
    for bits in [0'u64, 1, 127, 128, 255, 32768, 65535, 0x7fffffff'u64,
        0x80000000'u64, 0xffffffff'u64, 0x7fffffffffffffff'u64,
        0x8000000000000000'u64, uint64.high, 0xabcdef0123456789'u64]:
      var input = bits
      var output: array[30, uint64]
      entry(nil, addr input, addr output, nil)
      let a = canonical(bits, fixture.kind)
      let b = canonical(fixture.bits, fixture.kind)
      var expected: seq[uint64]
      for op in Ops:
        for pair in [(a, b), (b, a)]:
          let (x, y) = pair
          let result = case op
            of AddOp: x + y
            of SubtractOp: x - y
            of MultiplyOp: x * y
            of AndOp: x and y
            of OrOp: x or y
            else: x xor y
          expected.add(canonical(result, fixture.kind))
      let signed = fixture.kind in {Int8Type, Int16Type, Int32Type, Int64Type}
      for comparison in IrComparison:
        for pair in [(a, b), (b, a)]:
          let (x, y) = pair
          let less = if signed: cast[int64](x) < cast[int64](y) else: x < y
          let equal = x == y
          expected.add(uint64(case comparison
            of EqualComparison: equal
            of NotEqualComparison: not equal
            of LessComparison: less
            of LessEqualComparison: less or equal
            of GreaterComparison: not less and not equal
            of GreaterEqualComparison: not less))
      let mask = if width(fixture.kind) == 64: uint64.high
        else: (1'u64 shl width(fixture.kind)) - 1
      expected.add([canonical(a + b, fixture.kind),
        canonical((a and mask) shr int(b and 63), fixture.kind), b, a])
      expected.add([canonical(a * b, fixture.kind), canonical(b * a, fixture.kind)])
      for i, value in expected:
        doAssert output[i] == value,
          $fixture & " input=" & $bits & " output=" & $i &
          " expected=" & $value & " actual=" & $output[i]
        inc checks
  memory.release()
  echo "AMD64 immediate arithmetic/comparison checks: ", checks
else:
  echo "AMD64 immediate fixtures cross-emitted; execution requires AMD64"
