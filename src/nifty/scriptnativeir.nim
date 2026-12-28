## Inserts embedded-script work accounting before emitting native code.
import std/tables
import backend/[common, context, irs, ircache, irorders]
when not defined(release) or defined(niftyVerifyIrPasses):
  import backend/irchecks

type
  ScriptNativeContext* = object
    prefix*: RuntimeContext
    work*: ptr int64
    maxWork*: int64
    failure*: int64
    ## 0 succeeds, 1 exhausts work, 2 propagates a callback error, 3 exceeds the
    ## call depth and 4 exceeds the memory limit.
    depth*, maxDepth*: int64
    memory*, peakMemory*: ptr int64
    maxMemory*: int64
    user*: pointer

  ScriptMetering* = object
    ## Facts about the plan that the shared IR does not record.
    externs*: seq[bool] ## Host targets that call foreign code directly.
    frameCharges*: seq[int64] ## Logical memory of each routine's activation.
    guarded*: bool ## Checks depth and memory on entry to every routine.
    maxWork*: int64 ## Zero reads the limit from the runtime context.
    ## A positive limit must match every ScriptNativeContext using this code.

  Meter = object
    fn: IrFunction
    current: int32
    context, work, maxWork, zero: ValueId
    spent: ValueId
    hasSpent: bool
    pendingWork: int64
    workLimit: int64
    exhausted, saturated, stopped: BlockId

proc newBlock(meter: var Meter): BlockId =
  result = BlockId(meter.fn.blocks.len)
  meter.fn.blocks.add IrBlock()

proc arguments(meter: var Meter, values: openArray[ValueId]): Span =
  result = Span(first: int32(meter.fn.operands.len), count: int32(values.len))
  meter.fn.operands.add values

proc append(meter: var Meter, instruction: IrInstruction) =
  let blk = addr meter.fn.blocks[meter.current]
  if blk.instructions.count == 0:
    blk.instructions.first = int32(meter.fn.instructions.len)
  inc blk.instructions.count
  meter.fn.instructions.add instruction

proc define(meter: var Meter, instruction: IrInstruction,
    values: openArray[ValueId], kind: IrType, storage = 0'i32): ValueId =
  result = ValueId(meter.fn.values.len)
  meter.fn.values.add IrValue(valueType: kind, storage: storage)
  var item = instruction
  item.arguments = meter.arguments(values)
  item.results = Span(first: int32(result), count: 1)
  item.location = NoLocation
  meter.append(item)

proc constant(meter: var Meter, value: int64, kind = Int64Type,
    storage = 0'i32): ValueId =
  meter.define(IrInstruction(op: ConstantOp, bits: cast[uint64](value)), [],
    kind, storage)

proc load(meter: var Meter, address: ValueId, offset = 0, kind = Int64Type,
    volatile = true): ValueId =
  meter.define(IrInstruction(op: LoadOp, alignment: 8, offset: int64(offset),
    volatile: volatile), [address], kind)

proc store(meter: var Meter, address, value: ValueId, offset = 0) =
  let inputs = meter.arguments([address, value])
  meter.append IrInstruction(op: StoreOp, alignment: 8, offset: int64(offset),
    arguments: inputs, location: NoLocation, volatile: true)

proc compare(meter: var Meter, a, b: ValueId, comparison: IrComparison): ValueId =
  meter.define(IrInstruction(op: CompareOp, comparison: comparison), [a, b],
    BoolType)

proc terminate(meter: var Meter, kind: IrTerminatorKind,
    values: openArray[ValueId], targets: openArray[BlockId]) =
  let edges = Span(first: int32(meter.fn.edges.len), count: int32(targets.len))
  for target in targets: meter.fn.edges.add IrEdge(target: target)
  let inputs = meter.arguments(values)
  meter.fn.blocks[meter.current].terminator = IrTerminator(kind: kind,
    arguments: inputs, edges: edges, location: NoLocation)

proc guard(meter: var Meter, condition: ValueId, failed: BlockId) =
  let next = meter.newBlock()
  meter.terminate(BranchTerminator, [condition], [next, failed])
  meter.current = int32(next)

proc charge(meter: var Meter, cost: int64, failed: BlockId,
    publish = true, materialize = false) =
  # Guest stores cannot alias this private runtime counter. Keep its value
  # across blocks, using arguments at joins and loop headers. Calls and
  # volatile effects can observe or change the counter; ordinary guest stores
  # cannot. Publish before observers, byte-charge refusal, and returns. Block
  # arguments need the complete charged value, but no counter write.
  let spent = if meter.hasSpent: meter.spent else:
    meter.load(meter.work, kind =
      (if meter.workLimit > 0: Int64Type else: UInt64Type))
  if meter.workLimit > 0:
    # Compare the last materialized value against a cumulative constant ceiling.
    # Ordinary stores need a guard, but no intermediate counter arithmetic.
    # Byte operations publish their instruction charge before adding bytes,
    # so the accumulated cost fits int64 even for int32-sized IR blocks.
    let total = cost + (if meter.hasSpent: meter.pendingWork else: 0'i64)
    let ceiling = meter.constant(meter.workLimit - total)
    meter.guard(meter.compare(spent, ceiling, LessEqualComparison), failed)
    if publish or materialize:
      let amount = meter.constant(total)
      let charged = meter.define(IrInstruction(op: AddOp), [spent, amount], Int64Type)
      if publish: meter.store(meter.work, charged)
      meter.spent = charged
      meter.pendingWork = 0
    else:
      meter.spent = spent
      meter.pendingWork = total
    meter.hasSpent = true
    return
  # Both the spent budget and the cost fit in a nonnegative int64. Their sum
  # fits in uint64 even when it crosses int64.high, where it must be refused.
  let amount = meter.constant(cost, kind = UInt64Type)
  let charged = meter.define(IrInstruction(op: AddOp), [spent, amount], UInt64Type)
  let enough = meter.compare(charged, meter.maxWork, LessEqualComparison)
  meter.guard(enough, failed)
  if publish: meter.store(meter.work, charged)
  meter.spent = charged
  meter.hasSpent = true

proc account(meter: var Meter, field: int): tuple[address, value: ValueId] =
  ## Reads a budget counter that native code shares with the runtime.
  result.address = meter.load(meter.context, field, AddressType, volatile = false)
  result.value = meter.load(result.address)

proc enter(meter: var Meter, charge: int64, refused: BlockId) =
  ## Charges one activation exactly as the interpreter pushes a frame.
  let tooDeep = meter.newBlock()
  let tooLarge = meter.newBlock()
  let depth = meter.load(meter.context, offsetOf(ScriptNativeContext, depth))
  let maxDepth = meter.load(meter.context,
    offsetOf(ScriptNativeContext, maxDepth), volatile = false)
  meter.guard(meter.compare(depth, maxDepth, LessComparison), tooDeep)
  let memory = meter.account(offsetOf(ScriptNativeContext, memory))
  let maxMemory = meter.load(meter.context,
    offsetOf(ScriptNativeContext, maxMemory), volatile = false)
  let available = meter.define(IrInstruction(op: SubtractOp),
    [maxMemory, memory.value], Int64Type)
  let bytes = meter.constant(charge)
  meter.guard(meter.compare(available, bytes, GreaterEqualComparison), tooLarge)
  let one = meter.constant(1)
  meter.store(meter.context,
    meter.define(IrInstruction(op: AddOp), [depth, one], Int64Type),
    offsetOf(ScriptNativeContext, depth))
  let used = meter.define(IrInstruction(op: AddOp), [memory.value, bytes], Int64Type)
  meter.store(memory.address, used)
  let peak = meter.account(offsetOf(ScriptNativeContext, peakMemory))
  let raisePeak = meter.newBlock()
  let entered = meter.newBlock()
  meter.terminate(BranchTerminator,
    [meter.compare(peak.value, used, LessComparison)], [raisePeak, entered])
  meter.current = int32(raisePeak)
  meter.store(peak.address, used)
  meter.terminate(JumpTerminator, [], [entered])
  for (failed, code) in [(tooDeep, 3'i64), (tooLarge, 4'i64)]:
    meter.current = int32(failed)
    let failure = meter.constant(code)
    meter.store(meter.context, failure, offsetOf(ScriptNativeContext, failure))
    meter.terminate(JumpTerminator, [], [refused])
  meter.current = int32(entered)

proc leave(meter: var Meter, charge: int64) =
  ## Returns the activation's logical memory on every exit path.
  let one = meter.constant(1)
  let depth = meter.load(meter.context, offsetOf(ScriptNativeContext, depth))
  meter.store(meter.context,
    meter.define(IrInstruction(op: SubtractOp), [depth, one], Int64Type),
    offsetOf(ScriptNativeContext, depth))
  let memory = meter.account(offsetOf(ScriptNativeContext, memory))
  let bytes = meter.constant(charge)
  meter.store(memory.address, meter.define(IrInstruction(op: SubtractOp),
    [memory.value, bytes], Int64Type))

proc meterFunction(source: IrFunction, metering: ScriptMetering,
    frameCharge: int64): IrFunction {.raises: [BackendError].} =
  var meter = Meter(fn: source, workLimit: metering.maxWork)
  meter.fn.instructions = @[]
  for i, blk in source.blocks:
    meter.fn.blocks[i] = IrBlock(parameters: blk.parameters)
  let entry = source.blocks[0].parameters
  if entry.count == 0 or source.values[entry.first].valueType != AddressType or
      source.values[entry.first].storage != 0:
    error("Metered scripts require an untyped context pointer")
  meter.context = ValueId(entry.first)
  meter.work = meter.load(meter.context, offsetOf(ScriptNativeContext, work),
    AddressType, volatile = false)
  if meter.workLimit <= 0:
    meter.maxWork = meter.load(meter.context, offsetOf(ScriptNativeContext, maxWork),
      kind = UInt64Type, volatile = false)
  meter.zero = meter.constant(0)
  meter.exhausted = meter.newBlock()
  meter.saturated = meter.newBlock()
  meter.stopped = meter.newBlock()
  let refused = meter.newBlock()
  if metering.guarded: meter.enter(frameCharge, refused)
  let body = meter.current
  const
    Calls = {CallOp, HostCallOp, IndirectCallOp}
    ByteOperations = {MoveBytesOp, ClearBytesOp}
    Effects = Calls + ByteOperations + {StoreOp}
  var predecessors = newSeq[int](source.blocks.len)
  for predecessor in predecessors.mitems: predecessor = -1
  for owner, blk in source.blocks:
    for edge in blk.terminator.edges.indices:
      let target = int(source.edges[edge].target)
      predecessors[target] = if predecessors[target] == -1: owner else: -2
  var inherited = newSeq[bool](source.blocks.len)
  var incomingWork = newSeq[ValueId](source.blocks.len)
  for value in incomingWork.mitems: value = NoValue
  var renamed = newSeq[ValueId](source.values.len)
  for i in 0 ..< renamed.len: renamed[i] = ValueId(i)
  for i in 1 ..< source.blocks.len:
    let predecessor = predecessors[i]
    inherited[i] = predecessor >= 0 and predecessor < i and
      source.blocks[predecessor].terminator.kind in
        {JumpTerminator, BranchTerminator}
    if inherited[i]: continue
    # Joins and loop headers receive their charged work as an extra block
    # argument. Relocate existing parameters together to keep their span
    # contiguous, then redirect the original operand pool to those copies.
    let first = int32(meter.fn.values.len)
    for value in source.blocks[i].parameters.indices:
      renamed[value] = ValueId(meter.fn.values.len)
      meter.fn.values.add(source.values[value])
    incomingWork[i] = ValueId(meter.fn.values.len)
    meter.fn.values.add(IrValue(valueType:
      (if meter.workLimit > 0: Int64Type else: UInt64Type)))
    meter.fn.blocks[i].parameters = Span(first: first,
      count: source.blocks[i].parameters.count + 1)
  for i in 0 ..< source.operands.len:
    meter.fn.operands[i] = renamed[int32(source.operands[i])]
  var exits = newSeq[tuple[spent: ValueId, pending: int64]](source.blocks.len)
  for i, blk in source.blocks:
    meter.current = if i == 0: body else: int32(i)
    # Forward paths inherit deferred charges; joins receive the complete
    # counter through a block argument, including on every loop iteration.
    let predecessor = predecessors[i]
    meter.hasSpent = inherited[i] or int32(incomingWork[i]) >= 0
    meter.pendingWork = 0
    if inherited[i]:
      meter.spent = exits[predecessor].spent
      meter.pendingWork = exits[predecessor].pending
    elif meter.hasSpent:
      meter.spent = incomingWork[i]
    var start = int(blk.instructions.first)
    let finish = start + int(blk.instructions.count)
    for index in start ..< finish:
      let item = source.instructions[index]
      if item.op notin Effects and not item.volatile: continue
      # Meter a pure span together with the fee for the effect immediately
      # after it, before that effect or callback can change script state.
      # A foreign call costs one more unit, as in the interpreter.
      let foreign = item.op == HostCallOp and item.target < metering.externs.len and
        metering.externs[item.target]
      let byteCharge = item.op in ByteOperations and item.byteCount > 0
      meter.charge(int64(index - start + 1 + ord(foreign)), meter.saturated,
        publish = item.op in Calls or item.volatile or byteCharge)
      for pure in start ..< index: meter.append(source.instructions[pure])
      if byteCharge:
        # The interpreter charges the instruction first, then its bytes.
        meter.charge(int64(item.byteCount), meter.exhausted,
          publish = item.volatile)
      meter.append(item)
      if item.op in Calls or item.volatile: meter.hasSpent = false
      if item.op in Calls:
        let failure = meter.load(meter.context, offsetOf(ScriptNativeContext, failure))
        let succeeded = meter.compare(failure, meter.zero, EqualComparison)
        meter.guard(succeeded, meter.stopped)
      start = index + 1
    # Each original terminator is one work unit, like every ordinary opcode.
    # Joins and loop headers need a complete block argument. Other forward
    # paths can still defer the addition; neither transition exposes work.
    let publish = blk.terminator.kind notin {JumpTerminator, BranchTerminator}
    var materialize = false
    if not publish:
      for edge in blk.terminator.edges.indices:
        let target = int(source.edges[edge].target)
        if int32(incomingWork[target]) >= 0:
          materialize = true
          break
    meter.charge(int64(finish - start + 1), meter.saturated, publish, materialize)
    exits[i] = (meter.spent, meter.pendingWork)
    for index in start ..< finish: meter.append(source.instructions[index])
    if metering.guarded and blk.terminator.kind == ReturnTerminator:
      meter.leave(frameCharge)
    var terminator = blk.terminator
    terminator.edges.first = int32(meter.fn.edges.len)
    for index in blk.terminator.edges.indices:
      var edge = source.edges[index]
      if int32(incomingWork[int(edge.target)]) >= 0:
        doAssert meter.pendingWork == 0
        var inputs: seq[ValueId]
        for argument in edge.arguments.indices:
          inputs.add(meter.fn.operands[argument])
        inputs.add(meter.spent)
        edge.arguments = meter.arguments(inputs)
      meter.fn.edges.add(edge)
    meter.fn.blocks[meter.current].terminator = terminator

  meter.current = int32(meter.saturated)
  # Earlier unit charges in a partially affordable pure span consume the rest
  # of the budget. A rejected byte charge leaves its balance intact.
  let maximum = if meter.workLimit > 0: meter.constant(meter.workLimit)
    else: meter.maxWork
  meter.store(meter.work, maximum)
  meter.terminate(JumpTerminator, [], [meter.exhausted])
  meter.current = int32(meter.exhausted)
  let failure = meter.constant(1)
  meter.store(meter.context, failure, offsetOf(ScriptNativeContext, failure))
  meter.terminate(JumpTerminator, [], [meter.stopped])
  meter.current = int32(meter.stopped)
  if metering.guarded: meter.leave(frameCharge)
  meter.terminate(JumpTerminator, [], [refused])
  meter.current = int32(refused)
  var returns: seq[ValueId]
  for i, kind in source.signature.returns:
    let storage = if source.signature.returnStorage.len == 0: 0'i32
      else: source.signature.returnStorage[i]
    returns.add meter.constant(0, kind, storage)
  meter.terminate(ReturnTerminator, returns, [])
  # Metering splits the already arranged source blocks. Lay out the resulting
  # graph again so successful checks fall through and loop bodies stay close.
  # This changes placement only: every instruction and work charge remains.
  discard meter.fn.orderBlocks()
  move meter.fn

proc meteringKey(module: IrModule, index: int, metering: ScriptMetering): uint64 =
  ## Separates cached routines whose accounting differs for the same IR.
  result = hashIrFunction(module, index)
  template mix(value: uint64) = result = (result xor value) * 0x100000001b3'u64
  mix(cast[uint64](metering.maxWork))
  if metering.guarded: mix(1'u64 + uint64(metering.frameCharges[index]))
  for item in module.functions[index].instructions:
    if item.op == HostCallOp and item.target < metering.externs.len and
        metering.externs[item.target]:
      mix(uint64(item.target) + 1)

proc meterScriptModule*(input: IrModule, metering: ScriptMetering,
    cache: ptr Table[uint64, IrFunction] = nil): IrModule {.raises: [BackendError].} =
  ## Preserves the original module's function identities and logical work rules.
  when not defined(release) or defined(niftyVerifyIrPasses):
    verifyIr(input)
  if input.pointerBytes != 8: error("Metered native scripts require 64-bit pointers")
  result = input
  if cache == nil:
    for i, fn in input.functions:
      result.functions[i] = meterFunction(fn, metering, metering.frameCharges[i])
  else:
    for i, fn in input.functions:
      let h = input.meteringKey(i, metering)
      if h in cache[]:
        result.functions[i] = cache[].getOrDefault(h)
      else:
        let mfn = meterFunction(fn, metering, metering.frameCharges[i])
        cache[][h] = mfn
        result.functions[i] = mfn
  when not defined(release) or defined(niftyVerifyIrPasses):
    verifyIr(result)
