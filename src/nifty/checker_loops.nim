## Termination proofs for while loops.
##
## A proof names a measure that the condition keeps above zero, or that has
## finitely many values, and shows that every path back to the condition moves
## it by at least one step. Paths that leave the loop need no progress.

type
  LoopStage = enum
    DeclaredSteps, # Before the body is checked: only declared ranges.
    GuessedSteps,  # The same, but assume that every variable step is positive.
    CheckedSteps   # After the body is checked: the facts at each step.
  LoopMeasure = enum
    DistanceMeasure,  # A sum of variables and lengths that must shrink.
    HalvingMeasure,   # |x| at least halves: x / 2, x shr 1.
    RemainderMeasure  # |x| shrinks: x = y % x.
  LoopTerm = object
    place: seq[string] # The variable, or the container of a length.
    typ: Typ
    isLen: bool
    sign: int          # 1: the measure shrinks when this grows, -1: opposite.
    touched: bool
  LoopPath = object
    ## One path through the body, from the condition to this point.
    moved: int64
    left: bool         # The path has left the body.
    note: string       # Why it moved no further.
    remainders: HashSet[string] # Values saved by `let r = y % x`.
  LoopProof = object
    stage: LoopStage
    measure: LoopMeasure
    terms: seq[LoopTerm]
    changed: HashSet[string]   # Every root the loop may write.
    shared: HashSet[string]    # Roots it may also write through another name.
    lets: Table[string, Fact]  # Values of the body's own lets.
    nested: int
    least: int64               # The shortest way back to the condition.
    note, reason: string
    wild: bool                 # The failure was a change of unknown size.
  LoopVerdict = object
    proven: bool
    trips: int64 # -1 when finite, but beyond int64.
    reason: string
    exact: bool  # The reason comes from the rule that fits the loop.

const MaxLoopCandidates = 32
  ## Stepped variables tried per loop, which bounds the compile time.

proc atLine(line: int): string =
  " at line " & $(line mod fileLineBase)

proc placeSteps(e: Expr): seq[string] =
  ## `a.b[i].c` as a, b, [, c. Empty when the root is not a variable.
  var cur = e
  while cur != nil:
    case cur.kind
    of IdentExpr:
      result.add cur.sval
      result.reverse()
      return
    of FieldExpr: result.add cur.sval
    of IndexExpr: result.add "["
    of UnionProjectExpr: discard
    else: return @[]
    cur = cur.kids[0]

proc overwrites(target, place: seq[string]): bool =
  ## Can a write to target replace the value stored at place?
  if target.len == 0 or place.len == 0:
    return false
  for i in 0 ..< min(target.len, place.len):
    if target[i] != place[i]:
      return i > 0 and (target[i] == "[" or place[i] == "[")
  target.len <= place.len

proc plusChange(a, b: Fact): Fact =
  ## Adds two changes. An infinite end stays infinite.
  result.lo = if a.lo == IntLow or b.lo == IntLow: IntLow
    else: satAdd(a.lo, b.lo).v
  result.hi = if a.hi == IntHigh or b.hi == IntHigh: IntHigh
    else: satAdd(a.hi, b.hi).v

proc lengthChange(name: string, t: Typ): Fact =
  ## How one container method can change the length.
  case name
  of "pop", "popByte", "delete": Fact(lo: -1, hi: -1) # Proven nonempty.
  of "remove", "excl": Fact(lo: -1, hi: 0)
  of "clear": Fact(lo: IntLow, hi: 0)
  of "reserve": Fact(lo: 0, hi: 0)
  of "put", "incl", "push": Fact(lo: 0, hi: 1)
  of "add", "insert", "addByte":
    if name == "add" and t.kind == StringType: Fact(lo: 0, hi: IntHigh)
    elif t.dynamic: Fact(lo: 0, hi: 1) # The allocation may fail.
    else: Fact(lo: 1, hi: 1)
  else: fullFact()

proc valueChange(c: Ctx, e: Expr, term: LoopTerm): Fact =
  ## How evaluating an expression can change a term.
  if e.isNil:
    return
  var
    ownMethod = false
    storedRead = false
  if e.kind == MethodExpr and e.sval in mutMethods:
    let target = placeSteps(e.kids[0])
    if term.isLen and target == term.place:
      ownMethod = true # A length only exists on a builtin container.
      result = lengthChange(e.sval, term.typ)
    elif overwrites(target, term.place):
      return fullFact()
  elif e.kind == CallExpr and e.sval == "swap":
    for argument in e.kids:
      if overwrites(placeSteps(argument), term.place):
        return fullFact()
  elif e.kind == FieldExpr:
    # A stored field wins over a property with the same name.
    storedRead = c.declTypeOf(e.kids[0]).storedField(e.sval) != nil
  if not ownMethod and not storedRead:
    for call in e.possibleCalls:
      for name in c.overloads.getOrDefault(call, @[call]):
        let routine = c.declaration(name)
        if routine != nil:
          for i, argument in e.kids:
            let at = routine.parameterIndex(e, i)
            if at >= 0 and routine.params[at].isVar and
                overwrites(placeSteps(argument), term.place):
              return fullFact()
        if name in c.routineWrites and
            term.place[0] in c.routineWrites[name]:
          return fullFact()
  for i, child in e.kids:
    var change = c.valueChange(child, term)
    if (i == 1 and e.kind == BinExpr and e.sval in ["and", "or"]) or
        (i > 0 and e.kind == IfExpr):
      change = Fact(lo: min(change.lo, 0), hi: max(change.hi, 0))
    result = plusChange(result, change)

proc stepFact(c: Ctx, p: LoopProof, e: Expr): Fact =
  ## The range of a step, on every pass.
  if p.stage == CheckedSteps:
    return exprFact(e)
  if e.kind == IdentExpr and e.sval in p.lets:
    return p.lets[e.sval]
  if e.kind == IdentExpr and e.sval notin p.changed:
    let t = c.declTypeOf(e)
    if t != nil and t.kind == IntType and not t.opt:
      return c.curFact(e.sval)
  let declared = c.declFact(e, "", fullFact())
  if declared.ok: declared.f else: fullFact()

proc assignedChange(c: Ctx, p: LoopProof, s: Stmt, term: LoopTerm): Fact =
  ## How an assignment changes a distance term.
  result = plusChange(c.valueChange(s.lhs, term), c.valueChange(s.rhs, term))
  let target = placeSteps(s.lhs)
  if not overwrites(target, term.place):
    if term.isLen and target.len > term.place.len and
        target[0 ..< term.place.len] == term.place and
        term.typ.kind in {DenseMapType, SparseMapType}:
      result = plusChange(result, Fact(lo: 0, hi: 1)) # m[k] = v may insert.
    return
  if term.isLen or target != term.place or s.rhs.kind != BinExpr or
      s.rhs.sval notin ["+", "-", "*"] or
      placeSteps(s.rhs.kids[0]) != term.place:
    return fullFact()
  let operand = s.rhs.kids[1]
  if p.stage == GuessedSteps and not c.tryConstEval(operand).known:
    return plusChange(result, Fact(lo: term.sign, hi: term.sign))
  let step = c.stepFact(p, operand)
  case s.rhs.sval
  of "+": result = plusChange(result, step)
  of "-":
    let back = Fact(
      lo: if step.hi == IntHigh: IntLow else: satNeg(step.hi).v,
      hi: if step.lo == IntLow: IntHigh else: satNeg(step.lo).v)
    result = plusChange(result, back)
  else:
    # x * k adds x * (k - 1). Saturated ends are infinite.
    let grown = mulF(c.stepFact(p, s.rhs.kids[0]), Fact(
      lo: satSub(step.lo, 1).v, hi: satSub(step.hi, 1).v))
    result = plusChange(result, grown.f)

proc termName(term: LoopTerm): string =
  term.place.join(".") & (if term.isLen: ".len" else: "")

proc shrinks(term: LoopTerm): bool =
  term.isLen and term.sign < 0

proc advance(p: var LoopProof, path: var LoopPath, amount: int64, line: int,
    term: LoopTerm) =
  ## Adds the guaranteed progress of one statement to a path.
  let back = if term.shrinks: "grow" else: "move back"
  if p.nested == 0:
    path.moved = satAdd(path.moved, amount).v
    if amount < 0:
      path.note = ": it may " & back & atLine(line)
  elif amount < 0:
    p.reason = "'" & termName(term) & "' may " & back & " inside the loop" &
      atLine(line)
  else:
    path.note = ": a step inside another loop may never run"

proc runExprs(c: Ctx, p: var LoopProof, path: var LoopPath, line: int,
    exprs: openArray[Expr]) =
  ## Applies the effects of expressions that run once on this path.
  for term in p.terms.mitems:
    var change: Fact
    for e in exprs:
      change = plusChange(change, c.valueChange(e, term))
    if change.lo == 0 and change.hi == 0:
      continue
    term.touched = true
    let least = if term.sign > 0: change.lo
      elif change.hi == IntHigh: IntLow
      else: -change.hi
    if least == IntLow or p.measure != DistanceMeasure:
      p.reason = "'" & termName(term) & "' may get a new value" &
        atLine(line)
      p.wild = true
      return
    p.advance(path, least, line, term)

proc runAssign(c: Ctx, p: var LoopProof, path: var LoopPath, s: Stmt) =
  ## Applies one assignment to a path.
  if p.measure == DistanceMeasure:
    for term in p.terms.mitems:
      let change = c.assignedChange(p, s, term)
      if change.lo == 0 and change.hi == 0 and
          not overwrites(placeSteps(s.lhs), term.place):
        continue
      term.touched = true
      let least = if term.sign > 0: change.lo
        elif change.hi == IntHigh: IntLow
        else: -change.hi
      if least == IntLow:
        p.reason = "'" & termName(term) & "' does not change by a " &
          "known step" & atLine(s.line)
        p.wild = true
        return
      p.advance(path, least, s.line, term)
      if least == 0 and p.nested == 0:
        path.note = ": its step may be zero" & atLine(s.line)
    return
  c.runExprs(p, path, s.line, [s.lhs, s.rhs])
  let
    target = placeSteps(s.lhs)
    place = p.terms[0].place
  if p.reason != "" or not overwrites(target, place):
    return
  p.terms[0].touched = true
  let rhs = s.rhs
  var amount = -1'i64
  if target == place and p.measure == HalvingMeasure and rhs.kind == BinExpr and
      rhs.sval in ["/", "shr"] and placeSteps(rhs.kids[0]) == place:
    let step = c.stepFact(p, rhs.kids[1])
    let halves = if rhs.sval == "shr": step.lo >= 1
      else: step.lo >= 2 or step.hi <= -2
    amount = ord(halves or p.stage == GuessedSteps)
  elif target == place and p.measure == RemainderMeasure and
      ((rhs.kind == BinExpr and rhs.sval == "%" and
        placeSteps(rhs.kids[1]) == place) or
       (rhs.kind == IdentExpr and rhs.sval in path.remainders)):
    amount = 1
  path.remainders.clear() # They were taken by the old value.
  if amount < 0:
    p.reason = "'" & termName(p.terms[0]) & "' is set to an unrelated value" &
      atLine(s.line)
  else:
    p.advance(path, amount, s.line, p.terms[0])
    if amount == 0:
      path.note = ": it may stay the same" & atLine(s.line)

proc join(path: var LoopPath, other: LoopPath) =
  ## Keeps the slower of two paths that meet again.
  if other.left:
    return
  if path.left:
    path = other
    return
  # Not `a * b`: that allocates twice the smaller capacity, so joining the
  # branches of many ifs one after another would double it every time.
  var common: HashSet[string]
  for name in path.remainders:
    if name in other.remainders: common.incl name
  if other.moved < path.moved:
    path = other
  path.remainders = common

proc finish(p: var LoopProof, path: LoopPath, note: string) =
  ## Records a path that returns to the condition.
  if path.moved < p.least:
    p.least = path.moved
    p.note = note

proc runBody(c: Ctx, p: var LoopProof, path: var LoopPath, body: seq[Stmt]) =
  ## Follows every path through a statement list.
  for s in body:
    if path.left or p.reason != "":
      return
    watchCompile()
    case s.kind
    of VarStmt, LetStmt:
      c.runExprs(p, path, s.line, [s.init])
      # Sibling scopes may reuse a name, so always replace the old value.
      p.lets.del s.name
      path.remainders.excl s.name
      if s.kind == LetStmt and s.init != nil:
        if s.typ == nil or (s.typ.kind == IntType and not s.typ.opt):
          p.lets[s.name] = c.stepFact(p, s.init)
        if p.measure == RemainderMeasure and s.init.kind == BinExpr and
            s.init.sval == "%" and
            placeSteps(s.init.kids[1]) == p.terms[0].place:
          path.remainders.incl s.name
    of AssignStmt:
      c.runAssign(p, path, s)
    of IfStmt:
      # The subject of a case runs once, before any arm.
      c.runExprs(p, path, s.line, [s.value])
      let before = path
      var
        open = path # No condition has held yet.
        ends: seq[LoopPath]
        notes: seq[string]
      for branch in s.elifs:
        c.runExprs(p, open, branch.cond.line, [branch.cond])
        ends.add open
        c.runBody(p, ends[^1], branch.body)
        notes.add " when the branch" & atLine(branch.cond.line) & " runs"
      if s.elseBody.len > 0 or not s.isCase:
        ends.add open
      if s.elseBody.len > 0:
        c.runBody(p, ends[^1], s.elseBody)
        notes.add " when the 'else' branch" & atLine(s.elseBody[0].line) &
          " runs"
      elif not s.isCase: # A case without 'else' must cover every value.
        notes.add " when the 'if'" & atLine(s.line) & " is not taken"
      # Name the branch that lacks a step only when another one has it.
      var stepped = false
      for ending in ends:
        stepped = stepped or ending.moved != before.moved
      path = LoopPath(left: true)
      for i in 0 ..< ends.len:
        if stepped and ends[i].moved == before.moved and
            ends[i].note == before.note:
          ends[i].note = notes[i]
        path.join(ends[i])
    of WhileStmt, ForStmt, ForEachStmt, LoopStmt:
      c.runExprs(p, path, s.line, [s.lo, s.hi, s.value])
      p.lets.del s.name
      p.lets.del s.name2
      path.remainders.clear()
      inc p.nested
      var inner = path
      c.runExprs(p, inner, s.line, [s.cond])
      c.runBody(p, inner, s.body)
      dec p.nested
      path.note = inner.note
      if s.elseBody.len > 0:
        var capped = path
        c.runBody(p, capped, s.elseBody)
        path.join(capped)
    of WithStmt:
      if s.name notin c.globals or c.globals[s.name].kind != LockType:
        for term in p.terms:
          var hooked = s.name == term.place[0]
          for hook in s.resourceHooks:
            for name in c.overloads.getOrDefault(hook, @[hook]):
              hooked = hooked or term.place[0] in
                c.routineWrites.getOrDefault(name)
          if hooked:
            p.reason = "'" & termName(term) &
              "' may be changed by the with block" & atLine(s.line)
      c.runBody(p, path, s.body)
    of BlockStmt:
      c.runBody(p, path, s.body)
    of ContinueStmt:
      if p.nested == 0:
        p.finish(path, " when the 'continue'" & atLine(s.line) & " runs")
      path.left = true
    of BreakStmt, ReturnStmt:
      path.left = true
    of EchoStmt, DiscardStmt, CallStmt:
      c.runExprs(p, path, s.line, [s.value])
      c.runExprs(p, path, s.line, s.args)

proc follow(c: Ctx, p: var LoopProof, s: Stmt): bool =
  ## Does every path back to the condition make progress?
  p.least = IntHigh
  for term in p.terms:
    if term.place[0] in p.shared:
      p.reason = "'" & termName(term) & "' may change through another name " &
        "of the same storage"
      p.wild = true
      return false
  var path: LoopPath
  c.runExprs(p, path, s.line, [s.cond])
  if p.reason == "" and path.moved < 0:
    p.reason = "the condition may undo the progress of '" &
      termName(p.terms[0]) & "'"
  path = LoopPath()
  c.runBody(p, path, s.body)
  if p.reason != "":
    return false
  if not path.left:
    p.finish(path, path.note)
  if p.least >= 1:
    return true
  var
    names: seq[string]
    shrinks = false
  for term in p.terms:
    if term.touched:
      names.add "'" & termName(term) & "'"
      shrinks = shrinks or term.shrinks
  if names.len > 0:
    p.reason = names.join(" or ") & " does not " &
      (if shrinks: "shrink" else: "advance") & p.note
  false

proc conjuncts(e: Expr, into: var seq[Expr]) =
  if e.kind == BinExpr and e.sval == "and":
    conjuncts(e.kids[0], into)
    conjuncts(e.kids[1], into)
  else:
    into.add e

proc dependsOn(c: Ctx, e: Expr, changed: HashSet[string]): bool =
  ## May this expression have a different value on the next pass?
  case e.kind
  of IdentExpr:
    if e.sval in changed: return true
  of CallExpr:
    let routine = c.declaration(e.sval)
    if routine == nil or routine.kind != FuncRoutine or
        routine.externLib != "" or routine.hostBinding:
      return true
  of MethodExpr:
    if e.sval in mutMethods: return true
  else: discard
  for child in e.kids:
    if c.dependsOn(child, changed): return true

type LoopDistance = object
  ## limit - (moving terms): at least 1 whenever the body runs.
  limit: Fact         # Only hi is used: the largest value of the fixed part.
  huge: bool          # The fixed part has no int64 limit.
  terms: seq[LoopTerm]
  largest: seq[int64] # The largest signed value of each term, at any time.
  unbounded: bool     # A changing part has no fixed limit.

proc splitDistance(c: Ctx, e: Expr, sign: int, changed: HashSet[string],
    into: var LoopDistance) =
  ## Adds sign * e to the distance.
  if e.kind == BinExpr and e.sval in ["+", "-"] and
      not c.tryConstEval(e).known:
    c.splitDistance(e.kids[0], sign, changed, into)
    c.splitDistance(e.kids[1], (if e.sval == "+": sign else: -sign),
      changed, into)
    return
  let
    value = exprFact(e)
    infinite = if sign > 0: value.hi == IntHigh else: value.lo == IntLow
    largest = if sign > 0: value.hi else: satNeg(value.lo).v
  if c.dependsOn(e, changed):
    let place = placeSteps(e)
    if place.len > 0 and "[" notin place and c.stablePathName(e) != "" and
        not e.typ.opt and not e.unwrapOpt:
      let isLen = e.kind == FieldExpr and e.sval == "len" and
        e.kids[0].typ.kind in {SeqType, StringType, SetType, QueueType,
          DenseMapType, SparseMapType}
      if isLen or e.kind == IdentExpr or
          e.kids[0].typ.storedField(e.sval) != nil:
        into.terms.add LoopTerm(place: (if isLen: place[0 .. ^2] else: place),
          typ: (if isLen: e.kids[0].typ else: e.typ), isLen: isLen,
          sign: -sign)
        into.largest.add(if infinite: IntHigh else: largest)
        return
    if infinite:
      into.unbounded = true
  let sum = satAdd(into.limit.hi, largest)
  into.limit.hi = sum.v
  into.huge = into.huge or sum.ov or (sign < 0 and infinite)

proc startFact(c: Ctx, entry: Table[string, Fact], term: LoopTerm): Fact =
  let name = termName(term)
  if name in entry: entry[name]
  elif term.isLen: c.declFactByName(name)
  else: typeFact(term.typ)

proc spanTrips(span: int64, huge: bool, step: int64): int64 =
  ## Passes that fit when each one uses at least step of a span.
  if huge: return -1
  let trips = satAdd(max(span, 0) div step, 1)
  if trips.ov: -1 else: trips.v

proc proveDistance(c: Ctx, s: Stmt, compare: Expr, base: LoopProof,
    entry: Table[string, Fact]): LoopVerdict =
  ## `a < b` keeps b - a positive, so it bounds the loop if it always shrinks.
  var op = compare.sval
  let
    left = compare.kids[0]
    right = compare.kids[1]
    exact = op == "!="
  if exact:
    if exprFact(left).lo >= exprFact(right).hi: op = ">"
    elif exprFact(left).hi <= exprFact(right).lo: op = "<"
  var distance: LoopDistance
  let sign = if op in [">", ">="]: -1 else: 1
  c.splitDistance(right, sign, base.changed, distance)
  c.splitDistance(left, -sign, base.changed, distance)
  if op in ["<", ">"]:
    let less = satSub(distance.limit.hi, 1)
    distance.limit.hi = less.v
  if distance.terms.len == 0:
    result.reason = "the loop changes nothing that its condition compares"
    return
  if distance.unbounded:
    result.reason = "the limit in the condition is computed again on every " &
      "pass and has no fixed maximum"
    return
  # First let every changing part move. Then replace one of them by its
  # largest value: `head < queue.len` still ends when the queue grows,
  # because its capacity is fixed.
  for frozen in -1 ..< (if distance.terms.len > 1: distance.terms.len else: 0):
    var
      p = base
      span = distance.limit.hi
      huge = distance.huge
    if frozen >= 0 and distance.largest[frozen] == IntHigh:
      continue
    for i, term in distance.terms:
      if i == frozen:
        let sum = satAdd(span, distance.largest[i])
        span = sum.v
        huge = huge or sum.ov
        continue
      p.terms.add term
      let start = c.startFact(entry, term)
      # A signed end may be exactly int64.low, which has no negation.
      let part = if term.sign < 0: satAdd(span, start.hi)
        else: satSub(span, start.lo)
      span = part.v
      huge = huge or part.ov
    let shrinks = c.follow(p, s)
    if exact and op == "!=":
      if p.wild:
        result.reason = p.reason
      elif p.reason != "" or shrinks:
        result.reason = "'!=' only stops at one exact value; compare with " &
          "'<' or '>' instead"
      return
    if shrinks:
      return LoopVerdict(proven: true, trips: spanTrips(span, huge, p.least))
    if result.reason == "":
      result.reason = p.reason

proc ownedPlace(c: Ctx, place: seq[string]): bool =
  ## Other threads may step a shared global whose lock is not held.
  let name = place[0]
  name notin c.globals or c.factEligibleIdent(
    Expr(kind: IdentExpr, sval: name, symKind: GlobalSym))

proc loopTargets(c: Ctx, body: seq[Stmt], into: var seq[Stmt]) =
  ## Integer steps that could bound the loop, in source order.
  for s in body:
    if s.kind == AssignStmt and s.lhs.kind in {IdentExpr, FieldExpr} and
        into.len < MaxLoopCandidates:
      let
        place = placeSteps(s.lhs)
        t = c.declTypeOf(s.lhs)
      if place.len > 0 and "[" notin place and t != nil and
          t.kind == IntType and not t.opt and c.ownedPlace(place):
        var known = false
        for other in into:
          known = known or placeSteps(other.lhs) == place
        if not known:
          into.add s
    c.loopTargets(s.body, into)
    for branch in s.elifs:
      c.loopTargets(branch.body, into)
    c.loopTargets(s.elseBody, into)

proc proveTarget(c: var Ctx, s, step: Stmt, base: LoopProof,
    entry: Table[string, Fact]): LoopVerdict =
  ## Bounds a loop by one variable, whatever the condition says about it.
  let
    t = c.declTypeOf(step.lhs)
    place = placeSteps(step.lhs)
    rhs = step.rhs
    shrinks = rhs.kind == BinExpr and rhs.sval in ["/", "shr"]
    start = c.startFact(entry, LoopTerm(place: place, typ: t))
  result.exact = rhs.kind == BinExpr and rhs.sval in ["/", "shr", "%"]
  template tried(p: LoopProof) =
    if result.reason == "": result.reason = p.reason
  if t.rlo > IntLow and t.rhi < IntHigh and rhs.kind == BinExpr and
      rhs.sval in ["+", "-", "*"]:
    # Every store is proven to stay in the declared range.
    for sign in (if rhs.sval == "-": [-1, 1] else: [1, -1]):
      var p = base
      p.terms = @[LoopTerm(place: place, typ: t, sign: sign)]
      if c.follow(p, s):
        let span = if sign > 0: satSub(t.rhi, start.lo)
          else: satSub(start.hi, t.rlo)
        return LoopVerdict(proven: true,
          trips: spanTrips(span.v, span.ov, p.least))
      tried(p)
  elif shrinks:
    let head = c.facts
    c.addCondFacts(s.cond)
    let running = c.curFact(place.join("."))
    c.facts = head
    var p = base
    p.measure = HalvingMeasure
    p.terms = @[LoopTerm(place: place, typ: t, sign: 1)]
    if c.follow(p, s):
      if running.notZero or running.lo > 0 or running.hi < 0:
        # |x| is at most 2^63 and at least halves on every pass.
        return LoopVerdict(proven: true, trips: 64)
      result.reason = "'" & place.join(".") & "' stays 0 once it is 0, " &
        "and the condition does not exclude 0"
    tried(p)
  elif rhs.kind != BinExpr or rhs.sval notin ["+", "-", "*"]:
    var p = base
    p.measure = RemainderMeasure
    p.terms = @[LoopTerm(place: place, typ: t, sign: 1)]
    if c.follow(p, s):
      # |y % x| < |x|, and x = 0 cannot divide again.
      let size = maxMag(start)
      return LoopVerdict(proven: true,
        trips: if size >= uint64(IntHigh): -1 else: int64(size) + 1)
    tried(p)

proc proveWhile(c: var Ctx, s: Stmt, entry: Table[string, Fact],
    assigned: HashSet[string], stage: LoopStage): LoopVerdict =
  ## Finds the smallest proven number of passes. c.facts holds the facts
  ## that are true at every evaluation of the condition.
  var base = LoopProof(stage: stage, changed: assigned)
  c.collectAssignedExpr(s.cond, base.changed)
  if c.cur.aliases.len > 0:
    for name in c.withOtherNames(base.changed):
      for other in c.otherNames(name):
        if other in base.changed: base.shared.incl name
    base.changed = c.withOtherNames(base.changed)
  block once:
    var p = base
    if c.follow(p, s) and p.least == IntHigh:
      return LoopVerdict(proven: true, trips: 1) # Every path leaves.
  proc better(best: var LoopVerdict, found: LoopVerdict) =
    if found.proven and (not best.proven or best.trips < 0 or
        (found.trips >= 0 and found.trips < best.trips)):
      best = found
    elif not best.proven and found.reason != "" and
        (best.reason == "" or (found.exact and not best.exact)):
      best = found
  var parts: seq[Expr]
  conjuncts(s.cond, parts)
  for part in parts:
    if part.kind == BinExpr and part.sval == "or":
      result.better(LoopVerdict(reason: "an 'or' condition holds while " &
        "either side does, so no single step ends it"))
    var compare = part
    if part.kind == NotExpr and part.kids[0].kind == BinExpr:
      compare = Expr(kind: BinExpr, kids: part.kids[0].kids,
        sval: negateCmp(part.kids[0].sval))
    if compare.kind == BinExpr and
        compare.sval in ["<", "<=", ">", ">=", "!="] and
        compare.kids[0].typ.kind == IntType and
        compare.kids[1].typ.kind == IntType:
      result.better(c.proveDistance(s, compare, base, entry))
  if not result.proven or result.trips < 0:
    var targets: seq[Stmt]
    c.loopTargets(s.body, targets)
    for target in targets:
      result.better(c.proveTarget(s, target, base, entry))
  if not result.proven and result.reason == "":
    result.reason = "nothing in the loop steps toward the end of its condition"

proc unprovenWhile(reason: string): string =
  "cannot prove this while loop terminates: " & reason &
    "; add 'max N' to bound it (the loop then also stops after N iterations)"
