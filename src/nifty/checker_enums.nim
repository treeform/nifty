## Keeps enums apart from ints and from each other. An enum is stored and
## proven as a small range, so every use that wants a plain int is named here.

proc expectVal(c: var Ctx, e: Expr): Typ

proc enumMember(e: Expr, typ: Typ, ordinal: int) =
  ## Replaces a member name with its typed ordinal.
  e[] = Expr(kind: IntExpr, line: e.line, ival: int64(ordinal), typ: typ)[]
  e.setFact Fact(lo: e.ival, hi: e.ival, notZero: ordinal != 0)

proc hintEnum(c: Ctx, e: Expr, target: Typ) =
  ## Lets a known destination choose between enums that share a member name.
  if e == nil or not target.isEnum:
    return
  if e.kind == IfExpr:
    for i, kid in e.kids:
      if i > 0 and (not e.isCase or i mod 2 == 0 or
          (e.bval and i == e.kids.high)):
        c.hintEnum(kid, target)
  elif e.kind == IdentExpr:
    let owners = c.enumMembers.getOrDefault(e.sval)
    for owner in owners:
      if owners.len > 1 and owner.name == target.name:
        e.enumMember(owner, owner.enums.keys.find(e.sval))
        return

proc resolveEnumMember(c: Ctx, e: Expr): bool =
  ## Resolves a bare member such as French.
  if e.sval notin c.enumMembers:
    return false
  let owners = c.enumMembers[e.sval]
  let ordinal = owners[0].enums.keys.find(e.sval)
  if owners.len > 1:
    let name = owners[0].enums.names[ordinal]
    err(e.line, "'" & name & "' is a member of both " & owners[0].name &
      " and " & owners[1].name & "; write " & owners[0].name & "." & name)
  e.enumMember(owners[0], ordinal)
  true

proc resolveEnumField(c: Ctx, e: Expr): bool =
  ## Resolves a qualified member such as Side.French.
  let base = e.kids[0]
  if base.kind != IdentExpr or not c.namedTypes.getOrDefault(base.sval).isEnum:
    return false
  let typ = c.namedTypes[base.sval]
  let ordinal = typ.enums.names.find(e.sval)
  if ordinal < 0:
    err(e.line, "enum " & typ.name & " has no member '" & e.sval & "'")
  e.enumMember(typ, ordinal)
  true

proc convertEnum(c: var Ctx, e: Expr, name: string): bool =
  ## Checks int(side) and Side(n). Both keep the number, so facts carry over.
  let target = c.namedTypes.getOrDefault(name)
  if not (target.isEnum or (name == "int" and name notin c.allRoutines)):
    return false
  if e.kids.len != 1 or e.argNames.len > 0:
    err(e.line, name & "(x) takes exactly one value")
  let
    value = e.kids[0]
    source = c.expectVal(value)
  rejectOpt(source, value)
  if target.isEnum:
    if source.kind != IntType or source.isEnum:
      err(e.line, name & "(x) converts an int, got " & $source)
    if not exprFact(value).fits(target):
      err(e.line, "cannot prove " & rangeStr(exprFact(value)) & " is a member of " &
        name & " (0 .. " & $target.rhi & "); guard or clamp first")
  elif not source.isEnum:
    err(e.line, "int(x) converts an enum, got " & $source)
  let typ = if target.isEnum: target else: intType(0, source.rhi)
  if value.kind == IntExpr:
    value.typ = typ
    e[] = value[]
  else:
    e[] = Expr(kind: BinExpr, line: e.line, sval: "+", typ: typ, enumCast: true,
      kids: @[value, Expr(kind: IntExpr, line: e.line, typ: intType())])[]
    e.setFact exprFact(value)
  true

proc checkEnumOperands(e: Expr, a, b: Typ) =
  ## Enums compare within one type and have no arithmetic.
  if not a.isEnum and not b.isEnum:
    return
  if e.sval notin ["==", "!=", "<", "<=", ">", ">="]:
    err(e.line, "'" & e.sval & "' needs int operands, got " & $a & " and " & $b &
      "; convert an enum with int(x)")
  if not typeEq(a, b):
    err(e.line, "cannot compare " & $a & " with " & $b)

proc checkEnumKey(e: Expr, key: Typ, what: string) =
  ## An index or key belongs to the container's own domain.
  if (e.typ.isEnum or key.isEnum) and not (e.typ.isEnum and typeEq(e.typ, key)):
    err(e.line, what & " must be " & (if key == nil: "an int" else: $key) &
      ", got " & $e.typ)

proc methodDomain(base: Typ, name: string, i: int): Typ =
  ## The element or key type that builtin argument `i` must have, if any.
  case base.kind
  of SetType: base.elem
  of DenseMapType, SparseMapType: (if i == 1: base.elem else: base.val)
  of ArrayType, SeqType, QueueType, ChannelType:
    if i == (if name == "insert": 2 else: 1) and
        name in ["add", "push", "insert", "send", "contains", "find"]: base.elem
    else: nil
  else: nil

proc checkEnumUse(e: Expr) =
  ## Rejects enums where a builtin operation expects a plain int.
  case e.kind
  of NegExpr:
    e.kids[0].checkEnumKey(nil, "unary '-' operand")
  of CallExpr:
    if e.sval in ["float32", "float64"] and e.kids.len == 1:
      e.kids[0].checkEnumKey(nil, e.sval & "(x) operand")
  of MethodExpr:
    let base = e.kids[0].typ
    if base == nil or base.opt:
      return
    for i in 1 ..< e.kids.len:
      if e.kids[i].typ == nil or e.kids[i].typ.kind != IntType:
        continue
      let wanted = methodDomain(base, e.sval, i)
      if wanted == nil or not wanted.opt:
        e.kids[i].checkEnumKey(wanted, e.sval & " argument " & $i)
  else:
    discard
