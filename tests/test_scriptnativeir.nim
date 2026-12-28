## Checks fixed work limits, dynamic contexts, and metering-cache separation.
import std/tables
import nifty/scriptnativeir
import nifty/backend/[engine, memories, irchecks]

var function = IrFunction(name: "metered", failureMode: NoFailCall,
  signature: IrSignature(parameters:
    @[AddressType, AddressType, AddressType, AddressType]))
for i in 0 ..< 4:
  function.values.add(IrValue(valueType: AddressType))
function.values.add(IrValue(valueType: Int64Type))
function.operands = @[ValueId(2), ValueId(4)]
function.instructions = @[
  IrInstruction(op: ConstantOp, bits: 42, location: NoLocation,
    results: Span(first: 4, count: 1)),
  IrInstruction(op: StoreOp, alignment: 8, location: NoLocation,
    arguments: Span(first: 0, count: 2))]
function.blocks = @[IrBlock(parameters: Span(count: 4),
  instructions: Span(count: 2),
  terminator: IrTerminator(kind: ReturnTerminator, location: NoLocation))]
let input = IrModule(pointerBytes: 8, functions: @[function])
verifyIr(input)
let original = input.dumpModule()
var cache: Table[uint64, IrFunction]
var codeCaches: array[NativeTarget, NativeCodeCache]
for limit in [0'i64, 1, 2, 3, int64.high, 2, 0]:
  let metering = ScriptMetering(frameCharges: @[0'i64], maxWork: limit)
  let metered = meterScriptModule(input, metering, addr cache)
  let fresh = meterScriptModule(input, metering)
  verifyIr(metered)
  doAssert metered.dumpModule() == fresh.dumpModule()
  doAssert input.dumpModule() == original
  for target in NativeTarget:
    for image in [emitNative(metered, target, addr codeCaches[target]),
        emitNative(fresh, target)]:
      when NativeSupported:
        const local = when Arm64Supported: Arm64Target else: Amd64Target
        if target == local:
          var code = initCodeBuffer(image.bytes)
          type Entry = proc(context, arguments, output, arena: pointer)
            {.cdecl, raises: [].}
          let entry = cast[Entry](cast[uint](code.entry()) + uint(image.offsets[0]))
          let limits = if limit == 0: @[1'i64, 2, 3, int64.high] else: @[limit]
          for maximum in limits:
            for spent in [0'i64, maximum - 1]:
              var work = spent
              var output = 0'i64
              var context = ScriptNativeContext(work: addr work, maxWork: maximum)
              entry(addr context, nil, addr output, nil)
              let available = maximum - spent
              # Two units precede the store, followed by one for the return.
              doAssert output == (if available >= 2: 42'i64 else: 0'i64)
              doAssert work == (if available >= 3: spent + 3 else: maximum)
              doAssert context.failure == (if available >= 3: 0 else: 1)
          code.release()
doAssert cache.len == 5

echo "Fixed and dynamic native work limits preserve effects and cache identities"
