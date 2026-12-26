## Constants, read-only tables, and starting values. Included by checker.nim.

proc checkConstType(value: ConstDef) =
  ## Checks a scalar constant against its optional declared type.
  let typ = value.typ
  if typ.isNil: return
  if value.literal != nil and value.literal.typ.isEnum or typ.isEnum:
    if value.literal.isNil or not typeEq(value.literal.typ, typ):
      err(value.line, "const '" & value.name & "' is declared " & $typ &
        ", but its value is not")
    return
  let actual = if value.literal.isNil: IntType
    elif value.literal.kind == FloatExpr: FloatType else: BoolType
  if typ.kind != actual or typ.opt or (actual == FloatType and
      value.literal.typ != nil and value.literal.typ.width != typ.width):
    err(value.line, "const '" & value.name & "' is declared " & $typ &
      ", but its value is not")
  if actual == IntType and value.value notin typ.rlo .. typ.rhi:
    err(value.line, "const '" & value.name & "' (" & $value.value &
      ") does not fit " & $typ)
  if actual == FloatType and typ.width == 4: value.literal.typ = typ

proc inlineTables(c: Ctx, e: Expr) =
  ## Replaces table names by their values, leaving one tree of literals.
  if e.kind == IdentExpr and e.sval in c.tables:
    var copy = c.tables[e.sval][]
    copy.line = e.line
    if e.wrapOpt:
      copy.wrapOpt = true
      copy.wrapSource = e.wrapSource
      copy.typ = e.typ
    e[] = copy
    return
  for kid in e.kids: c.inlineTables(kid)
  if e.kind == UnionProjectExpr:
    let payload = e.kids[0].kids[0]
    e[] = payload[]

proc checkStored(c: var Ctx, global: var GlobalDef) =
  ## Checks a stored value exactly like a local declaration, then records it.
  if global.checked: return
  if global.typ != nil and global.typ.kind in {LockType, ChannelType}:
    err(global.line, "a " & $global.typ & " cannot have a starting value")
  let s = Stmt(kind: LetStmt, name: global.name, typ: global.typ,
    init: global.init, line: global.line)
  c.checkStmt(s, false)
  if global.constant and hasOwned(s.typ):
    err(global.line, "const '" & global.name & "' cannot hold growable storage")
  c.delFacts(global.name)
  c.scopes[^1].del global.name
  c.inlineTables(s.init)
  global.typ = s.typ
  global.checked = true

proc checkModuleValue(c: var Ctx, global: var GlobalDef) =
  ## Checks one module-level initializer outside any routine.
  c.cur = Routine(kind: FuncRoutine)
  c.scopes = @[initTable[string, Sym]()]
  c.checkStored(global)
  c.scopes.setLen(0)
  if global.constant: c.tables[global.name] = global.init

proc checkLocalConst(c: var Ctx, s: Stmt) =
  ## A local constant is a scoped name; its table is stored once per program.
  var symbol = Sym(kind: GlobalSym, typ: s.typ)
  if s.init.kind in {FloatExpr, BoolExpr, IntExpr} or
      (s.init.kind == StrExpr and s.typ.isNil):
    if c.isDeclared(s.name):
      err(s.line, "'" & s.name & "' is already declared (shadowing is not allowed)")
    checkConstType(ConstDef(name: s.name, typ: s.typ, literal: s.init,
      line: s.line))
    symbol.literal = s.init
  else:
    var global = GlobalDef(name: s.name, typ: s.typ, init: s.init,
      line: s.line, constant: true, owner: c.cur.name)
    c.checkStored(global)
    global.name = c.cur.name & "_" & s.name
    while global.name in c.usedNames or global.name in c.globals or
        global.name in c.allRoutines:
      global.name.add "_"
    symbolNames[global.name] = symbolNames.getOrDefault(s.name, s.name)
    c.globals[global.name] = global.typ
    c.tables[global.name] = global.init
    c.module.globals.add global
    symbol.typ = global.typ
    symbol.table = global.name
  c.scopes[^1][s.name] = symbol
  # The name now stands for its value, so nothing is left to run.
  s[] = Stmt(kind: BlockStmt, line: s.line)[]

proc expandConst(c: Ctx, e: Expr): bool =
  ## Turns a scalar constant into its literal and a local table into its storage.
  if e.kind != IdentExpr: return false
  var literal = c.literals.getOrDefault(e.sval)
  for i in countdown(c.scopes.high, 0):
    if e.sval in c.scopes[i]:
      let symbol = c.scopes[i][e.sval]
      if symbol.table.len > 0:
        e.sval = symbol.table
        return false
      literal = symbol.literal
      break
  if literal.isNil: return false
  e[] = literalCopy(literal, e.line)[]
  true

proc tableValue(c: Ctx, e: Expr): Expr =
  ## Finds the literal that a constant path into a table selects.
  case e.kind
  of IdentExpr:
    result = c.tables.getOrDefault(e.sval)
  of IndexExpr:
    let base = c.tableValue(e.kids[0])
    if base != nil and base.kind == ArrayExpr and not base.wrapOpt:
      let index = c.tryConstEval(e.kids[1])
      if index.known and index.val in 0 .. base.kids.high:
        result = base.kids[index.val]
  of FieldExpr:
    let base = c.tableValue(e.kids[0])
    if base != nil and base.kind == ObjectExpr and not base.wrapOpt:
      let fields = deOpt(base.typ).fields
      for i, kid in base.kids:
        if fields[base.constructorField(i)].name == e.sval: return kid
  else:
    discard
