## Starting values and constant tables as C initializers. Included by codegen.nim.

proc staticDefault(t: Typ, o: var string) =
  ## Spells the default value of a field the constructor left out.
  if not needsDefaultInit(t):
    o.add(if t.opt or t.kind notin {IntType, FloatType, BoolType, OpaqueType}: "{0}"
      else: "0")
    return
  case t.kind
  of IntType: o.add integerLiteral(defaultInt(t))
  of ArrayType:
    o.add "{"
    for i in 0 ..< t.len:
      if i > 0: o.add ", "
      staticDefault(t.elem, o)
    o.add "}"
  of UnionType:
    o.add "{ .m_tag = " & $t.members[0].typeId & "ULL, .m_payload.m_" &
      t.members[0].name & " = "
    staticDefault(t.members[0], o)
    o.add " }"
  else:
    o.add "{ "
    for i, field in t.fields:
      if i > 0: o.add ", "
      o.add ".m_" & field.name & " = "
      staticDefault(field.typ, o)
    o.add " }"

proc staticValue(e: Expr, t: Typ, o: var string) =
  ## Spells one checked literal tree as a C initializer.
  if e.wrapOpt:
    e.wrapOpt = false
    o.add "{ .m_val = "
    staticValue(e, e.wrapSource, o)
    o.add ", .m_ok = true }"
    e.wrapOpt = true
    return
  case e.kind
  of NoneExpr: o.add "{0}"
  of IntExpr: o.add integerLiteral(e.ival)
  of FloatExpr:
    o.add floatLiteral(Expr(kind: FloatExpr, fval: e.fval, typ: t))
  of BoolExpr: o.add(if e.bval: "true" else: "false")
  of StrExpr:
    o.add "{ .m_len = " & $e.sval.len & "LL, .m_data = " & cQuote(e.sval) & " }"
  of ArrayExpr:
    o.add "{"
    for i, kid in e.kids:
      if i > 0: o.add(if kid.kids.len > 0: ",\n  " else: ", ")
      staticValue(kid, t.elem, o)
    o.add "}"
  of ObjectExpr:
    if e.kids.len == 0:
      staticDefault(t, o)
      return
    var values = newSeq[Expr](t.fields.len)
    for i, kid in e.kids: values[e.constructorField(i)] = kid
    o.add "{ "
    for i, field in t.fields:
      if i > 0: o.add ", "
      o.add ".m_" & field.name & " = "
      if values[i].isNil: staticDefault(field.typ, o)
      else: staticValue(values[i], field.typ, o)
    o.add " }"
  of UnionWrapExpr:
    let member = e.kids[0].typ
    o.add "{ .m_tag = " & $member.typeId & "ULL, .m_payload.m_" & member.name & " = "
    staticValue(e.kids[0], member, o)
    o.add " }"
  else:
    raise newException(NiftyError,
      "Internal compiler error: value is not constant: " & $e.kind)
