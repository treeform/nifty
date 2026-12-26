## Constant values and starting values. Included by parser.nim.

proc isConst(p: Parser, name: string): bool =
  name in p.consts or name in p.literals or name in p.tables

proc leaveConsts(p: var Parser, first: int) =
  ## Forgets the constants a finished block declared.
  while p.localConsts.len > first:
    let name = p.localConsts.pop()
    p.consts.del name
    p.literals.del name
    p.tables.excl name

proc enumConstant(p: Parser, e: Expr, target: Typ): Expr

proc isPlainInt(value: Expr): bool =
  ## An enum member is stored as an int, but keeps its own type.
  value.kind == IntExpr and not value.typ.isEnum

proc foldConst(p: Parser, e: Expr): Expr =
  ## Reduces a constant expression to literals, constructors, and table names.
  if p.placeholders: return e # Only calls and names matter in this scan.
  let member = p.enumConstant(e, nil)
  if member != nil: return member
  result = e
  case e.kind
  of IntExpr, FloatExpr, BoolExpr, StrExpr, NoneExpr:
    discard
  of IdentExpr:
    if e.sval in p.literals:
      new(result)
      result[] = p.literals[e.sval][]
      result.line = e.line
    elif e.sval.startsWith(MathPrefix) and e.sval.mathName in MathConstants:
      result = Expr(kind: FloatExpr, line: e.line,
        fval: mathConstant(e.sval.mathName))
    elif e.sval notin p.tables:
      result = Expr(kind: IntExpr, line: e.line, ival: p.evalConst(e))
  of FieldExpr: # Slot.lo and Slot.hi
    result = Expr(kind: IntExpr, line: e.line, ival: p.evalConst(e))
  of NegExpr:
    e.kids[0] = p.foldConst(e.kids[0])
    if e.kids[0].kind == FloatExpr:
      result = e.kids[0]
      result.fval = -result.fval
    else:
      result = Expr(kind: IntExpr, line: e.line, ival: p.evalConst(e))
  of BinExpr:
    for kid in e.kids.mitems:
      kid = p.foldConst(kid)
      if kid.typ.isEnum:
        err(e.line, "'" & e.sval & "' needs numbers, got " & $kid.typ)
    let floats = ord(e.kids[0].kind == FloatExpr) + ord(e.kids[1].kind == FloatExpr)
    if floats == 2:
      result = foldFloats(e.sval, e.kids[0], e.kids[1])
    elif floats == 1 and IntExpr in {e.kids[0].kind, e.kids[1].kind}:
      err(e.line, "'" & e.sval & "' cannot mix int and float constants; " &
        "write the int as a float, e.g. 2.0")
    else:
      result = Expr(kind: IntExpr, line: e.line, ival: p.evalConst(e))
  of ArrayExpr:
    for kid in e.kids.mitems: kid = p.foldConst(kid)
  of CallExpr:
    if e.sval notin p.types: err(e.line, "constant expression expected")
    for kid in e.kids.mitems: kid = p.foldConst(kid)
  else:
    err(e.line, "constant expression expected")

proc parseConst(p: var Parser): tuple[typ: Typ, value: Expr, table: bool] =
  ## Parses everything after a const name. Scalars act as literals; anything
  ## with a declared shape becomes a read-only table in static storage.
  if p.atOp(":"):
    discard p.next
    result.typ = p.parseType()
    if result.typ.opt: err(p.peek.line, "a const cannot be optional")
  p.expectOp("=")
  result.value = p.foldConst(p.parseExpr())
  case result.value.kind
  of IntExpr, BoolExpr: discard
  of FloatExpr:
    # Later constants fold with this width, so resolve known aliases now.
    var typ = result.typ
    while typ != nil and typ.name in p.aliases: typ = p.aliases[typ.name]
    if typ != nil and typ.kind == FloatType and typ.width == 4:
      result.value.typ = typ
      result.value.fval = float64(float32(result.value.fval))
  of StrExpr: result.table = result.typ != nil
  else: result.table = true
