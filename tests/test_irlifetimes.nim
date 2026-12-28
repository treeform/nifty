## Checks liveness propagation across word boundaries, joins and cycles.
import nifty/backend/[irs, irlifetimes]

proc operands(function: var IrFunction, values: openArray[int]): Span =
  result = Span(first: int32(function.operands.len), count: int32(values.len))
  for value in values:
    function.operands.add(ValueId(value))

proc open(function: var IrFunction) =
  function.blocks.add(IrBlock(instructions:
    Span(first: int32(function.instructions.len))))

proc store(function: var IrFunction, value: int) =
  function.instructions.add(IrInstruction(op: StoreOp,
    arguments: function.operands([0, value])))
  inc function.blocks[^1].instructions.count

proc branch(function: var IrFunction, yes, no: int) =
  function.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
    arguments: function.operands([1]),
    edges: Span(first: int32(function.edges.len), count: 2))
  function.edges.add([IrEdge(target: BlockId(yes)), IrEdge(target: BlockId(no))])

proc jump(function: var IrFunction, target: int) =
  function.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(first: int32(function.edges.len), count: 1))
  function.edges.add(IrEdge(target: BlockId(target)))

block:
  var function: IrFunction
  for i in 0 .. 130:
    function.values.add(IrValue(valueType:
      if i == 0: AddressType elif i == 1: BoolType else: Int64Type))
  function.open()                       # 0: defines all incoming arguments
  function.blocks[0].parameters = Span(count: 130)
  function.branch(1, 2)
  function.open()                       # 1: duplicate successor edges
  function.store(65)
  function.branch(3, 3)
  function.open()                       # 2: joins the other arm
  function.store(127)
  function.jump(3)
  function.open()                       # 3: definition kills a live-out value
  function.instructions.add(IrInstruction(op: AddOp,
    arguments: function.operands([65, 129]),
    results: Span(first: 130, count: 1)))
  inc function.blocks[^1].instructions.count
  function.branch(3, 4)
  function.open()                       # 4: needs the loop's result
  function.store(130)
  function.blocks[^1].terminator.kind = ReturnTerminator
  function.open()                       # 5: unreachable component still analyzed
  function.store(128)
  function.jump(5)
  function.open()                       # 6: no uses and no successors
  function.blocks[^1].terminator.kind = ReturnTerminator

  let live = function.analyzeLiveness()
  doAssert live.words == 3
  let incoming = [@[], @[0, 1, 65, 129], @[0, 1, 65, 127, 129],
    @[0, 1, 65, 129], @[0, 130], @[0, 128], @[]]
  let outgoing = [@[0, 1, 65, 127, 129], @[0, 1, 65, 129],
    @[0, 1, 65, 129], @[0, 1, 65, 129, 130], @[], @[0, 128], @[]]
  for owner in 0 ..< function.blocks.len:
    for value in 0 ..< function.values.len:
      doAssert live.contains(owner, ValueId(value)) == (value in incoming[owner])
      doAssert live.contains(owner, ValueId(value), outgoing = true) ==
        (value in outgoing[owner])

block:
  for function in [IrFunction(), IrFunction(blocks: @[
      IrBlock(terminator: IrTerminator(kind: ReturnTerminator))])]:
    let live = function.analyzeLiveness()
    doAssert live.words == 0
    doAssert live.liveIn.len == 0 and live.liveOut.len == 0
    doAssert live.ranges.len == 0

echo "IR liveness propagation tests passed"
