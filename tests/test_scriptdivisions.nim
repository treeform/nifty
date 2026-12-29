## Sandbox division reduction preserves signed rounding and narrow results.
import nifty/scriptnativeir
import nifty/backend/[engine, memories, irchecks]

const Signed = {Int8Type, Int16Type, Int32Type, Int64Type}

proc width(kind: IrType): int = int(byteCount(kind, 8)) * 8

proc mask(kind: IrType): uint64 =
  if width(kind) == 64: uint64.high else: (1'u64 shl width(kind)) - 1

proc canonical(bits: uint64, kind: IrType): uint64 =
  result = bits and mask(kind)
  if kind in Signed and (result and (1'u64 shl (width(kind) - 1))) != 0:
    result = result or not mask(kind)

proc emit(fn: var IrFunction, op: IrOpcode, inputs: openArray[ValueId],
    kind: IrType, bits = 0'u64, offset = 0'i64): ValueId =
  result = ValueId(fn.values.len)
  let count = if op == StoreOp: 0'i32 else: 1'i32
  if count > 0: fn.values.add(IrValue(valueType: kind))
  let arguments = Span(first: int32(fn.operands.len), count: int32(inputs.len))
  fn.operands.add(inputs)
  fn.instructions.add(IrInstruction(op: op, bits: bits, offset: offset,
    alignment: 1, arguments: arguments, location: NoLocation,
    results: Span(first: int32(result), count: count)))
  inc fn.blocks[0].instructions.count

type Fixture = tuple[kind: IrType, divisor: uint64]
var fixtures: seq[Fixture]
var source = IrModule(pointerBytes: 8)
for kind in [Int8Type, UInt8Type, Int16Type, UInt16Type,
    Int32Type, UInt32Type, Int64Type, UInt64Type]:
  var divisors: seq[uint64]
  for shift in 0 ..< width(kind):
    let bits = 1'u64 shl shift
    divisors.add(bits)
    let negative = (0'u64 - bits) and mask(kind)
    if kind in Signed and negative != bits: divisors.add(negative)
  for divisor in divisors:
    var fn = IrFunction(name: $kind & "_" & $divisor, failureMode: NoFailCall,
      signature: IrSignature(parameters:
        @[AddressType, AddressType, AddressType, AddressType]))
    for i in 0 ..< 4: fn.values.add(IrValue(valueType: AddressType))
    fn.blocks.add(IrBlock(parameters: Span(count: 4),
      terminator: IrTerminator(kind: ReturnTerminator, location: NoLocation)))
    let input = fn.emit(LoadOp, [ValueId(1)], kind)
    let constant = fn.emit(ConstantOp, [], kind, divisor)
    let quotient = fn.emit(DivideOp, [input, constant], kind)
    let remainder = fn.emit(RemainderOp, [input, constant], kind)
    discard fn.emit(StoreOp, [ValueId(2), quotient], kind)
    discard fn.emit(StoreOp, [ValueId(2), remainder], kind, offset = 8)
    source.functions.add(fn)
    fixtures.add((kind, divisor))
verifyIr(source)

block:
  var zero = source.functions[0]
  for item in zero.instructions.mitems:
    if item.op == ConstantOp: item.bits = 0
  var module = guardScriptModule(IrModule(pointerBytes: 8, functions: @[zero]),
    ScriptGuards(frameCharges: @[0'i64]))
  discard module.optimizeScriptNative()
  var retained = 0
  for blk in module.functions[0].blocks:
    for index in blk.instructions.indices:
      if module.functions[0].instructions[index].op in {DivideOp, RemainderOp}:
        inc retained
  doAssert retained == 2 # Zero divisors must retain their trapping operations.

var checks = 0
for guarded in [false, true]:
  for optimized in [false, true]:
    var module = guardScriptModule(source, ScriptGuards(guarded: guarded,
      frameCharges: newSeq[int64](source.functions.len)))
    if optimized: discard module.optimizeScriptNative()
    verifyIr(module)
    when not defined(niftyNoScriptDivisionReduction) and
        not defined(niftyNoScriptLocalOptimization):
      if optimized:
        for fn in module.functions:
          for blk in fn.blocks:
            for index in blk.instructions.indices:
              doAssert fn.instructions[index].op notin {DivideOp, RemainderOp}
    for target in NativeTarget:
      let image = emitNative(module, target)
      when NativeSupported:
        const local = when Arm64Supported: Arm64Target else: Amd64Target
        if target == local:
          var code = initCodeBuffer(image.bytes)
          type Entry = proc(context, arguments, output, arena: pointer)
            {.cdecl, raises: [].}
          for index, fixture in fixtures:
            let kind = fixture.kind
            let bound = mask(kind)
            let sign = 1'u64 shl (width(kind) - 1)
            var inputs: seq[uint64]
            if width(kind) == 8:
              for bits in 0'u64 .. 255: inputs.add(bits)
            else:
              inputs = @[0'u64, 1, 2, bound, bound - 1, sign, sign - 1, sign + 1]
              for divisor in [fixture.divisor, 0'u64 - fixture.divisor]:
                inputs.add([divisor - 1, divisor, divisor + 1])
              var random = 0x4b5d73e491a6c20f'u64
              for sample in 0 ..< 32:
                random = random xor (random shl 13)
                random = random xor (random shr 7)
                random = random xor (random shl 17)
                inputs.add(random)
            let entry = cast[Entry](cast[uint](code.entry()) + uint(image.offsets[index]))
            for bits in inputs:
              var input = bits
              var output: array[2, uint64]
              var memory = 17'i64
              var peak = memory
              var context = ScriptNativeContext(maxDepth: 1, memory: addr memory,
                peakMemory: addr peak, maxMemory: 1024)
              entry(addr context, addr input, addr output, nil)
              var expected: array[2, uint64]
              if kind in Signed:
                let a = cast[int64](canonical(bits, kind))
                let b = cast[int64](canonical(fixture.divisor, kind))
                if a == int64.low and b == -1:
                  expected = [cast[uint64](int64.low), 0'u64]
                else:
                  expected = [cast[uint64](a div b) and bound,
                    cast[uint64](a mod b) and bound]
              else:
                expected = [(bits and bound) div fixture.divisor,
                  (bits and bound) mod fixture.divisor]
              doAssert output == expected, $fixture & " input=" & $bits &
                " expected=" & $expected & " actual=" & $output
              doAssert input == bits and context.failure == 0
              doAssert memory == 17 and peak == 17 and context.depth == 0
              inc checks
          code.release()
echo "Sandbox power-of-two division/remainder cases: ", checks
