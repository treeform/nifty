## Keeps checking behind an error without reporting its consequences.
##
## A name whose declaration or value was reported is unknown: whatever touches
## it raises KnownProblem, which is not shown. A name that a failed statement
## should have changed or tested is doubted: its type still counts, but proofs
## about it stay quiet, because the facts they need were lost.

type RecoveryPoint = object
  scopes, loops, locks, instances: int
  withDepth, mutBan, blind: int
  expandingPack: bool

proc checkBody(c: var Ctx, body: seq[Stmt])

proc recoveryPoint(c: Ctx): RecoveryPoint =
  RecoveryPoint(scopes: c.scopes.len, loops: c.loopWiths.len,
    locks: c.heldLocks.len, instances: c.instStack.len,
    withDepth: c.withDepth, mutBan: c.mutBan, blind: c.blind,
    expandingPack: c.expandingPack)

proc restore(c: var Ctx, point: RecoveryPoint) =
  c.scopes.setLen(min(c.scopes.len, point.scopes))
  c.loopWiths.setLen(min(c.loopWiths.len, point.loops))
  c.heldLocks.setLen(min(c.heldLocks.len, point.locks))
  c.instStack.setLen(min(c.instStack.len, point.instances))
  c.withDepth = point.withDepth
  c.mutBan = point.mutBan
  c.blind = point.blind
  c.expandingPack = point.expandingPack
  c.cstringInitializer = nil
  c.allowBigRet = false
  c.inReturnTransfer = false

proc rests(c: Ctx, e: Expr): bool =
  ## Whether a value depends on a doubted name or on an assumed proof.
  if e == nil: return false
  if e.assumed or (e.kind == IdentExpr and e.sval in c.doubted): return true
  for kid in e.kids:
    if c.rests(kid): return true

iterator header(s: Stmt): Expr =
  ## The expressions of a statement itself, without its blocks.
  for e in [s.init, s.lhs, s.rhs, s.cond, s.lo, s.hi, s.value]:
    if e != nil: yield e
  for e in s.args: yield e
  if s.kind == IfStmt and s.value != nil: # An unchecked case and its labels.
    for branch in s.elifs: yield branch.cond

proc rests(c: Ctx, s: Stmt): bool =
  if s == nil: return false
  for e in s.header:
    if c.rests(e): return true

proc doubt(c: var Ctx, name: string) =
  if name == "": return
  c.doubted.incl name
  c.modified.incl name # Perhaps by the statement that failed.
  c.movedOwners.excl name

proc doubt(c: var Ctx, e: Expr) =
  ## Doubts every name that an expression mentions.
  if e == nil: return
  if e.kind == IdentExpr:
    c.doubt(e.sval)
    if e.sval in c.unknownNames:
      # The name that was meant loses the facts as well.
      for scope in c.scopes:
        for known in scope.keys:
          if similar(known, e.sval): c.doubt(known)
      for known in c.globals.keys:
        if similar(symbolNames.getOrDefault(known, known), e.sval): c.doubt(known)
  elif e.borrow != nil: c.doubt(e.borrow.name)
  for kid in e.kids: c.doubt(kid)

const FlowErrors = ["cannot prove", "this optional has no stable name",
  "unreachable case label"]
  ## Errors that depend on facts from earlier statements, not only on types.

proc needsFacts(error: ref NiftyError): bool =
  if error.diagnostics.len == 0: return false
  let message = error.diagnostics[0].message
  for start in FlowErrors:
    if message.startsWith(start): return true
  "before proving it has a value" in message

proc blame(c: var Ctx, error: ref NiftyError) =
  ## Reports an error unless it follows from an earlier one.
  inc c.failures
  if error.needsFacts and (c.blind > 0 or c.rests(c.here)):
    c.errors.add newException(KnownProblem, "")
    return
  inc c.mistakes
  if c.cur != nil: c.cur.explainAliases(error)
  c.errors.add error

template survives(c: var Ctx, body: untyped): bool =
  ## Runs one check and keeps its error. False when the check failed.
  block:
    let point = c.recoveryPoint
    var fine = true
    try: body
    except CompileStopped, StaleCheckError: raise
    except NiftyError as error:
      fine = false
      c.restore(point)
      c.blame(error)
    fine

proc values(c: var Ctx, e: Expr, typ: var Typ): bool =
  ## Checks one of several values, so that the others are checked too.
  c.survives do:
    typ = c.expectVal(e)

proc values(c: var Ctx, e: Expr): bool =
  var typ: Typ
  c.values(e, typ)

proc unproven(c: var Ctx, line: int, message: string, about: Expr) =
  ## Reports a failed proof about a value and goes on as if it had held.
  inc c.failures
  inc c.assumptions
  if c.blind > 0 or c.rests(about):
    c.errors.add newException(KnownProblem, "")
  else:
    let error = diagnose(line, message)
    if c.cur != nil: c.cur.explainAliases(error)
    c.errors.add error
  about.assumed = true

proc assumeFits(e: Expr, t: Typ) =
  ## Continues with the range that a value should have had.
  let f = exprFact(e)
  let (lo, hi) = (max(f.lo, t.rlo), min(f.hi, t.rhi))
  e.setFact(if lo <= hi: Fact(lo: lo, hi: hi, notZero: f.notZero) else: typeFact(t))

proc namesMember(c: Ctx, e: Expr): bool =
  ## An enum member may need a hint from the part that failed.
  if e == nil: return false
  if e.kind == IdentExpr and e.sval in c.enumMembers: return true
  for kid in e.kids:
    if c.namesMember(kid): return true

proc checkBlind(c: var Ctx, e: Expr) =
  ## Finds more errors in a value whose neighbour failed. Facts and hints from
  ## that neighbour are missing, so errors that need them stay quiet.
  if e == nil or e.kind in {NoneExpr, ArrayExpr} or c.namesMember(e): return
  let (big, transfer) = (c.allowBigRet, c.inReturnTransfer)
  inc c.blind
  c.allowBigRet = true
  discard c.survives do:
    discard c.checkExpr(e)
  dec c.blind
  c.allowBigRet = big
  c.inReturnTransfer = transfer

proc callResult(c: Ctx, e: Expr): Typ =
  ## The type of a call that failed, when its declaration alone decides it.
  if e == nil or e.kind != CallExpr or e.sval in c.overloads or
      e.sval in c.unknown: return nil
  if e.sval in c.routineTab: result = c.routineTab[e.sval].ret
  if result.hasBroken: result = nil

proc declareFailed(c: var Ctx, name: string, typ: Typ, mutable: bool) =
  ## Declares what a failed statement should have declared.
  if name == "" or c.isDeclared(name): return
  c.scopes[^1][name] = Sym(kind: LocalSym, mutable: mutable, unknown: typ == nil,
    typ: (if typ == nil: intType() else: typ))
  c.doubt(name)

proc salvageBody(c: var Ctx, body: seq[Stmt]) =
  ## Checks a block that its failed statement did not reach.
  if body.len > 0 and not body[0].entered: c.checkBody(body)

proc salvage(c: var Ctx, s: Stmt) =
  ## Recovers what can still be known behind a failed statement.
  for e in s.header: c.doubt(e)
  for name in s.skipped: c.doubt(name)
  if s.borrow != nil: s.borrow.failed = true
  if s.body.len > 0 and s.body[0].borrow != nil: s.body[0].borrow.failed = true
  case s.kind
  of VarStmt, LetStmt:
    var typ = s.typ
    if typ == nil: typ = c.callResult(s.init)
    c.declareFailed(s.name, (if typ.hasBroken: nil else: typ), s.kind == VarStmt)
  of AssignStmt, ReturnStmt, BreakStmt, ContinueStmt, EchoStmt, DiscardStmt,
      CallStmt: discard
  of BlockStmt:
    if s.borrow != nil: c.declareFailed(s.borrow.name, nil, true)
    elif s.skipped.len > 0: c.declareFailed(s.name, nil, true)
    else: c.salvageBody(s.body)
  of IfStmt, WhileStmt, ForStmt, LoopStmt, ForEachStmt, WithStmt:
    # The block may have changed these already, so older facts are stale.
    var assigned: HashSet[string]
    c.collectAssigned(@[s], assigned)
    for name in assigned:
      c.delFacts name
      c.doubt(name)
    c.scopes.add initTable[string, Sym]()
    if s.kind == ForStmt: c.declareFailed(s.name, intType(), false)
    elif s.kind == ForEachStmt:
      c.declareFailed(s.name, nil, false)
      c.declareFailed(s.name2, nil, false)
      if s.borrow != nil: c.declareFailed(s.borrow.name, nil, true)
    inc c.blind # The header may have proven anything about the block.
    if s.kind == IfStmt:
      for branch in s.elifs: c.salvageBody(branch.body)
    elif s.kind == WithStmt:
      c.salvageBody(s.body)
    else:
      c.loopWiths.add c.withDepth
      c.salvageBody(s.body)
      discard c.loopWiths.pop
    c.salvageBody(s.elseBody)
    dec c.blind
    discard c.scopes.pop

proc spreadDoubt(c: var Ctx, s: Stmt) =
  ## A value computed from a doubted one is doubted as well.
  case s.kind
  of VarStmt, LetStmt:
    if c.rests(s.init): c.doubt(s.name)
  of AssignStmt:
    if c.rests(s.rhs) or c.rests(s.lhs):
      let root = s.lhs.rootIdent
      if root.kind == IdentExpr: c.doubt(root.sval)
  else: discard

proc checkStmts(c: var Ctx, body: seq[Stmt], topLevel = false) =
  ## Checks statements in order. A failed one does not stop the others.
  if body.len > 0: body[0].entered = true
  for s in body:
    let outer = c.here
    let before = c.assumptions
    c.here = s
    if s.skipped.len > 0:
      inc c.failures
      inc c.mistakes
      c.salvage(s)
    elif not c.survives(c.checkStmt(s, topLevel)): c.salvage(s)
    elif c.doubted.len > 0 or c.assumptions > before: c.spreadDoubt(s)
    c.here = outer

proc misspelled(c: Ctx, name: string): bool =
  ## A reported name nearby may be what makes this one look unused.
  let shown = symbolNames.getOrDefault(name, name)
  for unknown in c.unknownNames:
    if shown == unknown or similar(shown, unknown): return true

proc excused(c: Ctx, name: string): bool =
  name in c.doubted or c.misspelled(name)

proc skipsStmt(body: seq[Stmt]): bool =
  ## Whether part of a block did not parse.
  for s in body:
    if s.skipped.len > 0 or s.body.skipsStmt or s.elseBody.skipsStmt: return true
    for branch in s.elifs:
      if branch.body.skipsStmt: return true

proc declares(body: seq[Stmt], name: string): bool =
  for s in body:
    if name in [s.name, s.name2] or s.body.declares(name) or
        s.elseBody.declares(name): return true
    for branch in s.elifs:
      if branch.body.declares(name): return true

proc unknownName(c: var Ctx, line: int, kind, name: string) {.noreturn.} =
  ## Reports a name that nothing declares, with the one probably meant.
  c.unknownNames.incl symbolNames.getOrDefault(name, name)
  # A syntax error can end a block too early and hide its names.
  if kind == "identifier" and c.cur != nil and c.cur.body.skipsStmt and
      c.cur.body.declares(name): knownProblem()
  var names: seq[string]
  if kind == "identifier":
    for scope in c.scopes:
      for known in scope.keys: names.add known
    for known in c.consts.keys: names.add known
    for known in c.literals.keys: names.add known
    for known in c.globals.keys: names.add known
    for known in c.enumMembers.keys: names.add known
  else:
    for known in c.allRoutines: names.add known
  err(line, "unknown " & kind & ": '" & name & "'" & suggestion(name, names))
