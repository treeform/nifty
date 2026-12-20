## Constant and variable shifts agree at every integer width and count boundary.
import nifty/backend/[engine, memories, irchecks]

proc emit(f: var IrFunction, op: IrOpcode, args: openArray[ValueId],
    kind = UInt64Type, bits = 0'u64, offset = 0'i64, count = 1): ValueId =
  result = ValueId(f.values.len)
  let operands = Span(first: int32(f.operands.len), count: int32(args.len))
  f.operands.add(args)
  for i in 0 ..< count: f.values.add(IrValue(valueType: kind))
  f.instructions.add(IrInstruction(op: op, bits: bits, offset: offset,
    alignment: 1, arguments: operands,
    results: Span(first: int32(result), count: int32(count))))
  inc f.blocks[0].instructions.count

proc mask(width: int): uint64 =
  if width == 64: uint64.high else: (1'u64 shl width) - 1

proc canonical(bits: uint64, width: int, signed: bool): uint64 =
  result = bits and mask(width)
  if signed and (result and (1'u64 shl (width - 1))) != 0:
    result = result or not mask(width)

type Fixture = tuple[kind: IrType, width, amount: int, signed: bool]
var module = IrModule(pointerBytes: 8)
var fixtures: seq[Fixture]
for kind in [BoolType, CharType, Int8Type, UInt8Type, Int16Type, UInt16Type,
    Int32Type, UInt32Type, Int64Type, UInt64Type]:
  let width = if kind == BoolType: 1 else: int(byteCount(kind, 8)) * 8
  let signed = kind in {Int8Type, Int16Type, Int32Type, Int64Type}
  for amount in 0 .. 127:
    var f = IrFunction(name: "shifts" & $fixtures.len,
      failureMode: NoFailCall, signature: IrSignature(parameters:
        @[AddressType, AddressType, AddressType, AddressType]))
    for i in 0 ..< 4: f.values.add(IrValue(valueType: AddressType))
    f.blocks.add(IrBlock(parameters: Span(first: 0, count: 4),
      terminator: IrTerminator(kind: ReturnTerminator)))
    let input = f.emit(LoadOp, [ValueId(1)], kind)
    let constant = f.emit(ConstantOp, [], kind, uint64(amount))
    let variable = f.emit(LoadOp, [ValueId(1)], kind, offset = 8)
    var outputs: seq[ValueId]
    for count in [constant, variable]:
      for op in [ShiftLeftOp, ShiftRightOp, ArithmeticRightOp]:
        outputs.add(f.emit(op, [input, count], kind))
    # Keep inputs and all results live to exercise destination overlap and spills.
    outputs.add(input)
    outputs.add(constant)
    for i, value in outputs:
      var widened = value
      if width < 64:
        widened = f.emit(ConvertOp, [value],
          if signed: Int64Type else: UInt64Type)
        f.instructions[^1].conversion =
          if signed: SignExtendConversion else: ZeroExtendConversion
      discard f.emit(StoreOp, [ValueId(2), widened], offset = int64(i * 8), count = 0)
    fixtures.add((kind, width, amount, signed))
    module.functions.add(f)

let image = emitNative(module, Amd64Target)
when defined(amd64):
  type Entry = proc(context, arguments, returned, reserved: pointer) {.cdecl.}
  var memory = initCodeBuffer(image.bytes)
  var checks = 0
  for index, fixture in fixtures:
    let entry = cast[Entry](cast[uint](memory.entry()) + uint(image.offsets[index]))
    let width = fixture.width
    for bits in [0'u64, 1, mask(width), mask(width) shr 1,
        1'u64 shl (width - 1), 0xabcdef0123456789'u64]:
      var input = [bits, uint64(fixture.amount)]
      var output: array[8, uint64]
      entry(nil, addr input, addr output, nil)
      let value = canonical(bits, width, fixture.signed)
      let shift = int(canonical(uint64(fixture.amount), width, fixture.signed) and 63)
      let expected = [
        canonical(value shl shift, width, fixture.signed),
        canonical((bits and mask(width)) shr shift, width, fixture.signed),
        canonical(cast[uint64](cast[int64](value) shr shift), width, fixture.signed)]
      for i in 0 ..< 6:
        doAssert output[i] == expected[i mod 3],
          $fixture & " input=" & $bits & " result=" & $i &
          " actual=" & $output[i] & " expected=" & $expected[i mod 3]
      doAssert output[6] == value
      doAssert output[7] == canonical(uint64(fixture.amount), width, fixture.signed)
      inc checks
  memory.release()
  echo "AMD64 constant/variable shift checks: ", checks
else:
  echo "AMD64 shift fixtures cross-emitted; execution requires AMD64"
