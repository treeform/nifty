## Pure divergent programs for packet execution experiments.
import nifty/backend/[irs, irpackets]

proc args(f: var IrFunction, values: openArray[ValueId]): Span =
  result = Span(first: int32(f.operands.len), count: int32(values.len))
  f.operands.add(values)

proc newBlock(f: var IrFunction, kinds: openArray[IrType] = []): seq[ValueId] =
  let first = int32(f.values.len)
  for kind in kinds:
    result.add(ValueId(f.values.len))
    f.values.add(IrValue(valueType: kind))
  f.blocks.add(IrBlock(parameters: Span(first: first, count: int32(kinds.len)),
    instructions: Span(first: int32(f.instructions.len))))

proc emit(f: var IrFunction, op: IrOpcode, values: openArray[ValueId],
    kind = Float32Type, bits = 0'u64, target = 0'i32,
    comparison = LessComparison): ValueId =
  result = ValueId(f.values.len)
  f.values.add(IrValue(valueType: kind))
  f.instructions.add(IrInstruction(op: op, arguments: f.args(values),
    results: Span(first: int32(result), count: 1), bits: bits,
    target: target, comparison: comparison))
  inc f.blocks[^1].instructions.count

proc edge(f: var IrFunction, target: int, values: openArray[ValueId]): int32 =
  result = int32(f.edges.len)
  f.edges.add(IrEdge(target: BlockId(target), arguments: f.args(values)))

proc branch(f: var IrFunction, condition: ValueId, yes, no: int,
    a: openArray[ValueId] = [], b: openArray[ValueId] = []) =
  let first = f.edge(yes, a)
  discard f.edge(no, b)
  f.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
    arguments: f.args([condition]), edges: Span(first: first, count: 2))

proc jump(f: var IrFunction, target: int, values: openArray[ValueId]) =
  f.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(first: f.edge(target, values), count: 1))

proc finish(f: var IrFunction, value: ValueId) =
  f.blocks[^1].terminator = IrTerminator(kind: ReturnTerminator,
    arguments: f.args([value]))

proc routine(name: string): IrFunction =
  result = IrFunction(name: name, directOnly: true, failureMode: NoFailCall,
    signature: IrSignature(parameters: @[AddressType, Float32Type],
      returns: @[Float32Type]))
  discard result.newBlock(result.signature.parameters)

proc branchFixture*(mode = 0, comparison = LessComparison): IrModule =
  ## mode 0: non-layout-order diamond, float/bool phis, nested branch and calls.
  ## mode 1: different early returns. mode 2: parallel edges to the same block.
  ## mode 3: a loop to refuse. mode 4: a memory load to refuse.
  result = IrModule(pointerBytes: 8, functions: @[floatMap(1)])
  var f = routine("divergentMain")
  let
    ctx = ValueId(0)
    x = ValueId(1)
    zero = f.emit(ConstantOp, [])
    yes = f.emit(ConstantOp, [], BoolType, bits = 1)
    no = f.emit(ConstantOp, [], BoolType)
    condition = f.emit(CompareOp, [x, zero], BoolType, comparison = comparison)
  if mode == 4:
    discard f.emit(LoadOp, [ctx])
    f.instructions[^1].alignment = 1
  if mode == 2:
    let negative = f.emit(NegateOp, [x])
    f.branch(condition, 1, 1, [negative, yes], [x, no])
    let phi = f.newBlock([Float32Type, BoolType])
    let value = f.emit(SelectOp, [phi[1], phi[0], x])
    f.finish(value)
  else:
    f.branch(condition, 3, 1)
    discard f.newBlock() # 1: alternate path, before the join in physical order
    let
      one = f.emit(ConstantOp, [], bits = uint64(cast[uint32](1'f32)))
      reciprocal = f.emit(DivideOp, [one, x])
    f.jump(2, [reciprocal, no])
    let phi = f.newBlock([Float32Type, BoolType]) # 2: join, before block 3
    let
      a = f.emit(AndOp, [phi[1], yes], BoolType)
      b = f.emit(OrOp, [a, no], BoolType)
      c = f.emit(NotOp, [b], BoolType)
      d = f.emit(XorOp, [c, yes], BoolType)
      e = f.emit(SelectOp, [condition, d, no], BoolType)
      predicate = f.emit(CompareOp, [e, yes], BoolType, comparison = EqualComparison)
      chosen = f.emit(SelectOp, [predicate, phi[0], x])
      next = f.emit(CallOp, [ctx, chosen], target = 2)
    if mode == 3: f.jump(2, [next, e])
    else: f.branch(predicate, 4, 5)
    discard f.newBlock() # 3: initial true path
    let negated = f.emit(NegateOp, [x])
    if mode == 1: f.finish(negated)
    else:
      let called = f.emit(CallOp, [ctx, negated], target = 2)
      f.jump(2, [called, yes])
    discard f.newBlock() # 4: second-level true return
    f.finish(next)
    discard f.newBlock() # 5: second-level false return
    let negatedNext = f.emit(NegateOp, [next])
    f.finish(negatedNext)
  # Unreachable pure code must not affect returned lanes or require masks.
  discard f.newBlock()
  let dead = f.emit(ConstantOp, [], bits = uint64(cast[uint32](999'f32)))
  f.finish(dead)
  result.functions.add(f)
  var helper = routine("squareBias")
  let
    squared = helper.emit(MultiplyOp, [ValueId(1), ValueId(1)])
    bias = helper.emit(ConstantOp, [], bits = uint64(cast[uint32](0.25'f32)))
    answer = helper.emit(AddOp, [squared, bias])
  if mode == 1:
    let condition = helper.emit(CompareOp, [ValueId(1), bias], BoolType)
    helper.branch(condition, 1, 2)
    discard helper.newBlock()
    let negated = helper.emit(NegateOp, [answer])
    helper.finish(negated)
    discard helper.newBlock()
    helper.finish(answer)
  else: helper.finish(answer)
  result.functions.add(helper)
