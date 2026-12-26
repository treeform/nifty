## Lowers the checked range builtins to comparisons and typed choices, so every
## backend and the interpreter agree and scripts bill the same work.

proc choose(g: var Lower, cond, yes, no: ValueId): ValueId =
  g.emit(IrInstruction(op: SelectOp), [cond, yes, no], g.kind(yes))

proc limit(g: var Lower, op: IrComparison, a, b: ValueId): ValueId =
  ## Min or max: b when it wins or when a is NaN, otherwise a.
  result = g.choose(g.compare(op, b, a), b, a)
  if g.kind(a) in {Float32Type, Float64Type}:
    result = g.choose(g.compare(NotEqualComparison, a, a), b, result)

proc rangeCall(g: var Lower, e: Expr): ValueId =
  ## Every argument is evaluated once, left to right.
  var v: seq[ValueId]
  for k in e.kids:
    v.add g.expression(k)
  case e.sval
  of "@min": g.limit(LessComparison, v[0], v[1])
  of "@max": g.limit(GreaterComparison, v[0], v[1])
  of "@clamp":
    g.limit(LessComparison, g.limit(GreaterComparison, v[0], v[1]), v[2])
  of "@abs":
    # Subtracting from zero also turns -0.0 into 0.0.
    let zero = g.constant(0, g.kind(v[0]))
    g.choose(g.compare(LessEqualComparison, v[0], zero),
      g.binary(SubtractOp, zero, v[0]), v[0])
  of "@wrap":
    if e.kids[0].rlo >= 0:
      g.convert(g.binary(RemainderOp, g.convert(v[0], UInt64Type),
        g.convert(v[1], UInt64Type)), Int64Type)
    else:
      let rest = g.binary(RemainderOp, v[0], v[1])
      g.choose(g.compare(LessComparison, rest, g.constant(0)),
        g.binary(AddOp, rest, v[1]), rest)
  of "@in", "@in<":
    let above = g.compare(GreaterEqualComparison, v[0], v[1])
    g.binary(AndOp, above, g.compare(
      if e.sval == "@in": LessEqualComparison else: LessComparison, v[0], v[2]))
  else: v[0] # "@as": the proof already happened.
