## Checks arithmetic immediate selection against exact declared-width results.
import nifty/backend/[engine, arms, armplans, common, context, irchecks,
  irmachines, memories]

var encoding: Assembler
encoding.addImmediate(Word64, X3, X4, 4096)
encoding.subtractImmediate(Word32, X3, X4, 4095)
encoding.compareImmediate(Word64, X4, 0xfff000)
encoding.compareNegativeImmediate(Word64, X4, 1)
doAssert encoding.code == @[0x91400483'u32, 0x513ffc83'u32,
  0xf17ffc9f'u32, 0xb100049f'u32]
for invalid in [-1, 4097, 0x1000000]:
  var rejected = false
  try:
    encoding.addImmediate(Word64, X3, X4, invalid)
  except BackendError:
    rejected = true
  doAssert rejected

proc operands(function: var IrFunction, values: openArray[ValueId]): Span =
  ## Appends an active use list.
  result = Span(first: int32(function.operands.len), count: int32(values.len))
  function.operands.add(values)

proc instruction(function: var IrFunction, op: IrOpcode,
    values: openArray[ValueId], kind: IrType, bits = 0'u64,
    offset = 0'i64, comparison = EqualComparison): ValueId =
  ## Adds one typed instruction, keeping stored outputs in separate words.
  result = ValueId(function.values.len)
  let count = if op == StoreOp: 0'i32 else: 1'i32
  if count > 0:
    function.values.add(IrValue(valueType: kind))
  function.instructions.add(IrInstruction(op: op, bits: bits,
    arguments: function.operands(values), comparison: comparison,
    results: Span(first: int32(result), count: count),
    offset: offset, alignment: 1))
  inc function.blocks[^1].instructions.count

proc canonical(bits: uint64, kind: IrType): uint64 =
  ## Normalizes integers independently of the instruction selector.
  let width = if kind == BoolType: 1 else: int(byteCount(kind, 8)) * 8
  if width == 64:
    return bits
  let mask = (1'u64 shl width) - 1
  result = bits and mask
  if kind in {Int8Type, Int16Type, Int32Type} and
      (result and (1'u64 shl (width - 1))) != 0:
    result = result or not mask

proc fits(bits: uint64): bool =
  ## Recognizes both architectural unsigned immediate encodings.
  let magnitude = if cast[int64](bits) < 0: 0'u64 - bits else: bits
  magnitude <= 4095 or
    (magnitude mod 4096 == 0 and magnitude div 4096 <= 4095)

type Fixture = tuple[kind: IrType, literal: uint64]
var
  module = IrModule(pointerBytes: 8)
  fixtures: seq[Fixture]
for kind in [BoolType, CharType, Int8Type, UInt8Type, Int16Type, UInt16Type,
    Int32Type, UInt32Type, Int64Type, UInt64Type]:
  for literal in [0'u64, 1'u64, 127'u64, 128'u64, 255'u64, 4095'u64,
      4096'u64, 4097'u64, 0xfff000'u64, 0x1000000'u64,
      uint64.high, uint64.high - 4094, uint64.high - 4095,
      0x80000000'u64, 0x8000000000000000'u64]:
    var function = IrFunction(name: "immediate" & $fixtures.len,
      failureMode: NoFailCall, signature: IrSignature(parameters:
        @[AddressType, AddressType, AddressType, AddressType]))
    for i in 0 ..< 4:
      function.values.add(IrValue(valueType: AddressType))
    function.blocks.add(IrBlock(parameters: Span(first: 0, count: 4),
      terminator: IrTerminator(kind: ReturnTerminator)))
    let
      input = function.instruction(LoadOp, [ValueId(1)], kind)
      constant = function.instruction(ConstantOp, [], kind, bits = literal)
    var outputs: seq[ValueId]
    if kind notin {BoolType, CharType}:
      outputs.add(function.instruction(AddOp, [input, constant], kind))
      outputs.add(function.instruction(AddOp, [constant, input], kind))
      outputs.add(function.instruction(SubtractOp, [input, constant], kind))
    for comparison in IrComparison:
      outputs.add(function.instruction(CompareOp, [input, constant], BoolType,
        comparison = comparison))
    for index, output in outputs:
      discard function.instruction(StoreOp, [ValueId(2), output], kind,
        offset = int64(index * 8))
    let widened = function.instruction(ConvertOp, [input], UInt64Type)
    function.instructions[^1].conversion =
      if kind in {Int8Type, Int16Type, Int32Type, Int64Type}:
        SignExtendConversion else: ZeroExtendConversion
    discard function.instruction(StoreOp, [ValueId(2), widened], UInt64Type,
      offset = 9 * 8)
    let plan = integerImmediates(function)
    when not defined(nimkeyNoArmIntegerImmediates):
      doAssert plan.omitted[int32(constant)] == fits(canonical(literal, kind))
    else:
      doAssert not plan.omitted[int32(constant)]
    fixtures.add((kind, literal))
    module.functions.add(function)

let inputs = [0'u64, 1'u64, 127'u64, 128'u64, 255'u64, 256'u64,
  32767'u64, 32768'u64, 65535'u64, 4095'u64, 4096'u64, 0xfff000'u64,
  0x7fffffff'u64, 0x80000000'u64, 0xffffffff'u64,
  0x7fffffffffffffff'u64, 0x8000000000000000'u64, uint64.high]
for words in [false, true]:
  let image = emitArm64Ir(module, MaxNativeBytes, unsignedWords = words)
  when defined(arm64):
    var bytes: seq[byte]
    for word in image.words:
      for shift in [0, 8, 16, 24]:
        bytes.add(byte((word shr shift) and 255))
    var buffer = initCodeBuffer(bytes)
    var ctx: RuntimeContext
    type Entry = proc(ctx, input, output, reserved: pointer)
      {.cdecl, raises: [].}
    for index, fixture in fixtures:
      let
        call = cast[Entry](cast[uint](buffer.entry()) + uint(image.offsets[index]))
        right = canonical(fixture.literal, fixture.kind)
        width = byteCount(fixture.kind, 8) * 8
        mask = if width == 64: uint64.high else: (1'u64 shl width) - 1
      for bits in inputs:
        var
          input = bits
          output: array[10, uint64]
          expected: seq[uint64]
        let left = canonical(bits, fixture.kind)
        if fixture.kind notin {BoolType, CharType}:
          expected.add((left + right) and mask)
          expected.add((left + right) and mask)
          expected.add((left - right) and mask)
        let
          signed = fixture.kind in {Int8Type, Int16Type, Int32Type, Int64Type}
          less = if signed: cast[int64](left) < cast[int64](right)
            else: left < right
          equal = left == right
        expected.add([uint64(equal), uint64(not equal), uint64(less),
          uint64(less or equal), uint64(not less and not equal),
          uint64(not less)])
        call(ctx.addr, input.addr, output.addr, nil)
        doAssert output[9] == left
        for position, value in expected:
          doAssert output[position] == value,
            $fixture & " input=" & $bits & " position=" & $position
    buffer.release()
echo "ARM arithmetic immediates preserve wrapping and comparison flags"
