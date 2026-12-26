## Builtin float maths, and arithmetic operators on objects.

const OperatorRoutines = {"+": "add", "-": "sub", "*": "mul", "/": "div"}.toTable

proc mathRoutine(c: var Ctx, name: string, line: int) =
  ## Adds a routine of the maths module to the program on its first use.
  ## The body is checked after all user routines; see checkMathRoutines.
  if name in c.routineTab: return
  if c.mathModule == nil: c.mathModule = parse(mathTokens(line))
  for r in c.mathModule.routines:
    if r.name != name: continue
    for definition in c.mathModule.types:
      if typeEq(definition.typ, r.ret) and definition.name notin c.namedTypes:
        c.namedTypes[definition.name] = definition.typ
        c.module.types.add definition
        discard c.module.ensureTypeId(definition.typ)
    c.module.sourceNames[name] = r.sourceName
    c.allRoutines.incl name
    c.checked.incl name
    c.routineTab[name] = r
    c.mathRoutines.add r
    return
  err(line, "unknown func or proc: '" & name & "'")

proc checkMathRoutines(c: var Ctx) =
  ## Checking a body may add the routines that it calls.
  var i = 0
  while i < c.mathRoutines.len:
    c.checkRoutine(c.mathRoutines[i])
    inc i

proc checkMathCall(c: var Ctx, e: Expr): bool =
  ## Resolves a call to a builtin that no visible user routine replaces.
  ## Float32 values are computed as float64 and rounded once.
  let name = e.sval.mathName
  if name == e.sval and name in c.allRoutines: return false
  let internal = MathPrefix & name
  if name in ["bits", "fromBits"] and name != e.sval:
    discard c.expectVal(e.kids[0])
    if name == "bits":
      e.typ = intType()
      e.setFact fullFact()
    elif e.kids[0].kind == IntExpr:
      e[] = Expr(kind: FloatExpr, line: e.line,
        fval: cast[float64](e.kids[0].ival), typ: floatType(8, "float64"))[]
    else:
      e.typ = floatType(8, "float64")
    return true
  if name notin MathOperations and name notin MathFunctions:
    if name == e.sval or name in MathConstants: return false
    c.mathRoutine(internal, e.line) # A helper inside the maths module.
    return false
  let arity = if name in ["atan2", "pow", "hypot"]: 2 else: 1
  if e.kids.len != arity:
    err(e.line, "'" & name & "' expects " & $arity & " argument(s), got " &
      $e.kids.len)
  # Literals take the width of the other argument.
  var want: Typ
  for literals in [false, true]:
    for arg in e.kids:
      if not literals: rejectOpt(c.expectVal(arg), arg)
      if want == nil and arg.typ.kind == FloatType and
          arg.isNumericLiteral == literals:
        want = arg.typ
  if want == nil: want = floatType(8, "float64")
  for arg in e.kids:
    discard coerceFloatLit(arg, want)
    if arg.typ.kind != FloatType:
      err(arg.line, "'" & name & "' needs a float, got " & $arg.typ &
        (if arg.typ.kind == IntType: "; convert explicitly with float64(x)" else: ""))
    if arg.typ.width != want.width:
      err(arg.line, "'" & name & "' cannot mix " & $want & " and " & $arg.typ &
        "; convert explicitly (float64(x) or float32(x))")
  e.typ = want
  e.sval = internal
  if name in MathOperations: return true
  c.mathRoutine(internal, e.line)
  if want.width == 4:
    let wide = floatType(8, "float64")
    let call = Expr(kind: CallExpr, line: e.line, sval: internal, typ: wide)
    for arg in e.kids:
      call.kids.add Expr(kind: CallExpr, line: arg.line, sval: "float64",
        kids: @[arg], typ: wide)
    e.sval = "float32"
    e.kids = @[call]
  true

proc checkMathConstant(c: Ctx, e: Expr): bool =
  ## pi and tau are literals, so they fit float32 and float64 alike.
  let name = e.sval.mathName
  if name notin MathConstants or (name == e.sval and c.isDeclared(name)):
    return false
  e.kind = FloatExpr
  e.fval = if name == "pi": cast[float64](0x400921FB54442D18'u64)
    else: cast[float64](0x401921FB54442D18'u64)
  e.typ = floatType(8, "float64")
  true

proc checkOperator(c: var Ctx, e: Expr, bigOk: bool): bool =
  ## Rewrites arithmetic on an object to a call of the func it names, just as
  ## a property becomes getX or setX. The operands are already checked.
  var isObject = false
  for operand in e.kids:
    isObject = isObject or (operand.typ.kind in {ObjectType, UnionType} and
      not operand.typ.opt)
  if not isObject or (e.kind == BinExpr and e.sval notin OperatorRoutines):
    return false
  let operator = if e.kind == NegExpr: "-" else: e.sval
  let wanted = if e.kind == NegExpr: "neg" else: OperatorRoutines[operator]
  let routine = if e.dotHooks == nil: ""
    elif e.kind == NegExpr: e.dotHooks.negate
    else: e.dotHooks.routine
  if routine == "":
    var types = $e.kids[0].typ
    if e.kids.len > 1: types.add ", " & $e.kids[1].typ
    err(e.line, "'" & operator & "' on objects needs a visible func " & wanted &
      "(" & types & ")")
  if e.expandedUpdate:
    err(e.line, "self-update must use '" & operator & "='")
  e.kind = CallExpr
  e.sval = routine
  e.dotHooks = nil
  for operand in e.kids: operand.checkedReceiver = true
  c.allowBigRet = bigOk
  if c.checkExpr(e) == nil or c.routineTab[e.sval].kind != FuncRoutine:
    err(e.line, "'" & operator & "' needs '" & wanted &
      "' to be a func that returns a value")
  true
