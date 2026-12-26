## Range builtins: min, max, clamp, abs, wrap, `x in lo .. hi`, RangeType(x).
## Interval arithmetic gives every int result its proven range, so a clamped
## value fits a declared range without another guard. Checked calls keep a
## reserved "@name" spelling that no later pass can mistake for a routine.

proc minF(a, b: Fact): Fact =
  Fact(lo: min(a.lo, b.lo), hi: min(a.hi, b.hi),
    notZero: a.notZero and b.notZero)

proc maxF(a, b: Fact): Fact =
  Fact(lo: max(a.lo, b.lo), hi: max(a.hi, b.hi),
    notZero: a.notZero and b.notZero)

proc rangeCallFact(name: string, a: seq[Fact]): tuple[ok: bool, f: Fact] =
  ## The result range of a builtin call, or not ok without its proof.
  case name
  of "@min": (true, minF(a[0], a[1]))
  of "@max": (true, maxF(a[0], a[1]))
  of "@clamp": (true, minF(maxF(a[0], a[1]), a[2]))
  of "@as": (true, a[0])
  of "@abs":
    let x = a[0]
    if x.lo == IntLow: (false, fullFact())
    elif x.lo >= 0: (true, x)
    elif x.hi <= 0: (true, Fact(lo: -x.hi, hi: -x.lo, notZero: x.notZero))
    else: (true, Fact(lo: 0, hi: max(-x.lo, x.hi), notZero: x.notZero))
  of "@wrap":
    let (x, size) = (a[0], a[1])
    if size.lo <= 0: (false, fullFact())
    elif x.lo >= 0 and x.hi < size.lo: (true, x) # already inside
    else:
      let hi = size.hi - 1
      (true, Fact(lo: 0, hi: if x.lo >= 0: min(hi, x.hi) else: hi))
  else: (false, fullFact())

proc upperBounds(e: Expr): seq[Expr] =
  ## Expressions that a min, max or clamp result can never exceed.
  proc larger(a, b: Expr): seq[Expr] =
    ## A bound of one side holds for the maximum if the other fits below it.
    for (side, other) in [(a, b), (b, a)]:
      for bound in upperBounds(side):
        if exprFact(other).hi <= exprFact(bound).lo:
          result.add bound
  if e.kind != CallExpr: @[e]
  else:
    case e.sval
    of "@as": upperBounds(e.kids[0])
    of "@min": upperBounds(e.kids[0]) & upperBounds(e.kids[1])
    of "@max": larger(e.kids[0], e.kids[1])
    of "@clamp": upperBounds(e.kids[2]) & larger(e.kids[0], e.kids[1])
    else: @[]

proc namesRange(c: Ctx, e: Expr): bool =
  ## Does this expression name an int range type instead of a value?
  if e.kind != IdentExpr: false
  elif e.sval in c.namedTypes:
    let t = c.namedTypes[e.sval]
    t.kind == IntType and not t.opt
  else: e.sval in hardwareInts and not c.isDeclared(e.sval)

proc rangeNamed(c: Ctx, e: Expr): Typ =
  if e.sval in c.namedTypes: c.namedTypes[e.sval] else: hardwareInt(e.sval)

proc callBounds(c: Ctx, e: Expr, name = ""): seq[Expr] =
  ## The upper bounds that evaluating the call, or storing it in `name`,
  ## leaves unchanged.
  var touched: HashSet[string]
  c.collectAssignedExpr(e, touched)
  touched.incl name
  touched = c.withOtherNames(touched)
  for bound in upperBounds(e):
    var stable = true
    for changed in touched:
      if containsIdent(bound, changed): stable = false
    if stable: result.add bound

proc declRangeCall(c: Ctx, e: Expr, loopVar: string, loopFact: Fact):
    tuple[ok: bool, f: Fact] =
  ## The declared-range interval of a call that may not be checked yet.
  let target =
    if e.sval == "@clamp" and e.kids.len == 2: e.kids[1]
    else: Expr(kind: IdentExpr, sval: e.sval)
  if c.namesRange(target):
    return (true, typeFact(c.rangeNamed(target)))
  let count = case e.sval
    of "@abs", "@as": 1
    of "@min", "@max", "@wrap": 2
    of "@clamp": 3
    else: -1
  if e.kids.len != count:
    return (false, fullFact())
  var facts: seq[Fact]
  for k in e.kids:
    let f = c.declFact(k, loopVar, loopFact)
    if not f.ok:
      return
    facts.add f.f
  rangeCallFact(e.sval, facts)

proc rangeEnds(t: Typ, line: int): seq[Expr] =
  for value in [t.rlo, t.rhi]:
    result.add Expr(kind: IntExpr, line: line, ival: value)

proc isFloatLit(e: Expr): bool =
  e.kind == FloatExpr or (e.kind == NegExpr and e.kids[0].kind == FloatExpr)

proc checkRangeConversion(c: var Ctx, e: Expr): Typ =
  ## RangeType(x): the ordinary store proof, giving a value of that type.
  let target = Expr(kind: IdentExpr, sval: e.sval)
  let typ = c.rangeNamed(target)
  if e.kids.len != 1:
    err(e.line, e.sval & "(x) takes exactly one argument")
  let x = e.kids[0]
  let t = c.expectVal(x)
  rejectOpt(t, x)
  if t.kind != IntType:
    err(e.line, e.sval & "(x) converts ints, got " & $t &
      (if t.kind == FloatType: "; use .toInt first" else: ""))
  if not exprFact(x).fits(typ):
    err(e.line, "cannot prove value (" & rangeStr(exprFact(x)) & ") fits " &
      e.sval & " (" & rangeStr(typeFact(typ)) & "); guard it first or use clamp(" &
      (if x.kind == IdentExpr: x.sval else: "x") & ", " & e.sval & ")")
  e.sval = "@as"
  e.typ = typ
  e.setFact exprFact(x)
  typ

proc checkRangeCall(c: var Ctx, e: Expr): Typ =
  let name = e.sval[1 .. ^1]
  if name == "as":
    # Checked before: prove it again, since the operand's facts can change.
    discard c.expectVal(e.kids[0])
    if not exprFact(e.kids[0]).fits(e.typ):
      err(e.line, "cannot prove value (" & rangeStr(exprFact(e.kids[0])) &
        ") fits " & $e.typ & "; guard or clamp first")
    e.setFact exprFact(e.kids[0])
    return e.typ
  if name == "clamp" and e.kids.len == 2 and c.namesRange(e.kids[1]):
    # clamp(x, RangeType) is clamp(x, lo, hi) typed as RangeType.
    let typ = c.rangeNamed(e.kids[1])
    e.kids = @[Expr(kind: CallExpr, line: e.line, sval: "@clamp",
      kids: @[e.kids[0]] & rangeEnds(typ, e.line))]
    e.sval = "@as"
    e.typ = typ
    discard c.expectVal(e.kids[0])
    if e.kids[0].typ.kind != IntType:
      err(e.line, "clamp to an int range type needs an int")
    e.setFact exprFact(e.kids[0])
    return typ
  let (count, form) = case name
    of "abs": (1, "abs(x) takes exactly one argument")
    of "min", "max": (2, name & "(a, b) takes exactly two arguments")
    of "wrap": (2, "wrap(x, size) takes exactly two arguments")
    else: (3, "clamp takes (x, lo, hi) or (x, RangeType)")
  if e.kids.len != count:
    err(e.line, form)
  for k in e.kids:
    rejectOpt(c.expectVal(k), k)
  # Float literals take the width of the first argument that has one.
  var want = e.kids[0].typ
  for k in e.kids:
    if not isFloatLit(k):
      want = k.typ
      break
  let label = if name in ["in", "in<"]: "in" else: name
  for k in e.kids:
    if k.typ.isEnum and (label != "in" or not typeEq(k.typ, e.kids[0].typ)) or
        label == "in" and e.kids[0].typ.isEnum and not k.typ.isEnum:
      err(e.line, "'" & label & "' cannot take " & $e.kids[0].typ &
        (if typeEq(k.typ, e.kids[0].typ): "" else: " with " & $k.typ) &
        "; enums only belong to their own type, so convert with int(x)")
    if k.typ.kind notin {IntType, FloatType}:
      err(e.line, "'" & label & "' needs int or float operands, got " & $k.typ)
    let mixed = k.typ.kind != want.kind or
      (want.kind == FloatType and not coerceFloatLit(k, want) and
        k.typ.width != want.width)
    if mixed:
      err(e.line, "'" & label & "' cannot mix " & $want & " and " & $k.typ &
        "; convert explicitly (float64(x), float32(x), or x.toInt)")
  if label == "in":
    e.typ = Typ(kind: BoolType)
    return e.typ
  if want.kind == FloatType:
    if name == "wrap":
      err(e.line, "wrap(x, size) needs ints, got " & $want)
    e.typ = want
    return want
  var facts: seq[Fact]
  for k in e.kids:
    facts.add exprFact(k)
  let r = rangeCallFact(e.sval, facts)
  if not r.ok:
    if name == "abs":
      err(e.line, "cannot prove abs does not overflow: the value may be " &
        "the smallest int64; clamp or guard first")
    err(e.line, "cannot prove the wrap size is positive (size is " &
      rangeStr(facts[1]) & "); guard > 0 first")
  if name == "clamp" and facts[1].lo > facts[2].hi:
    err(e.line, "clamp bounds are reversed: " & rangeStr(facts[1]) &
      " is above " & rangeStr(facts[2]))
  e.typ = intType()
  e.setFact r.f
  e.typ
