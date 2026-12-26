## Default values, and routines passed to generic routines at compile time.
## A routine argument is never a value: each distinct one makes an instance
## whose body calls that routine directly.

proc checkStmt(c: var Ctx, s: Stmt, topLevel: bool)

proc signatureText(r: Routine): string =
  ## Prints a routine's shape the way a routine parameter declares it.
  result = $r.kind & "("
  for i, parameter in r.params:
    if i > 0: result.add ", "
    result.add (if parameter.label != "": parameter.label else: parameter.name)
    result.add ": "
    if parameter.isVar: result.add "var "
    result.add $parameter.typ
  result.add ")"
  if r.ret != nil: result.add ": " & $r.ret

proc arrange(c: var Ctx, e: Expr, r: Routine, name: string, ats: var seq[Typ]) =
  ## Puts already checked arguments into parameter order and checks defaults.
  let written = e.arrangeArguments(r, name)
  if written.len > 0:
    var arranged = newSeq[Typ](r.params.len)
    for i, position in written:
      if position >= 0: arranged[i] = ats[position]
      elif e.kids[i].kind != NoneExpr: arranged[i] = c.expectVal(e.kids[i])
    ats = arranged
  for i, parameter in r.params:
    let given = c.routineCandidates(e.kids[i]).len > 0
    if given and parameter.signature.isNil:
      err(e.kids[i].line, "'" & e.kids[i].sval &
        "' is a routine, not a value (call it with parentheses)")
    if not given and parameter.signature != nil:
      err(e.kids[i].line, "argument '" & parameter.label & "' of '" & name &
        "' must name a " & signatureText(parameter.signature))

proc unifyPat(c: Ctx, pat, at: Typ, sizes: var Table[string, int64],
    typs: var Table[string, Typ], order: var seq[string],
    line: int, gname: string, argExpr: Expr = nil)

proc bindSignatureType(c: Ctx, pat, at: Typ, sizes: var Table[string, int64],
    typs: var Table[string, Typ], order: var seq[string], line: int) =
  ## Requires the exact type a signature asks for, binding new $names.
  if (pat == nil) != (at == nil): err(line, "")
  if pat == nil: return
  if not hasTypeVar(pat):
    if not (typeEq(pat, at) and typeRangeEq(pat, at) and pat.opt == at.opt):
      err(line, "")
    return
  c.unifyPat(pat, at, sizes, typs, order, line, "")
  if pat.kind != TypeVarType and pat.genericName == "":
    c.bindSignatureType(pat.elem, at.elem, sizes, typs, order, line)
    c.bindSignatureType(pat.val, at.val, sizes, typs, order, line)

proc bindRoutine(c: Ctx, gname: string, parameter: Param, e: Expr,
    sizes: var Table[string, int64], typs: var Table[string, Typ],
    order: var seq[string]): string =
  ## Picks the one routine of this name that has the required signature.
  let
    wanted = parameter.signature
    candidates = c.routineCandidates(e)
    before = (sizes, typs, order)
  var generic = false
  for name in candidates:
    if name notin c.routineTab:
      generic = generic or name in c.generics
      continue
    let routine = c.routineTab[name]
    if routine.kind == ThreadRoutine or routine.params.len != wanted.params.len or
        (wanted.kind == FuncRoutine and routine.kind != FuncRoutine):
      continue
    var trial = before
    try:
      for i, pattern in wanted.params:
        if pattern.isVar != routine.params[i].isVar: err(e.line, "")
        c.bindSignatureType(pattern.typ, routine.params[i].typ,
          trial[0], trial[1], trial[2], e.line)
      c.bindSignatureType(wanted.ret, routine.ret,
        trial[0], trial[1], trial[2], e.line)
    except NiftyError:
      continue
    if result != "":
      err(e.line, "'" & e.sval & "' names several routines that fit argument '" &
        parameter.label & "' of '" & gname & "'")
    result = name
    (sizes, typs, order) = trial
  if result == "":
    var binds: seq[string]
    for name in before[2]:
      binds.add "$" & name & " = " &
        (if name in before[0]: $before[0][name] else: $before[1][name])
    let got =
      if candidates.len > 1: "no overload of '" & e.sval & "' matches"
      elif generic: "'" & e.sval & "' is generic; pass a concrete routine"
      else: "'" & e.sval & "' is " & signatureText(c.routineTab[candidates[0]])
    err(e.line, "argument '" & parameter.label & "' of '" & gname &
      "' must be " & signatureText(wanted) &
      (if binds.len > 0: " with " & binds.join(", ") else: "") & "; " & got)
  if result == c.cur.name:
    err(e.line, "recursion is not allowed: '" & e.sval & "' passes itself to '" &
      gname & "'")
  if result notin c.checked:
    err(e.line, "'" & e.sval & "' is passed before its declaration " &
      "(declare-before-use keeps the call graph recursion-free)")

proc bindCalls(e: Expr, targets: Table[string, string]) =
  ## Points an instance's uses of a routine parameter at the real routine.
  if e.isNil: return
  if e.sval in targets and (e.kind in {CallExpr, IdentExpr} or
      (e.kind == MethodExpr and e.sval notin builtinMethods)):
    if e.kind == MethodExpr: e.kind = CallExpr
    e.sval = targets[e.sval]
    e.directCall = true
  for child in e.kids: bindCalls(child, targets)

proc bindCalls(body: seq[Stmt], targets: Table[string, string]) =
  for s in body:
    for e in [s.init, s.lhs, s.rhs, s.cond, s.lo, s.hi, s.value]:
      bindCalls(e, targets)
    for e in s.args: bindCalls(e, targets)
    bindCalls(s.body, targets)
    for branch in s.elifs:
      bindCalls(branch.cond, targets)
      bindCalls(branch.body, targets)
    bindCalls(s.elseBody, targets)

proc dropRoutineArguments(e: Expr, r: Routine) =
  ## An instance has no parameter left for a bound routine.
  if e.kids.len != r.params.len: return
  var
    position = newSeq[int](e.kids.len)
    values: seq[Expr]
    order: seq[int]
  for i, parameter in r.params:
    position[i] = values.len
    if parameter.signature.isNil: values.add e.kids[i]
  if values.len == e.kids.len: return
  for i in e.evalOrder:
    if r.params[i].signature.isNil: order.add position[i]
  e.kids = values
  e.evalOrder = order

proc checkDefaults(c: var Ctx, r: Routine) =
  ## Uses the rules of an initialized local of the parameter's type.
  for parameter in r.params:
    if parameter.default.isNil: continue
    # A borrowed text parameter takes any literal without a copy.
    if parameter.default.kind == StrExpr and not parameter.typ.opt and
        (parameter.typ.kind == CStringType or
          (parameter.typ.kind == StringType and parameter.typ.dynamic)): continue
    c.scopes = @[initTable[string, Sym]()]
    let
      earlier = c.errors.len
      origin = "  in the default value of '" & parameter.label & "'"
    try:
      c.checkStmt(Stmt(kind: LetStmt, line: r.line, name: "default value",
        typ: parameter.typ, init: copyUpdateExpr(parameter.default)), true)
      c.errors.addNote(earlier, origin)
    except NiftyError as ex:
      ex.addNote origin
      raise ex
  c.facts = initTable[string, Fact]()
