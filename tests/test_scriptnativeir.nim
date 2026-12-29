## Native script IR carries only memory/depth guards and callback unwinding.
import std/tables
import nifty/scriptnativeir
import nifty/backend/[engine, memories, irchecks]

var function = IrFunction(name: "guarded", failureMode: NoFailCall,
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
for guarded in [false, true, false, true]:
  for frameBytes in [64'i64, 128]:
    let guards = ScriptGuards(guarded: guarded, frameCharges: @[frameBytes])
    let cached = guardScriptModule(input, guards, addr cache)
    let fresh = guardScriptModule(input, guards)
    verifyIr(cached)
    doAssert cached.dumpModule() == fresh.dumpModule()
    doAssert input.dumpModule() == original
    if not guarded:
      for blk in cached.functions[0].blocks:
        doAssert blk.terminator.kind != BranchTerminator
    for target in NativeTarget:
      for image in [emitNative(cached, target, addr codeCaches[target]),
          emitNative(fresh, target)]:
        when NativeSupported:
          const local = when Arm64Supported: Arm64Target else: Amd64Target
          if target == local:
            var code = initCodeBuffer(image.bytes)
            type Entry = proc(context, arguments, output, arena: pointer)
              {.cdecl, raises: [].}
            let entry = cast[Entry](cast[uint](code.entry()) + uint(image.offsets[0]))
            for maxDepth in [0'i64, 1]:
              for available in [0'i64, frameBytes - 1, frameBytes]:
                var output = 0'i64
                var memory = 17'i64
                var peak = memory
                var context = ScriptNativeContext(maxDepth: maxDepth,
                  memory: addr memory, peakMemory: addr peak,
                  maxMemory: memory + available)
                entry(addr context, nil, addr output, nil)
                let failure = if not guarded: 0'i64
                  elif maxDepth == 0: 3'i64
                  elif available < frameBytes: 4'i64
                  else: 0'i64
                doAssert context.failure == failure
                doAssert output == (if failure == 0: 42'i64 else: 0'i64)
                doAssert context.depth == 0
                doAssert memory == 17
                doAssert peak == (if guarded and failure == 0: 17 + frameBytes else: 17)
            code.release()
doAssert cache.len == 3
block:
  var sameBody = input
  sameBody.functions.add(function)
  sameBody.functions.add(function)
  sameBody.functions[1].name = "first"
  sameBody.functions[2].name = "second"
  let guards = ScriptGuards(frameCharges: @[64'i64, 64, 64])
  var shared: Table[uint64, IrFunction]
  let cached = guardScriptModule(sameBody, guards, addr shared)
  doAssert cached.dumpModule() == guardScriptModule(sameBody, guards).dumpModule()
echo "Native script guards preserve effects, memory/depth boundaries and cache identities"
