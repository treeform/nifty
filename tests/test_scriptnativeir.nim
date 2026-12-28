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

# Both arms of a diamond inherit the entry's counter, and the join receives
# it alongside an existing value parameter. Exhaustion preserves only the
# stores reached on the selected arm.
var diamond = function
diamond.values.add(IrValue(valueType: BoolType))
diamond.values.add(IrValue(valueType: Int64Type))
diamond.operands.add([ValueId(1), ValueId(5)])
diamond.operands.add([ValueId(2), ValueId(6), ValueId(4)])
diamond.instructions.add(IrInstruction(op: LoadOp, alignment: 1,
  location: NoLocation, arguments: Span(first: 2, count: 1),
  results: Span(first: 5, count: 1)))
for offset in [8'i64, 16, 24]:
  diamond.instructions.add(IrInstruction(op: StoreOp, alignment: 8,
    offset: offset, location: NoLocation,
    arguments: Span(first: (if offset == 24: 4 else: 0), count: 2)))
diamond.edges = @[IrEdge(target: BlockId(1)), IrEdge(target: BlockId(2)),
  IrEdge(target: BlockId(3), arguments: Span(first: 6, count: 1)),
  IrEdge(target: BlockId(3), arguments: Span(first: 6, count: 1))]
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
  IrBlock(parameters: Span(first: 6, count: 1),
    instructions: Span(first: 5, count: 1),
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
  doAssert counterLoads == 1 # Only entry; the join receives a block argument.
  doAssert counterStores == 2 # Return and saturation; no branch/join writes.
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

echo "Forward branches retain exact partial effects and pass work to their join"

# Loop headers already carry an induction value. Append the work parameter
# without disturbing that value, and check partial stores on every iteration.
var loop = function
for i in 5 .. 10:
  loop.values.add(IrValue(valueType: (if i == 9: BoolType else: Int64Type)))
loop.operands = @[ValueId(8), ValueId(6), ValueId(9), ValueId(2), ValueId(8),
  ValueId(8), ValueId(7), ValueId(5), ValueId(10)]
loop.instructions.setLen(1) # The original constant is one charged pure opcode.
for (value, bits) in [(5'i32, 0'u64), (6'i32, 3'u64), (7'i32, 1'u64)]:
  loop.instructions.add(IrInstruction(op: ConstantOp, bits: bits,
    location: NoLocation, results: Span(first: value, count: 1)))
loop.instructions.add(IrInstruction(op: CompareOp, comparison: LessComparison,
  location: NoLocation, arguments: Span(count: 2),
  results: Span(first: 9, count: 1)))
loop.instructions.add(IrInstruction(op: StoreOp, alignment: 8,
  location: NoLocation, arguments: Span(first: 3, count: 2)))
loop.instructions.add(IrInstruction(op: AddOp, location: NoLocation,
  arguments: Span(first: 5, count: 2), results: Span(first: 10, count: 1)))
loop.edges = @[
  IrEdge(target: BlockId(1), arguments: Span(first: 7, count: 1)),
  IrEdge(target: BlockId(2)), IrEdge(target: BlockId(3)),
  IrEdge(target: BlockId(1), arguments: Span(first: 8, count: 1))]
loop.blocks = @[
  IrBlock(parameters: Span(count: 4), instructions: Span(count: 4),
    terminator: IrTerminator(kind: JumpTerminator, location: NoLocation,
      edges: Span(count: 1))),
  IrBlock(parameters: Span(first: 8, count: 1),
    instructions: Span(first: 4, count: 1),
    terminator: IrTerminator(kind: BranchTerminator, location: NoLocation,
      arguments: Span(first: 2, count: 1), edges: Span(first: 1, count: 2))),
  IrBlock(instructions: Span(first: 5, count: 2),
    terminator: IrTerminator(kind: JumpTerminator, location: NoLocation,
      edges: Span(first: 3, count: 1))),
  IrBlock(terminator: IrTerminator(kind: ReturnTerminator, location: NoLocation))]
let loops = IrModule(pointerBytes: 8, functions: @[loop])
verifyIr(loops)
for limit in [0'i64, 30, int64.high]:
  let metered = meterScriptModule(loops,
    ScriptMetering(frameCharges: @[0'i64], maxWork: limit))
  verifyIr(metered)
  var counterLoads = 0
  var counterStores = 0
  for item in metered.functions[0].instructions:
    if item.op == LoadOp and item.volatile: inc counterLoads
    if item.op == StoreOp and item.volatile and item.offset == 0:
      inc counterStores
  doAssert counterLoads == 1
  doAssert counterStores == 2 # Return and saturation, including all iterations.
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
        for available in 0'i64 .. 25:
          let spent = maximum - available
          var work = spent
          var output = 99'i64
          var context = ScriptNativeContext(work: addr work, maxWork: maximum)
          entry(addr context, nil, addr output, nil)
          doAssert output == (if available >= 18: 2'i64
            elif available >= 13: 1'i64 elif available >= 8: 0'i64 else: 99'i64)
          doAssert work == spent + min(available, 23'i64)
          doAssert context.failure == (if available >= 23: 0 else: 1)
        code.release()

echo "Loop work arguments retain induction values and exact exhaustion"

# A loop can keep work in block arguments, but an observation inside its body
# must still see every preceding charge, including on later iterations.
var observedLoop = loop
observedLoop.values.add(IrValue(valueType: Int64Type))
let observationInputs = int32(observedLoop.operands.len)
observedLoop.operands.add([ValueId(1), ValueId(2), ValueId(11)])
observedLoop.instructions.setLen(6)
observedLoop.instructions.add(IrInstruction(op: LoadOp, alignment: 8,
  volatile: true, location: NoLocation,
  arguments: Span(first: observationInputs, count: 1),
  results: Span(first: 11, count: 1)))
observedLoop.instructions.add(IrInstruction(op: StoreOp, alignment: 8,
  offset: 8, location: NoLocation,
  arguments: Span(first: observationInputs + 1, count: 2)))
observedLoop.instructions.add(loop.instructions[6])
observedLoop.blocks[2].instructions.count = 4
let loopObservations = IrModule(pointerBytes: 8, functions: @[observedLoop])
verifyIr(loopObservations)
for limit in [0'i64, 40, int64.high]:
  let metered = meterScriptModule(loopObservations,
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
        let maximum = if limit == 0: 40'i64 else: limit
        for available in 0'i64 .. 31:
          let spent = maximum - available
          var work = spent
          var output = [99'i64, 99'i64]
          var context = ScriptNativeContext(work: addr work, maxWork: maximum)
          entry(addr context, addr work, addr output, nil)
          doAssert output[0] == (if available >= 22: 2'i64
            elif available >= 15: 1'i64 elif available >= 8: 0'i64 else: 99'i64)
          doAssert output[1] == (if available >= 24: spent + 23
            elif available >= 17: spent + 16
            elif available >= 10: spent + 9 else: 99'i64)
          doAssert work == spent + min(available, 29'i64)
          doAssert context.failure == (if available >= 29: 0 else: 1)
        code.release()

echo "Loop observations publish deferred work at every iteration and boundary"
