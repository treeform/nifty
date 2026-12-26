## Turns case arms into ordinary comparisons, and long chains into trees.
import std/algorithm
import types, assignmentupdates

const TreeArms = 8
  ## A chain this long costs more comparisons than a balanced tree.

proc addRange*(ranges: var seq[CaseRange], item: CaseRange) =
  ## Keeps disjoint ranges sorted and joins neighbours. The item is new, so
  ## neither neighbour can end or start at the edge that is extended by one.
  let at = ranges.lowerBound(item)
  let
    joinsLeft = at > 0 and ranges[at - 1].hi + 1 == item.lo
    joinsRight = at < ranges.len and item.hi + 1 == ranges[at].lo
  if joinsLeft and joinsRight:
    ranges[at - 1].hi = ranges[at].hi
    ranges.delete(at)
  elif joinsLeft: ranges[at - 1].hi = item.hi
  elif joinsRight: ranges[at].lo = item.lo
  else: ranges.insert(item, at)

proc overlap*(ranges: seq[CaseRange], item: CaseRange): tuple[found: bool,
    part: CaseRange] =
  ## Finds the first values of `item` that are already present.
  for r in ranges:
    if r.lo <= item.hi and item.lo <= r.hi:
      return (true, (max(r.lo, item.lo), min(r.hi, item.hi)))

proc without*(domain, removed: seq[CaseRange]): seq[CaseRange] =
  ## Subtracts sorted disjoint ranges.
  for d in domain:
    var
      lo = d.lo
      done = false
    for r in removed:
      if r.hi < lo: continue
      if r.lo > d.hi: break
      if r.lo > lo: result.add (lo, r.lo - 1)
      if r.hi >= d.hi:
        done = true
        break
      lo = r.hi + 1
    if not done: result.add (lo, d.hi)

proc constant(value: int64, line: int, typ: Typ): Expr =
  Expr(kind: IntExpr, line: line, ival: value, typ: typ, rlo: value,
    rhi: value, rnz: value != 0)

proc caseCondition*(subject: Expr, ranges, domain: seq[CaseRange], line: int,
    typ: Typ = nil): Expr =
  ## Tests a repeatable subject. Bounds the domain already implies are left out.
  proc compare(op: string, value: int64): Expr =
    Expr(kind: BinExpr, line: line, sval: op,
      kids: @[copyUpdateExpr(subject), constant(value, line, typ)])
  for r in ranges:
    var test: Expr
    if r.lo == r.hi:
      test = compare("==", r.lo)
    else:
      if domain.len == 0 or r.lo > domain[0].lo: test = compare(">=", r.lo)
      if domain.len == 0 or r.hi < domain[^1].hi:
        let upper = compare("<=", r.hi)
        test = if test == nil: upper
          else: Expr(kind: BinExpr, line: line, sval: "and", kids: @[test, upper])
      if test == nil: test = compare(">=", r.lo)
    result = if result == nil: test
      else: Expr(kind: BinExpr, line: line, sval: "or", kids: @[result, test])

proc caseSubject(condition: Expr): Expr =
  ## The checked subject is the first operand of every generated condition.
  result = condition
  while result.kind == BinExpr: result = result.kids[0]

proc below(subject: Expr, limit: int64, line: int): Expr =
  let value = Expr()
  value[] = subject[]
  Expr(kind: BinExpr, line: line, sval: "<", typ: Typ(kind: BoolType),
    kids: @[value, constant(limit, line, intType())])

proc tree(subject: Expr, segments: seq[CaseSegment], line: int,
    leaf: proc(arm: int): seq[Stmt]): seq[Stmt] =
  ## Splits the sorted segments in half until one arm is left.
  if segments.len == 1:
    return leaf(segments[0].arm)
  let middle = segments.len div 2
  @[Stmt(kind: IfStmt, line: line, elifs: @[Elif(
      cond: below(subject, segments[middle].lo, line),
      body: tree(subject, segments[0 ..< middle], line, leaf))],
    elseBody: tree(subject, segments[middle .. ^1], line, leaf))]

proc balanceCases*(body: seq[Stmt], serial: var int) =
  ## Runs on checked code. Style and proof rules only ever see the chain.
  for s in body:
    balanceCases(s.body, serial)
    for branch in s.elifs:
      balanceCases(branch.body, serial)
    balanceCases(s.elseBody, serial)
    if s.kind != IfStmt or s.caseSegments.len == 0:
      continue
    let segments = move s.caseSegments
    if s.elifs.len < TreeArms:
      continue
    let
      subject = caseSubject(s.elifs[0].cond)
      line = s.line
      elifs = s.elifs
      elseBody = s.elseBody
    proc body(arm: int): seq[Stmt] =
      if arm == elifs.len: elseBody else: elifs[arm].body
    var
      uses = newSeq[int](s.elifs.len + 1)
      single = true
    for segment in segments:
      inc uses[segment.arm]
      single = single and uses[segment.arm] == 1
    if single:
      s[] = tree(subject, segments, line, body)[0][]
      continue
    # Arms with several values: find the arm number first, then its body.
    # Both steps are trees, and no body is written twice.
    inc serial
    let
      name = "__arm_" & $serial
      number = Expr(kind: IdentExpr, line: line, sval: name,
        symKind: LocalSym, mut: true, typ: intType(), rlo: 0,
        rhi: int64(elifs.len))
    proc choose(arm: int): seq[Stmt] =
      let target = Expr()
      target[] = number[]
      @[Stmt(kind: AssignStmt, line: line, lhs: target,
        rhs: constant(arm, line, intType()))]
    var arms: seq[CaseSegment]
    for arm in 0 .. elifs.len:
      if uses[arm] > 0: arms.add (int64(arm), int64(arm), arm)
    s[] = Stmt(kind: BlockStmt, line: line, syntheticBlock: true, body: @[
      Stmt(kind: VarStmt, line: line, name: name, typ: intType(),
        init: constant(0, line, intType()))] &
      tree(subject, segments, line, choose) &
      tree(number, arms, line, body))[]
