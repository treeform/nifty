## Expand property writes to ordinary statements before IR lowering.

proc propertyLocal(c: var Ctx): string =
  while true:
    inc c.propertySerial
    result = "__property_" & $c.propertySerial
    if not c.isDeclared(result): return

proc propertyIdent(name: string, line: int): Expr =
  Expr(kind: IdentExpr, line: line, sval: name)

proc capturedIndexFacts(c: var Ctx, s: Stmt) =
  ## Saving an index preserves its existing upper-bound proof. The copied
  ## predicates still depend on the owner, so shrinking it invalidates them.
  var added: seq[string]
  let lin = c.indexOffsetExpr(s.init)
  if lin.ok:
    let marker = "@index@" & lin.name
    for key in c.facts.keys:
      let at = key.find(marker)
      if at < 0: continue
      let suffix = key[at + marker.len .. ^1]
      var offset = 0'i64
      if suffix.len > 0:
        if not suffix.startsWith("@+") and not suffix.startsWith("@-"): continue
        try: offset = parseBiggestInt(suffix[1..^1])
        except ValueError: continue
      if lin.offset <= offset:
        added.add key[0..<at] & "@index@" & s.name
  let length = c.resolveLenTarget(s.init)
  if length.ok and length.offset < 0:
    added.add length.path & "@index@" & s.name
  for key in added: c.facts[key] = Fact(lo: 1, hi: 1)
  if s.init.kind == IdentExpr and c.factEligibleIdent(s.init):
    # Proofs about xs[i] also hold for xs[saved].
    var renamed: Table[string, Fact]
    for key, fact in c.facts:
      let step = "[@" & s.init.sval & "]"
      if step in key:
        renamed[key.replace(step, "[@" & s.name & "]")] = fact
    for key, fact in renamed:
      c.facts[key] = fact

proc expandIndexedUpdate(c: var Ctx, s: Stmt): bool =
  ## Freeze an effectful address in source order before reading its value.
  ## Stable paths keep their names, and therefore their relational proofs.
  proc needsCapture(e: Expr): bool =
    if e.kind notin {FieldExpr, IndexExpr}: return false
    if e.kind == IndexExpr and not stableUpdateExpr(e.kids[1]): return true
    needsCapture(e.kids[0])
  if not needsCapture(s.lhs): return false
  var body: seq[Stmt]
  proc capture(c: var Ctx, e: Expr) =
    if e.kind notin {FieldExpr, IndexExpr}: return
    capture(c, e.kids[0])
    if e.kind == IndexExpr: discard c.expandConst(e.kids[1])
    if e.kind == IndexExpr and e.kids[1].kind notin
        {IntExpr, StrExpr, BoolExpr}:
      let index = e.kids[1]
      let name = c.propertyLocal()
      body.add Stmt(kind: LetStmt, line: index.line, name: name, init: index,
        capturedIndex: true)
      e.kids[1] = propertyIdent(name, index.line)
  c.capture(s.lhs)
  body.add updateStmt(s.lhs, s.rhs.kids[1], s.updateOp, s.line, s.rhs.dotHooks)
  s[] = Stmt(kind: BlockStmt, line: s.line, body: body, syntheticBlock: true)[]
  true

proc capturePlace(c: var Ctx, e: Expr, body: var seq[Stmt]): tuple[read, write: Expr] =
  ## A var setter needs the original location. Save computed indices once,
  ## but check the location again at write-back in case the RHS invalidated
  ## a bound, optional or union proof.
  case e.kind
  of IdentExpr:
    result = (propertyIdent(e.sval, e.line), propertyIdent(e.sval, e.line))
  of UnionProjectExpr:
    result = c.capturePlace(e.kids[0], body)
  of FieldExpr, IndexExpr:
    let place = c.capturePlace(e.kids[0], body)
    result.read = Expr(kind: e.kind, line: e.line, sval: e.sval,
      dotHooks: e.dotHooks, kids: @[place.read])
    result.write = Expr(kind: e.kind, line: e.line, sval: e.sval,
      dotHooks: e.dotHooks, kids: @[place.write])
    if e.kind == IndexExpr:
      let index = e.kids[1]
      if index.kind == IdentExpr and not index.mut:
        result.read.kids.add propertyIdent(index.sval, index.line)
        result.write.kids.add propertyIdent(index.sval, index.line)
      else:
        let name = c.propertyLocal()
        index.checkedReceiver = index.typ != nil
        body.add Stmt(kind: LetStmt, line: index.line, name: name, init: index,
          capturedIndex: true)
        result.read.kids.add propertyIdent(name, index.line)
        result.write.kids.add propertyIdent(name, index.line)
  else:
    err(e.line, "a property with a var setter needs a mutable receiver")

proc expandPropertyWrite(c: var Ctx, s: Stmt): bool =
  ## Find the first virtual field along the path. Type each receiver
  ## once, even when a real field wins and we keep the original store.
  var candidates: seq[Expr]
  var target = s.lhs
  while target.kind == FieldExpr:
    if target.dotHooks != nil: candidates.add target
    target = target.kids[0]
  for i in countdown(candidates.high, 0):
    let field = candidates[i]
    let base = field.kids[0]
    let t = c.expectVal(base)
    base.checkedReceiver = true
    if t.kind notin {ObjectType, UnionType} or t.opt: continue
    if t.storedField(field.sval) != nil: continue
    if field.sval == "ok" and base.unwrapOpt: continue
    let hooks = field.dotHooks
    let line = field.line
    if hooks.setter == "":
      if field != s.lhs: continue # A getter may itself return a handle.
      err(line, "property '" & field.sval & "' is read-only")
    proc setter(receiver, value: Expr): Stmt =
      Stmt(kind: CallStmt, line: line, value: Expr(kind: CallExpr, line: line,
        sval: hooks.setter, kids: @[receiver, value], propertyUse: WriteProperty))
    if field == s.lhs and s.updateOp == "":
      s[] = setter(base, s.rhs)[]
      return true
    if hooks.getter == "":
      err(line, "property '" & field.sval & "' is write-only")

    # A component store is an explicit read, local update and write-back.
    # Keep the original place for a var setter. Evaluate a computed handle
    # once, before the getter and the right-hand side.
    var body: seq[Stmt]
    var readBase, writeBase: Expr
    var name = hooks.setter
    if name in c.overloads:
      name = c.resolveOverload(name, t, line)
    let routine = c.routineTab.getOrDefault(name, c.generics.getOrDefault(name))
    if routine != nil and routine.params.len > 0 and routine.params[0].isVar:
      (readBase, writeBase) = c.capturePlace(base, body)
    elif base.kind == IdentExpr and not base.mut:
      readBase = base
      writeBase = propertyIdent(base.sval, line)
    else:
      let name = c.propertyLocal()
      body.add Stmt(kind: LetStmt, line: line, name: name, init: base)
      readBase = propertyIdent(name, line)
      writeBase = propertyIdent(name, line)
    let temp = c.propertyLocal()
    body.add Stmt(kind: VarStmt, line: line, name: temp,
      init: Expr(kind: CallExpr, line: line, sval: hooks.getter, kids: @[readBase]))
    field[] = propertyIdent(temp, line)[]
    if s.updateOp != "":
      body.add updateStmt(s.lhs, s.rhs.kids[1], s.updateOp, line, s.rhs.dotHooks)
    else:
      body.add Stmt(kind: AssignStmt, line: line, lhs: s.lhs, rhs: s.rhs)
    body.add setter(writeBase, propertyIdent(temp, line))
    s[] = Stmt(kind: BlockStmt, line: line, body: body, syntheticBlock: true)[]
    return true
