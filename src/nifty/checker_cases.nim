## Checks case arms and rewrites them as the if form that every later pass
## already understands. Arm facts travel on the generated conditions.

const MaxListed = 8 ## Missing values named in one error.

type CasePlan = object
  ## The values a subject can hold, and those its arms have used.
  typ: Typ              # Label type, or the union.
  path: string          # Where facts about the subject attach.
  subject: Expr         # Repeatable expression that conditions compare.
  declared, possible: seq[CaseRange]
  covered: seq[CaseRange]
  arms: seq[seq[CaseRange]]

proc applyCaseFacts(c: var Ctx, facts: CaseFacts, negated: bool) =
  ## Records what a taken or skipped arm proves about the subject.
  if facts.path == "":
    return
  for key in (if negated: facts.restKeys else: facts.hitKeys):
    c.facts[key] = Fact(lo: 1, hi: 1)
  let (hull, notZero) =
    if negated: (facts.rest, facts.restNz) else: (facts.hit, facts.hitNz)
  if facts.hitKeys.len + facts.restKeys.len == 0 and hull.lo <= hull.hi:
    c.applyCmpFact(facts.path, ">=", hull.lo)
    c.applyCmpFact(facts.path, "<=", hull.hi)
    if notZero:
      c.applyCmpFact(facts.path, "!=", 0)

proc caseText(typ: Typ, value: int64): string =
  ## Spells one value the way a label would.
  if typ.isEnum: typ.enums.names[value]
  elif typ.kind == UnionType:
    for member in typ.members:
      if member.typeId == value: return $member
    ""
  elif typ.kind == BoolType: (if value == 0: "false" else: "true")
  elif typ.dname == "char" and value in 32'i64 .. 126'i64: "'" & chr(int(value)) & "'"
  else: $value

proc caseText(typ: Typ, ranges: seq[CaseRange]): string =
  ## Lists values, one by one when each has its own name.
  var parts: seq[string]
  for r in ranges:
    if typ.isEnum:
      for value in r.lo .. r.hi: parts.add caseText(typ, value)
    elif r.lo == r.hi: parts.add caseText(typ, r.lo)
    elif r.lo == IntLow and r.hi == IntHigh: parts.add "every int"
    elif r.lo == IntLow: parts.add "everything below " & caseText(typ, r.hi + 1)
    elif r.hi == IntHigh: parts.add "everything above " & caseText(typ, r.lo - 1)
    else: parts.add caseText(typ, r.lo) & " .. " & caseText(typ, r.hi)
  if parts.len > MaxListed:
    parts = parts[0 ..< MaxListed] & @["and " & $(parts.len - MaxListed) & " more"]
  parts.join(", ")

proc hull(ranges: seq[CaseRange]): CaseRange =
  if ranges.len == 0: (1'i64, 0'i64) else: (ranges[0].lo, ranges[^1].hi)

proc caseDomain(c: var Ctx, plan: var CasePlan, subject: Expr) =
  ## Finds every value that an arm may name or must cover.
  let typ = subject.typ
  rejectOpt(typ, subject)
  var value = subject
  if value.kind == UnionProjectExpr:
    value = value.kids[0]
  plan.typ = value.typ
  case plan.typ.kind
  of UnionType:
    plan.path = c.stablePathName(value)
    for member in plan.typ.members:
      plan.declared.addRange (member.typeId, member.typeId)
      if plan.path == "" or
          plan.path & "@union" & $member.typeId notin c.facts:
        plan.possible.addRange (member.typeId, member.typeId)
  of BoolType:
    plan.declared = @[(0'i64, 1'i64)]
    plan.possible = plan.declared
  of IntType:
    plan.path = c.factName(subject)
    let fact = exprFact(subject)
    plan.possible = @[(fact.lo, fact.hi)]
    plan.declared =
      if plan.path != "" or typ.isEnum: @[(typ.rlo, typ.rhi)]
      else: plan.possible
  else:
    err(subject.line, "case needs an enum, int, char, bool or union, got " & $typ)

proc caseLabel(c: var Ctx, plan: CasePlan, label: Expr): int64 =
  ## Evaluates one constant label of the subject's type.
  if plan.typ.kind == UnionType:
    if label.kind == IdentExpr and label.sval in c.namedTypes:
      for member in plan.typ.members:
        if typeEq(member, c.namedTypes[label.sval]): return member.typeId
    err(label.line, "a label of this case must be a member type of " & $plan.typ)
  c.hintEnum(label, plan.typ)
  let typ = c.expectVal(label)
  if not typeEq(typ, plan.typ):
    err(label.line, "case label must be " & $plan.typ & ", got " & $typ)
  if typ.kind == BoolType:
    if label.kind != BoolExpr:
      err(label.line, "case label must be a constant")
    return int64(label.bval)
  let constant = c.tryConstEval(label)
  if not constant.known:
    err(label.line, "case label must be a constant")
  constant.val

proc addArm(c: var Ctx, plan: var CasePlan, labels: Expr) =
  ## Adds one arm, rejecting values that can never reach it.
  var arm: seq[CaseRange]
  for label in labels.kids:
    var item: CaseRange
    if label.kind == BinExpr and label.sval in ["..", "..<"]:
      if plan.typ.kind notin {IntType}:
        err(label.line, "a case range needs an int or enum subject")
      item = (c.caseLabel(plan, label.kids[0]), c.caseLabel(plan, label.kids[1]))
      if item.lo > item.hi or (label.sval == "..<" and item.lo == item.hi):
        err(label.line, "empty case range")
      if label.sval == "..<": dec item.hi
    else:
      item.lo = c.caseLabel(plan, label)
      item.hi = item.lo
    let repeated = overlap(plan.covered, item)
    if repeated.found:
      err(label.line, "duplicate case label: " &
        caseText(plan.typ, @[repeated.part]) & " is already handled")
    let outside = without(@[item], plan.declared)
    # Another binding of a generic may still need an arm that is dead here.
    if outside.len > 0 and c.instStack.len == 0:
      err(label.line, "unreachable case label: the value is never " &
        caseText(plan.typ, outside))
    plan.covered.addRange item
    arm.addRange item
  plan.arms.add arm

proc finishArms(c: Ctx, plan: CasePlan, line, elseLine: int, hasElse: bool) =
  ## The arms cover every possible value exactly once.
  let missing = without(plan.possible, plan.covered)
  if not hasElse and missing.len > 0:
    err(line, "case does not handle " & caseText(plan.typ, missing) &
      "; add an arm or else")
  if hasElse and (c.instStack.len == 0 or plan.typ.kind == BoolType) and
      without(plan.declared, plan.covered).len == 0:
    err(elseLine, "unreachable else: the case already handles every value")

proc armCondition(plan: CasePlan, arm, line: int,
    rest: var seq[CaseRange]): Expr =
  ## Tests one arm. `rest` holds what the earlier arms left possible.
  if plan.typ.kind == BoolType:
    # A statement passes its checked subject, an expression its own copy.
    result = plan.subject
    if plan.arms[arm][0].lo == 0:
      result = Expr(kind: NotExpr, line: line, kids: @[result])
    return
  result = caseCondition(plan.subject, plan.arms[arm],
    (if plan.typ.kind == UnionType: @[] else: plan.declared), line,
    (if plan.typ.isEnum: plan.typ else: nil))
  let facts = CaseFacts(path: plan.path)
  rest = without(rest, plan.arms[arm])
  if plan.typ.kind == UnionType:
    for member in plan.typ.members:
      let key = plan.path & "@union" & $member.typeId
      if overlap(plan.arms[arm], (member.typeId, member.typeId)).found:
        facts.restKeys.add key
      else:
        facts.hitKeys.add key
  else:
    var hit = without(plan.arms[arm], without(plan.arms[arm], plan.possible))
    if hit.len == 0: hit = plan.arms[arm] # Proven dead, like a false if.
    facts.hit = hull(hit)
    facts.hitNz = not overlap(hit, (0'i64, 0'i64)).found
    facts.rest = hull(rest)
    facts.restNz = not overlap(rest, (0'i64, 0'i64)).found
  result.caseFacts = facts

proc unionTag(value: Expr): Expr =
  Expr(kind: CallExpr, line: value.line, sval: "type", kids: @[value])

proc expandCase(c: var Ctx, s: Stmt) =
  ## Rewrites a case statement, binding its subject once when needed.
  let
    subject = s.value
    original = copyUpdateExpr(subject)
    line = s.line
  discard c.expectVal(subject)
  var plan: CasePlan
  c.caseDomain(plan, subject)
  var before: seq[Stmt]
  if plan.typ.kind == BoolType:
    # At most one condition remains, so it can hold the checked subject.
    plan.subject = subject
  elif subject.kind == IdentExpr and not subject.unwrapOpt and
      plan.typ.kind != UnionType and (subject.symKind == LocalSym or
        (subject.symKind == ParamSym and not subject.isVarParam)):
    plan.subject = original
  else:
    # One load serves every comparison. Facts still reach the original path.
    let name = c.propertyLocal()
    var init = subject
    init.checkedReceiver = true
    if plan.typ.kind == UnionType:
      if init.kind == UnionProjectExpr: init = init.kids[0]
      init.checkedReceiver = true
      init = unionTag(init)
    before.add Stmt(kind: LetStmt, line: line, name: name, init: init)
    plan.subject = propertyIdent(name, line)
  for branch in s.elifs:
    c.addArm(plan, branch.cond)
  let hasElse = s.elseBody.len > 0
  c.finishArms(plan, line, (if hasElse: s.elseBody[0].line else: line), hasElse)
  # Without an else, the last arm is what remains when the others fail.
  if not hasElse:
    s.elseBody = s.elifs.pop().body
  let chain = Stmt(kind: IfStmt, line: line, isCase: true, elifs: s.elifs,
    elseBody: s.elseBody)
  var rest = plan.possible
  for i in 0 ..< chain.elifs.len:
    chain.elifs[i].cond = armCondition(plan, i, chain.elifs[i].cond.line, rest)
  if plan.typ.kind != BoolType:
    for i, arm in plan.arms:
      for r in arm: chain.caseSegments.add (r.lo, r.hi, i)
    if hasElse:
      # Values between two union tags never occur, so gaps need no arm.
      let whole = @[hull(plan.declared)]
      for r in without(whole, plan.covered):
        chain.caseSegments.add (r.lo, r.hi, chain.elifs.len)
    chain.caseSegments.sort()
  if plan.typ.kind == BoolType:
    subject.checkedReceiver = true
    if chain.elifs.len == 0:
      before.add Stmt(kind: LetStmt, line: line, name: c.propertyLocal(),
        init: subject)
  let body = if chain.elifs.len > 0: @[chain] else: chain.elseBody
  s[] =
    if before.len == 0 and chain.elifs.len > 0: chain[]
    else: Stmt(kind: BlockStmt, line: line, isCase: chain.elifs.len > 0,
      syntheticBlock: true, body: before & body)[]

proc expandCaseExpr(c: var Ctx, e: Expr) =
  ## Rewrites a case expression as nested if expressions.
  let original = e.kids[0]
  if not stableUpdateExpr(original):
    err(e.line, "a case expression reads its subject more than once; " &
      "bind the value with let first")
  let subject = copyUpdateExpr(original)
  discard c.expectVal(subject)
  var plan: CasePlan
  c.caseDomain(plan, subject)
  plan.subject = if plan.typ.kind == UnionType: unionTag(original) else: original
  let count = (e.kids.len - 1) div 2
  var values: seq[Expr]
  for i in 0 ..< count:
    c.addArm(plan, e.kids[1 + 2 * i])
    values.add e.kids[2 + 2 * i]
  c.finishArms(plan, e.line, e.kids[^1].line, e.bval)
  var value = if e.bval: e.kids[^1] else: values.pop()
  var
    tests: seq[Expr]
    rest = plan.possible
  for i in 0 .. values.high:
    tests.add armCondition(plan, i, e.kids[1 + 2 * i].line, rest)
  for i in countdown(values.high, 0):
    value = Expr(kind: IfExpr, line: tests[i].line,
      kids: @[tests[i], values[i], value])
  e[] = value[]

proc expandEnumLoop(c: var Ctx, s: Stmt): bool =
  ## for side in Side: visits every member in declaration order.
  if s.value.kind != IdentExpr or
      not c.namedTypes.getOrDefault(s.value.sval).isEnum:
    return false
  if s.name2.len > 0:
    err(s.line, "only maps iterate with two variables (for k, v in m:)")
  let typ = c.namedTypes[s.value.sval]
  var
    name = s.name
    body = s.body
  if not name.startsWith("__discard_"):
    name = c.propertyLocal()
    body = @[Stmt(kind: LetStmt, line: s.line, name: s.name,
      init: Expr(kind: CallExpr, line: s.line, sval: s.value.sval,
        kids: @[propertyIdent(name, s.line)]))] & body
  s[] = Stmt(kind: ForStmt, line: s.line, name: name, inclusive: true, body: body,
    lo: Expr(kind: IntExpr, line: s.line),
    hi: Expr(kind: IntExpr, line: s.line, ival: typ.rhi))[]
  true

proc nameEnumIndex(c: var Ctx, s: Stmt, container: Typ) =
  ## A loop over array[Side, T] counts with an int, and its index is a Side.
  if container == nil or container.index == nil:
    return
  let name = c.propertyLocal()
  s.body = @[Stmt(kind: LetStmt, line: s.line, name: s.name,
    init: Expr(kind: CallExpr, line: s.line, sval: container.index.name,
      kids: @[propertyIdent(name, s.line)]))] & s.body
  s.name = name
