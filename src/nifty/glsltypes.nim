## Shader-only types. The CPU type universe and proof rules stay unchanged.
import std/[strutils, sequtils]
import common, types

type
  ShaderStage* = enum
    shaderVertex = "vertex", shaderFragment = "fragment", shaderCompute = "compute"
  ShaderSource* = object
    ## One compiled stage, identified by its source module and shader block.
    file*, name*, source*: string
    id*: int64
    stage*: ShaderStage
    uniforms*: seq[ShaderUniform]
    longestLoop*: int64 ## Most iterations of any single loop.
    loopSteps*: int64
      ## Most loop iterations that one invocation can run, counting helper
      ## calls and ignoring early exits. Stops at high(int64).
  ShaderUniform* = object
    ## Source-level interface before the GPU optimizes unused fields away.
    name*: string
    kind*: GType
    arrayLen*: int  ## Zero for a single value.
    binding*: int   ## Explicit image unit, or -1 for a regular uniform.
  GType* = enum
    gVoid = "void"
    gFloat = "float", gVec2 = "vec2", gVec3 = "vec3", gVec4 = "vec4"
    gInt = "int", gIVec2 = "ivec2", gIVec3 = "ivec3", gIVec4 = "ivec4"
    gUint = "uint", gUVec2 = "uvec2", gUVec3 = "uvec3", gUVec4 = "uvec4"
    gBool = "bool", gBVec2 = "bvec2", gBVec3 = "bvec3", gBVec4 = "bvec4"
    gMat2 = "mat2", gMat3 = "mat3", gMat4 = "mat4"
    gMat2x4 = "mat2x4"
    gSampler2D = "sampler2D", gSamplerCube = "samplerCube"
    gSampler3D = "sampler3D", gShadow = "sampler2DShadow"
    gArrayTex = "sampler2DArray", gMultiTex = "sampler2DMS"
    gImageRGBA = "image2DArray", gImageR = "imageR16FArray"
  GValue* = object
    typ*: GType
    code*: string

const
  Vectors* = {gVec2..gVec4, gIVec2..gIVec4, gUVec2..gUVec4, gBVec2..gBVec4}
  Matrices* = {gMat2..gMat4}
  Images* = {gImageRGBA, gImageR}
  Samplers* = {gSampler2D..gMultiTex} + Images
  Floats* = {gFloat..gVec4}
  Integers* = {gInt..gUVec4}
  Scalars = {gFloat, gInt, gUint, gBool}
  ShaderNames* = ["Vec2", "Vec3", "Vec4", "IVec2", "IVec3", "IVec4",
    "UVec2", "UVec3", "UVec4", "BVec2", "BVec3", "BVec4",
    "Mat2", "Mat3", "Mat4", "Mat2x4", "Sampler2D", "Sampler2d", "SamplerCube",
    "Sampler2DArray", "Sampler2DShadow", "Sampler3D", "Sampler2DMS",
    "ImageRGBA16FArray", "ImageR16FArray"]

proc shaderType*(t: Typ, line: int): GType =
  if t == nil: return gVoid
  if not t.opt:
    case t.kind
    of IntType:
      if t.dname == "int32" or (t.dname == "" and t.isFullRange): return gInt
      if t.dname == "uint32": return gUint
    of FloatType:
      if t.width == 4: return gFloat
    of BoolType: return gBool
    of ObjectType:
      if t.name in ShaderNames:
        if t.name == "ImageRGBA16FArray": return gImageRGBA
        for k in Vectors + Matrices + Samplers + {gMat2x4}:
          if ($k).toLowerAscii == t.name.toLowerAscii: return k
    else: discard
  err(line, "unsupported shader type " & $t)

proc width*(t: GType): int =
  if t in Matrices: ord(t) - ord(gMat2) + 2
  elif t == gMat2x4: 2
  elif t in Vectors: (ord(t) - 1) mod 4 + 1
  else: 1

proc scalar*(t: GType): GType =
  if t in Matrices + {gMat2x4}: gFloat
  elif t in Vectors: GType(ord(t) - t.width + 1)
  else: t

proc vector(t: GType, n: int): GType =
  GType(ord(t.scalar) + n - 1)

proc zero*(t: GType): string =
  case t
  of gFloat: "0.0"
  of gInt: "0"
  of gUint: "0u"
  of gBool: "false"
  of gVoid, gSampler2D..gImageR: raiseAssert "not an initializable shader value"
  else: $t & "(" & zero(t.scalar) & ")"

proc require*(v: GValue, typ: GType, line: int) =
  if v.typ != typ:
    err(line, "shader expected " & $typ & ", got " & $v.typ)

proc swizzle*(base: GValue, fields: string, line: int, write: bool): GValue =
  if base.typ in Vectors and fields.len in 1..4:
    for alphabet in ["xyzw", "rgba", "stpq"]:
      var valid = true
      var seen: set[char]
      for c in fields:
        let lane = alphabet.find(c)
        if lane < 0 or lane >= base.typ.width or (write and c in seen):
          valid = false
          break
        seen.incl c
      if valid:
        return GValue(typ: vector(base.typ, fields.len), code: base.code & "." & fields)
  err(line, "invalid swizzle ." & fields & " on " & $base.typ)

proc indexValue*(base: GValue, index: int64, line: int): GValue =
  if base.typ notin Vectors + Matrices + {gMat2x4} or index < 0 or index >= base.typ.width:
    err(line, "shader index out of bounds for " & $base.typ)
  result.typ = if base.typ == gMat2x4: gVec4
    elif base.typ in Matrices: vector(gFloat, base.typ.width) else: base.typ.scalar
  result.code = base.code & "[" & $index & "]"

proc binary*(op: string, a, b: GValue, line: int): GValue =
  let x = a.typ
  let y = b.typ
  var operator = op
  var t = gVoid
  case op
  of "shl", "shr", "bitand", "bitxor", "bitor":
    if x == y and x in Integers: t = x
    operator = case op
      of "shl": "<<"
      of "shr": ">>"
      of "bitand": "&"
      of "bitxor": "^"
      else: "|"
  of "and", "or":
    if x == gBool and y == gBool: t = gBool
    operator = if op == "and": "&&" else: "||"
  of "==", "!=":
    if x == y and x notin Samplers: t = gBool
  of "<", "<=", ">", ">=":
    if x == y and x in {gInt, gUint, gFloat}: t = gBool
  of "+", "-", "*", "/", "%":
    if x.scalar == y.scalar and x.scalar in {gFloat, gInt, gUint}:
      if x == y or y in Scalars: t = x
      elif x in Scalars: t = y
      elif op == "*" and x.width == y.width:
        if x in Matrices and y in Vectors: t = y
        if y in Matrices and x in Vectors: t = x
      if op == "*" and gMat2x4 in {x, y} and x notin Scalars and y notin Scalars: t = gVoid
    if op == "%" and t notin Integers: t = gVoid
  else: discard
  if t == gVoid:
    err(line, "unsupported shader operation " & $x & " " & op & " " & $y)
  GValue(typ: t, code: "(" & a.code & " " & operator & " " & b.code & ")")

proc constructor(name: string): GType =
  case name
  of "float32": return gFloat
  of "int32", "int": return gInt
  of "uint32": return gUint
  of "bool": return gBool
  else:
    for k in Vectors + Matrices:
      if name == $k or (name in ShaderNames and name.toLowerAscii == $k):
        return k
    return gVoid

proc construct(t: GType, args: seq[GValue], line: int): GValue =
  if args.len == 0:
    if t in Vectors: return GValue(typ: t, code: zero(t))
    if t in Matrices: return GValue(typ: t, code: $t & "(1.0)")
  var codes: seq[string]
  var size = 0
  for arg in args:
    if arg.typ notin Vectors + Scalars and not
        (t in Matrices and args.len == 1 and arg.typ in Matrices):
      err(line, "cannot construct " & $t & " from " & $arg.typ)
    size += arg.typ.width
    codes.add arg.code
  let single = args.len == 1 and args[0].typ in Scalars + Matrices
  if t in Vectors and args.len == 1 and size == t.width - 1 and size > 1:
    # vmath supplies a zero final component for vec3(xy) and vec4(xyz).
    codes.add zero(t.scalar)
    inc size
  if not single and size != (if t in Matrices: t.width * t.width else: t.width):
    err(line, "wrong number of components for " & $t)
  GValue(typ: t, code: $t & "(" & codes.join(", ") & ")")

proc intrinsic*(name: string, args: seq[GValue], stage: ShaderStage, line: int): GValue =
  let ctor = constructor(name)
  if ctor != gVoid: return construct(ctor, args, line)
  let n = args.len
  let a = if n > 0: args[0].typ else: gVoid
  let b = if n > 1: args[1].typ else: gVoid
  let c = if n > 2: args[2].typ else: gVoid
  var fn = case name
    of "dist": "distance"
    of "arcsin": "asin"
    of "arccos": "acos"
    of "arctan": "atan"
    of "toRadians": "radians"
    of "toDegrees": "degrees"
    of "ln": "log"
    else: name
  var t = gVoid
  case fn
  of "mat2x4":
    if n == 2 and a == gVec4 and b == gVec4: t = gMat2x4
  of "all", "any":
    if n == 1 and a in {gBVec2..gBVec4}: t = gBool
  of "lessThan", "greaterThan":
    if n == 2 and a == b and a in Vectors and a.scalar != gBool:
      t = vector(gBool, a.width)
  of "refract":
    if n == 3 and a in Floats and a == b and c == gFloat: t = a
  of "sinh", "cosh", "tanh":
    if n == 1 and a in Floats: t = a
  of "sin", "cos", "tan", "asin", "acos", "atan", "exp", "exp2", "log",
      "log2", "sqrt", "inversesqrt", "floor", "ceil", "round", "trunc",
      "fract", "radians", "degrees", "normalize":
    if n == 1 and a in Floats: t = a
  of "abs", "sign":
    if n == 1 and a in Floats + {gInt..gIVec4}: t = a
  of "dFdx", "dFdy", "fwidth":
    if stage == shaderFragment and n == 1 and a in Floats: t = a
  of "length":
    if n == 1 and a in Floats: t = gFloat
  of "dot", "distance", "reflect", "pow", "atan2":
    if n == 2 and a in Floats and a == b:
      t = if fn in ["dot", "distance"]: gFloat else: a
      if name == "atan2": fn = "atan"
  of "cross":
    if n == 2 and a == gVec3 and b == a: t = a
  of "min", "max", "mod":
    if n == 2 and (a in Floats or (a in Integers and name != "mod")) and
        b in {a, a.scalar}: t = a
  of "mix":
    if n == 3 and a in Floats and b == a and c in {a, gFloat}: t = a
  of "clamp":
    if n == 3 and a in Floats + Integers and b in {a, a.scalar} and c == b: t = a
  of "step":
    if n == 2 and b in Floats and a in {b, gFloat}: t = b
  of "smoothstep":
    if n == 3 and c in Floats and a in {c, gFloat} and a == b: t = c
  of "transpose", "inverse":
    if n == 1 and a in Matrices: t = a
  of "texture", "textureLod":
    if ((n == 2 and name == "texture") or (n == 3 and name == "textureLod" and c == gFloat)) and
        ((a == gSampler2D and b == gVec2) or (a in {gArrayTex, gSampler3D, gSamplerCube} and b == gVec3)):
      t = gVec4
    if name == "texture" and n == 2 and a == gShadow and b == gVec3: t = gFloat
  of "texelFetch":
    if n == 3 and a in {gSampler2D, gMultiTex} and b == gIVec2 and c == gInt: t = gVec4
  of "textureSize":
    if n == 2 and b == gInt:
      if a in {gSampler2D, gSamplerCube, gShadow}: t = gIVec2
      if a in {gSampler3D, gArrayTex}: t = gIVec3
    if n == 1 and a == gMultiTex: t = gIVec2
  else: err(line, "unknown shader function '" & name & "'")
  if t == gVoid: err(line, "invalid arguments or stage for shader function " & name)
  GValue(typ: t, code: fn & "(" & args.mapIt(it.code).join(", ") & ")")
