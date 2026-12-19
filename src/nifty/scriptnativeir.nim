## Inserts embedded-script work accounting before emitting native code.
import std/tables
import backend/[common, context, irs, ircache]
when not defined(release) or defined(niftyVerifyIrPasses):
  import backend/irchecks

type
  ScriptNativeContext* = object
    prefix*: RuntimeContext
    work*: ptr int64
    maxWork*: int64
    failure*: int64 ## 0 succeeds, 1 exhausts work, 2 propagates a callback error.
    user*: pointer

  Meter = object
    fn: IrFunction
    current: int32
    context, work, maxWork, zero: ValueId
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

proc charge(meter: var Meter, cost: int64, failed: BlockId) =
  let spent = meter.load(meter.work)
  let amount = meter.constant(cost)
  let available = meter.define(IrInstruction(op: SubtractOp),
    [meter.maxWork, spent], Int64Type)
  let enough = meter.compare(available, amount, GreaterEqualComparison)
  meter.guard(enough, failed)
  let charged = meter.define(IrInstruction(op: AddOp), [spent, amount], Int64Type)
  meter.store(meter.work, charged)

proc meterFunction(source: IrFunction): IrFunction {.raises: [BackendError].} =
  var meter = Meter(fn: source)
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
  meter.maxWork = meter.load(meter.context, offsetOf(ScriptNativeContext, maxWork),
    volatile = false)
  meter.zero = meter.constant(0)
  meter.exhausted = meter.newBlock()
  meter.saturated = meter.newBlock()
  meter.stopped = meter.newBlock()
  const
    Calls = {CallOp, HostCallOp, IndirectCallOp}
    ByteOperations = {MoveBytesOp, ClearBytesOp}
    Effects = Calls + ByteOperations + {StoreOp}
  for i, blk in source.blocks:
    meter.current = int32(i)
    var start = int(blk.instructions.first)
    let finish = start + int(blk.instructions.count)
    for index in start ..< finish:
      let item = source.instructions[index]
      if item.op notin Effects and not item.volatile: continue
      # Meter a pure span together with the fee for the effect immediately
      # after it, before that effect or callback can change script state.
      meter.charge(int64(index - start + 1), meter.saturated)
      for pure in start ..< index: meter.append(source.instructions[pure])
      if item.op in ByteOperations and item.byteCount > 0:
        # The interpreter charges the instruction first, then its bytes.
        meter.charge(int64(item.byteCount), meter.exhausted)
      meter.append(item)
      if item.op in Calls:
        let failure = meter.load(meter.context, offsetOf(ScriptNativeContext, failure))
        let succeeded = meter.compare(failure, meter.zero, EqualComparison)
        meter.guard(succeeded, meter.stopped)
      start = index + 1
    # Each original terminator is one work unit, like every ordinary opcode.
    meter.charge(int64(finish - start + 1), meter.saturated)
    for index in start ..< finish: meter.append(source.instructions[index])
    meter.fn.blocks[meter.current].terminator = blk.terminator

  meter.current = int32(meter.saturated)
  # Earlier unit charges in a partially affordable pure span consume the rest
  # of the budget. A rejected byte charge leaves its balance intact.
  meter.store(meter.work, meter.maxWork)
  meter.terminate(JumpTerminator, [], [meter.exhausted])
  meter.current = int32(meter.exhausted)
  let failure = meter.constant(1)
  meter.store(meter.context, failure, offsetOf(ScriptNativeContext, failure))
  meter.terminate(JumpTerminator, [], [meter.stopped])
  meter.current = int32(meter.stopped)
  var returns: seq[ValueId]
  for i, kind in source.signature.returns:
    let storage = if source.signature.returnStorage.len == 0: 0'i32
      else: source.signature.returnStorage[i]
    returns.add meter.constant(0, kind, storage)
  meter.terminate(ReturnTerminator, returns, [])
  move meter.fn

proc meterScriptModule*(input: IrModule,
    cache: ptr Table[uint64, IrFunction] = nil): IrModule {.raises: [BackendError].} =
  ## Preserves the original module's function identities and logical work rules.
  when not defined(release) or defined(niftyVerifyIrPasses):
    verifyIr(input)
  if input.pointerBytes != 8: error("Metered native scripts require 64-bit pointers")
  result = input
  if cache == nil:
    for i, fn in input.functions:
      result.functions[i] = meterFunction(fn)
  else:
    for i, fn in input.functions:
      let h = hashIrFunction(input, i)
      if h in cache[]:
        result.functions[i] = cache[].getOrDefault(h)
      else:
        let mfn = meterFunction(fn)
        cache[][h] = mfn
        result.functions[i] = mfn
  when not defined(release) or defined(niftyVerifyIrPasses):
    verifyIr(result)
