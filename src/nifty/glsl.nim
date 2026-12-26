## Compile a shader block with the Nifty parser and shader-specific type rules.
## Only data types and pure operations mapped here can reach GLSL.
import std/[sets, tables, strutils, sequtils, math]
import common, lexer, parser, types, glsltypes, assignmentupdates, callarguments,
  caselowering, constants
export ShaderStage, ShaderSource

type
  Binding = object
    value: GValue
    writable: bool
    arrayLen: int64 # 0 for a scalar binding, -1 for an SSBO
    writeOnly: bool
  Stage = ref object
    kind: ShaderStage
    entry: Routine
    helpers: Table[string, Routine]
    visiting, emitted: HashSet[string]
    constants: Table[string, int64]
    literals: Table[string, Expr]
    inputs, outputs, uniforms: Table[string, GType]
    declarations: seq[ShaderUniform]
    resources: Table[string, Binding]
    sharedArrays: seq[GlobalDef]
    slots: HashSet[string]
    macros: HashSet[string]
    header, functions: string
    helperSteps: Table[string, int64]
    longestLoop: int64
  Body = ref object
    stage: Stage
    locals: Table[string, Binding]
    written: HashSet[string]
    helper: bool
    returns: GType
    depth, loops: int
    code: string
    cases: int ## Case subjects bound so far.
    steps: int64 ## Loop iterations so far.
    repeats: int64 ## How often the statement being compiled can run.
  ExpandShader* = proc(tokens: seq[Token], defines: HashSet[string]): seq[Token] {.closure.}

const
  # Use Nifty's generic-object parser for the declaration-only wrappers.
  Prelude = """
object Uniform[$T] =
  value: $T
object Attribute[$T] =
  value: $T
object ReadBuffer[$T] =
  value: $T
object WriteBuffer[$T] =
  value: $T
object StorageBuffer[$T] =
  value: $T
"""
  Reserved = """
attribute const uniform varying buffer shared coherent volatile restrict readonly
writeonly atomic_uint layout centroid flat smooth noperspective patch sample
break continue do for while switch case default if else subroutine in out inout
float double int void bool true false invariant precise discard return struct
lowp mediump highp precision main common partition active asm class union enum
typedef template this resource goto inline noinline public static extern external
interface long short half fixed unsigned superp input output filter sizeof cast
namespace using sampler2DArray sampler3D sampler2DShadow
""".splitWhitespace

func saturatingProduct(a, b: int64): int64 =
  if a == 0 or b == 0: 0'i64
  elif a > high(int64) div b: high(int64)
  else: a * b

proc addSteps(b: Body, count: int64) =
  ## Adds iterations of one loop or helper call at the current nesting.
  let steps = saturatingProduct(b.repeats, count)
  b.steps = if steps > high(int64) - b.steps: high(int64) else: b.steps + steps

proc validName(name: string, line: int) =
  if name.len == 0 or not (name[0].isAlphaAscii or name[0] == '_') or
      not name.allCharsInSet(IdentChars) or "__" in name or
      name.startsWith("gl_") or name.startsWith("GL_") or
      name.startsWith("nifty_") or name in Reserved:
    err(line, "reserved or invalid GLSL name '" & name & "'")
  for typ in GType:
    if name == $typ: err(line, "reserved GLSL name '" & name & "'")

proc addLocal(b: Body, name: string, t: GType, line: int, writable = false,
    public = false) =
  if name in b.locals or name in b.stage.constants or
      name in b.stage.literals or name in b.stage.macros:
    err(line, "duplicate shader name '" & name & "'")
  if "__" in name or name.startsWith("gl_"):
    err(line, "reserved shader name '" & name & "'")
  let code = if public: name else: "nifty_v" & name
  b.locals[name] = Binding(value: GValue(typ: t, code: code), writable: writable)

proc builtin(s: Stage, name: string): Binding =
  template built(t: GType, mutable = false): Binding =
    Binding(value: GValue(typ: t, code: name), writable: mutable)
  case s.kind
  of shaderCompute:
    case name
    of "gl_GlobalInvocationID", "gl_LocalInvocationID", "gl_WorkGroupID",
        "gl_NumWorkGroups", "gl_WorkGroupSize": return built(gUVec3)
    of "gl_LocalInvocationIndex": return built(gUint)
    else: discard
  of shaderVertex:
    case name
    of "gl_Position": return built(gVec4, true)
    of "gl_PointSize": return built(gFloat, true)
    of "gl_VertexID", "gl_InstanceID": return built(gInt)
    else: discard
  of shaderFragment:
    case name
    of "gl_FragCoord": return built(gVec4)
    of "gl_FragDepth": return built(gFloat, true)
    of "gl_FrontFacing": return built(gBool)
    of "gl_PointCoord": return built(gVec2)
    else: discard

proc intLiteral(value: int64, line: int): string =
  if value < low(int32) or value > high(int32): err(line, "shader int outside int32")
  if value == low(int32): "(-2147483647 - 1)" else: $value

proc emitHelper(s: Stage, r: Routine)
proc expr(b: Body, e: Expr, write = false): GValue

proc call(b: Body, e: Expr, statement = false): GValue =
  if e.sval notin b.stage.helpers:
    if e.argNames.len > 0:
      err(e.line, "shader builtin '" & e.sval & "' takes no named arguments")
    let args = e.kids.mapIt(b.expr(it))
    return intrinsic(e.sval, args, b.stage.kind, e.line)
  let r = b.stage.helpers[e.sval]
  discard e.arrangeArguments(r, r.name)
  if (r.ret == nil) != statement: err(e.line, "wrong use of shader routine " & r.name)
  var args: seq[GValue]
  for i, param in r.params:
    let arg = b.expr(e.kids[i], param.isVar)
    arg.require(shaderType(param.typ, r.line), e.line)
    args.add arg
  b.stage.emitHelper(r)
  b.addSteps(b.stage.helperSteps[r.name])
  GValue(typ: shaderType(r.ret, r.line),
    code: "nifty_f" & r.name & "(" & args.mapIt(it.code).join(", ") & ")")

proc constInt(b: Body, e: Expr): int64 =
  case e.kind
  of IntExpr: return e.ival
  of IdentExpr:
    if e.sval in b.stage.constants: return b.stage.constants[e.sval]
  of NegExpr:
    let n = b.constInt(e.kids[0])
    if n != low(int64): return -n
  else: discard
  err(e.line, "shader loop bounds and indices require integer constants")

proc caseTest(b: Body, subject, labels: Expr, used: var seq[CaseRange]): Expr =
  ## Tests one arm. Shader ints have no range, so only repeats are rejected.
  var arm: seq[CaseRange]
  for label in labels.kids:
    var item: CaseRange
    if label.kind == BinExpr and label.sval in ["..", "..<"]:
      item = (b.constInt(label.kids[0]), b.constInt(label.kids[1]))
      if item.lo > item.hi or (label.sval == "..<" and item.lo == item.hi):
        err(label.line, "empty case range")
      if label.sval == "..<": dec item.hi
    else:
      item = (b.constInt(label), b.constInt(label))
    if overlap(used, item).found: err(label.line, "duplicate shader case label")
    used.addRange item
    arm.addRange item
  caseCondition(subject, arm, @[], labels.line)

proc expandCaseExpr(b: Body, e: Expr): Expr =
  ## A shader case expression becomes nested conditional expressions.
  if not stableUpdateExpr(e.kids[0]):
    err(e.line, "a case expression reads its subject more than once; " &
      "bind the value with let first")
  if not e.bval: err(e.line, "a shader case needs else")
  b.expr(e.kids[0]).require(gInt, e.line)
  var used: seq[CaseRange]
  var tests: seq[Expr]
  for i in countup(1, e.kids.len - 3, 2):
    tests.add b.caseTest(e.kids[0], e.kids[i], used)
  result = e.kids[^1]
  for i in countdown(tests.high, 0):
    result = Expr(kind: IfExpr, line: e.line,
      kids: @[tests[i], e.kids[2 + 2 * i], result])

proc expr(b: Body, e: Expr, write = false): GValue =
  if write and e.kind notin {IdentExpr, FieldExpr, IndexExpr}:
    err(e.line, "invalid shader assignment target")
  case e.kind
  of IntExpr:
    result = GValue(typ: gInt, code: intLiteral(e.ival, e.line))
  of FloatExpr:
    if abs(e.fval) > 3.4028234663852886e38 or classify(e.fval) in {fcInf, fcNegInf, fcNan}:
      err(e.line, "shader literal outside float32")
    result = GValue(typ: gFloat, code: $e.fval)
  of BoolExpr:
    result = GValue(typ: gBool, code: $e.bval)
  of IdentExpr:
    if not write and e.sval in b.stage.constants:
      return GValue(typ: gInt, code: intLiteral(b.stage.constants[e.sval], e.line))
    if not write and e.sval in b.stage.literals:
      return b.expr(literalCopy(b.stage.literals[e.sval], e.line))
    var binding = b.locals.getOrDefault(e.sval)
    if binding.value.typ == gVoid:
      binding = b.stage.resources.getOrDefault(e.sval)
    if binding.arrayLen != 0: err(e.line, "index shader array " & e.sval)
    if binding.value.typ == gVoid:
      binding = b.stage.builtin(e.sval)
      if b.helper: binding.writable = false
    if binding.value.typ == gVoid: err(e.line, "unknown shader identifier '" & e.sval & "'")
    if write and not binding.writable: err(e.line, "read-only shader value '" & e.sval & "'")
    if write: b.written.incl e.sval
    result = binding.value
  of IndexExpr:
    let base = e.kids[0]
    if base.kind == IdentExpr:
      let binding = b.locals.getOrDefault(base.sval, b.stage.resources.getOrDefault(base.sval))
      if binding.arrayLen != 0:
        if write and not binding.writable: err(e.line, "read-only shader buffer " & base.sval)
        if not write and binding.writeOnly: err(e.line, "write-only shader buffer " & base.sval)
        let index = b.expr(e.kids[1])
        index.require(gInt, e.line)
        let last = if binding.arrayLen < 0: base.sval & ".length() - 1" else: $(binding.arrayLen-1)
        return GValue(typ: binding.value.typ, code: base.sval & "[clamp(" & index.code & ", 0, " & last & ")]")
    result = indexValue(b.expr(e.kids[0], write), b.constInt(e.kids[1]), e.line)
  of FieldExpr:
    if not write and e.sval in ["length", "normalize", "float32", "int32", "uint32",
        "toRadians", "toDegrees", "inverse", "transpose"]:
      return b.call(e)
    result = swizzle(b.expr(e.kids[0], write), e.sval, e.line, write)
  of MethodExpr, CallExpr:
    result = b.call(e)
  of NegExpr, NotExpr:
    let a = b.expr(e.kids[0])
    if e.kind == NotExpr: a.require(gBool, e.line)
    elif a.typ notin Floats + Integers + Matrices: err(e.line, "cannot negate " & $a.typ)
    result = GValue(typ: a.typ, code: (if e.kind == NotExpr: "(!" else: "(-") & a.code & ")")
  of BinExpr:
    var a = b.expr(e.kids[0])
    var c = b.expr(e.kids[1])
    if a.typ notin Floats + Integers + Matrices or c.typ notin Floats + Integers + Matrices:
      e.checkNumericUpdate(false)
    # vmath accepts integer literals in float/vector arithmetic. Make the
    # conversion explicit for GLSL ES, which has no implicit numeric casts.
    if e.kids[0].kind == IntExpr and c.typ in Floats + Matrices:
      a = GValue(typ: gFloat, code: a.code & ".0")
    if e.kids[1].kind == IntExpr and a.typ in Floats + Matrices:
      c = GValue(typ: gFloat, code: c.code & ".0")
    result = binary(e.sval, a, c, e.line)
    e.checkNumericUpdate(true)
  of IfExpr:
    if e.isCase: return b.expr(b.expandCaseExpr(e))
    let c = b.expr(e.kids[0])
    c.require(gBool, e.line)
    let a = b.expr(e.kids[1])
    let d = b.expr(e.kids[2])
    d.require(a.typ, e.line)
    if a.typ in Samplers: err(e.line, "cannot select a sampler")
    result = GValue(typ: a.typ, code: "(" & c.code & " ? " & a.code & " : " & d.code & ")")
  else: err(e.line, "unsupported shader expression " & $e.kind)

proc emit(b: Body, code: string) =
  b.code.add repeat("  ", b.depth) & code & "\n"

proc expandCase(b: Body, s: Stmt): Stmt =
  ## Binds the subject once, then tests the arms in order.
  if s.elseBody.len == 0: err(s.line, "a shader case needs else")
  let subject = b.expr(s.value)
  subject.require(gInt, s.line)
  inc b.cases
  let name = "niftyCase" & $b.cases
  b.addLocal(name, gInt, s.line)
  b.emit "int " & b.locals[name].value.code & " = " & subject.code & ";"
  result = Stmt(kind: IfStmt, line: s.line, elseBody: s.elseBody)
  var used: seq[CaseRange]
  let value = Expr(kind: IdentExpr, line: s.line, sval: name)
  for branch in s.elifs:
    result.elifs.add Elif(cond: b.caseTest(value, branch.cond, used),
      body: branch.body)

proc statements(b: Body, body: seq[Stmt]): bool {.discardable.} =
  ## Check lexical scope and report whether all paths return.
  inc b.depth
  var locals: seq[string]
  for source in body:
    if result: err(source.line, "unreachable shader statement")
    let st = if source.isCase: b.expandCase(source) else: source
    case st.kind
    of LetStmt, VarStmt:
      var t = shaderType(st.typ, st.line)
      if t in Samplers: err(st.line, "samplers must be uniforms")
      var init: string
      if st.init == nil:
        if t == gVoid or st.kind == LetStmt: err(st.line, "expected shader initializer")
        init = zero(t)
      else:
        let value = b.expr(st.init)
        if t == gVoid: t = value.typ
        if t in Samplers: err(st.line, "samplers must be uniforms")
        value.require(t, st.line)
        init = value.code
      b.addLocal(st.name, t, st.line, st.kind == VarStmt)
      locals.add st.name
      b.emit $t & " " & b.locals[st.name].value.code & " = " & init & ";"
    of AssignStmt:
      let lhs = b.expr(st.lhs, true)
      let rhs = b.expr(st.rhs)
      rhs.require(lhs.typ, st.line)
      if st.updateOp == "":
        b.emit lhs.code & " = " & rhs.code & ";"
      else:
        var operand = b.expr(st.rhs.kids[1])
        if st.rhs.kids[1].kind == IntExpr and lhs.typ in Floats + Matrices:
          operand.code.add ".0"
        b.emit lhs.code & " " & st.updateOp & "= " & operand.code & ";"
    of ReturnStmt:
      if st.value == nil:
        if b.returns != gVoid: err(st.line, "shader function needs a return value")
        b.emit "return;"
      else:
        let v = b.expr(st.value)
        v.require(b.returns, st.line)
        b.emit "return " & v.code & ";"
      result = true
    of IfStmt:
      var complete = st.elseBody.len > 0
      for i, branch in st.elifs:
        let c = b.expr(branch.cond)
        c.require(gBool, st.line)
        b.emit (if i == 0: "if (" else: "} else if (") & c.code & ") {"
        if not b.statements(branch.body): complete = false
      if st.elseBody.len > 0:
        b.emit "} else {"
        if not b.statements(st.elseBody): complete = false
      b.emit "}"
      result = complete
    of ForStmt:
      let lo = b.constInt(st.lo)
      let hi = b.constInt(st.hi)
      let lowText = intLiteral(lo, st.line)
      let highText = intLiteral(hi, st.line)
      if (st.descending and lo == low(int32)) or
          (not st.descending and st.inclusive and hi == high(int32)):
        err(st.line, "shader loop counter would overflow")
      if st.name2.len > 0: err(st.line, "shader range needs one counter")
      let name = if st.name.startsWith("__discard_"): "niftyLoop" & $b.depth else: st.name
      b.addLocal(name, gInt, st.line)
      let v = b.locals[name].value.code
      let start = if st.descending: highText else: lowText
      let stop = if st.descending: " >= " & lowText
        elif st.inclusive: " <= " & highText else: " < " & highText
      b.emit "for (int " & v & " = " & start & "; " & v & stop & "; " &
        (if st.descending: "--" else: "++") & v & ") {"
      let trips = max(0'i64, if st.inclusive: hi - lo + 1 else: hi - lo)
      b.stage.longestLoop = max(b.stage.longestLoop, trips)
      let outer = b.repeats
      b.addSteps(trips)
      b.repeats = saturatingProduct(outer, trips)
      inc b.loops
      b.statements(st.body)
      dec b.loops
      b.repeats = outer
      b.emit "}"
      b.locals.del(name)
    of WhileStmt:
      err(st.line, "shaders have no while loops" &
        (if st.elseBody.len > 0: " and no loop 'else:'" else: "") &
        "; use 'for i in 0 ..< N:' with constant bounds and 'break'")
    of BreakStmt, ContinueStmt:
      if b.loops == 0: err(st.line, "expected an enclosing shader loop")
      b.emit (if st.kind == BreakStmt: "break;" else: "continue;")
    of CallStmt:
      let e = st.value
      if e.sval in b.stage.helpers:
        b.emit b.call(e, statement = true).code & ";"
      elif b.stage.kind == shaderCompute and e.sval == "barrier" and e.kids.len == 0:
        b.emit "barrier();"
      elif b.stage.kind == shaderCompute and e.sval == "imageStore" and e.kids.len == 3:
        let image = b.expr(e.kids[0])
        if image.typ notin Images: err(e.line, "imageStore requires an image")
        let pos = b.expr(e.kids[1])
        let value = b.expr(e.kids[2])
        pos.require(gIVec3, e.line)
        value.require(gVec4, e.line)
        b.emit "imageStore(" & image.code & ", " & pos.code & ", " & value.code & ");"
      elif b.stage.kind == shaderFragment and not b.helper and
          e.sval == "discardFragment" and e.kids.len == 0:
        b.emit "discard;"
        result = true
      else:
        err(st.line, "unsupported shader statement call '" & st.value.sval & "'")
    else: err(st.line, "unsupported shader statement " & $st.kind)
  for name in locals: b.locals.del(name)
  dec b.depth

proc emitHelper(s: Stage, r: Routine) =
  if r.name in s.emitted: return
  if r.name in s.visiting: err(r.line, "recursive shader function '" & r.name & "'")
  if s.visiting.len >= 64: err(r.line, "shader helper nesting exceeds 64")
  s.visiting.incl r.name
  let b = Body(stage: s, helper: true, repeats: 1, returns: shaderType(r.ret, r.line))
  if b.returns in Samplers: err(r.line, "invalid shader function return type")
  var parameters: seq[string]
  for p in r.params:
    if p.isVar and r.kind == FuncRoutine: err(r.line, "shader functions require value parameters")
    let t = shaderType(p.typ, r.line)
    if t in Images or (p.isVar and t in Samplers): err(r.line, "invalid shader argument")
    b.addLocal(p.name, t, r.line, p.isVar)
    parameters.add (if p.isVar: "inout " else: "") & $t & " " & b.locals[p.name].value.code
  if not b.statements(r.body) and b.returns != gVoid: err(r.line, "missing return in shader function " & r.name)
  s.functions.add $b.returns & " nifty_f" & r.name & "(" & parameters.join(", ") &
    ") {\n" & b.code & "}\n\n"
  s.helperSteps[r.name] = b.steps
  s.visiting.excl r.name
  s.emitted.incl r.name

proc slot(s: Stage, category, name: string, line: int): int =
  let key = "binding" & name.capitalizeAscii()
  let index = s.constants.getOrDefault(key, -1)
  if index notin 0'i64..31'i64: err(line, "expected " & key & " in 0..31")
  result = int(index)
  if category & $index in s.slots: err(line, "duplicate " & category & " binding " & $index)
  s.slots.incl category & $index

proc emitComputeLayout(b: Body) =
  let s = b.stage
  let x = s.constants.getOrDefault("workgroupX", 1)
  let y = s.constants.getOrDefault("workgroupY", 1)
  let z = s.constants.getOrDefault("workgroupZ", 1)
  if x notin 1'i64..1024'i64 or y notin 1'i64..1024'i64 or z notin 1'i64..64'i64 or x*y*z > 1024:
    err(s.entry.line, "invalid compute workgroup dimensions")
  s.header.add "layout(local_size_x = " & $x & ", local_size_y = " & $y &
    ", local_size_z = " & $z & ") in;\n"
  for g in s.sharedArrays:
    validName(g.name, g.line)
    if g.typ.kind != ArrayType or g.typ.opt or g.typ.len notin 1'i64..8192'i64:
      err(g.line, "compute shared memory requires a fixed array")
    let t = shaderType(g.typ.elem, g.line)
    if t in Samplers: err(g.line, "invalid shared array type")
    b.addLocal(g.name, t, g.line, true, public = true)
    b.locals[g.name].arrayLen = g.typ.len
    s.resources[g.name] = b.locals[g.name]
    s.header.add "shared " & $t & " " & g.name & "[" & $g.typ.len & "];\n"

proc emitInterface(b: Body) =
  let s = b.stage
  let r = s.entry
  if s.kind == shaderCompute: b.emitComputeLayout()
  elif s.sharedArrays.len > 0: err(s.sharedArrays[0].line, "use shader parameters instead of globals")
  var names: HashSet[string]
  var location = 0
  for p in r.params:
    if p.name in names: err(r.line, "duplicate shader parameter " & p.name)
    names.incl p.name
    let wrapper = p.typ.genericName
    let uniform = wrapper == "Uniform"
    let buffer = wrapper in ["ReadBuffer", "WriteBuffer", "StorageBuffer"]
    if p.typ.opt or (wrapper == "Attribute" and s.kind != shaderVertex) or
        (wrapper != "" and (p.isVar or (not buffer and wrapper notin ["Uniform", "Attribute"]))) or
        (buffer and s.kind != shaderCompute):
      err(r.line, "invalid shader parameter " & p.name)
    let raw = if wrapper == "": p.typ else: p.typ.genericArgs[0].typ
    let arrayLen = if uniform and raw.kind == ArrayType and not raw.opt: raw.len else: 0
    let t = shaderType(if arrayLen > 0: raw.elem else: raw, r.line)
    if p.name.startsWith("gl_"):
      let built = s.builtin(p.name)
      if built.value.typ != t or built.writable != p.isVar or wrapper != "":
        err(r.line, "invalid shader builtin " & p.name)
      continue
    validName(p.name, r.line)
    if s.kind == shaderCompute and not (uniform or buffer):
      err(r.line, "compute inputs require uniform or storage bindings")
    b.addLocal(p.name, t, r.line, p.isVar, public = true)
    var prefix = ""
    if buffer:
      if t in Samplers: err(r.line, "invalid storage element")
      let qualifier = case wrapper
        of "ReadBuffer": "readonly "
        of "WriteBuffer": "writeonly "
        else: ""
      s.header.add "layout(std430, binding = " & $s.slot("buffer", p.name, r.line) &
        ") " & qualifier & "buffer nifty_buf" & p.name & " { " & $t & " " & p.name & "[]; };\n"
      b.locals[p.name].arrayLen = -1
      b.locals[p.name].writable = wrapper != "ReadBuffer"
      b.locals[p.name].writeOnly = wrapper == "WriteBuffer"
      s.resources[p.name] = b.locals[p.name]
      continue
    if uniform:
      if arrayLen > 4096 or (arrayLen > 0 and t in Samplers):
        err(r.line, "unsupported uniform array")
      b.locals[p.name].arrayLen = arrayLen
      s.resources[p.name] = b.locals[p.name]
      s.declarations.add ShaderUniform(name: p.name, kind: t,
        arrayLen: int(arrayLen), binding: -1)
      if t in Images:
        if s.kind != shaderCompute: err(r.line, "images require compute")
        let format = if t == gImageR: "r16f" else: "rgba16f"
        let unit = s.slot("image", p.name, r.line)
        s.declarations[^1].binding = unit
        s.header.add "layout(binding = " & $unit & ", " &
          format & ") writeonly uniform image2DArray " & p.name & ";\n"
        continue
      prefix = "uniform "
      s.uniforms[p.name] = t
    else:
      if t in Samplers or t.scalar == gBool:
        err(r.line, $t & " requires a uniform")
      if p.isVar: s.outputs[p.name] = t
      else:
        s.inputs[p.name] = t
        s.resources[p.name] = b.locals[p.name]
      if (s.kind == shaderVertex and not p.isVar) or
          (s.kind == shaderFragment and p.isVar):
        if s.kind == shaderFragment and t in Matrices:
          err(r.line, "fragment output cannot be a matrix")
        prefix = "layout(location = " & $location & ") "
        location += (if t in Matrices: t.width else: 1)
      elif t in Integers:
        prefix = "flat "
      prefix.add(if p.isVar: "out " else: "in ")
    let suffix = if arrayLen > 0: "[" & $arrayLen & "]" else: ""
    s.header.add prefix & $t & " " & p.name & suffix & ";\n"

proc parseStage(s: Stage, body: seq[Token], line: int) =
  # Shader scopes are intentionally independent of CPU objects named Vec3, etc.
  var base = Module()
  for name in ShaderNames:
    base.types.add TypeDef(name: name, typ: Typ(kind: ObjectType, name: name))
  var toks = tokenize(Prelude)
  toks.setLen(toks.len - 1)
  toks.add body
  toks.add Token(kind: EofToken, line: line)
  let m = parseWithBase(toks, base)
  s.sharedArrays = m.globals
  for g in m.globals:
    if g.init != nil:
      err(g.line, if g.constant: "shaders support only int, float, and bool consts"
        else: "shared shader arrays cannot have a starting value")
  for td in m.types:
    if td.typ.isEnum:
      err(td.line, "enums are not supported in shaders; use int consts")
    if td.typ.genericName notin ["Uniform", "Attribute", "ReadBuffer", "WriteBuffer", "StorageBuffer"]:
      err(td.line, "unsupported shader declaration " & td.name)
  for c in m.consts:
    if c.literal != nil:
      s.literals[c.name] = c.literal
      continue
    discard intLiteral(c.value, c.line)
    s.constants[c.name] = c.value
  var names: HashSet[string]
  for r in m.routines:
    if r.generic or r.externLib.len > 0 or r.name in names or "__" in r.name:
      err(r.line, "invalid or duplicate shader routine '" & r.name & "'")
    names.incl r.name
    if r.kind == ProcRoutine and r.name in ["vertex", "fragment", "compute"] and r.ret == nil:
      if r.name == $s.kind: s.entry = r
    elif (r.kind == FuncRoutine and r.ret != nil) or r.kind == ProcRoutine:
      s.helpers[r.name] = r
    else:
      err(r.line, "expected a shader func or proc vertex/fragment")

proc generate(s: Stage): tuple[source: string, steps: int64] =
  let b = Body(stage: s, repeats: 1)
  b.emitInterface()
  b.statements(s.entry.body)
  if s.kind == shaderVertex and "gl_Position" notin b.written:
    err(s.entry.line, "vertex shader must write gl_Position")
  for name in s.outputs.keys:
    if name notin b.written: err(s.entry.line, "shader output '" & name & "' is never written")
  (s.header & "\n" & s.functions & "void main() {\n" & b.code & "}\n", b.steps)

proc link(vertex, fragment: Stage) =
  if vertex.entry == nil or fragment.entry == nil: return
  for name, t in fragment.inputs:
    if vertex.outputs.getOrDefault(name) != t:
      err(fragment.entry.line, "missing or mismatched vertex output '" & name & "'")
  for name, t in fragment.uniforms:
    if name in vertex.uniforms and (vertex.uniforms[name] != t or
        vertex.resources[name].arrayLen != fragment.resources[name].arrayLen):
      err(fragment.entry.line, "mismatched shader uniform '" & name & "'")

proc compileShaderBlock*(name, file: string, line: int, body: seq[Token],
    defines: seq[string], expand: ExpandShader): seq[ShaderSource] =
  ## Resolve when-defined separately in each shader stage, independent of host OS.
  var stages: array[ShaderStage, Stage]
  var compute, graphics: bool
  for i in 1 ..< body.len:
    if body[i-1].kind == IdentToken and body[i-1].text == "proc":
      case body[i].text
      of "compute": compute = true
      of "vertex", "fragment": graphics = true
      else: discard
  if compute and graphics: err(line, "cannot mix compute and graphics stages")
  if compute and ("glslES" in defines or "glsl330" in defines or "glsl410" in defines):
    err(line, "compute requires GLSL 430")
  let target = if compute or "glsl430" in defines: "glsl430"
    elif "glslES" in defines: "glslES"
    elif "glsl330" in defines: "glsl330" else: "glsl410"
  if ["glsl330", "glsl410", "glslES", "glsl430"].countIt(it in defines) > 1:
    err(line, "choose only one GLSL target")
  for kind in ShaderStage:
    if (kind == shaderCompute) != compute: continue
    let s = Stage(kind: kind)
    stages[kind] = s
    s.header = case target
      of "glsl430": "#version 430 core\n"
      of "glslES": "#version 300 es\n"
      of "glsl330": "#version 330 core\n"
      else: "#version 410 core\n"
    s.header.add "#define NIFTY_GLSL 1\n#define NIFTY_" & ($kind).toUpperAscii & " 1\n"
    var symbols = ["glsl", "shader", $kind, target].toHashSet
    for d in defines:
      if d in ["vertex", "fragment", "compute"]: err(line, "shader stage define is automatic: " & d)
      if d in symbols: continue
      validName(d, line)
      symbols.incl d
      # Keep lower-case feature switches from replacing GLSL keywords or swizzles.
      let macroName = if d == d.toUpperAscii: d else: "NIFTY_DEFINE_" & d
      if macroName in s.macros or macroName in ["NIFTY_GLSL", "NIFTY_VERTEX", "NIFTY_FRAGMENT", "NIFTY_COMPUTE"]:
        err(line, "duplicate shader define " & d)
      s.macros.incl macroName
      s.header.add "#define " & macroName & " 1\n"
    if target == "glslES":
      s.header.add "precision highp float;\nprecision highp int;\n"
    s.parseStage(expand(body, symbols), line)
    if s.entry != nil:
      let (source, steps) = s.generate()
      result.add ShaderSource(file: file, name: name, stage: kind, source: source,
        uniforms: s.declarations, longestLoop: s.longestLoop, loopSteps: steps)
  if result.len == 0: err(line, "shader requires proc vertex, fragment or compute")
  if not compute: link(stages[shaderVertex], stages[shaderFragment])
