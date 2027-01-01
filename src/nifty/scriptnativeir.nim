## Inserts callback unwinding and memory/depth guards before emitting native code.
import std/tables
import backend/[common, context, irs, ircache, irorders, irinlines, iroptimizations]
when not defined(release) or defined(niftyVerifyIrPasses):
  import backend/irchecks

type
  ScriptNativeContext* = object
    prefix*: RuntimeContext
    failure*: int64
    ## 0 succeeds, 2 propagates a callback error, 3 exceeds call depth,
    ## and 4 exceeds logical memory.
    depth*, maxDepth*: int64
    memory*, peakMemory*: ptr int64
    maxMemory*: int64
    user*: pointer

  ScriptGuards* = object
    frameCharges*: seq[int64] ## Logical memory of each routine's activation.
    guarded*: bool ## Checks depth and memory on entry to every routine.

  Builder = object
    fn: IrFunction
    current: int32
    context, zero: ValueId
    stopped: BlockId

proc optimizeScriptNative*(module: var IrModule): IrInlineStats =
  ## Optimizes already-guarded code, preserving original logical frame charges.
  when not defined(nimkeyNoScriptArgumentCache):
    module.cachePrivateArgumentFields()
  when not defined(niftyNoScriptLocalOptimization):
    const divisionCleanup: set[IrOptimization] =
      when defined(niftyNoScriptDivisionReduction): {}
      else: {ReduceIrDivisions}
    const cleanup = {PromoteIrSlots, SimplifyIrConversions,
      FoldIrConstants, RemoveIrIdentities, SimplifyIrParameters,
      ThreadIrJumps, MergeIrBlocks, ReuseIrExpressions, FoldIrAddresses,
      ForwardIrStores, ReuseIrLoads, RemoveIrDeadValues}
    module.optimizeIr(cleanup)
    when not defined(niftyNoScriptInlining):
      # Clone the guards with each small helper. Function indices remain stable,
      # and the original call graph still supplies conservative stack bounds.
      let config = IrInlineConfig(maxCalleeInstructions: 96,
        maxCalleeBlocks: 16, maxCalleeSlots: 16,
        maxFunctionInstructions: 4096, maxFunctionBlocks: 512,
        maxFunctionSlots: 512, maxFunctionGrowth: 2,
        maxModuleGrowth: 100000, maxCalls: 4096)
      result = module.inlineIr(config)
    if result.callsInlined > 0 or divisionCleanup != {}:
      # Expanding arithmetic must not consume the helper inlining budget.
      module.optimizeIr(cleanup + divisionCleanup)
      when not defined(niftyNoScriptMaskedParameters):
        let shortened = module.foldMaskedParameters()
        when not defined(niftyNoScriptInlining) and
            not defined(niftyNoScriptMaskedInlining):
          if shortened.len > 0:
            # Revisit only helpers shortened by masked-value cleanup. This small
            # separate budget cannot spend itself on unrelated existing calls.
            let small = module.inlineIr(IrInlineConfig(
              maxCalleeInstructions: 16, maxCalleeBlocks: 2, maxCalleeSlots: 4,
              maxFunctionInstructions: 4096, maxFunctionBlocks: 512,
              maxFunctionSlots: 512, maxFunctionGrowth: 2,
              maxModuleGrowth: 8192, maxCalls: 512, onlyCallees: shortened))
            result.callsInlined += small.callsInlined
            result.instructionsAdded += small.instructionsAdded
            result.blocksAdded += small.blocksAdded
            result.slotsAdded += small.slotsAdded
            result.candidatesRejected += small.candidatesRejected
            result.budgetRejected += small.budgetRejected
            if small.callsInlined > 0:
              module.optimizeIr(cleanup + divisionCleanup)
    when not defined(niftyNoScriptInlining) and
        not defined(niftyNoScriptLeafInlining):
      # Earlier inlining and cleanup can turn larger routines into tiny leaves.
      # Revisit these without expanding another layer of calls or stack slots.
      var leaves = newSeq[bool](module.functions.len)
      for i, fn in module.functions:
        if fn.blocks.len != 1 or fn.slots.len != 0 or
            fn.blocks[0].instructions.count > 12:
          continue
        leaves[i] = true
        for index in fn.blocks[0].instructions.indices:
          if fn.instructions[index].op in {CallOp, HostCallOp, IndirectCallOp}:
            leaves[i] = false
      let small = module.inlineIr(IrInlineConfig(
        maxCalleeInstructions: 12, maxCalleeBlocks: 1, maxCalleeSlots: 0,
        maxFunctionInstructions: 4096, maxFunctionBlocks: 512,
        maxFunctionSlots: 512, maxFunctionGrowth: 2,
        maxModuleGrowth: 32768, maxCalls: 4096, onlyCallees: leaves))
      result.callsInlined += small.callsInlined
      result.instructionsAdded += small.instructionsAdded
      result.blocksAdded += small.blocksAdded
      result.slotsAdded += small.slotsAdded
      result.candidatesRejected += small.candidatesRejected
      result.budgetRejected += small.budgetRejected
      if small.callsInlined > 0:
        module.optimizeIr(cleanup)

proc newBlock(builder: var Builder): BlockId =
  result = BlockId(builder.fn.blocks.len)
  builder.fn.blocks.add IrBlock()

proc arguments(builder: var Builder, values: openArray[ValueId]): Span =
  result = Span(first: int32(builder.fn.operands.len), count: int32(values.len))
  builder.fn.operands.add values

proc append(builder: var Builder, instruction: IrInstruction) =
  let blk = addr builder.fn.blocks[builder.current]
  if blk.instructions.count == 0:
    blk.instructions.first = int32(builder.fn.instructions.len)
  inc blk.instructions.count
  builder.fn.instructions.add instruction

proc define(builder: var Builder, instruction: IrInstruction,
    values: openArray[ValueId], kind: IrType, storage = 0'i32): ValueId =
  result = ValueId(builder.fn.values.len)
  builder.fn.values.add IrValue(valueType: kind, storage: storage)
  var item = instruction
  item.arguments = builder.arguments(values)
  item.results = Span(first: int32(result), count: 1)
  item.location = NoLocation
  builder.append(item)

proc constant(builder: var Builder, value: int64, kind = Int64Type,
    storage = 0'i32): ValueId =
  builder.define(IrInstruction(op: ConstantOp, bits: cast[uint64](value)), [],
    kind, storage)

proc load(builder: var Builder, address: ValueId, offset = 0, kind = Int64Type,
    volatile = true): ValueId =
  builder.define(IrInstruction(op: LoadOp, alignment: 8, offset: int64(offset),
    volatile: volatile), [address], kind)

proc store(builder: var Builder, address, value: ValueId, offset = 0) =
  let inputs = builder.arguments([address, value])
  builder.append IrInstruction(op: StoreOp, alignment: 8, offset: int64(offset),
    arguments: inputs, location: NoLocation, volatile: true)

proc compare(builder: var Builder, a, b: ValueId, comparison: IrComparison): ValueId =
  builder.define(IrInstruction(op: CompareOp, comparison: comparison), [a, b],
    BoolType)

proc terminate(builder: var Builder, kind: IrTerminatorKind,
    values: openArray[ValueId], targets: openArray[BlockId]) =
  let edges = Span(first: int32(builder.fn.edges.len), count: int32(targets.len))
  for target in targets: builder.fn.edges.add IrEdge(target: target)
  let inputs = builder.arguments(values)
  builder.fn.blocks[builder.current].terminator = IrTerminator(kind: kind,
    arguments: inputs, edges: edges, location: NoLocation)

proc guard(builder: var Builder, condition: ValueId, failed: BlockId) =
  let next = builder.newBlock()
  builder.terminate(BranchTerminator, [condition], [next, failed])
  builder.current = int32(next)

proc account(builder: var Builder, field: int): tuple[address, value: ValueId] =
  ## Reads a budget counter that native code shares with the runtime.
  result.address = builder.load(builder.context, field, AddressType, volatile = false)
  result.value = builder.load(result.address)

proc needsActiveFrame(fn: IrFunction, context: ValueId): bool =
  ## Only a nested call or a use of the private script context can observe
  ## the current depth and memory between a successful entry and its return.
  for item in fn.instructions:
    if item.op in {CallOp, IndirectCallOp, HostCallOp}:
      return true
  for blk in fn.blocks:
    if blk.terminator.kind in {InvokeTerminator, InvokeHostTerminator}:
      return true
  for operand in fn.operands:
    if int32(operand) == int32(context):
      return true

proc enter(builder: var Builder, charge: int64, refused: BlockId,
    trackFrame: bool) =
  ## Charges one activation exactly as the interpreter pushes a frame.
  let tooDeep = builder.newBlock()
  let tooLarge = builder.newBlock()
  let depth = builder.load(builder.context, offsetOf(ScriptNativeContext, depth))
  let maxDepth = builder.load(builder.context,
    offsetOf(ScriptNativeContext, maxDepth), volatile = false)
  builder.guard(builder.compare(depth, maxDepth, LessComparison), tooDeep)
  let memory = builder.account(offsetOf(ScriptNativeContext, memory))
  let maxMemory = builder.load(builder.context,
    offsetOf(ScriptNativeContext, maxMemory), volatile = false)
  let available = builder.define(IrInstruction(op: SubtractOp),
    [maxMemory, memory.value], Int64Type)
  let bytes = builder.constant(charge)
  builder.guard(builder.compare(available, bytes, GreaterEqualComparison), tooLarge)
  # A leaf still checks both limits and contributes to peak memory.
  if trackFrame:
    let one = builder.constant(1)
    builder.store(builder.context,
      builder.define(IrInstruction(op: AddOp), [depth, one], Int64Type),
      offsetOf(ScriptNativeContext, depth))
  let used = builder.define(IrInstruction(op: AddOp), [memory.value, bytes], Int64Type)
  if trackFrame: builder.store(memory.address, used)
  let peak = builder.account(offsetOf(ScriptNativeContext, peakMemory))
  let raisePeak = builder.newBlock()
  let entered = builder.newBlock()
  builder.terminate(BranchTerminator,
    [builder.compare(peak.value, used, LessComparison)], [raisePeak, entered])
  builder.current = int32(raisePeak)
  builder.store(peak.address, used)
  builder.terminate(JumpTerminator, [], [entered])
  for (failed, code) in [(tooDeep, 3'i64), (tooLarge, 4'i64)]:
    builder.current = int32(failed)
    let failure = builder.constant(code)
    builder.store(builder.context, failure, offsetOf(ScriptNativeContext, failure))
    builder.terminate(JumpTerminator, [], [refused])
  builder.current = int32(entered)

proc leave(builder: var Builder, charge: int64) =
  ## Returns the activation's logical memory on every exit path.
  let one = builder.constant(1)
  let depth = builder.load(builder.context, offsetOf(ScriptNativeContext, depth))
  builder.store(builder.context,
    builder.define(IrInstruction(op: SubtractOp), [depth, one], Int64Type),
    offsetOf(ScriptNativeContext, depth))
  let memory = builder.account(offsetOf(ScriptNativeContext, memory))
  let bytes = builder.constant(charge)
  builder.store(memory.address, builder.define(IrInstruction(op: SubtractOp),
    [memory.value, bytes], Int64Type))

proc failingFunctions(module: IrModule, guarded: bool): seq[bool] =
  ## The private VM error flag changes only in callbacks or guarded entries.
  ## Propagate that possibility through direct calls, including call cycles.
  result = newSeq[bool](module.functions.len)
  when defined(niftyNoScriptFailureAnalysis):
    for failed in result.mitems: failed = true
    return
  if guarded:
    for failed in result.mitems: failed = true
    return
  var callers = newSeq[seq[int]](module.functions.len)
  var pending: seq[int]
  for owner, fn in module.functions:
    var failed = fn.failureMode != NoFailCall
    for blk in fn.blocks:
      for index in blk.instructions.indices:
        let item = fn.instructions[index]
        case item.op
        of HostCallOp, IndirectCallOp: failed = true
        of CallOp:
          if item.target < 0 or item.target >= module.functions.len:
            failed = true
          else:
            callers[item.target].add(owner)
        else: discard
    if failed:
      result[owner] = true
      pending.add(owner)
  while pending.len > 0:
    for caller in callers[pending.pop()]:
      if not result[caller]:
        result[caller] = true
        pending.add(caller)

proc canFail(item: IrInstruction, failures: openArray[bool]): bool =
  case item.op
  of HostCallOp, IndirectCallOp: true
  of CallOp:
    item.target < 0 or item.target >= failures.len or failures[item.target]
  else: false

proc guardFunction(source: IrFunction, guards: ScriptGuards,
    frameCharge: int64, failures: openArray[bool]): IrFunction
    {.raises: [BackendError].} =
  var builder = Builder(fn: source)
  builder.fn.instructions = @[]
  for i, blk in source.blocks:
    builder.fn.blocks[i] = IrBlock(parameters: blk.parameters)
  let entry = source.blocks[0].parameters
  if entry.count == 0 or source.values[entry.first].valueType != AddressType or
      source.values[entry.first].storage != 0:
    error("Native scripts require an untyped context pointer")
  builder.context = ValueId(entry.first)
  builder.zero = builder.constant(0)
  builder.stopped = builder.newBlock()
  let refused = builder.newBlock()
  let trackFrame = guards.guarded and source.needsActiveFrame(builder.context)
  if guards.guarded: builder.enter(frameCharge, refused, trackFrame)
  let body = builder.current
  for i, blk in source.blocks:
    builder.current = if i == 0: body else: int32(i)
    for index in blk.instructions.indices:
      let item = source.instructions[index]
      builder.append(item)
      if item.canFail(failures):
        let failure = builder.load(builder.context, offsetOf(ScriptNativeContext, failure))
        let succeeded = builder.compare(failure, builder.zero, EqualComparison)
        builder.guard(succeeded, builder.stopped)
    if trackFrame and blk.terminator.kind == ReturnTerminator:
      builder.leave(frameCharge)
    builder.fn.blocks[builder.current].terminator = blk.terminator
  builder.current = int32(builder.stopped)
  if trackFrame: builder.leave(frameCharge)
  builder.terminate(JumpTerminator, [], [refused])
  builder.current = int32(refused)
  var returns: seq[ValueId]
  for i, kind in source.signature.returns:
    let storage = if source.signature.returnStorage.len == 0: 0'i32
      else: source.signature.returnStorage[i]
    returns.add(builder.constant(0, kind, storage))
  builder.terminate(ReturnTerminator, returns, [])
  discard builder.fn.orderBlocks()
  move builder.fn

proc guardsKey(module: IrModule, index: int, guards: ScriptGuards,
    failures: openArray[bool]): uint64 =
  ## Separates cached routines by their memory/depth instrumentation.
  # Tag the mode before its variable data: a zero-byte guarded frame must
  # not collide with an unguarded routine containing one failing call.
  result = (hashIrFunction(module, index) xor uint64(guards.guarded)) *
    0x100000001b3'u64
  if guards.guarded:
    result = (result xor (1'u64 + uint64(guards.frameCharges[index]))) *
      0x100000001b3'u64
  else:
    # A reloaded callee can gain or lose a callback without changing its caller.
    for blk in module.functions[index].blocks:
      for i in blk.instructions.indices:
        let item = module.functions[index].instructions[i]
        if item.op == CallOp:
          result = (result xor uint64(item.canFail(failures))) *
            0x100000001b3'u64

proc guardScriptModule*(input: IrModule, guards: ScriptGuards,
    cache: ptr Table[uint64, IrFunction] = nil): IrModule {.raises: [BackendError].} =
  ## Adds callback unwinding and optional memory/depth checks, without work charges.
  when not defined(release) or defined(niftyVerifyIrPasses):
    verifyIr(input)
  if input.pointerBytes != 8: error("Native scripts require 64-bit pointers")
  result = input
  let failures = input.failingFunctions(guards.guarded)
  if cache == nil:
    for i, fn in input.functions:
      result.functions[i] = guardFunction(fn, guards, guards.frameCharges[i], failures)
  else:
    for i, fn in input.functions:
      let h = input.guardsKey(i, guards, failures)
      if h in cache[]:
        result.functions[i] = cache[].getOrDefault(h)
        # Code hashes omit names; identical bodies retain their own symbols.
        result.functions[i].name = fn.name
      else:
        let guarded = guardFunction(fn, guards, guards.frameCharges[i], failures)
        cache[][h] = guarded
        result.functions[i] = guarded
  when not defined(release) or defined(niftyVerifyIrPasses):
    verifyIr(result)
