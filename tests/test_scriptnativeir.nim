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
  # This straight-line source has only budget branches. Their successful
  # continuations should be adjacent, with refusal paths out of the hot path.
  for owner, blk in metered.functions[0].blocks:
    if blk.terminator.kind == BranchTerminator:
      let success = metered.functions[0].edges[blk.terminator.edges.first]
      doAssert int32(success.target) == owner + 1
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

# A byte operation has two separate charges. Refusing its bytes must retain
# the preceding stores and the instruction charge without clearing memory.
var effects = function
effects.instructions.add(IrInstruction(op: StoreOp, alignment: 8, offset: 8,
  location: NoLocation, arguments: Span(first: 0, count: 2)))
effects.instructions.add(IrInstruction(op: ClearBytesOp, alignment: 8,
  byteCount: 8, location: NoLocation, arguments: Span(first: 0, count: 1)))
effects.instructions.add(IrInstruction(op: StoreOp, alignment: 8, offset: 16,
  location: NoLocation, arguments: Span(first: 0, count: 2)))
effects.blocks[0].instructions.count = int32(effects.instructions.len)
let stores = IrModule(pointerBytes: 8, functions: @[effects])
verifyIr(stores)
for limit in [0'i64, 30, int64.high]:
  let metered = meterScriptModule(stores,
    ScriptMetering(frameCharges: @[0'i64], maxWork: limit))
  verifyIr(metered)
  # The work pointer is loaded once from the context. Its counter is read
  # once for all stores and the byte charge in this original basic block.
  var counterLoads = 0
  var counterAdds = 0
  for item in metered.functions[0].instructions:
    if item.op == LoadOp and item.volatile: inc counterLoads
    if item.op == AddOp: inc counterAdds
  doAssert counterLoads == 1
  # Fixed limits need arithmetic only when publishing before the byte charge
  # and at the return. Every intervening store still has its own budget guard.
  doAssert counterAdds == (if limit > 0: 2 else: 6)
  for target in NativeTarget:
    let image = emitNative(metered, target)
    when NativeSupported:
      const local = when Arm64Supported: Arm64Target else: Amd64Target
      if target == local:
        var code = initCodeBuffer(image.bytes)
        type Entry = proc(context, arguments, output, arena: pointer)
          {.cdecl, raises: [].}
        let entry = cast[Entry](cast[uint](code.entry()) + uint(image.offsets[0]))
        let maximum = if limit == 0: 30'i64 else: limit
        for available in 0'i64 .. 20:
          var work = maximum - available
          var output = [99'i64, 99, 99]
          var context = ScriptNativeContext(work: addr work, maxWork: maximum)
          entry(addr context, nil, addr output, nil)
          doAssert output[0] ==
            (if available >= 12: 0'i64 elif available >= 2: 42'i64 else: 99'i64)
          doAssert output[1] == (if available >= 3: 42'i64 else: 99'i64)
          doAssert output[2] == (if available >= 13: 42'i64 else: 99'i64)
          let used = if available < 4: available
            elif available < 12: 4'i64 else: min(available, 14'i64)
          doAssert work == maximum - available + used
          doAssert context.failure == (if available >= 14: 0 else: 1)
        code.release()

echo "Consecutive effects retain every charge and partial byte refusal"

# A volatile observation must see all earlier charges even when ordinary
# guest stores have not published their intermediate counter values.
var observed = function
observed.values.add(IrValue(valueType: Int64Type))
observed.operands.add([ValueId(1), ValueId(2), ValueId(5)])
for offset in [8'i64, 16]:
  observed.instructions.add(IrInstruction(op: StoreOp, alignment: 8,
    offset: offset, location: NoLocation, arguments: Span(first: 0, count: 2)))
observed.instructions.add(IrInstruction(op: LoadOp, alignment: 8,
  volatile: true, location: NoLocation, arguments: Span(first: 2, count: 1),
  results: Span(first: 5, count: 1)))
observed.instructions.add(IrInstruction(op: StoreOp, alignment: 8, offset: 24,
  location: NoLocation, arguments: Span(first: 3, count: 2)))
observed.blocks[0].instructions.count = int32(observed.instructions.len)
let observation = IrModule(pointerBytes: 8, functions: @[observed])
verifyIr(observation)
for limit in [0'i64, 30, int64.high]:
  let metered = meterScriptModule(observation,
    ScriptMetering(frameCharges: @[0'i64], maxWork: limit))
  verifyIr(metered)
  for target in NativeTarget:
    let image = emitNative(metered, target)
    when NativeSupported:
      const local = when Arm64Supported: Arm64Target else: Amd64Target
      if target == local:
        var code = initCodeBuffer(image.bytes)
        type Entry = proc(context, arguments, output, arena: pointer)
          {.cdecl, raises: [].}
        let entry = cast[Entry](cast[uint](code.entry()) + uint(image.offsets[0]))
        let maximum = if limit == 0: 30'i64 else: limit
        for available in 0'i64 .. 9:
          let spent = maximum - available
          var work = spent
          var output = [99'i64, 99, 99, 99]
          var context = ScriptNativeContext(work: addr work, maxWork: maximum)
          entry(addr context, addr work, addr output, nil)
          for slot in 0 ..< 3:
            doAssert output[slot] == (if available >= slot + 2: 42'i64 else: 99'i64)
          doAssert output[3] == (if available >= 6: spent + 5 else: 99'i64)
          doAssert work == spent + min(available, 7'i64)
          doAssert context.failure == (if available >= 7: 0 else: 1)
        code.release()

echo "Volatile observations see deferred work before every budget boundary"

# Both arms of a diamond can inherit the entry's counter. Its join must
# reload, and exhaustion must preserve only the stores reached on that arm.
var diamond = function
diamond.values.add(IrValue(valueType: BoolType))
diamond.operands.add([ValueId(1), ValueId(5)])
diamond.instructions.add(IrInstruction(op: LoadOp, alignment: 1,
  location: NoLocation, arguments: Span(first: 2, count: 1),
  results: Span(first: 5, count: 1)))
for offset in [8'i64, 16, 24]:
  diamond.instructions.add(IrInstruction(op: StoreOp, alignment: 8,
    offset: offset, location: NoLocation, arguments: Span(first: 0, count: 2)))
diamond.edges = @[IrEdge(target: BlockId(1)), IrEdge(target: BlockId(2)),
  IrEdge(target: BlockId(3)), IrEdge(target: BlockId(3))]
diamond.blocks = @[
  IrBlock(parameters: Span(count: 4), instructions: Span(count: 3),
    terminator: IrTerminator(kind: BranchTerminator, location: NoLocation,
      arguments: Span(first: 3, count: 1), edges: Span(count: 2))),
  IrBlock(instructions: Span(first: 3, count: 1),
    terminator: IrTerminator(kind: JumpTerminator, location: NoLocation,
      edges: Span(first: 2, count: 1))),
  IrBlock(instructions: Span(first: 4, count: 1),
    terminator: IrTerminator(kind: JumpTerminator, location: NoLocation,
      edges: Span(first: 3, count: 1))),
  IrBlock(instructions: Span(first: 5, count: 1),
    terminator: IrTerminator(kind: ReturnTerminator, location: NoLocation))]
let branches = IrModule(pointerBytes: 8, functions: @[diamond])
verifyIr(branches)
for limit in [0'i64, 30, int64.high]:
  let metered = meterScriptModule(branches,
    ScriptMetering(frameCharges: @[0'i64], maxWork: limit))
  verifyIr(metered)
  var counterLoads, counterStores = 0
  for item in metered.functions[0].instructions:
    if item.op == LoadOp and item.volatile: inc counterLoads
    if item.op == StoreOp and item.volatile and item.offset == 0:
      inc counterStores
  doAssert counterLoads == 2 # Entry and join, neither branch arm.
  doAssert counterStores == 4 # Both arms, return, and saturation on failure.
  for target in NativeTarget:
    let image = emitNative(metered, target)
    when NativeSupported:
      const local = when Arm64Supported: Arm64Target else: Amd64Target
      if target == local:
        var code = initCodeBuffer(image.bytes)
        type Entry = proc(context, arguments, output, arena: pointer)
          {.cdecl, raises: [].}
        let entry = cast[Entry](cast[uint](code.entry()) + uint(image.offsets[0]))
        let maximum = if limit == 0: 30'i64 else: limit
        for path in [false, true]:
          for available in 0'i64 .. 10:
            let spent = maximum - available
            var work = spent
            var condition = uint8(ord(path))
            var output = [99'i64, 99, 99, 99]
            var context = ScriptNativeContext(work: addr work, maxWork: maximum)
            entry(addr context, addr condition, addr output, nil)
            doAssert output[0] == (if available >= 2: 42'i64 else: 99'i64)
            doAssert output[1] ==
              (if path and available >= 5: 42'i64 else: 99'i64)
            doAssert output[2] ==
              (if not path and available >= 5: 42'i64 else: 99'i64)
            doAssert output[3] == (if available >= 7: 42'i64 else: 99'i64)
            doAssert work == spent + min(available, 8'i64)
            doAssert context.failure == (if available >= 8: 0 else: 1)
        code.release()

echo "Forward branches retain exact partial effects and reload at their join"
