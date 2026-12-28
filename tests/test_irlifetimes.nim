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

block:
  # Call-free blocks separate calls with different live sets. Invoke results
  # must not cross their own call, while a later ordinary call can keep them.
  for call in [CallOp, HostCallOp, IndirectCallOp]:
    for invoke in [InvokeTerminator, InvokeHostTerminator]:
      var function: IrFunction
      for i in 0 .. 131:
        function.values.add(IrValue(valueType:
          if i == 0: AddressType
          elif i in [65, 130]: Float64Type
          else: Int64Type))
      function.open()
      function.blocks[0].parameters = Span(count: 130)
      function.store(129)
      function.jump(1)
      function.open()
      let firstCall = function.instructions.len
      function.instructions.add(IrInstruction(op: call, cold: true,
        arguments: function.operands([0, 129]),
        results: Span(first: 130, count: 1)))
      inc function.blocks[^1].instructions.count
      function.store(65)
      function.jump(2)
      function.open()
      function.store(130)
      function.jump(3)
      function.open()
      function.blocks[^1].terminator = IrTerminator(kind: invoke,
        arguments: function.operands([130]),
        results: Span(first: 131, count: 1),
        edges: Span(first: int32(function.edges.len), count: 2))
      function.edges.add([IrEdge(target: BlockId(4)),
        IrEdge(target: BlockId(5))])
      function.open()
      let secondCall = function.instructions.len
      function.instructions.add(IrInstruction(op: HostCallOp,
        arguments: function.operands([127])))
      inc function.blocks[^1].instructions.count
      function.store(131)
      function.store(128)
      function.blocks[^1].terminator.kind = ReturnTerminator
      function.open()
      function.store(127)
      function.blocks[^1].terminator.kind = ReturnTerminator

      let live = function.analyzeLiveness()
      let crossing = function.liveAcrossCalls(live)
      let filtered = function.liveAcrossCalls(live, ignoreColdFloatCalls = true)
      for value in 0 ..< function.values.len:
        doAssert crossing[value] == (value in [0, 65, 127, 128, 131])
        doAssert filtered[value] == (value in [0, 127, 128, 131])
      let through = function.liveThroughCalls(live)
      for index, values in through:
        var actual: seq[int]
        for value in values:
          actual.add(int(int32(value)))
        if index == firstCall:
          doAssert actual == @[0, 65, 127, 128]
        elif index == secondCall:
          doAssert actual == @[0, 128, 131]
        else:
          doAssert actual.len == 0

block:
  # Sparse definitions straddle word boundaries. Killing the two call results
  # empties a middle active word before the last one; later blocks reuse both.
  var function: IrFunction
  for value in 0 .. 129:
    function.values.add(IrValue(valueType:
      if value == 0: AddressType else: Int64Type))
  function.open()
  function.blocks[0].parameters = Span(count: 1)
  function.instructions.add(IrInstruction(op: CallOp,
    results: Span(first: 127, count: 2)))
  function.instructions.add(IrInstruction(op: AddOp,
    arguments: function.operands([127, 128]),
    results: Span(first: 65, count: 1)))
  function.blocks[^1].instructions.count = 2
  function.store(65)
  function.jump(1)
  for value in [64, 129]:
    function.open()
    function.instructions.add(IrInstruction(op: ConstantOp,
      results: Span(first: int32(value), count: 1)))
    inc function.blocks[^1].instructions.count
    function.store(value)
    if value == 64:
      function.jump(2)
    else:
      function.blocks[^1].terminator.kind = ReturnTerminator
  let analysis = function.analyzeLiveness()
  let conflicts = function.interference(analysis)
  for left in 0 ..< function.values.len:
    for right in 0 ..< function.values.len:
      let pair = (min(left, right), max(left, right))
      let expected = pair in [(0, 64), (0, 65), (0, 127), (0, 128),
        (0, 129), (127, 128)]
      let actual = (conflicts[left * analysis.words + right div 64] and
        (1'u64 shl (right mod 64))) != 0
      doAssert actual == expected

  # Fixed values can be omitted even when they share a word or a multi-result
  # definition with a register value. The remaining conflicts stay exact.
  for omitted in [@[0], @[65, 127], @[64, 128, 129], @[0, 64, 65, 127, 128, 129]]:
    var excluded = newSeq[bool](function.values.len)
    for value in omitted: excluded[value] = true
    let filtered = function.interference(analysis, excluded)
    for left in 0 ..< function.values.len:
      for right in 0 ..< function.values.len:
        let pair = (min(left, right), max(left, right))
        let expected = not excluded[left] and not excluded[right] and
          pair in [(0, 64), (0, 65), (0, 127), (0, 128), (0, 129), (127, 128)]
        let actual = (filtered[left * analysis.words + right div 64] and
          (1'u64 shl (right mod 64))) != 0
        doAssert actual == expected

echo "IR liveness propagation tests passed"
