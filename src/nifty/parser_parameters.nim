## Routine parameters: compile-time routine signatures and default values.

proc parseSignature(p: var Parser): Routine =
  ## Parses `proc(item: var $T): bool`, the shape a routine argument must have.
  let t = p.next
  result = Routine(kind: (if t.text == "func": FuncRoutine else: ProcRoutine),
    line: t.line)
  p.expectOp("(")
  while not p.atOp(")"):
    if result.params.len > 0: p.expectOp(",")
    var names = @[p.expectIdent()]
    while p.atOp(","):
      discard p.next
      names.add p.expectIdent()
    p.expectOp(":")
    let isVar = p.atIdent("var")
    if isVar: discard p.next
    if p.atIdent("proc") or p.atIdent("func"):
      err(p.peek.line, "a routine parameter cannot itself take routines")
    let typ = p.parseType()
    for name in names:
      result.params.add Param(name: name, typ: typ, isVar: isVar)
  p.expectOp(")")
  if p.atOp(":"):
    discard p.next
    result.ret = p.parseType()

proc enumConstant(p: Parser, e: Expr, target: Typ): Expr =
  ## Resolves French or Side.French, preferring the parameter's own enum.
  proc member(typ: Typ, at: int): Expr =
    if at >= 0: result = Expr(kind: IntExpr, line: e.line, ival: at, typ: typ)
  if e.kind == FieldExpr:
    if e.kids[0].kind == IdentExpr:
      let typ = p.types.getOrDefault(e.kids[0].sval)
      if typ.isEnum: return member(typ, typ.enums.names.find(e.sval))
  elif e.kind == IdentExpr:
    if target.isEnum and e.sval in target.enums.keys:
      return member(target, target.enums.keys.find(e.sval))
    for typ in p.types.values:
      if typ.isEnum and e.sval in typ.enums.keys:
        return member(typ, typ.enums.keys.find(e.sval))

proc constantValue(p: Parser, e: Expr, target: Typ = nil): Expr =
  ## Folds named constants, so a default means the same thing in every caller.
  result = p.enumConstant(e, target)
  if result != nil: return
  case e.kind
  of IntExpr, FloatExpr, BoolExpr, StrExpr, NoneExpr:
    return e
  of IdentExpr, BinExpr:
    if e.kind == BinExpr or e.sval in p.consts:
      return Expr(kind: IntExpr, line: e.line, ival: p.evalConst(e))
  of NegExpr:
    result = Expr(kind: NegExpr, line: e.line, kids: @[p.constantValue(e.kids[0])])
    if result.kids[0].kind == IntExpr:
      result = Expr(kind: IntExpr, line: e.line, ival: p.evalConst(result))
    return
  of ArrayExpr, CallExpr:
    if e.kind == ArrayExpr or e.sval in p.types:
      for i, child in e.kids: e.kids[i] = p.constantValue(child)
      return e
  else: discard
  err(e.line, "a default value must be a constant")

proc addParameters(p: var Parser, r: Routine, names: seq[string], isVar: bool) =
  ## Finishes one `name: type = default` group after its colon and `var`.
  let line = p.peek.line
  var signature: Routine
  var typ: Typ
  if p.atIdent("proc") or p.atIdent("func"):
    if isVar: err(line, "a routine parameter cannot be var")
    if names.len > 1: err(line, "declare each routine parameter separately")
    signature = p.parseSignature()
    typ = Typ(kind: TypeVarType, gname: names[0])
  else:
    typ = p.parseType()
  var value: Expr
  if p.atOp("="):
    if isVar: err(line, "a var parameter cannot have a default value")
    if signature != nil: err(line, "a routine parameter cannot have a default value")
    discard p.next
    value = p.constantValue(p.parseExpr(), typ)
  elif r.params.len > 0 and r.params[^1].default != nil:
    err(line, "parameter '" & names[0] & "' needs a default value, because '" &
      r.params[^1].name & "' before it has one")
  for name in names:
    r.params.add Param(name: name, typ: typ, isVar: isVar,
      signature: signature, default: value)

proc labelParameters(m: Module) =
  ## Callers name a parameter as its module spells it, before renaming.
  for routine in m.routines:
    for parameter in routine.params.mitems:
      parameter.label = m.sourceNames.getOrDefault(parameter.name, parameter.name)

proc sizeParameters(p: Parser, params: seq[string], fields: seq[Token]): seq[bool] =
  ## Tells which $names of a generic object stand for sizes, not types.
  const Arithmetic = ["..", "..<", "+", "-", "*", "/"]
  proc op(at: int): string =
    if at in 0 .. fields.high and fields[at].kind == OpToken: fields[at].text else: ""
  result = newSeq[bool](params.len)
  var open: seq[tuple[name: string, argument: int]]
  for i, token in fields:
    if token.kind != OpToken: continue
    case token.text
    of "[", "(":
      open.add ((if i > 0: fields[i - 1].text else: ""), 0)
    of "]", ")":
      if open.len > 0: discard open.pop
    of ",":
      if open.len > 0: inc open[^1].argument
    of "$":
      let param = if i < fields.high: params.find(fields[i + 1].text) else: -1
      if param < 0: continue
      let (before, after) = (op(i - 1), op(i + 2))
      if before in Arithmetic or after in Arithmetic:
        result[param] = true
      elif open.len > 0 and before in ["[", ","] and after in [",", "]"]:
        let (name, argument) = open[^1]
        if name == "string" or (argument == 0 and after == "," and
            name in ["array", "seq", "queue", "channel", "table"]):
          result[param] = true
        elif name in p.genericObjects and
            argument < p.genericObjects[name].paramIsSize.len and
            p.genericObjects[name].paramIsSize[argument]:
          result[param] = true
    else: discard

proc parseTemplateBody*(r: Routine): seq[Stmt] =
  ## Parses a generic body before its $names are bound. Types and constants
  ## are placeholders: this tree only shows calls, globals and lock scopes.
  var toks = r.toks[r.bodyStart .. ^1]
  toks.add Token(kind: EofToken, line: r.toks[^1].line)
  var p = Parser(toks: toks, symbolicExpr: true, placeholders: true)
  if r.scope != nil: p.genericObjects = r.scope.genericObjects
  p.parseBody()
