## Native script IR carries only memory/depth guards and callback unwinding.
import std/tables
import nifty/scriptnativeir
import nifty/backend/[engine, memories, irchecks]

var callbackDepth, callbackMemory: int64

proc callbackFailure(context: ptr ScriptNativeContext) {.cdecl, raises: [].} =
  callbackDepth = context.depth
  callbackMemory = context.memory[]
  if context.user != nil:
    context.failure = 2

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
block:
  # Even without a call, an explicit read of the private context must see
  # the active frame. The ordinary leaf needs no depth stores at all.
  var observer = function
  observer.operands.add(ValueId(0))
  observer.instructions[0] = IrInstruction(op: LoadOp, alignment: 8,
    offset: offsetOf(ScriptNativeContext, depth), location: NoLocation,
    arguments: Span(first: 2, count: 1), results: Span(first: 4, count: 1))
  let guarded = guardScriptModule(IrModule(pointerBytes: 8,
    functions: @[function, observer]),
    ScriptGuards(guarded: true, frameCharges: @[64'i64, 64]))
  verifyIr(guarded)
  for index, fn in guarded.functions:
    var writesDepth = false
    for item in fn.instructions:
      if item.op == StoreOp and item.offset == offsetOf(ScriptNativeContext, depth):
        writesDepth = true
    doAssert writesDepth == (index == 1)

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
block:
  # An inlined callee must still refuse entry at its original depth/memory
  # boundary, leave the caller's earlier effects visible, and unwind counters.
  var caller = IrFunction(name: "caller", failureMode: NoFailCall,
    signature: function.signature)
  for i in 0 ..< 4: caller.values.add(IrValue(valueType: AddressType))
  for i in 4 ..< 8: caller.values.add(IrValue(valueType: Int64Type))
  caller.operands = @[ValueId(2), ValueId(4), ValueId(0), ValueId(1),
    ValueId(2), ValueId(3), ValueId(2), ValueId(5), ValueId(6),
    ValueId(2), ValueId(7)]
  caller.instructions = @[
    IrInstruction(op: ConstantOp, bits: 5, results: Span(first: 4, count: 1)),
    IrInstruction(op: StoreOp, alignment: 8, arguments: Span(count: 2)),
    IrInstruction(op: CallOp, target: 0, arguments: Span(first: 2, count: 4)),
    IrInstruction(op: LoadOp, alignment: 8, arguments: Span(first: 6, count: 1),
      results: Span(first: 5, count: 1)),
    IrInstruction(op: ConstantOp, bits: 1, results: Span(first: 6, count: 1)),
    IrInstruction(op: AddOp, arguments: Span(first: 7, count: 2),
      results: Span(first: 7, count: 1)),
    IrInstruction(op: StoreOp, alignment: 8, arguments: Span(first: 9, count: 2))]
  for item in caller.instructions.mitems: item.location = NoLocation
  caller.blocks = @[IrBlock(parameters: Span(count: 4),
    instructions: Span(count: int32(caller.instructions.len)),
    terminator: IrTerminator(kind: ReturnTerminator, location: NoLocation))]
  let chain = IrModule(pointerBytes: 8, functions: @[function, caller])
  let originalChain = chain.dumpModule()
  for guarded in [false, true]:
    for optimized in [false, true]:
      var codeIr = guardScriptModule(chain,
        ScriptGuards(guarded: guarded, frameCharges: @[64'i64, 128]))
      if optimized:
        let stats = codeIr.optimizeScriptNative()
        when not defined(niftyNoScriptInlining) and
            not defined(niftyNoScriptLocalOptimization):
          doAssert stats.callsInlined == 1
      verifyIr(codeIr)
      doAssert codeIr.functions.len == 2
      doAssert chain.dumpModule() == originalChain
      for target in NativeTarget:
        let image = emitNative(codeIr, target)
        when NativeSupported:
          const local = when Arm64Supported: Arm64Target else: Amd64Target
          if target == local:
            var code = initCodeBuffer(image.bytes)
            type Entry = proc(context, arguments, output, arena: pointer)
              {.cdecl, raises: [].}
            let entry = cast[Entry](cast[uint](code.entry()) + uint(image.offsets[1]))
            for maxDepth in 0'i64 .. 2:
              for available in [0'i64, 127, 128, 191, 192]:
                var output, memory = 0'i64
                memory = 17
                var peak = memory
                var context = ScriptNativeContext(maxDepth: maxDepth,
                  memory: addr memory, peakMemory: addr peak,
                  maxMemory: memory + available)
                entry(addr context, nil, addr output, nil)
                var expected, failure, expectedPeak: int64
                expectedPeak = 17
                if not guarded:
                  expected = 43
                elif maxDepth == 0:
                  failure = 3
                elif available < 128:
                  failure = 4
                else:
                  expected = 5
                  expectedPeak = 145
                  if maxDepth == 1: failure = 3
                  elif available < 192: failure = 4
                  else:
                    expected = 43
                    expectedPeak = 209
                doAssert output == expected and context.failure == failure
                doAssert memory == 17 and peak == expectedPeak and context.depth == 0
            code.release()

  # Reloading a leaf to introduce a callback must invalidate error-check
  # decisions in both its direct caller and the unchanged outer caller.
  var wrapper = caller
  wrapper.name = "wrapper"
  wrapper.instructions[2].target = 1
  var callbackLeaf = function
  let argument = int32(callbackLeaf.operands.len)
  callbackLeaf.operands.add(ValueId(0))
  callbackLeaf.instructions.insert(IrInstruction(op: HostCallOp,
    arguments: Span(first: argument, count: 1), location: NoLocation), 0)
  inc callbackLeaf.blocks[0].instructions.count
  let host = IrHost(name: "callbackFailure", failureMode: NoFailCall,
    signature: IrSignature(parameters: @[AddressType]))
  var bindings = [cast[pointer](callbackFailure)]
  for guarded in [false, true]:
    var shared: Table[uint64, IrFunction]
    for withCallback in [false, true, false]:
      let module = IrModule(pointerBytes: 8,
        functions: @[(if withCallback: callbackLeaf else: function), caller, wrapper],
        hosts: @[host])
      let guards = ScriptGuards(guarded: guarded,
        frameCharges: @[64'i64, 128, 256])
      let fresh = guardScriptModule(module, guards)
      let cached = guardScriptModule(module, guards, addr shared)
      doAssert cached.dumpModule() == fresh.dumpModule()
      when not defined(niftyNoScriptFailureAnalysis):
        if not guarded and not withCallback:
          for fn in cached.functions:
            for blk in fn.blocks:
              doAssert blk.terminator.kind != BranchTerminator
      for optimized in [false, true]:
        var codeIr = cached
        if optimized: discard codeIr.optimizeScriptNative()
        verifyIr(codeIr)
        for target in NativeTarget:
          let image = emitNative(codeIr, target)
          when NativeSupported:
            const local = when Arm64Supported: Arm64Target else: Amd64Target
            if target == local:
              var code = initCodeBuffer(image.bytes)
              type Entry = proc(context, arguments, output, arena: pointer)
                {.cdecl, raises: [].}
              let entry = cast[Entry](cast[uint](code.entry()) + uint(image.offsets[2]))
              for fail in [false, true]:
                var output = 0'i64
                var memory = 17'i64
                var peak = memory
                var context = ScriptNativeContext(maxDepth: 3,
                  memory: addr memory, peakMemory: addr peak, maxMemory: 1024,
                  user: (if fail: addr output else: nil))
                context.prefix.hosts = bindings.addr
                callbackDepth = -1
                callbackMemory = -1
                entry(addr context, nil, addr output, nil)
                if withCallback:
                  doAssert callbackDepth == (if guarded: 3 else: 0)
                  doAssert callbackMemory == (if guarded: 465 else: 17)
                let stopped = fail and withCallback
                doAssert output == (if stopped: 5'i64 else: 44'i64)
                doAssert context.failure == (if stopped: 2'i64 else: 0'i64)
                doAssert memory == 17 and context.depth == 0
                doAssert peak == (if guarded: 465'i64 else: 17'i64)
              code.release()

  var modes: Table[uint64, IrFunction]
  let callbacks = IrModule(pointerBytes: 8,
    functions: @[callbackLeaf, caller, wrapper], hosts: @[host])
  for guarded in [false, true, false]:
    let guards = ScriptGuards(guarded: guarded, frameCharges: @[0'i64, 0, 0])
    let cached = guardScriptModule(callbacks, guards, addr modes)
    let fresh = guardScriptModule(callbacks, guards)
    doAssert cached.dumpModule() == fresh.dumpModule()

echo "Native script guards preserve effects, memory/depth boundaries, inlining and caches"
