## Checks that block layout keeps loops contiguous and exits out of them.
## Run: nim r tests/test_irorders.nim
import nifty/backend/[irs, irchecks, irorders]

proc routine(): IrFunction =
  ## Creates a routine whose blocks each start with an identifying constant.
  result = IrFunction(name: "order", failureMode: NoFailCall,
    signature: IrSignature(parameters: @[AddressType]))
  result.values.add(IrValue(valueType: AddressType))

proc open(function: var IrFunction): ValueId =
  ## Starts the next block and tags it with its original index.
  let tag = uint64(function.blocks.len)
  function.blocks.add(IrBlock(
    parameters: Span(count: (if tag == 0: 1 else: 0)),
    instructions: Span(first: int32(function.instructions.len), count: 1)))
  result = ValueId(function.values.len)
  function.values.add(IrValue(valueType: BoolType))
  function.instructions.add(IrInstruction(op: ConstantOp, bits: tag,
    alignment: 1, location: NoLocation,
    results: Span(first: int32(result), count: 1),
    arguments: Span(first: int32(function.operands.len))))

proc jump(function: var IrFunction, target: int) =
  function.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    location: NoLocation,
    edges: Span(first: int32(function.edges.len), count: 1))
  function.edges.add(IrEdge(target: BlockId(target)))

proc branch(function: var IrFunction, condition: ValueId, yes, no: int) =
  function.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
    location: NoLocation,
    arguments: Span(first: int32(function.operands.len), count: 1),
    edges: Span(first: int32(function.edges.len), count: 2))
  function.operands.add(condition)
  function.edges.add([IrEdge(target: BlockId(yes)), IrEdge(target: BlockId(no))])

proc leave(function: var IrFunction) =
  function.blocks[^1].terminator = IrTerminator(kind: ReturnTerminator,
    location: NoLocation)

proc layout(function: IrFunction): seq[int] =
  ## Lists original block indices in their final order.
  for data in function.blocks:
    result.add(int(function.instructions[data.instructions.first].bits))

proc ordered(function: var IrFunction): seq[int] =
  var module = IrModule(pointerBytes: 8, functions: @[function])
  verifyIr(module)
  discard module.functions[0].orderBlocks()
  verifyIr(module)
  module.functions[0].layout()

block:
  # A checked loop body: the failing exits are written first, as lowering does.
  var function = routine()
  var c = function.open()         # 0: entry
  function.jump(1)
  c = function.open()             # 1: loop test
  function.branch(c, 2, 9)
  c = function.open()             # 2: bounds check, failing edge first
  function.branch(c, 3, 4)
  discard function.open()         # 3: failure
  function.leave()
  c = function.open()             # 4: two-way body
  function.branch(c, 5, 7)
  c = function.open()             # 5: checked arm, failing edge first
  function.branch(c, 6, 8)
  discard function.open()         # 6: failure inside one arm
  function.leave()
  discard function.open()         # 7: other arm
  function.jump(8)
  discard function.open()         # 8: latch
  function.jump(1)
  discard function.open()         # 9: normal exit
  function.leave()
  let order = function.ordered()
  doAssert order.len == 10
  var position: array[10, int]
  for index, owner in order:
    position[owner] = index
  # The loop occupies one contiguous range starting at its header.
  let body = [1, 2, 4, 5, 7, 8]
  for owner in body:
    doAssert position[owner] >= position[1] and
      position[owner] < position[1] + body.len, $order
  # Passing checks fall through to the next block of work.
  doAssert position[4] == position[2] + 1, $order
  doAssert position[5] == position[4] + 1, $order
  # Every exit follows the loop.
  for owner in [3, 6, 9]:
    doAssert position[owner] >= position[1] + body.len, $order

block:
  # An inner loop stays inside its outer loop, and its exit follows it.
  var function = routine()
  var c = function.open()         # 0
  function.jump(1)
  c = function.open()             # 1: outer test
  function.branch(c, 2, 6)
  c = function.open()             # 2: inner test, exit edge first
  function.branch(c, 5, 3)
  c = function.open()             # 3: inner body with a failing exit
  function.branch(c, 7, 4)
  discard function.open()         # 4: inner latch
  function.jump(2)
  discard function.open()         # 5: outer latch
  function.jump(1)
  discard function.open()         # 6: normal exit
  function.leave()
  discard function.open()         # 7: failure
  function.leave()
  let order = function.ordered()
  doAssert order == @[0, 1, 2, 3, 4, 5, 6, 7] or
    order == @[0, 1, 2, 3, 4, 5, 7, 6], $order

block:
  # Straight-line code prefers the path that keeps working over an early exit.
  var function = routine()
  var c = function.open()         # 0
  function.branch(c, 1, 2)
  discard function.open()         # 1: early failure
  function.leave()
  discard function.open()         # 2: work
  function.jump(3)
  discard function.open()         # 3
  function.leave()
  doAssert function.ordered() == @[0, 2, 3, 1]

block:
  # Both arms enter a join. An edge back into one arm does not make that
  # arm a natural-loop header, because it does not dominate the join.
  var function = routine()
  var c = function.open()         # 0
  function.branch(c, 1, 2)
  discard function.open()         # 1
  function.jump(3)
  discard function.open()         # 2
  function.jump(3)
  c = function.open()             # 3
  function.branch(c, 1, 4)
  discard function.open()         # 4
  function.leave()
  discard function.open()         # 5: unreachable self-loop
  function.jump(5)
  doAssert function.loopDepths() == @[0'i32, 0, 0, 0, 0, 0]
  discard function.ordered()

block:
  # Multiple latches belong to one loop; a self-loop adds a nested level.
  var function = routine()
  discard function.open()         # 0
  function.jump(1)
  var c = function.open()         # 1
  function.branch(c, 2, 3)
  discard function.open()         # 2: first latch
  function.jump(1)
  c = function.open()             # 3: inner self-loop
  function.branch(c, 3, 4)
  discard function.open()         # 4: second latch
  function.jump(1)
  doAssert function.loopDepths() == @[0'i32, 1, 1, 2, 1]
  discard function.ordered()

echo "IR block order tests passed"
