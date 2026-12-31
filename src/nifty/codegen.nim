## C code generation: checked Module -> one C99 + pthreads translation unit.
## Because nifty enforces declare-before-use, the generated C needs no
## forward prototypes: definitions appear in call order.

import std/[math, strutils, tables, sets, sequtils]
import floatenv
import common, types, semantics, echolowering, standardbridges, bulkloops,
  packing, mathbuiltins, constants

type
  Gen = object
    o: string
    ind: int
    tmpN: int
    src: string
    routines: Table[string, Routine]
    emitted: HashSet[string] # typedefs already generated, by mangled name
    frameOf: Table[string, int64]  # routine -> its own arena frame bytes
    needOf: Table[string, int64]   # routine -> worst-case arena incl callees
    bigOffs: Table[string, Table[string, int64]] # routine -> local -> offset
    exprOffsets: Table[string, Table[pointer, int64]]
    exprBytes: Table[string, int64]
    curRoutine: string
    curOffsets: Table[string, int64]
    curArena: Table[string, int64] # current routine's big locals
    curRet: Typ                    # return type of the routine being emitted
    curFrame: int64                # current routine's arena frame bytes
    curThread: bool
    rawFloatStorage: bool
    source: Module
    ownerPaths: Table[BindingId, string]
    tempDrops: seq[tuple[typ: Typ, path: string]]
    typesReady: bool
    pendingOwners, pendingDynamics, pendingElements: seq[Typ]
    defaultTypes: seq[Typ]

proc put(g: var Gen, s: string) =
  g.o.add spaces(g.ind * 2)
  g.o.add s
  g.o.add '\n'

proc cQuote(s: string): string =
  ## Encodes literal bytes without absorbing following octal digits.
  result = "\""
  for ch in s:
    case ch
    of '\\': result.add "\\\\"
    of '"': result.add "\\\""
    of '\n': result.add "\\n"
    of '\r': result.add "\\r"
    of '\t': result.add "\\t"
    of '\0': result.add "\\000"
    else: result.add ch
  result.add "\""

proc mangleNum(n: int64): string =
  if n < 0: "m" & $(0'u64 - cast[uint64](n)) else: $n

proc mangle(t: Typ): string =
  if t.opt:
    return "p" & mangle(deOpt(t))
  case t.kind
  of IntType:
    if t.width > 0 and t.width != 8: (if t.rlo >= 0: "u" else: "i") & $(t.width * 8)
    elif t.width == 8 and t.rlo >= 0: "u64"
    else: "i"
  of FloatType: "f" & $(t.width * 8)
  of BoolType: "b"
  of ArrayType: "a" & $t.len & "_" & mangle(t.elem)
  of SeqType:
    (if t.dynamic: "dq" else: "q" & $t.len) & "_" & mangle(t.elem)
  of CStringType: "cs"
  of StringType: (if t.dynamic: "ds" else: "s" & $t.len)
  of SetType: "t" & mangleNum(t.elem.rlo) & "_" & mangleNum(t.elem.rhi)
  of QueueType: "u" & $t.len & "_" & mangle(t.elem)
  of ChannelType: "c" & $t.len & "_" & mangle(t.elem)
  of DenseMapType: "d" & mangleNum(t.elem.rlo) & "_" & mangleNum(t.elem.rhi) &
    "_" & mangle(t.val)
  of SparseMapType: "m" & $t.len & "_" & mangle(t.elem) & "_" & mangle(t.val)
  of ObjectType: "o" & t.name
  of UnionType: "u_" & t.name
  of OpaqueType: "h" & t.name
  else: "x"

proc cBase(t: Typ): string =
  if t.opt:
    return "NS_" & mangle(t)
  case t.kind
  of BoolType: "bool"
  of OpaqueType: "void *"
  of FloatType: (if t.width == 4: "float" else: "double")
  of IntType:
    if t.width == 0 or (t.width == 8 and t.rlo < 0): "int64_t"
    else: (if t.rlo >= 0: "uint" else: "int") & $(t.width * 8) & "_t"
  of ObjectType: "S_" & t.name
  of UnionType: "U_" & t.name
  of SeqType, StringType, CStringType, SetType, QueueType, DenseMapType, SparseMapType,
      ChannelType: "NS_" & mangle(t)
  else: "int64_t"

proc cDecl(name: string, t: Typ): string =
  var base = t
  var dims = ""
  while base.kind == ArrayType:
    dims.add "[" & $base.len & "]"
    base = base.elem
  cBase(base) & " " & name & dims

proc cFloatBits(name, value: string): string =
  ## Casts between equally wide floats and integers without converting.
  case name
  of "__float32Bits":
    "((int64_t)((union { float f; uint32_t u; }){ .f = (" & value & ") }).u)"
  of "__float64Bits":
    "(((union { double f; int64_t u; }){ .f = (" & value & ") }).u)"
  of "__bitsFloat32":
    "ni_f32(((union { uint32_t u; float f; }){ .u = (uint32_t)(" & value & ") }).f)"
  else:
    "ni_f64(((union { int64_t u; double f; }){ .u = (" & value & ") }).f)"

proc canonicalResult(t: Typ, expression: string): string =
  if t == nil or t.kind != FloatType: return expression
  (if t.width == 4: "ni_f32(" else: "ni_f64(") & expression & ")"

proc arithmetic(g: Gen, t: Typ, expression: string): string =
  ## Pure arithmetic cannot distinguish NaN payloads. Normalize eagerly if
  ## a foreign routine can see the underlying storage through a pointer.
  if g.rawFloatStorage: canonicalResult(t, expression) else: expression

proc passByPtr(t: Typ): bool =
  ## var parameters pass by pointer, except arrays which already decay.
  t.kind != ArrayType

proc initMangle(t: Typ): string =
  ## Distinguishes default-init helpers when int range lower bounds differ.
  if t.opt:
    return mangle(t)
  case t.kind
  of IntType:
    if t.rlo > 0 or t.rhi < 0: mangle(t) & "_d" & mangleNum(defaultInt(t))
    else: mangle(t)
  of ArrayType:
    "a" & $t.len & "_" & initMangle(t.elem)
  else:
    mangle(t)

proc initialize(g: var Gen, destination: string, typ: Typ) =
  ## Initializes fresh storage without allocating or exposing empty tags.
  if needsDefaultInit(typ):
    g.put "ni_init_" & initMangle(typ) & "(" & destination & ");"
  else:
    g.put "memset(" & destination & ", 0, " & $typeSize(typ) & "LL);"

include codegen_memory

proc externSym(r: Routine): string =
  ## Keep binary FFI prototypes separate from names in runtime headers.
  "ni_extern_" & r.name

proc externName(r: Routine): string =
  ## Resolve the original linker symbol, including explicit aliases.
  if r.cname != "": r.cname else: r.name

proc genStrMethod(g: var Gen, e: Expr, ordered: bool): string
proc genOrdered(g: var Gen, e: Expr): string
proc genPathOrdered(g: var Gen, e: Expr): string
proc destinationCall(e: Expr): bool
proc genCallInto(g: var Gen, e: Expr, dest: string)
proc borrowArg(g: var Gen, e: Expr, target: Typ, ordered: bool): string

proc cMathOperation(e: Expr, value: string): string =
  ## Calls the prelude helper of one exact float operation.
  "ni_" & e.sval.mathOperation & (if e.typ.width == 4: "f" else: "") &
    "(" & value & ")"

proc floatLiteral(e: Expr): string =
  ## Emits the parsed value after rounding to its checked storage width.
  let
    single = e.typ != nil and e.typ.width == 4
    value = if single: float64(float32(e.fval)) else: e.fval
    suffix = if single: "f" else: ""
  case value.classify
  of fcInf:
    if single: "INFINITY" else: "((double)INFINITY)"
  of fcNegInf:
    if single: "(-INFINITY)" else: "(-((double)INFINITY))"
  of fcNan:
    if single: "NAN" else: "((double)NAN)"
  else:
    $value & suffix

proc integerLiteral(value: int64): string =
  ## The positive magnitude of int64.min is not a signed C integer literal.
  ## Emitting it as unary minus followed by an LL literal requires an extension.
  if value == low(int64): "INT64_MIN" else: $value & "LL"

proc rangeCall(e: Expr, args: seq[string]): string =
  ## A range builtin over arguments that were already generated in order.
  if e.sval == "@as":
    return args[0]
  let t = e.kids[0].typ
  let suffix = if t.kind != FloatType: "i" elif t.width == 4: "f" else: "d"
  let name = if e.sval == "@in<": "within" else: e.sval[1 .. ^1]
  "ni_" & name & "_" & suffix & "(" & args.join(", ") & ")"
include codegen_static

proc genExpr(g: var Gen, e: Expr): string =
  if e.wrapOpt and typeSize(e.typ) > arenaThreshold:
    return g.genOrdered(e)
  if e.wrapOpt:
    # A plain value flowing into an optional destination.
    let optT = e.typ
    e.wrapOpt = false
    e.typ = deOpt(optT)
    let inner = g.genExpr(e)
    e.typ = optT
    e.wrapOpt = true
    return "((" & cBase(optT) & "){ .m_val = " & inner & ", .m_ok = true })"
  if destinationCall(e):
    return g.genOrdered(e)
  if e.kind == NoneExpr and typeSize(e.typ) > arenaThreshold:
    return g.genOrdered(e)
  case e.kind
  of ObjectExpr, ArrayExpr, UnionWrapExpr, IfExpr:
    g.genOrdered(e)
  of UnionProjectExpr:
    "(" & g.genExpr(e.kids[0]) & ").m_payload.m_" & e.typ.name
  of TypeIdExpr:
    if e.ival > 0 and e.kids.len == 0:
      $e.ival & "LL"
    elif e.ival > 0:
      "((void)(" & g.genExpr(e.kids[0]) & "), " & $e.ival & "LL)"
    else:
      "((int64_t)(" & g.genExpr(e.kids[0]) & ").m_tag)"
  of NoneExpr:
    "((" & cBase(e.typ) & "){0})"
  of IntExpr:
    integerLiteral(e.ival)
  of FloatExpr:
    floatLiteral(e)
  of BoolExpr:
    if e.bval: "true" else: "false"
  of StrExpr:
    if e.typ != nil and e.typ.kind == CStringType:
      "(" & cBase(e.typ) & "){ .m_len = " & $(e.sval.len + 1) &
        "LL, .m_cap = " & $(e.sval.len + 1) &
        "LL, .m_data = (uint8_t *)" & cQuote(e.sval) & " }"
    elif e.typ != nil and e.typ.kind == StringType:
      if e.typ.dynamic:
        "(" & cBase(e.typ) & "){ .m_len = " & $e.sval.len &
          "LL, .m_cap = " & $e.sval.len &
          "LL, .m_data = (uint8_t *)" & cQuote(e.sval) & " }"
      else:
        "(" & cBase(e.typ) & "){ .m_len = " & $e.sval.len & "LL, .m_data = " &
          cQuote(e.sval) & " }"
    else:
      cQuote(e.sval)
  of IdentExpr:
    let nm =
      case e.symKind
      of ConstSym: "C_" & e.sval
      of GlobalSym: "g_" & e.sval
      of LocalSym:
        if g.source.mode(e.binding) == ReadBorrowMode:
          "(*v_" & e.sval & ")"
        elif e.sval in g.curArena:
          "(*v_" & e.sval & ")" # big local: lives on the thread's arena
        else:
          "v_" & e.sval
      of ParamSym:
        if (g.source.mode(e.binding).isBorrow or bigRet(e.typ)) and
            e.typ.passByPtr:
          "(*p_" & e.sval & ")"
        else:
          "p_" & e.sval
    if e.unwrapOpt: nm & ".m_val" else: nm
  of NegExpr:
    g.arithmetic(e.typ, "(-" & g.genExpr(e.kids[0]) & ")")
  of NotExpr:
    "(!" & g.genExpr(e.kids[0]) & ")"
  of BinExpr:
    let isStrCmp = e.sval in ["==", "!=", "<", "<=", ">", ">="] and
      e.kids[0].typ != nil and e.kids[0].typ.kind in {StringType, StringLitType}
    if isStrCmp:
      proc strSlice(g: var Gen, x: Expr): string =
        if x.kind == StrExpr and (x.typ == nil or x.typ.kind == StringLitType):
          cQuote(x.sval) & ", " & $x.sval.len & "LL"
        else:
          let v = g.genExpr(x)
          "(const char *)(" & v & ").m_data, (" & v & ").m_len"
      if e.sval in ["==", "!="]:
        let eq = "ni_streq(" & strSlice(g, e.kids[0]) & ", " & strSlice(g, e.kids[1]) & ")"
        return if e.sval == "==": "(" & eq & ")" else: "(!" & eq & ")"
      let cmp = "ni_strcmp(" & strSlice(g, e.kids[0]) & ", " & strSlice(g, e.kids[1]) & ")"
      return "(" & cmp & " " & e.sval & " 0)"
    let isSetOp = e.sval in ["+", "*", "-", "==", "!=", "<", "<=", ">", ">="] and
      e.kids[0].typ != nil and e.kids[0].typ.kind == SetType
    if isSetOp:
      let st = cBase(e.kids[0].typ)
      let a = g.genExpr(e.kids[0])
      let b = g.genExpr(e.kids[1])
      case e.sval
      of "+": return st & "_union(" & a & ", " & b & ")"
      of "*": return st & "_inter(" & a & ", " & b & ")"
      of "-": return st & "_diff(" & a & ", " & b & ")"
      of "==": return st & "_eq(" & a & ", " & b & ")"
      of "!=": return "(!" & st & "_eq(" & a & ", " & b & "))"
      of "<=": return st & "_subset(" & a & ", " & b & ")"
      of "<": return "(" & st & "_subset(" & a & ", " & b & ") && (" & a & ").m_len < (" & b & ").m_len)"
      of ">=": return st & "_subset(" & b & ", " & a & ")"
      else: return "(" & st & "_subset(" & b & ", " & a & ") && (" & b & ").m_len < (" & a & ").m_len)"
    let isContainerEq = e.sval in ["==", "!="] and e.kids[0].typ != nil and
      e.kids[0].typ.kind in {SeqType, ArrayType, DenseMapType, SparseMapType}
    if isContainerEq:
      let ct = e.kids[0].typ
      let fn = if ct.kind == ArrayType: "NS_" & mangle(ct) & "_eq"
               else: cBase(ct) & "_eq"
      let a = g.genExpr(e.kids[0])
      let b = g.genExpr(e.kids[1])
      let call =
        if ct.kind == ArrayType: fn & "(" & a & ", " & b & ")"
        else: fn & "(&" & a & ", &" & b & ")"
      return if e.sval == "==": call else: "(!" & call & ")"
    let a = g.genExpr(e.kids[0])
    let b = g.genExpr(e.kids[1])
    let isFloat = e.kids[0].typ != nil and e.kids[0].typ.kind == FloatType
    case e.sval
    # / and % are proven safe by the checker; no runtime check needed.
    of "and": "(" & a & " && " & b & ")"
    of "or": "(" & a & " || " & b & ")"
    of "bitand": "((int64_t)((uint64_t)(" & a & ") & (uint64_t)(" & b & ")))"
    of "bitor": "((int64_t)((uint64_t)(" & a & ") | (uint64_t)(" & b & ")))"
    of "bitxor": "((int64_t)((uint64_t)(" & a & ") ^ (uint64_t)(" & b & ")))"
    of "shl": "((int64_t)((uint64_t)(" & a & ") << (uint64_t)(" & b & ")))"
    of "shr": "((int64_t)((uint64_t)(" & a & ") >> (uint64_t)(" & b & ")))"
    else:
      if e.pow2Divisor and e.sval == "/":
        "((int64_t)((uint64_t)(" & a & ") >> ni_ctz64((uint64_t)(" & b & "))))"
      elif e.pow2Divisor and e.sval == "%":
        "((int64_t)((uint64_t)(" & a & ") & ((uint64_t)(" & b & ") - 1ULL)))"
      elif e.sval in ["/", "%"] and e.typ != nil and e.typ.kind == IntType and
          e.kids[0].rlo >= 0 and e.kids[0].rhi >= e.kids[0].rlo and
          e.kids[1].rlo > 0 and e.kids[1].rhi >= e.kids[1].rlo:
        "((int64_t)((uint64_t)(" & a & ") " & e.sval & " (uint64_t)(" & b & ")))"
      elif isFloat or e.kids[0].typ.kind == OpaqueType:
        g.arithmetic(e.typ, "(" & a & " " & e.sval & " " & b & ")")
      else:
        "((int64_t)" & a & " " & e.sval & " (int64_t)" & b & ")"
  of IndexExpr:
    # The checker proved the index is in bounds; no runtime check needed.
    if e.kids[0].typ != nil and e.kids[0].typ.kind == DenseMapType:
      g.genExpr(e.kids[0]) & ".m_vals[(" & g.genExpr(e.kids[1]) & ") - " &
        $e.kids[0].typ.elem.rlo & "LL]"
    elif e.kids[0].typ != nil and e.kids[0].typ.kind == SparseMapType:
      cBase(e.kids[0].typ) & "_at(&" & g.genExpr(e.kids[0]) & ", " &
        g.genExpr(e.kids[1]) & ")"
    elif e.kids[0].typ != nil and e.kids[0].typ.kind in {SeqType, StringType}:
      g.genExpr(e.kids[0]) & ".m_data[" & g.genExpr(e.kids[1]) & "]" &
        (if e.unwrapOpt: ".m_val" else: "")
    else:
      g.genExpr(e.kids[0]) & "[" & g.genExpr(e.kids[1]) & "]" &
        (if e.unwrapOpt: ".m_val" else: "")
  of CallExpr:
    if e.sval in ["float32", "float64"]:
      let casted = "((" & cBase(e.typ) & ")(" & g.genExpr(e.kids[0]) & "))"
      return g.arithmetic(e.typ, casted)
    if e.sval in FloatBits:
      return cFloatBits(e.sval, g.genExpr(e.kids[0]))
    if e.sval.mathOperation != "":
      return cMathOperation(e, g.genExpr(e.kids[0]))
    if e.sval.startsWith("@"):
      var args: seq[string]
      for k in e.kids: args.add g.genExpr(k)
      return rangeCall(e, args)
    let r = g.routines[e.sval]
    var parts: seq[string]
    for i, a in e.kids:
      if r.externLib != "" and r.params[i].typ.kind in {StringType, CStringType}:
        parts.add g.genExpr(a) & ".m_data"
      elif bigRet(r.params[i].typ) and r.params[i].typ.passByPtr and
          not g.source.mode(r.params[i].binding).isBorrow:
        parts.add "&(" & g.genOrdered(a) & ")"
      elif g.source.mode(r.params[i].binding).isBorrow and
          r.params[i].typ.passByPtr:
        parts.add g.borrowArg(a, r.params[i].typ, false)
      else:
        parts.add g.genExpr(a)
    if r.externLib != "":
      externSym(r) & "(" & parts.join(", ") & ")"
    else:
      "f_" & e.sval & "(" & parts.join(", ") & ")"
  of FieldExpr:
    if e.isOptOk:
      g.genExpr(e.kids[0]) & ".m_ok"
    elif e.kids[0].typ != nil and e.kids[0].typ.kind == OpaqueType:
      "(" & g.genExpr(e.kids[0]) & " == NULL)"
    elif e.kids[0].typ != nil and e.kids[0].typ.kind == FloatType:
      "ni_ftoi(" & g.genExpr(e.kids[0]) & ")"
    elif e.sval == "toCString" and e.kids[0].typ != nil and
        e.kids[0].typ.kind == StringType:
      let base = g.genExpr(e.kids[0])
      "ni_make_cstring(" & base & ".m_data, " & base & ".m_len)"
    elif e.sval == "toInt" and e.kids[0].typ != nil and
        e.kids[0].typ.kind == StringType:
      cBase(e.kids[0].typ) & "_toInt(&" & g.genExpr(e.kids[0]) & ")"
    elif e.kids[0].typ != nil and not e.kids[0].typ.opt and
        e.kids[0].typ.kind in {SeqType, StringType, SetType, QueueType, DenseMapType, SparseMapType}:
      g.genExpr(e.kids[0]) & (if e.sval == "cap": ".m_cap" else: ".m_len")
    elif e.unwrapOpt:
      g.genExpr(e.kids[0]) & ".m_" & e.sval & ".m_val"
    else:
      g.genExpr(e.kids[0]) & ".m_" & e.sval
  of MethodExpr:
    let bt = e.kids[0].typ
    if e.sval == "or" and bt != nil and bt.opt:
      if bt.kind == IntType and e.typ != nil and e.typ.kind == IntType and
          (e.typ.rlo != bt.rlo or e.typ.rhi != bt.rhi):
        let base = g.genExpr(e.kids[0])
        return "(" & base & ".m_ok ? ((int64_t)" & base & ".m_val) : ((int64_t)(" &
          g.genExpr(e.kids[1]) & ")))"
      return cBase(bt) & "_or(" & g.genExpr(e.kids[0]) & ", " &
        g.genExpr(e.kids[1]) & ")"
    if bt != nil and bt.kind == FloatType:
      return "ni_ftoi(" & g.genExpr(e.kids[0]) & ")"
    if bt != nil and bt.kind == StringType:
      return g.genStrMethod(e, false)
    if bt != nil and bt.kind == ArrayType:
      let fn = "NS_" & mangle(bt) & "_" & e.sval
      return fn & "(" & g.genExpr(e.kids[0]) & ", " & g.genExpr(e.kids[1]) & ")"
    let fn = cBase(bt) & "_" & e.sval
    let basePtr = "&" & g.genExpr(e.kids[0])
    if bt.dynamic and bt.kind == SeqType and e.kids.len == 2 and
        (e.sval == "copyFrom" or
          (e.sval in ["add", "push"] and hasOwned(bt.elem))):
      let arg =
        if e.sval == "copyFrom": g.borrowArg(e.kids[1], bt, false)
        else: "&" & g.genExpr(e.kids[1])
      return fn & "(" & basePtr & ", " & arg & ")"
    if e.kids.len > 2:
      fn & "(" & basePtr & ", " & g.genExpr(e.kids[1]) & ", " &
        g.genExpr(e.kids[2]) & ")"
    elif e.kids.len > 1:
      fn & "(" & basePtr & ", " & g.genExpr(e.kids[1]) & ")"
    else:
      fn & "(" & basePtr & ")"

proc borrowArg(g: var Gen, e: Expr, target: Typ, ordered: bool): string =
  ## Emit the nonowning descriptor conversion approved by the checker.
  let path = if ordered: g.genPathOrdered(e) else: g.genExpr(e)
  if e.borrowedView:
    return "&(" & cBase(target) & "){ .m_len = " & path &
      ".m_len, .m_cap = " & $e.typ.len & "LL, .m_data = (void *)" &
      path & ".m_data }"
  "&" & path

proc strNeedle(g: var Gen, a: Expr, ordered: bool): string =
  ## A string argument as the C pair (data, length).
  if a.kind == StrExpr and (a.typ == nil or a.typ.kind != StringType):
    "(const uint8_t *)" & cQuote(a.sval) & ", " & $a.sval.len & "LL"
  else:
    let av = if ordered: g.genPathOrdered(a) else: g.genExpr(a)
    av & ".m_data, " & av & ".m_len"

proc genStrMethod(g: var Gen, e: Expr, ordered: bool): string =
  ## Every string method call; all are total and capacity-bounded.
  let bt = e.kids[0].typ
  let n = cBase(bt)
  let basePtr = "&" &
    (if ordered: g.genPathOrdered(e.kids[0]) else: g.genExpr(e.kids[0]))
  case e.sval
  of "add", "copyFrom":
    let suffix = if e.sval == "add": "adds" else: "copyFrom"
    n & "_" & suffix & "(" & basePtr & ", " &
      g.strNeedle(e.kids[1], ordered) & ")"
  of "startsWith", "endsWith", "contains", "find":
    n & "_" & e.sval & "(" & basePtr & ", " &
      g.strNeedle(e.kids[1], ordered) & ")"
  of "copyRange":
    let src = g.strNeedle(e.kids[1], ordered)
    let lo = if ordered: g.genOrdered(e.kids[2]) else: g.genExpr(e.kids[2])
    let hi = if ordered: g.genOrdered(e.kids[3]) else: g.genExpr(e.kids[3])
    n & "_copyRange(" & basePtr & ", " & src & ", " & lo & ", " & hi & ")"
  of "toCString":
    let base = if ordered: g.genPathOrdered(e.kids[0]) else: g.genExpr(e.kids[0])
    "ni_make_cstring(" & base & ".m_data, " & base & ".m_len)"
  of "toInt", "clear", "popByte":
    n & "_" & e.sval & "(" & basePtr & ")"
  of "insert":
    let idx = if ordered: g.genOrdered(e.kids[1]) else: g.genExpr(e.kids[1])
    let val = if ordered: g.genOrdered(e.kids[2]) else: g.genExpr(e.kids[2])
    n & "_insert(" & basePtr & ", " & idx & ", " & val & ")"
  else:
    let a = if ordered: g.genOrdered(e.kids[1]) else: g.genExpr(e.kids[1])
    n & "_" & e.sval & "(" & basePtr & ", " & a & ")"

proc hasEffects(g: Gen, e: Expr): bool =
  ## Does evaluating this expression run a proc or mutate a container?
  ## (func calls are pure and echo-free by construction.)
  if e.isNil:
    return false
  if e.kind in {ObjectExpr, ArrayExpr, UnionWrapExpr, IfExpr} or producesHeapOwner(e):
    return true
  if e.kind == CallExpr and e.sval == "swap" and e.sval notin g.routines:
    return true
  if e.kind == CallExpr and e.sval in g.routines and
      g.routines[e.sval].kind == ProcRoutine:
    return true
  if e.kind == MethodExpr and e.sval in mutMethods:
    return true
  for k in e.kids:
    if g.hasEffects(k):
      return true

proc markDropFloor(g: Gen): int =
  g.tempDrops.len

proc flushTempDrops(g: var Gen, floor = 0) =
  while g.tempDrops.len > floor:
    let item = g.tempDrops.pop()
    g.put "ni_drop_" & mangle(item.typ) & "(&(" & item.path & "));"

proc genPathOrdered(g: var Gen, e: Expr): string =
  ## An lvalue path with its index expressions hoisted in source order.
  case e.kind
  of UnionProjectExpr:
    "(" & g.genPathOrdered(e.kids[0]) & ").m_payload.m_" & e.typ.name
  of FieldExpr:
    let field = g.genPathOrdered(e.kids[0]) & ".m_" & e.sval
    if e.unwrapOpt: field & ".m_val" else: field
  of IndexExpr:
    let base = g.genPathOrdered(e.kids[0])
    let idx = g.genOrdered(e.kids[1])
    let payload = if e.unwrapOpt: ".m_val" else: ""
    if e.kids[0].typ != nil and e.kids[0].typ.kind in {SeqType, StringType}:
      base & ".m_data[" & idx & "]" & payload
    else:
      base & "[" & idx & "]" & payload
  else:
    if g.hasEffects(e): g.genOrdered(e) else: g.genExpr(e)

proc freshTemp(g: var Gen, e: Expr): string =
  ## Places large expression storage in its statically planned arena slot.
  let name = "ni_t" & $g.tmpN
  inc g.tmpN
  if e.typ != nil and typeSize(e.typ) > arenaThreshold:
    let key = cast[pointer](e)
    if key notin g.exprOffsets[g.curRoutine]:
      let offset = sizeAlign(g.exprBytes[g.curRoutine], 8, e.line)
      g.exprOffsets[g.curRoutine][key] = offset
      g.exprBytes[g.curRoutine] = sizeAdd(offset, typeSize(e.typ), e.line)
    let offset = g.exprOffsets[g.curRoutine][key]
    g.put cDecl("(*" & name & ")", e.typ) &
      " = (void *)(ni_base + " & $offset & "LL);"
    "(*" & name & ")"
  else:
    g.put cDecl(name, e.typ) & ";"
    name

proc tempFor(g: var Gen, e: Expr, val: string): string =
  if e.typ != nil and typeSize(e.typ) > arenaThreshold:
    let temporary = g.freshTemp(e)
    g.put temporary & " = " & val & ";"
    return temporary
  let t = "ni_t" & $g.tmpN
  inc g.tmpN
  let ctype =
    if e.typ == nil: "int64_t"
    elif e.typ.opt: cBase(e.typ)
    elif e.typ.kind in {FloatType, OpaqueType}: cBase(e.typ)
    elif e.typ.kind == BoolType: "bool"
    elif e.typ.kind in {ObjectType, UnionType, SeqType, StringType, CStringType, SetType, QueueType,
      DenseMapType, SparseMapType}: cBase(e.typ)
    else: "int64_t"
  g.put ctype & " " & t & " = " & val & ";"
  t

proc clearMovedLocals(g: var Gen, e: Expr) =
  if e == nil: return
  if e.kind == IdentExpr and e.movedLocal and e.symKind == LocalSym:
    let target = if e.sval in g.curArena: "(*v_" & e.sval & ")" else: "v_" & e.sval
    g.put "memset(&" & target & ", 0, sizeof(" & target & "));"
  elif e.kind == UnionWrapExpr and e.kids.len == 1:
    g.clearMovedLocals(e.kids[0])

proc genOrdered(g: var Gen, e: Expr): string =
  ## Emit the expression with strict left-to-right evaluation, effects
  ## included: effectful nodes become their own C statements, and every
  ## read is captured at the moment the program text reaches it, so C's
  ## unspecified subexpression order can never be observed.
  if e.wrapOpt and typeSize(e.typ) > arenaThreshold:
    let temporary = g.freshTemp(e)
    let optional = e.typ
    let wasConsumed = e.consumedOwner
    e.wrapOpt = false
    e.typ = deOpt(optional)
    e.consumedOwner = true
    let inner = g.genOrdered(e)
    e.typ = optional
    e.wrapOpt = true
    e.consumedOwner = wasConsumed
    g.put "memmove(&" & temporary & ".m_val, &(" & inner &
      "), sizeof(" & temporary & ".m_val));"
    g.put temporary & ".m_ok = true;"
    if producesHeapOwner(e) and not wasConsumed:
      g.tempDrops.add((optional, temporary))
    return temporary
  if e.wrapOpt:
    let optT = e.typ
    let wasConsumed = e.consumedOwner
    e.wrapOpt = false
    e.typ = deOpt(optT)
    e.consumedOwner = true
    let inner = g.genOrdered(e)
    e.typ = optT
    e.wrapOpt = true
    e.consumedOwner = wasConsumed
    let wrapped = "((" & cBase(optT) & "){ .m_val = " & inner & ", .m_ok = true })"
    if producesHeapOwner(e) and not wasConsumed:
      let tmp = g.tempFor(e, wrapped)
      g.tempDrops.add((optT, tmp))
      return tmp
    return wrapped
  if destinationCall(e):
    let temporary = g.freshTemp(e)
    g.genCallInto(e, "&" & temporary)
    if producesHeapOwner(e) and not e.consumedOwner:
      g.tempDrops.add((e.typ, temporary))
    return temporary
  if e.kind == NoneExpr and typeSize(e.typ) > arenaThreshold:
    let temporary = g.freshTemp(e)
    g.initialize("&" & temporary, e.typ)
    return temporary
  case e.kind
  of ObjectExpr:
    let temporary = g.freshTemp(e)
    g.initialize("&" & temporary, e.typ)
    for i, child in e.kids:
      let
        destination = temporary & ".m_" & e.typ.fields[e.constructorField(i)].name
        value = g.genOrdered(child)
      if child.typ.kind == ArrayType:
        g.put "memcpy(" & destination & ", " & value & ", " &
          $typeSize(child.typ) & "LL);"
      else:
        g.put destination & " = " & value & ";"
      g.clearMovedLocals(child)
    if producesHeapOwner(e) and not e.consumedOwner:
      g.tempDrops.add((e.typ, temporary))
    temporary
  of ArrayExpr:
    let temporary = g.freshTemp(e)
    g.put "memset(" & temporary & ", 0, " & $typeSize(e.typ) & "LL);"
    for i, child in e.kids:
      let
        destination = temporary & "[" & $i & "]"
        value = g.genOrdered(child)
      if child.typ.kind == ArrayType:
        g.put "memcpy(" & destination & ", " & value & ", " &
          $typeSize(child.typ) & "LL);"
      else:
        g.put destination & " = " & value & ";"
      g.clearMovedLocals(child)
    if producesHeapOwner(e) and not e.consumedOwner:
      g.tempDrops.add((e.typ, temporary))
    temporary
  of IfExpr:
    let temporary = g.freshTemp(e)
    let cond = g.genOrdered(e.kids[0])
    g.put "if (" & cond & ") {"
    inc g.ind
    let v1 = g.genOrdered(e.kids[1])
    if e.typ.kind == ArrayType:
      g.put "memcpy(" & temporary & ", " & v1 & ", " & $typeSize(e.typ) & "LL);"
    else:
      g.put temporary & " = " & v1 & ";"
    dec g.ind
    g.put "} else {"
    inc g.ind
    let v2 = g.genOrdered(e.kids[2])
    if e.typ.kind == ArrayType:
      g.put "memcpy(" & temporary & ", " & v2 & ", " & $typeSize(e.typ) & "LL);"
    else:
      g.put temporary & " = " & v2 & ";"
    dec g.ind
    g.put "}"
    temporary
  of UnionWrapExpr:
    let
      payload = g.genOrdered(e.kids[0])
      temporary = g.freshTemp(e)
    g.put temporary & ".m_tag = " & $e.kids[0].typ.typeId & "ULL;"
    g.put temporary & ".m_payload.m_" & e.kids[0].typ.name & " = " & payload & ";"
    if producesHeapOwner(e) and not e.consumedOwner:
      g.tempDrops.add((e.typ, temporary))
    temporary
  of UnionProjectExpr:
    g.tempFor(e, g.genPathOrdered(e))
  of TypeIdExpr:
    if e.ival > 0:
      if e.kids.len > 0 and g.hasEffects(e.kids[0]):
        discard g.genOrdered(e.kids[0])
      $e.ival & "LL"
    else:
      g.tempFor(e, "((int64_t)(" & g.genOrdered(e.kids[0]) & ").m_tag)")
  of NoneExpr, IntExpr, FloatExpr, BoolExpr, StrExpr:
    g.genExpr(e)
  of IdentExpr:
    if e.typ != nil and e.typ.kind == ArrayType:
      g.genExpr(e) # arrays are reference-like; the path is the value
    else:
      g.tempFor(e, g.genExpr(e))
  of FieldExpr:
    if e.typ != nil and e.typ.kind == ArrayType:
      g.genPathOrdered(e)
    elif e.isOptOk:
      g.tempFor(e, g.genOrdered(e.kids[0]) & ".m_ok")
    elif e.kids[0].typ != nil and e.kids[0].typ.kind == OpaqueType:
      g.tempFor(e, "(" & g.genOrdered(e.kids[0]) & " == NULL)")
    elif e.kids[0].typ != nil and e.kids[0].typ.kind == FloatType:
      g.tempFor(e, "ni_ftoi(" & g.genOrdered(e.kids[0]) & ")")
    elif e.sval == "toCString" and e.kids[0].typ != nil and
        e.kids[0].typ.kind == StringType:
      let base = g.genPathOrdered(e.kids[0])
      let res = g.tempFor(e, "ni_make_cstring(" & base & ".m_data, " & base & ".m_len)")
      if producesHeapOwner(e) and not e.consumedOwner:
        g.tempDrops.add((e.typ, res))
      res
    elif e.sval == "toInt" and e.kids[0].typ != nil and
        e.kids[0].typ.kind == StringType:
      let base = g.tempFor(e.kids[0], g.genOrdered(e.kids[0]))
      g.tempFor(e, cBase(e.kids[0].typ) & "_toInt(&" & base & ")")
    elif e.kids[0].typ != nil and
        not e.kids[0].typ.opt and e.kids[0].typ.kind in
          {SeqType, StringType, SetType, QueueType, DenseMapType, SparseMapType}:
      g.tempFor(e, g.genPathOrdered(e.kids[0]) &
        (if e.sval == "cap": ".m_cap" else: ".m_len"))
    else:
      g.tempFor(e, g.genPathOrdered(e))
  of IndexExpr:
    if e.kids[0].typ != nil and e.kids[0].typ.kind == DenseMapType:
      let base = g.genPathOrdered(e.kids[0])
      let k = g.genOrdered(e.kids[1])
      g.tempFor(e, base & ".m_vals[(" & k & ") - " &
        $e.kids[0].typ.elem.rlo & "LL]")
    elif e.kids[0].typ != nil and e.kids[0].typ.kind == SparseMapType:
      let base = g.genPathOrdered(e.kids[0])
      let k = g.genOrdered(e.kids[1])
      g.tempFor(e, cBase(e.kids[0].typ) & "_at(&" & base & ", " & k & ")")
    elif e.typ != nil and e.typ.kind == ArrayType:
      g.genPathOrdered(e)
    else:
      g.tempFor(e, g.genPathOrdered(e))
  of NegExpr:
    g.arithmetic(e.typ, "(-" & g.genOrdered(e.kids[0]) & ")")
  of NotExpr:
    "(!" & g.genOrdered(e.kids[0]) & ")"
  of BinExpr:
    if e.sval in ["and", "or"]:
      # Short-circuit preserved: the right side runs only when needed.
      let t = "ni_t" & $g.tmpN
      inc g.tmpN
      g.put "bool " & t & " = " & g.genOrdered(e.kids[0]) & ";"
      g.put (if e.sval == "and": "if (" & t & ") {"
        else: "if (!" & t & ") {")
      inc g.ind
      let rhsFloor = g.markDropFloor()
      let r = g.genOrdered(e.kids[1])
      g.put t & " = " & r & ";"
      g.flushTempDrops(rhsFloor)
      dec g.ind
      g.put "}"
      t
    elif e.sval in ["==", "!=", "<", "<=", ">", ">="] and e.kids[0].typ != nil and
        e.kids[0].typ.kind in {StringType, StringLitType}:
      proc strSliceOrd(g: var Gen, x: Expr): string =
        if x.kind == StrExpr and (x.typ == nil or x.typ.kind == StringLitType):
          cQuote(x.sval) & ", " & $x.sval.len & "LL"
        elif x.kind in {IdentExpr, FieldExpr, IndexExpr}:
          let v = g.genPathOrdered(x)
          "(const char *)(" & v & ").m_data, (" & v & ").m_len"
        else:
          let v = g.genOrdered(x)
          "(const char *)(" & v & ").m_data, (" & v & ").m_len"
      let a = strSliceOrd(g, e.kids[0])
      let b = strSliceOrd(g, e.kids[1])
      if e.sval in ["==", "!="]:
        let eq = "ni_streq(" & a & ", " & b & ")"
        g.tempFor(e, if e.sval == "==": "(" & eq & ")" else: "(!" & eq & ")")
      else:
        let cmp = "ni_strcmp(" & a & ", " & b & ")"
        g.tempFor(e, "(" & cmp & " " & e.sval & " 0)")
    elif e.sval in ["+", "*", "-", "==", "!=", "<", "<=", ">", ">="] and
        e.kids[0].typ != nil and e.kids[0].typ.kind == SetType:
      let st = cBase(e.kids[0].typ)
      let a = g.genOrdered(e.kids[0])
      let b = g.genOrdered(e.kids[1])
      let expr =
        case e.sval
        of "+": st & "_union(" & a & ", " & b & ")"
        of "*": st & "_inter(" & a & ", " & b & ")"
        of "-": st & "_diff(" & a & ", " & b & ")"
        of "==": st & "_eq(" & a & ", " & b & ")"
        of "!=": "(!" & st & "_eq(" & a & ", " & b & "))"
        of "<=": st & "_subset(" & a & ", " & b & ")"
        of "<": "(" & st & "_subset(" & a & ", " & b & ") && (" & a & ").m_len < (" & b & ").m_len)"
        of ">=": st & "_subset(" & b & ", " & a & ")"
        else: "(" & st & "_subset(" & b & ", " & a & ") && (" & b & ").m_len < (" & a & ").m_len)"
      g.tempFor(e, expr)
    elif e.sval in ["==", "!="] and e.kids[0].typ != nil and
        e.kids[0].typ.kind in {SeqType, ArrayType, DenseMapType, SparseMapType}:
      let ct = e.kids[0].typ
      let fn = if ct.kind == ArrayType: "NS_" & mangle(ct) & "_eq"
               else: cBase(ct) & "_eq"
      let a = g.genOrdered(e.kids[0])
      let b = g.genOrdered(e.kids[1])
      let call =
        if ct.kind == ArrayType: fn & "(" & a & ", " & b & ")"
        else: fn & "(&" & a & ", &" & b & ")"
      g.tempFor(e, if e.sval == "==": call else: "(!" & call & ")")
    else:
      let a = g.genOrdered(e.kids[0])
      let b = g.genOrdered(e.kids[1])
      if e.sval == "bitand":
        "((int64_t)((uint64_t)(" & a & ") & (uint64_t)(" & b & ")))"
      elif e.sval == "bitor":
        "((int64_t)((uint64_t)(" & a & ") | (uint64_t)(" & b & ")))"
      elif e.sval == "bitxor":
        "((int64_t)((uint64_t)(" & a & ") ^ (uint64_t)(" & b & ")))"
      elif e.sval == "shl":
        "((int64_t)((uint64_t)(" & a & ") << (uint64_t)(" & b & ")))"
      elif e.sval == "shr":
        "((int64_t)((uint64_t)(" & a & ") >> (uint64_t)(" & b & ")))"
      elif e.pow2Divisor and e.sval == "/":
        "((int64_t)((uint64_t)(" & a & ") >> ni_ctz64((uint64_t)(" & b & "))))"
      elif e.pow2Divisor and e.sval == "%":
        "((int64_t)((uint64_t)(" & a & ") & ((uint64_t)(" & b & ") - 1ULL)))"
      elif e.sval in ["/", "%"] and e.typ != nil and e.typ.kind == IntType and
          e.kids[0].rlo >= 0 and e.kids[0].rhi >= e.kids[0].rlo and
          e.kids[1].rlo > 0 and e.kids[1].rhi >= e.kids[1].rlo:
        "((int64_t)((uint64_t)(" & a & ") " & e.sval & " (uint64_t)(" & b & ")))"
      elif e.kids[0].typ != nil and e.kids[0].typ.kind in {FloatType, OpaqueType}:
        g.arithmetic(e.typ, "(" & a & " " & e.sval & " " & b & ")")
      else:
        "((int64_t)" & a & " " & e.sval & " (int64_t)" & b & ")"
  of CallExpr:
    if e.sval in ["float32", "float64"]:
      let casted = "((" & cBase(e.typ) & ")(" & g.genOrdered(e.kids[0]) & "))"
      return g.arithmetic(e.typ, casted)
    if e.sval in FloatBits:
      return cFloatBits(e.sval, g.genOrdered(e.kids[0]))
    if e.sval.mathOperation != "":
      return cMathOperation(e, g.genOrdered(e.kids[0]))
    if e.sval.startsWith("@"):
      var args: seq[string]
      for k in e.kids: args.add g.genOrdered(k)
      return g.tempFor(e, rangeCall(e, args))
    if e.sval == "swap" and e.sval notin g.routines:
      let
        lhs = g.genPathOrdered(e.kids[0])
        rhs = g.genPathOrdered(e.kids[1])
        t = e.kids[0].typ
        tmp = "ni_t" & $g.tmpN
      inc g.tmpN
      if t.kind == ArrayType:
        g.put cDecl(tmp, t) & ";"
        g.put "memcpy(" & tmp & ", " & lhs & ", " & $typeSize(t) & "LL);"
        g.put "memcpy(" & lhs & ", " & rhs & ", " & $typeSize(t) & "LL);"
        g.put "memcpy(" & rhs & ", " & tmp & ", " & $typeSize(t) & "LL);"
      elif e.kids[0].kind == IndexExpr and e.kids[0].kids[0].typ != nil and
          e.kids[0].kids[0].typ.kind == StringType:
        g.put "uint8_t " & tmp & " = " & lhs & ";"
        g.put lhs & " = " & rhs & ";"
        g.put rhs & " = " & tmp & ";"
      else:
        g.put cDecl(tmp, t) & " = " & lhs & ";"
        g.put lhs & " = " & rhs & ";"
        g.put rhs & " = " & tmp & ";"
      return ""
    let r = g.routines[e.sval]
    var parts = newSeq[string](e.kids.len)
    for i in e.argumentOrder:
      let a = e.kids[i]
      if r.externLib != "" and r.params[i].typ.kind in {StringType, CStringType}:
        parts[i] = g.genPathOrdered(a) & ".m_data"
      elif bigRet(r.params[i].typ) and r.params[i].typ.passByPtr and
          not g.source.mode(r.params[i].binding).isBorrow:
        parts[i] = "&(" & g.genOrdered(a) & ")"
      elif g.source.mode(r.params[i].binding).isBorrow and
          r.params[i].typ.passByPtr:
        parts[i] = g.borrowArg(a, r.params[i].typ, true)
      elif a.typ != nil and a.typ.kind == ArrayType:
        parts[i] = g.genPathOrdered(a)
      else:
        parts[i] = g.genOrdered(a)
    let call =
      if r.externLib != "": externSym(r) & "(" & parts.join(", ") & ")"
      else: "f_" & e.sval & "(" & parts.join(", ") & ")"
    # Pure calls can read borrowed storage that a later expression changes.
    # Capture their results before evaluating that later expression.
    if r.ret.isNil:
      g.put call & ";"
      ""
    else:
      let res = g.tempFor(e, call)
      if producesHeapOwner(e) and not e.consumedOwner:
        g.tempDrops.add((e.typ, res))
      res
  of MethodExpr:
    let bt = e.kids[0].typ
    if e.sval == "or" and bt != nil and bt.opt:
      let b = g.genOrdered(e.kids[0])
      let f = g.genOrdered(e.kids[1])
      if bt.kind == IntType and e.typ != nil and e.typ.kind == IntType and
          (e.typ.rlo != bt.rlo or e.typ.rhi != bt.rhi):
        return g.tempFor(e, "(" & b & ".m_ok ? ((int64_t)" & b & ".m_val) : ((int64_t)" & f & "))")
      return g.tempFor(e, cBase(bt) & "_or(" & b & ", " & f & ")")
    if bt != nil and bt.kind == FloatType:
      return "ni_ftoi(" & g.genOrdered(e.kids[0]) & ")"
    var call: string
    if bt != nil and bt.kind == StringType:
      call = g.genStrMethod(e, true)
      if e.typ.isNil:
        g.put call & ";"
        return ""
      let res = g.tempFor(e, call)
      if producesHeapOwner(e) and not e.consumedOwner:
        g.tempDrops.add((e.typ, res))
      return res
    let base = g.genPathOrdered(e.kids[0])
    if bt != nil and bt.kind == ArrayType:
      let fn = "NS_" & mangle(bt) & "_" & e.sval
      let arg = g.genOrdered(e.kids[1])
      return g.tempFor(e, fn & "(" & base & ", " & arg & ")")
    let fn = cBase(bt) & "_" & e.sval
    if bt.dynamic and bt.kind == SeqType and e.kids.len == 2 and e.moveAppend:
      let moved = g.freshTemp(e.kids[1])
      if destinationCall(e.kids[1]):
        g.genCallInto(e.kids[1], "&" & moved)
      elif e.kids[1].typ.kind == ArrayType:
        let v = g.genPathOrdered(e.kids[1])
        g.put "memcpy(" & moved & ", " & v & ", " & $typeSize(e.kids[1].typ) & "LL);"
      else:
        let v = g.genOrdered(e.kids[1])
        g.put moved & " = " & v & ";"
      call = fn & "Move(&" & base & ", &" & moved & ")"
    elif bt.dynamic and bt.kind == SeqType and e.kids.len == 2 and
        (e.sval == "copyFrom" or
          (e.sval in ["add", "push"] and hasOwned(bt.elem))):
      let arg =
        if e.sval == "copyFrom": g.borrowArg(e.kids[1], bt, true)
        else: "&" & g.genPathOrdered(e.kids[1])
      call = fn & "(&" & base & ", " & arg & ")"
    elif e.kids.len > 2:
      let a1 = g.genOrdered(e.kids[1])
      let a2 = g.genOrdered(e.kids[2])
      call = fn & "(&" & base & ", " & a1 & ", " & a2 & ")"
    elif e.kids.len > 1:
      call = fn & "(&" & base & ", " & g.genOrdered(e.kids[1]) & ")"
    else:
      call = fn & "(&" & base & ")"
    if e.typ.isNil:
      g.put call & ";"
      ""
    else:
      let res = g.tempFor(e, call)
      if producesHeapOwner(e) and not e.consumedOwner:
        g.tempDrops.add((e.typ, res))
      res

proc destinationCall(e: Expr): bool =
  ## Large user calls and dynamic gets can write directly to a destination.
  e != nil and bigRet(e.typ) and (e.kind == CallExpr or
    (e.kind == MethodExpr and e.sval == "get" and
      e.kids[0].typ.dynamic))

proc genCallInto(g: var Gen, e: Expr, dest: string) =
  ## A big-return call: C cannot return arrays (and big values would land
  ## on the C stack), so the caller passes where the result goes and the
  ## callee fills it in place.
  if e.kind == MethodExpr:
    let base = g.genPathOrdered(e.kids[0])
    let index = g.genOrdered(e.kids[1])
    g.put cBase(e.kids[0].typ) & "_getInto(&" & base & ", " &
      index & ", " & dest & ");"
    return
  let r = g.routines[e.sval]
  var parts = newSeq[string](e.kids.len)
  for i in e.argumentOrder:
    let a = e.kids[i]
    if bigRet(r.params[i].typ) and r.params[i].typ.passByPtr and
        not g.source.mode(r.params[i].binding).isBorrow:
      parts[i] = "&(" & g.genOrdered(a) & ")"
    elif g.source.mode(r.params[i].binding).isBorrow and
        r.params[i].typ.passByPtr:
      parts[i] = g.borrowArg(a, r.params[i].typ, true)
    elif a.typ != nil and a.typ.kind == ArrayType:
      parts[i] = g.genPathOrdered(a)
    else:
      parts[i] = g.genOrdered(a)
  parts.add dest
  g.put "f_" & e.sval & "(" & parts.join(", ") & ");"

proc collectBig(body: seq[Stmt], offs: var Table[string, int64],
    off: var int64, hi: var int64) =
  ## Assign arena offsets (8-aligned) to every big local in a routine.
  ## A block's big locals die with the block, so after it the offset
  ## rewinds: sibling blocks overlay the same bytes (zero-init at every
  ## declaration makes the reuse invisible), and the frame is the
  ## high-water mark, not the sum.
  for s in body:
    if s.kind in {VarStmt, LetStmt} and s.typ != nil and
        typeSize(s.typ) > arenaThreshold:
      off = sizeAlign(off, 8, s.line)
      offs[$s.line & ":" & s.name] = off
      off = sizeAdd(off, typeSize(s.typ), s.line)
      if off > hi:
        hi = off
    if s.kind == BlockStmt:
      let entry = off
      collectBig(s.body, offs, off, hi)
      off = entry
    else:
      collectBig(s.body, offs, off, hi)
    for br in s.elifs:
      collectBig(br.body, offs, off, hi)
    collectBig(s.elseBody, offs, off, hi)

proc walkCalleeExpr(e: Expr, into: var HashSet[string]) =
  if e.isNil:
    return
  if e.kind == CallExpr:
    into.incl e.sval
  for k in e.kids:
    walkCalleeExpr(k, into)

proc collectCallees(body: seq[Stmt], into: var HashSet[string]) =
  for s in body:
    for e in [s.init, s.lhs, s.rhs, s.cond, s.lo, s.hi, s.value]:
      walkCalleeExpr(e, into)
    for a in s.args:
      walkCalleeExpr(a, into)
    if s.kind == WithStmt and s.typ != nil and s.typ.kind != LockType:
      for name in s.resourceHooks: into.incl name
    collectCallees(s.body, into)
    for br in s.elifs:
      walkCalleeExpr(br.cond, into)
      collectCallees(br.body, into)
    collectCallees(s.elseBody, into)

proc genCond(g: var Gen, e: Expr): string =
  ## A condition wrapped in exactly one set of parentheses.
  let s = g.genExpr(e)
  if e.kind in {BinExpr, NotExpr, NegExpr} or
      (e.kind == FieldExpr and e.kids[0].typ != nil and
        e.kids[0].typ.kind == OpaqueType and e.sval == "isNull"): s
  else: "(" & s & ")"

proc genStmt(g: var Gen, s: Stmt)

proc cleanup(g: var Gen, drops: seq[BindingId]) =
  ## Emit destruction in the order established by the semantic pass.
  for binding in drops:
    let owner = g.source.semantics.bindings[binding]
    g.put "ni_drop_" & mangle(owner.typ) & "(&" &
      g.ownerPaths[binding] & ");"

proc genBody(g: var Gen, body: seq[Stmt], scope: int) =
  ## Emit a checked scope and its planned fallthrough destruction.
  for s in body:
    g.genStmt(s)
  g.cleanup(g.source.semantics.scopes[scope].drops)
  for s in body:
    if s.kind in {VarStmt, LetStmt}:
      g.curArena.del s.name

proc genBlock(g: var Gen, body: seq[Stmt], scope: int) =
  ## Emit the body inside an indented C block.
  inc g.ind
  g.genBody(body, scope)
  dec g.ind

proc genStmt(g: var Gen, s: Stmt) =
  let stmtFloor = g.markDropFloor()
  case s.kind
  of VarStmt, LetStmt:
    let declaration = $s.line & ":" & s.name
    if declaration in g.curOffsets:
      g.curArena[s.name] = g.curOffsets[declaration]
    if g.source.mode(s.binding) == OwnerMode:
      g.ownerPaths[s.binding] =
        if s.name in g.curArena: "(*v_" & s.name & ")"
        else: "v_" & s.name
    if s.name in g.curArena:
      # A big local: a typed pointer into this thread's arena.
      let off = $g.curArena[s.name] & "LL"
      var base = s.typ
      var dims = ""
      while base.kind == ArrayType:
        dims.add "[" & $base.len & "]"
        base = base.elem
      if dims.len > 0:
        g.put cBase(base) & " (*v_" & s.name & ")" & dims & " = (" &
          cBase(base) & " (*)" & dims & ")(ni_base + " & off & ");"
      else:
        g.put cBase(s.typ) & " *v_" & s.name & " = (" & cBase(s.typ) &
          " *)(ni_base + " & off & ");"
      if destinationCall(s.init):
        g.genCallInto(s.init, "v_" & s.name)
      elif s.init != nil and s.typ.kind == ArrayType:
        let v =
          if g.hasEffects(s.init): g.genPathOrdered(s.init)
          else: g.genExpr(s.init)
        g.put "memcpy(v_" & s.name & ", " & v & ", " &
          $typeSize(s.typ) & "LL);"
      elif s.init != nil:
        let v =
          if g.hasEffects(s.init): g.genOrdered(s.init)
          else: g.genExpr(s.init)
        g.put "*v_" & s.name & " = " & v & ";"
      else:
        g.initialize("v_" & s.name, s.typ)
      g.flushTempDrops(stmtFloor)
      return
    if destinationCall(s.init):
      g.put cDecl("v_" & s.name, s.typ) & ";"
      g.genCallInto(s.init, "&v_" & s.name)
      g.flushTempDrops(stmtFloor)
      return
    if s.typ.kind == ArrayType and s.init != nil:
      # C cannot initialize an array from another; declare then copy.
      let v =
        if g.hasEffects(s.init): g.genPathOrdered(s.init)
        else: g.genExpr(s.init)
      g.put cDecl("v_" & s.name, s.typ) & ";"
      g.put "memcpy(v_" & s.name & ", " & v & ", " & $typeSize(s.typ) & "LL);"
      g.flushTempDrops(stmtFloor)
      return
    if s.init == nil and s.typ.kind == IntType and not s.typ.opt:
      g.put cDecl("v_" & s.name, s.typ) & " = " &
        integerLiteral(defaultInt(s.typ)) & ";"
      return
    if s.init == nil and needsDefaultInit(s.typ):
      g.put cDecl("v_" & s.name, s.typ) & ";"
      g.initialize("&v_" & s.name, s.typ)
      return
    let init =
      if s.init != nil and g.hasEffects(s.init): g.genOrdered(s.init)
      elif s.init != nil: g.genExpr(s.init)
      elif s.typ.opt: "{0}"
      elif s.typ.kind in {ArrayType, ObjectType, UnionType, SeqType, StringType, SetType, QueueType,
        DenseMapType, SparseMapType}: "{0}"
      elif s.typ.kind == BoolType: "false"
      else: "0"
    g.put cDecl("v_" & s.name, s.typ) & " = " & init & ";"
    g.flushTempDrops(stmtFloor)
  of AssignStmt:
    if hasOwned(s.lhs.typ):
      let lhs = g.genPathOrdered(s.lhs)
      let captured = "ni_t" & $g.tmpN
      inc g.tmpN
      if typeSize(s.rhs.typ) > arenaThreshold:
        let rhs =
          if s.lhs.typ.kind == ArrayType: g.genPathOrdered(s.rhs)
          else: g.genOrdered(s.rhs)
        g.put "ni_drop_" & mangle(s.lhs.typ) & "(&(" & lhs & "));"
        if s.lhs.typ.kind == ArrayType:
          g.put "memcpy(" & lhs & ", " & rhs & ", " & $typeSize(s.lhs.typ) & "LL);"
        else:
          g.put lhs & " = " & rhs & ";"
        g.flushTempDrops(stmtFloor)
        return
      g.put cDecl(captured, s.rhs.typ) & ";"
      if destinationCall(s.rhs):
        g.genCallInto(s.rhs, "&" & captured)
      elif s.lhs.typ.kind == ArrayType:
        let rhs = g.genPathOrdered(s.rhs)
        g.put "memcpy(" & captured & ", " & rhs & ", " & $typeSize(s.lhs.typ) & "LL);"
      else:
        let rhs = g.genOrdered(s.rhs)
        g.put captured & " = " & rhs & ";"
      g.put "ni_drop_" & mangle(s.lhs.typ) & "(&(" & lhs & "));"
      if s.lhs.typ.kind == ArrayType:
        g.put "memcpy(" & lhs & ", " & captured & ", " & $typeSize(s.lhs.typ) & "LL);"
      else:
        g.put lhs & " = " & captured & ";"
      g.flushTempDrops(stmtFloor)
      return
    if destinationCall(s.rhs):
      let lhs =
        if g.hasEffects(s.lhs): g.genPathOrdered(s.lhs)
        else: g.genExpr(s.lhs)
      g.genCallInto(s.rhs, "&(" & lhs & ")")
      g.flushTempDrops(stmtFloor)
      return
    if s.lhs.typ != nil and s.lhs.typ.kind == ArrayType:
      var lhs, rhs: string
      if g.hasEffects(s.lhs) or g.hasEffects(s.rhs):
        lhs = g.genPathOrdered(s.lhs)
        rhs = g.genPathOrdered(s.rhs)
      else:
        lhs = g.genExpr(s.lhs)
        rhs = g.genExpr(s.rhs)
      g.put "memcpy(" & lhs & ", " & rhs & ", " & $typeSize(s.lhs.typ) & "LL);"
      g.flushTempDrops(stmtFloor)
      return
    if s.lhs.kind == IndexExpr and s.lhs.kids[0].typ != nil and
        s.lhs.kids[0].typ.kind in {DenseMapType, SparseMapType}:
      let mt = s.lhs.kids[0].typ
      var base, k, v: string
      if g.hasEffects(s.lhs) or g.hasEffects(s.rhs):
        base = g.genPathOrdered(s.lhs.kids[0])
        k = g.genOrdered(s.lhs.kids[1])
        v = g.genOrdered(s.rhs)
      else:
        base = g.genExpr(s.lhs.kids[0])
        k = g.genExpr(s.lhs.kids[1])
        v = g.genExpr(s.rhs)
      if mt.kind == DenseMapType:
        g.put cBase(mt) & "_put(&" & base & ", " & k & ", " & v & ");"
      else:
        g.put "(void)" & cBase(mt) & "_put(&" & base & ", " & k & ", " &
          v & ");"
    elif g.hasEffects(s.lhs) or g.hasEffects(s.rhs):
      # Left-to-right, as written: target indexes first, then the value.
      let lhs = g.genPathOrdered(s.lhs)
      let rhs = g.genOrdered(s.rhs)
      g.put lhs & " = " & rhs & ";"
    else:
      g.put g.genExpr(s.lhs) & " = " & g.genExpr(s.rhs) & ";"
    g.flushTempDrops(stmtFloor)
  of IfStmt:
    var anyEff = false
    for br in s.elifs:
      if g.hasEffects(br.cond):
        anyEff = true
    if not anyEff:
      for i, br in s.elifs:
        g.put (if i == 0: "if " else: "} else if ") & g.genCond(br.cond) & " {"
        g.genBlock(br.body, br.scope)
      if s.elseBody.len > 0:
        g.put "} else {"
        g.genBlock(s.elseBody, s.elseScope)
      g.put "}"
    else:
      # Effectful conditions run in order, each only when reached:
      # nested else blocks give every condition its own sequence point.
      var closes = 0
      for i, br in s.elifs:
        let condFloor = g.markDropFloor()
        let cnd =
          if g.hasEffects(br.cond): g.genOrdered(br.cond)
          else: g.genExpr(br.cond)
        g.flushTempDrops(condFloor)
        g.put "if (" & cnd & ") {"
        g.genBlock(br.body, br.scope)
        if i < s.elifs.len - 1 or s.elseBody.len > 0:
          g.put "} else {"
          inc g.ind
          inc closes
        else:
          g.put "}"
      if s.elseBody.len > 0:
        g.genBody(s.elseBody, s.elseScope)
      for _ in 0 ..< closes:
        dec g.ind
        g.put "}"
  of WhileStmt:
    proc emitCappedWhile(g: var Gen, s: Stmt) =
      ## A run-time cap, or an else that needs to know why the loop ended.
      let
        ctr = "ni_trips" & $g.tmpN
        cap = "ni_cap" & $g.tmpN
      inc g.tmpN
      g.put "{"
      inc g.ind
      let capFloor = g.markDropFloor()
      let bound = if s.hi == nil: $s.maxTrips & "LL"
        elif g.hasEffects(s.hi): g.genOrdered(s.hi)
        else: g.genExpr(s.hi)
      g.put "const int64_t " & cap & " = " & bound & ";"
      g.flushTempDrops(capFloor)
      g.put "int64_t " & ctr & " = 0;"
      g.put "for (;; ++" & ctr & ") {"
      inc g.ind
      if s.elseBody.len == 0:
        g.put "if (" & ctr & " >= " & cap & ") break;"
      let condFloor = g.markDropFloor()
      let cnd = if g.hasEffects(s.cond): g.genOrdered(s.cond)
        else: g.genExpr(s.cond)
      g.flushTempDrops(condFloor)
      g.put "if (!(" & cnd & ")) break;"
      if s.elseBody.len > 0:
        # The condition is still true at the cap: leave a mark for the else.
        g.put "if (" & ctr & " >= " & cap & ") { " & ctr & " = -1; break; }"
      g.genBody(s.body, s.bodyScope)
      dec g.ind
      g.put "}"
      if s.elseBody.len > 0:
        g.put "if (" & ctr & " < 0) {"
        g.genBlock(s.elseBody, s.elseScope)
        g.put "}"
      dec g.ind
      g.put "}"
    proc emitScalarWhile(g: var Gen, s: Stmt) =
      if s.hi != nil or s.elseBody.len > 0:
        g.emitCappedWhile(s)
      elif g.hasEffects(s.cond):
        # The condition re-runs every iteration with defined order:
        # evaluate it inside the loop, then decide.
        g.put "{"
        inc g.ind
        if s.maxTrips > 0:
          let ctr = "ni_trips" & $g.tmpN
          inc g.tmpN
          g.put "for (int64_t " & ctr & " = 0; " & ctr & " < " &
            $s.maxTrips & "LL; ++" & ctr & ") {"
        else:
          g.put "for (;;) {"
        inc g.ind
        let condFloor = g.markDropFloor()
        let cnd = g.genOrdered(s.cond)
        g.flushTempDrops(condFloor)
        g.put "if (!(" & cnd & ")) break;"
        g.genBody(s.body, s.bodyScope)
        dec g.ind
        g.put "}"
        dec g.ind
        g.put "}"
      elif s.maxTrips > 0:
        # `while cond max N` is bounded by construction: the loop also
        # stops after N iterations (even across continue).
        let ctr = "ni_trips" & $g.tmpN
        inc g.tmpN
        g.put "for (int64_t " & ctr & " = 0; " & ctr & " < " &
          $s.maxTrips & "LL && " & g.genCond(s.cond) & "; ++" & ctr & ") {"
        g.genBlock(s.body, s.bodyScope)
        g.put "}"
      else:
        g.put "while " & g.genCond(s.cond) & " {"
        g.genBlock(s.body, s.bodyScope)
        g.put "}"
    let scan = analyzeWordScanWhileLoop(g.source, s)
    if not scan.valid:
      g.emitScalarWhile(s)
    else:
      let
        id = $g.tmpN
        idxExpr = g.genExpr(scan.idxIdent)
        rawLimVar = "ni_wrl" & id
        limVar = "ni_wlim" & id
        i0Var = "ni_wi0" & id
        baVar = "ni_wba" & id
        bbVar = "ni_wbb" & id
        laVar = "ni_wla" & id
        lbVar = "ni_wlb" & id
        contAExpr = g.genExpr(scan.containerA)
        contBExpr = g.genExpr(scan.containerB)
        baseAInit = if scan.baseA.isNil: "0LL" else: g.genExpr(scan.baseA)
        baseBInit = if scan.baseB.isNil: "0LL" else: g.genExpr(scan.baseB)
      inc g.tmpN
      g.put "{"
      inc g.ind
      g.put "const int64_t " & i0Var & " = " & idxExpr & ";"
      g.put "const int64_t " & rawLimVar & " = " & g.genExpr(scan.limitExpr) & ";"
      let enterCmp = if scan.limitInclusive: i0Var & " <= " & rawLimVar
        else: i0Var & " < " & rawLimVar
      g.put "if (" & enterCmp & ") {"
      inc g.ind
      g.put "const int64_t " & limVar & " = " &
        (if scan.limitInclusive: rawLimVar else: "(" & rawLimVar & " - 1LL)") & ";"
      g.put "const int64_t " & baVar & " = " & baseAInit & ";"
      g.put "const int64_t " & bbVar & " = " & baseBInit & ";"
      g.put "const int64_t " & laVar & " = (" & contAExpr & ").m_len;"
      g.put "const int64_t " & lbVar & " = (" & contBExpr & ").m_len;"
      var fastCond = i0Var & " >= 0LL && " & limVar & " <= " &
        integerLiteral(high(int64) - 8) & " && " &
        baVar & " >= 0LL && " & bbVar & " >= 0LL && " &
        laVar & " >= 4LL && " & lbVar & " >= 4LL && " &
        "(uint64_t)" & baVar & " + (uint64_t)" & limVar &
        " <= (uint64_t)(" & laVar & " - 4LL) && " &
        "(uint64_t)" & bbVar & " + (uint64_t)" & limVar &
        " <= (uint64_t)(" & lbVar & " - 4LL) && " &
        "(uint64_t)" & baVar & " + (uint64_t)" & limVar & " <= " &
        $scan.maxPosBound & "ULL && " &
        "(uint64_t)" & bbVar & " + (uint64_t)" & limVar & " <= " &
        $scan.maxPosBound & "ULL"
      if s.maxTrips > 0:
        fastCond &= " && (((uint64_t)(" & limVar & " - " & i0Var &
          ")) >> 2) < " & $s.maxTrips & "ULL"
      if scan.hasIdxCap:
        fastCond &= " && " & limVar & " <= " & integerLiteral(scan.maxAllowedIdx)
      g.put "if (" & fastCond & ") {"
      inc g.ind
      g.put idxExpr & " = ni_scan_le32_words((" & contAExpr & ").m_data + " &
        baVar & ", (" & contBExpr & ").m_data + " & bbVar & ", " &
        i0Var & ", " & limVar & ");"
      dec g.ind
      g.put "} else {"
      inc g.ind
      g.emitScalarWhile(s)
      dec g.ind
      g.put "}"
      dec g.ind
      g.put "}"
      dec g.ind
      g.put "}"
  of ForStmt:
    proc emitScalarFor(g: var Gen, s: Stmt, stmtFloor: int) =
      let tmp = "ni_end" & $g.tmpN
      inc g.tmpN
      g.put "{"
      inc g.ind
      let loS =
        if g.hasEffects(s.lo): g.genOrdered(s.lo) else: g.genExpr(s.lo)
      let hiS =
        if g.hasEffects(s.hi): g.genOrdered(s.hi) else: g.genExpr(s.hi)
      if s.descending:
        g.put "int64_t v_" & s.name & " = " & hiS & ";"
        g.put "const int64_t " & tmp & " = " & loS & ";"
        g.flushTempDrops(stmtFloor)
        g.put "for (; v_" & s.name & " >= " & tmp & "; --v_" & s.name & ") {"
      else:
        g.put "int64_t v_" & s.name & " = " & loS & ";"
        g.put "const int64_t " & tmp & " = " & hiS & ";"
        g.flushTempDrops(stmtFloor)
        g.put "for (; v_" & s.name & (if s.inclusive: " <= " else: " < ") & tmp &
          "; ++v_" & s.name & ") {"
      g.genBlock(s.body, s.bodyScope)
      g.put "}"
      dec g.ind
      g.put "}"
    let bulk = analyzeBulkForLoop(g.source, s)
    if bulk.kind == NoBulkLoop:
      g.emitScalarFor(s, stmtFloor)
    else:
      let id = $g.tmpN
      inc g.tmpN
      let loVar = "ni_blo" & id
      let hiVar = "ni_bhi" & id
      g.put "{"
      inc g.ind
      g.put "const int64_t " & loVar & " = " & g.genExpr(s.lo) & ";"
      g.put "const int64_t " & hiVar & " = " & g.genExpr(s.hi) & ";"
      g.flushTempDrops(stmtFloor)
      g.put "if (" & hiVar & " > " & loVar & ") {"
      inc g.ind
      let dstExpr = g.genExpr(bulk.dst)
      case bulk.kind
      of BulkZeroFill:
        let unVar = "ni_bun" & id
        g.put "const uint64_t " & unVar & " = (uint64_t)" & hiVar &
          " - (uint64_t)" & loVar & ";"
        let dstData =
          if bulk.dst.typ.kind == ArrayType: "(uint8_t *)(" & dstExpr & ")"
          else: "(uint8_t *)((" & dstExpr & ").m_data)"
        g.put "memset(" & dstData & " + (size_t)" & loVar & " * " &
          $bulk.elemBytes & "ULL, 0, (size_t)" & unVar & " * " &
          $bulk.elemBytes & "ULL);"
      of BulkCrossCopy:
        let
          srcExpr = g.genExpr(bulk.src)
          unVar = "ni_bun" & id
          dsVar = "ni_bds" & id
          ssVar = "ni_bss" & id
          dlVar = "ni_bdl" & id
          slVar = "ni_bsl" & id
          dsInit = case bulk.dstIndex.mode
            of LoopVarIndex: loVar
            of OffsetLoopVarIndex:
              "((int64_t)(" & g.genExpr(bulk.dstIndex.baseExpr) & ") + " & loVar & ")"
            of SteppedCursorIndex: g.genExpr(bulk.dstIndex.cursorIdent)
          ssInit = case bulk.srcIndex.mode
            of LoopVarIndex: loVar
            of OffsetLoopVarIndex:
              "((int64_t)(" & g.genExpr(bulk.srcIndex.baseExpr) & ") + " & loVar & ")"
            of SteppedCursorIndex: g.genExpr(bulk.srcIndex.cursorIdent)
        g.put "const uint64_t " & unVar & " = (uint64_t)" & hiVar &
          " - (uint64_t)" & loVar & ";"
        g.put "const int64_t " & dsVar & " = " & dsInit & ";"
        g.put "const int64_t " & ssVar & " = " & ssInit & ";"
        g.put "const int64_t " & dlVar & " = (" & dstExpr & ").m_len;"
        g.put "const int64_t " & slVar & " = (" & srcExpr & ").m_len;"
        g.put "if (" & dsVar & " >= 0LL && " & dsVar & " <= " & dlVar &
          " && " & unVar & " <= (uint64_t)(" & dlVar & " - " & dsVar &
          ") && " & ssVar & " >= 0LL && " & ssVar & " <= " & slVar &
          " && " & unVar & " <= (uint64_t)(" & slVar & " - " & ssVar & ")) {"
        inc g.ind
        g.put "memcpy((" & dstExpr & ").m_data + " & dsVar & ", (" & srcExpr &
          ").m_data + " & ssVar & ", (size_t)" & unVar & ");"
        if bulk.dstIndex.mode == SteppedCursorIndex:
          let cur = g.genExpr(bulk.dstIndex.cursorIdent)
          g.put cur & " = " & dsVar & " + (int64_t)" & unVar & ";"
        if bulk.srcIndex.mode == SteppedCursorIndex:
          let cur = g.genExpr(bulk.srcIndex.cursorIdent)
          g.put cur & " = " & ssVar & " + (int64_t)" & unVar & ";"
        dec g.ind
        if bulk.hasExitGuards:
          g.put "} else {"
          inc g.ind
          g.emitScalarFor(s, stmtFloor)
          dec g.ind
        g.put "}"
      of BulkSelfForwardCopy:
        let
          dlVar = "ni_bdl" & id
          distVar = "ni_bdist" & id
        g.put "const int64_t " & dlVar & " = (" & dstExpr & ").m_len;"
        g.put "const int64_t " & distVar & " = " & g.genExpr(bulk.distance) & ";"
        g.put "if (" & loVar & " >= 0LL && " & hiVar & " <= " & dlVar &
          " && " & distVar & " > 0LL && " & distVar & " <= " & loVar & ") {"
        inc g.ind
        g.put "ni_expand_match((" & dstExpr & ").m_data, " & loVar & ", " &
          hiVar & " - " & loVar & ", " & distVar & ");"
        dec g.ind
        if bulk.hasExitGuards:
          g.put "} else {"
          inc g.ind
          g.emitScalarFor(s, stmtFloor)
          dec g.ind
        g.put "}"
      of NoBulkLoop:
        discard
      dec g.ind
      g.put "}"
      dec g.ind
      g.put "}"
  of LoopStmt:
    g.put "for (;;) {"
    g.genBlock(s.body, s.bodyScope)
    g.put "}"
  of WithStmt:
    if s.typ.kind == LockType:
      g.put "pthread_mutex_lock(&g_" & s.name & ");"
      g.put "{"
      g.genBlock(s.body, s.bodyScope)
      g.put "}"
      g.put "pthread_mutex_unlock(&g_" & s.name & ");"
    else:
      let hooks = s.resourceHooks
      g.put g.genExpr(Expr(kind: CallExpr, sval: hooks[0], kids: @[s.lhs])) & ";"
      g.put "{"
      g.genBlock(s.body, s.bodyScope)
      g.put "}"
      g.put g.genExpr(Expr(kind: CallExpr, sval: hooks[1], kids: @[s.lhs])) & ";"
  of ReturnStmt:
    if s.value.isNil:
      g.cleanup(s.drops)
      if g.curFrame > 0:
        g.put "ni_sp = ni_base;"
      g.put (if g.curThread: "return NULL;" else: "return;")
    elif bigRet(g.curRet):
      if destinationCall(s.value):
        # A same-type call: forward our destination straight through.
        g.genCallInto(s.value, "ni_ret")
      elif g.curRet.kind == ArrayType:
        let v =
          if g.hasEffects(s.value): g.genPathOrdered(s.value)
          else: g.genExpr(s.value)
        g.put "memcpy(ni_ret, " & v & ", " & $typeSize(g.curRet) & "LL);"
      else:
        let v =
          if g.hasEffects(s.value): g.genOrdered(s.value)
          else: g.genExpr(s.value)
        g.put "*ni_ret = " & v & ";"
      g.flushTempDrops(stmtFloor)
      g.cleanup(s.drops)
      if g.curFrame > 0:
        g.put "ni_sp = ni_base;"
      g.put "return;"
    else:
      let v =
        if g.hasEffects(s.value): g.genOrdered(s.value)
        else: g.genExpr(s.value)
      let captured = "ni_return" & $g.tmpN
      inc g.tmpN
      g.put cDecl(captured, g.curRet) & " = " & v & ";"
      g.flushTempDrops(stmtFloor)
      g.cleanup(s.drops)
      if g.curFrame > 0:
        g.put "ni_sp = ni_base;"
      g.put "return " & captured & ";"
  of BreakStmt:
    g.cleanup(s.drops)
    g.put "break;"
  of ContinueStmt:
    g.cleanup(s.drops)
    g.put "continue;"
  of EchoStmt:
    raise newException(ValueError, "echo must be expanded before C generation")
  of BlockStmt:
    g.put "{"
    g.genBlock(s.body, s.bodyScope)
    g.put "}"
  of ForEachStmt:
    let it = "ni_it" & $g.tmpN
    let ix = "ni_ix" & $g.tmpN
    let nn = "ni_n" & $g.tmpN
    inc g.tmpN
    g.put "{"
    inc g.ind
    let basePath =
      if g.hasEffects(s.value): g.genPathOrdered(s.value)
      else: g.genExpr(s.value)
    if s.value.typ.kind == ArrayType:
      g.put "for (int64_t " & ix & " = 0; " & ix & " < " & $s.value.typ.len &
        "LL; ++" & ix & ") {"
      inc g.ind
      if g.source.mode(s.binding) == ReadBorrowMode:
        if s.typ.kind == ArrayType:
          g.put "const " & cDecl("(*v_" & s.name & ")", s.typ) & " = &" &
            basePath & "[" & ix & "];"
        else:
          g.put "const " & cBase(s.typ) & " *v_" & s.name & " = &" &
            basePath & "[" & ix & "];"
      else:
        g.put cBase(s.typ) & " v_" & s.name & " = " & basePath & "[" & ix & "];"
    else:
      g.put "const " & cBase(s.value.typ) & " *" & it & " = &" & basePath & ";"
      if s.value.typ.kind in {SetType, DenseMapType}:
        let lo = $s.value.typ.elem.rlo & "LL"
        let hi = $s.value.typ.elem.rhi & "LL"
        g.put "for (int64_t " & ix & " = " & lo & "; " & ix & " <= " & hi &
          "; ++" & ix & ") {"
        inc g.ind
        g.put "if (!" & cBase(s.value.typ) & "_contains(" & it & ", " & ix &
          ")) continue;"
        g.put cBase(s.typ) & " v_" & s.name & " = " & ix & ";"
        if s.name2.len > 0:
          g.put cBase(s.typ2) & " v_" & s.name2 & " = " & it & "->m_vals[" &
            ix & " - " & lo & "];"
      elif s.value.typ.kind == SparseMapType:
        g.put "const int64_t " & nn & " = " & it & "->m_len;"
        g.put "for (int64_t " & ix & " = 0; " & ix & " < " & nn & "; ++" & ix &
          ") {"
        inc g.ind
        g.put cBase(s.typ) & " v_" & s.name & " = " & it & "->m_keys[" & ix & "];"
        if s.name2.len > 0:
          g.put cBase(s.typ2) & " v_" & s.name2 & " = " & it & "->m_vals[" &
            ix & "];"
      elif s.value.typ.kind == QueueType:
        g.put "const int64_t " & nn & " = " & it & "->m_len;"
        g.put "for (int64_t " & ix & " = 0; " & ix & " < " & nn & "; ++" & ix &
          ") {"
        inc g.ind
        g.put cBase(s.typ) & " v_" & s.name & " = " & it & "->m_data[(" & it &
          "->m_head + " & ix & ") % " & $s.value.typ.len & "LL];"
      else:
        g.put "const int64_t " & nn & " = " & it & "->m_len;"
        g.put "for (int64_t " & ix & " = 0; " & ix & " < " & nn & "; ++" & ix &
          ") {"
        inc g.ind
        if g.source.mode(s.binding) == ReadBorrowMode:
          g.put "const " & cBase(s.typ) & " *v_" & s.name & " = &" &
            it & "->m_data[" & ix & "];"
        else:
          g.put cBase(s.typ) & " v_" & s.name & " = " & it & "->m_data[" & ix & "];"
    g.genBody(s.body, s.bodyScope)
    dec g.ind
    g.put "}"
    dec g.ind
    g.put "}"
  of DiscardStmt:
    if g.hasEffects(s.value):
      let v = g.genOrdered(s.value)
      if v.len > 0:
        g.put "(void)(" & v & ");"
    else:
      g.put "(void)(" & g.genExpr(s.value) & ");"
    g.flushTempDrops(stmtFloor)
  of CallStmt:
    if g.hasEffects(s.value):
      let v = g.genOrdered(s.value)
      if v.len > 0:
        g.put v & ";"
    else:
      g.put g.genExpr(s.value) & ";"
    g.flushTempDrops(stmtFloor)

const cPrelude = """
#include <stdio.h>
#include <stdint.h>
#include <stdbool.h>
#include <math.h>
#include <string.h>
static bool ni_streq(const char *a, int64_t alen, const char *b, int64_t blen) {
  return alen == blen && (alen == 0 || memcmp(a, b, (size_t)alen) == 0);
}
static int ni_strcmp(const char *a, int64_t alen, const char *b, int64_t blen) {
  int64_t n = alen < blen ? alen : blen;
  if (n > 0) {
    int r = memcmp(a, b, (size_t)n);
    if (r != 0) return r;
  }
  return alen < blen ? -1 : (alen > blen ? 1 : 0);
}
static int64_t ni_popcount64(uint64_t x) {
  x = x - ((x >> 1) & 0x5555555555555555ULL);
  x = (x & 0x3333333333333333ULL) + ((x >> 2) & 0x3333333333333333ULL);
  x = (x + (x >> 4)) & 0x0F0F0F0F0F0F0F0FULL;
  return (int64_t)((x * 0x0101010101010101ULL) >> 56);
}
static inline int ni_ctz64(uint64_t x) {
#if defined(__GNUC__) || defined(__clang__)
  return __builtin_ctzll(x);
#else
  int n = 0;
  if ((x & 0xFFFFFFFFULL) == 0) { n += 32; x >>= 32; }
  if ((x & 0xFFFFULL) == 0) { n += 16; x >>= 16; }
  if ((x & 0xFFULL) == 0) { n += 8; x >>= 8; }
  if ((x & 0xFULL) == 0) { n += 4; x >>= 4; }
  if ((x & 0x3ULL) == 0) { n += 2; x >>= 2; }
  if ((x & 0x1ULL) == 0) { n += 1; }
  return n;
#endif
}
static inline void ni_expand_match(uint8_t *data, int64_t dst, int64_t n, int64_t dist) {
  uint8_t * restrict out = data + dst;
  const uint8_t *src = out - dist;
  if (dist >= n) {
    memcpy(out, src, (size_t)n);
  } else if (dist == 1) {
    memset(out, *src, (size_t)n);
  } else {
    memcpy(out, src, (size_t)dist);
    int64_t copied = dist;
    while (copied < n) {
      int64_t chunk = (n - copied) < copied ? (n - copied) : copied;
      memcpy(out + copied, out, (size_t)chunk);
      copied += chunk;
    }
  }
}
static inline uint32_t ni_load_le32(const uint8_t *p) {
  uint32_t w;
  memcpy(&w, p, 4);
#if defined(__BYTE_ORDER__) && defined(__ORDER_BIG_ENDIAN__) && (__BYTE_ORDER__ == __ORDER_BIG_ENDIAN__)
  w = ((w & 0x000000FFU) << 24) | ((w & 0x0000FF00U) << 8) |
      ((w & 0x00FF0000U) >> 8) | ((w & 0xFF000000U) >> 24);
#endif
  return w;
}
static inline uint64_t ni_load_le64(const uint8_t *p) {
  uint64_t w;
  memcpy(&w, p, 8);
#if defined(__BYTE_ORDER__) && defined(__ORDER_BIG_ENDIAN__) && (__BYTE_ORDER__ == __ORDER_BIG_ENDIAN__)
  w = ((w & 0x00000000000000FFULL) << 56) | ((w & 0x000000000000FF00ULL) << 40) |
      ((w & 0x0000000000FF0000ULL) << 24) | ((w & 0x00000000FF000000ULL) << 8) |
      ((w & 0x000000FF00000000ULL) >> 8) | ((w & 0x0000FF0000000000ULL) >> 24) |
      ((w & 0x00FF000000000000ULL) >> 40) | ((w & 0xFF00000000000000ULL) >> 56);
#endif
  return w;
}
static inline int64_t ni_scan_le32_words(const uint8_t *pa, const uint8_t *pb, int64_t idx, int64_t lim) {
  const int64_t lim32 = lim - 28LL;
  while (idx <= lim32) {
    uint64_t d0 = ni_load_le64(pa + idx) ^ ni_load_le64(pb + idx);
    if (d0 != 0ULL) {
      if ((uint32_t)d0 == 0U) idx += 4LL;
      return idx;
    }
    uint64_t d1 = ni_load_le64(pa + idx + 8LL) ^ ni_load_le64(pb + idx + 8LL);
    if (d1 != 0ULL) {
      idx += ((uint32_t)d1 == 0U) ? 12LL : 8LL;
      return idx;
    }
    uint64_t d2 = ni_load_le64(pa + idx + 16LL) ^ ni_load_le64(pb + idx + 16LL);
    if (d2 != 0ULL) {
      idx += ((uint32_t)d2 == 0U) ? 20LL : 16LL;
      return idx;
    }
    uint64_t d3 = ni_load_le64(pa + idx + 24LL) ^ ni_load_le64(pb + idx + 24LL);
    if (d3 != 0ULL) {
      idx += ((uint32_t)d3 == 0U) ? 28LL : 24LL;
      return idx;
    }
    idx += 32LL;
  }
  const int64_t lim8 = lim - 4LL;
  while (idx <= lim8) {
    uint64_t d = ni_load_le64(pa + idx) ^ ni_load_le64(pb + idx);
    if (d != 0ULL) {
      if ((uint32_t)d == 0U) idx += 4LL;
      return idx;
    }
    idx += 8LL;
  }
  if (idx <= lim) {
    if (ni_load_le32(pa + idx) == ni_load_le32(pb + idx)) idx += 4LL;
  }
  return idx;
}
#include <pthread.h>
#include <stdlib.h>
#ifdef _WIN32
#include <io.h>
#include <fcntl.h>
#define flockfile _lock_file
#define funlockfile _unlock_file
#else
#include <signal.h>
extern void flockfile(FILE *);
extern void funlockfile(FILE *);
#endif

// A fatal runtime error exits without releasing potentially live workers.
static void ni_runtime_failure(const char *message) {
  fputs(message, stderr);
  fflush(stderr);
  _Exit(1);
}
// Buffered output is checked once more after every program thread finishes.
static void ni_output_failure(void) {
  ni_runtime_failure("nifty: stdout write failed\n");
}

// No program thread enters user code before every thread has been created.
// A failed creation aborts every waiting worker before joining them.
static pthread_mutex_t ni_start_mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t ni_start_condition = PTHREAD_COND_INITIALIZER;
static int ni_start_decision = 0;
typedef struct {
  void *(*entry)(void *);
  void *argument;
} ni_start_argument;
static void *ni_start_worker(void *address) {
  ni_start_argument *worker = (ni_start_argument *)address;
  if (pthread_mutex_lock(&ni_start_mutex) != 0)
    ni_runtime_failure("nifty: thread startup synchronization failed\n");
  while (ni_start_decision == 0)
    if (pthread_cond_wait(&ni_start_condition, &ni_start_mutex) != 0)
      ni_runtime_failure("nifty: thread startup synchronization failed\n");
  int run = ni_start_decision > 0;
  if (pthread_mutex_unlock(&ni_start_mutex) != 0)
    ni_runtime_failure("nifty: thread startup synchronization failed\n");
  return run ? worker->entry(worker->argument) : NULL;
}
static void ni_start_release(int decision) {
  if (pthread_mutex_lock(&ni_start_mutex) != 0)
    ni_runtime_failure("nifty: thread startup synchronization failed\n");
  ni_start_decision = decision;
  if (pthread_cond_broadcast(&ni_start_condition) != 0)
    ni_runtime_failure("nifty: thread startup synchronization failed\n");
  if (pthread_mutex_unlock(&ni_start_mutex) != 0)
    ni_runtime_failure("nifty: thread startup synchronization failed\n");
}
// Compile-time fault injection is available only in explicit test builds.
#ifdef NIFTY_TEST_THREAD_FAIL_AT
#define NI_START_FAIL(index) ((index) == NIFTY_TEST_THREAD_FAIL_AT)
#else
#define NI_START_FAIL(index) 0
#endif

// The one float -> int conversion: saturating, NaN-safe (NaN -> 0).
// A bare C cast of an out-of-range or NaN value is undefined behavior,
// so nifty never emits one.
static inline int64_t ni_ftoi(double f) {
  if (f != f) return 0;
  if (f >= 9223372036854775807.0) return INT64_MAX;
  if (f <= -9223372036854775808.0) return INT64_MIN;
  return (int64_t)f;
}

// Exact float operations. NaN signs differ between processors, so every NaN
// result becomes the positive quiet one.
static inline int64_t ni_bits(double f) {
  if (f != f) return 0x7FF8000000000000LL;
  int64_t bits;
  memcpy(&bits, &f, 8);
  return bits;
}
static inline double ni_fromBits(int64_t bits) {
  double f;
  memcpy(&f, &bits, 8);
  return f;
}
static inline float ni_f32(float f) {
  return f == f ? f : __builtin_nanf("");
}
static inline double ni_f64(double f) {
  return f == f ? f : __builtin_nan("");
}
// The platform's round may add 0.5 first, which is wrong just below 0.5.
static inline double ni_nearest(double f) {
  double size = fabs(f), low = floor(size);
  return copysign(size - low >= 0.5 ? low + 1.0 : low, f);
}
#define NI_MATH(name, type, call) \
  static inline type name(type f) { \
    f = call(f); \
    return f == f ? f : (type)ni_fromBits(0x7FF8000000000000LL); \
  }
NI_MATH(ni_sqrt, double, sqrt)
NI_MATH(ni_sqrtf, float, sqrtf)
NI_MATH(ni_floor, double, floor)
NI_MATH(ni_floorf, float, floorf)
NI_MATH(ni_round, double, ni_nearest)
NI_MATH(ni_roundf, float, ni_nearest)
// Range builtins. A NaN argument loses to the other one; ties keep the first.
// abs subtracts from zero so that -0.0 becomes 0.0.
#define NI_RANGES(T, S) \
static inline T ni_min_##S(T a, T b) { return b < a || a != a ? b : a; } \
static inline T ni_max_##S(T a, T b) { return b > a || a != a ? b : a; } \
static inline T ni_clamp_##S(T x, T lo, T hi) { \
  return ni_min_##S(ni_max_##S(x, lo), hi); } \
static inline T ni_abs_##S(T x) { return x <= 0 ? 0 - x : x; } \
static inline bool ni_in_##S(T x, T lo, T hi) { return x >= lo && x <= hi; } \
static inline bool ni_within_##S(T x, T lo, T hi) { return x >= lo && x < hi; }
NI_RANGES(int64_t, i)
NI_RANGES(float, f)
NI_RANGES(double, d)
static inline int64_t ni_wrap_i(int64_t x, int64_t size) {
  int64_t r = x % size;
  return r < 0 ? r + size : r;
}
"""

const cMemoryPrelude = """
#include <stdlib.h>
#ifndef NIFTY_REALLOC
#define NIFTY_REALLOC realloc
#endif
#ifndef NIFTY_FREE
#define NIFTY_FREE free
#endif
static void *ni_realloc(void *p, size_t n) {
  return NIFTY_REALLOC(p, n);
}
static void ni_free(void *p) {
  NIFTY_FREE(p);
}
"""

proc emitTypeDefs(g: var Gen, t: Typ) =
  ## Emit typedefs (and the inline ops for seq/string) exactly once each,
  ## dependencies first. Declare-before-use makes this a simple post-order.
  if t.isNil:
    return
  if hasOwned(t) and (not t.dynamic or t.opt) and t.kind != CStringType:
    if not g.pendingOwners.anyIt(mangle(it) == mangle(t)):
      g.pendingOwners.add t
  if needsDefaultInit(t) and not g.defaultTypes.anyIt(initMangle(it) == initMangle(t)):
    g.defaultTypes.add t
  if t.opt:
    let base = deOpt(t)
    g.emitTypeDefs(base)
    let key = mangle(t)
    if key in g.emitted:
      return
    g.emitted.incl key
    let n = "NS_" & key
    let b = cBase(base)
    if "forward:" & key notin g.emitted:
      g.put "typedef struct " & n & " " & n & ";"
      g.emitted.incl "forward:" & key
    g.put ""
    g.put "struct " & n & " {"
    g.put "  " & b & " m_val;"
    g.put "  bool m_ok;"
    g.put "};"
    g.put "static " & b & " " & n & "_or(" & n & " r, " & b &
      " fb) { return r.m_ok ? r.m_val : fb; }"
    if base.kind == CStringType:
      g.put "static void ni_drop_pcs(NS_pcs *s) {"
      g.put "  if (s->m_ok) ni_drop_cs(&s->m_val);"
      g.put "  memset(s, 0, sizeof(*s)); }"
      g.put "static bool ni_copy_pcs(NS_pcs *s, const NS_pcs *d) {"
      g.put "  if (s == d) return true;"
      g.put "  NS_pcs tmp = {0};"
      g.put "  if (d->m_ok && !ni_copy_cs(&tmp.m_val, &d->m_val)) return false;"
      g.put "  tmp.m_ok = d->m_ok; ni_drop_pcs(s); *s = tmp; return true; }"
      g.put "static NS_pcs ni_make_cstring(const uint8_t *p, int64_t n) {"
      g.put "  NS_pcs out = {0};"
      g.put "  if (n < 0 || n == INT64_MAX || (uint64_t)n >= SIZE_MAX) return out;"
      g.put "  if (n && memchr(p, 0, (size_t)n)) return out;"
      g.put "  uint8_t *data = ni_realloc(NULL, (size_t)n + 1);"
      g.put "  if (!data) return out;"
      g.put "  if (n) memcpy(data, p, (size_t)n);"
      g.put "  data[n] = 0; out.m_val.m_data = data;"
      g.put "  out.m_val.m_len = out.m_val.m_cap = n + 1; out.m_ok = true; return out;"
      g.put "}"
    return
  if t.kind == CStringType:
    let key = mangle(t)
    if key in g.emitted:
      return
    g.emitted.incl key
    if "forward:" & key notin g.emitted:
      g.put "typedef struct NS_cs NS_cs;"
      g.emitted.incl "forward:" & key
    g.put "struct NS_cs { int64_t m_len, m_cap; uint8_t *m_data; };"
    g.put "static void ni_drop_cs(NS_cs *s) { ni_free(s->m_data); memset(s, 0, sizeof(*s)); }"
    g.put "static bool ni_copy_cs(NS_cs *s, const NS_cs *d) {"
    g.put "  if (s == d) return true;"
    g.put "  uint8_t *p = ni_realloc(NULL, (size_t)d->m_len);"
    g.put "  if (!p) return false;"
    g.put "  memcpy(p, d->m_data, (size_t)d->m_len);"
    g.put "  ni_drop_cs(s); s->m_data = p; s->m_len = s->m_cap = d->m_len; return true;"
    g.put "}"
    return
  if t.dynamic:
    if t.kind == SeqType:
      let key = mangle(t)
      if key in g.emitted:
        return
      g.emitted.incl key
      g.emitTypeDefs(optOf(intType()))
      if "forward:" & mangle(t) notin g.emitted:
        g.put "typedef struct " & cBase(t) & " " & cBase(t) & ";"
        g.emitted.incl "forward:" & mangle(t)
      g.put "struct " & cBase(t) & " { int64_t m_len, m_cap; " &
        cBase(t.elem) & " *m_data; };"
      g.pendingDynamics.add t
      g.pendingElements.add t.elem
      return
    else:
      if mangle(t) in g.emitted:
        return
      g.emitted.incl mangle(t)
      g.emitTypeDefs(optOf(intType()))
      if "forward:" & mangle(t) notin g.emitted:
        g.put "typedef struct " & cBase(t) & " " & cBase(t) & ";"
        g.emitted.incl "forward:" & mangle(t)
      g.put "struct " & cBase(t) & " { int64_t m_len, m_cap; uint8_t *m_data; };"
    g.pendingDynamics.add t
    return
  case t.kind
  of ArrayType:
    g.emitTypeDefs(t.elem)
    if not t.elem.opt and t.elem.kind in {IntType, BoolType, FloatType, StringType}:
      let key = mangle(t)
      if key notin g.emitted:
        g.emitted.incl key
        g.emitTypeDefs(optOf(intType()))
        let n = "NS_" & key
        let e = cBase(t.elem)
        let optI = "NS_" & mangle(optOf(intType()))
        let eqExpr =
          if t.elem.kind == StringType:
            "ni_streq((const char *)(a[i]).m_data, (a[i]).m_len, (const char *)(v).m_data, (v).m_len)"
          else:
            "a[i] == v"
        let eqPair =
          if t.elem.kind == StringType:
            "ni_streq((const char *)(a[i]).m_data, (a[i]).m_len, (const char *)(b[i]).m_data, (b[i]).m_len)"
          else:
            "(a[i] == b[i])"
        g.put "static bool " & n & "_contains(const " & e & " *a, " & e & " v) {"
        g.put "  for (int64_t i = 0; i < " & $t.len & "LL; ++i) if (" & eqExpr & ") return true; return false; }"
        g.put "static " & optI & " " & n & "_find(const " & e & " *a, " & e & " v) {"
        g.put "  " & optI & " o = {0}; for (int64_t i = 0; i < " & $t.len & "LL; ++i) if (" & eqExpr & ") { o.m_val = i; o.m_ok = true; return o; } return o; }"
        g.put "static bool " & n & "_eq(const " & e & " *a, const " & e & " *b) {"
        g.put "  for (int64_t i = 0; i < " & $t.len & "LL; ++i) if (!" & eqPair & ") return false; return true; }"
  of ObjectType:
    let key = mangle(t)
    if key in g.emitted:
      return
    g.emitted.incl key
    for f in t.fields:
      g.emitTypeDefs(f.typ)
    g.put ""
    g.put "struct " & cBase(t) & " {"
    if t.fields.len == 0:
      g.put "  uint8_t m_empty;"
    for f in t.fields:
      g.put "  " & cDecl("m_" & f.name, f.typ) & ";"
    g.put "};"
  of UnionType:
    let key = mangle(t)
    if key in g.emitted:
      return
    g.emitted.incl key
    for member in t.members:
      g.emitTypeDefs(member)
    g.put "struct " & cBase(t) & " {"
    g.put "  uint64_t m_tag;"
    g.put "  union {"
    for member in t.members:
      g.put "    " & cDecl("m_" & member.name, member) & ";"
    g.put "  } m_payload;"
    g.put "};"
  of SeqType:
    g.emitTypeDefs(t.elem)
    let key = mangle(t)
    if key in g.emitted:
      return
    g.emitted.incl key
    let n = "NS_" & key
    let e = cBase(t.elem)
    if "forward:" & key notin g.emitted:
      g.put "typedef struct " & n & " " & n & ";"
      g.emitted.incl "forward:" & key
    g.put ""
    g.put "struct " & n & " {"
    g.put "  int64_t m_len;"
    g.put "  " & e & " m_data[" & $t.len & "];"
    g.put "};"
    g.put "static void " & n & "_add(" & n & " *s, " & e &
      " v) { s->m_data[s->m_len] = v; s->m_len += 1; }"
    g.put "static bool " & n & "_push(" & n & " *s, " & e &
      " v) { if (s->m_len >= " & $t.len &
      "LL) return false; s->m_data[s->m_len] = v; s->m_len += 1; return true; }"
    g.put "static " & e & " " & n & "_pop(" & n &
      " *s) { s->m_len -= 1; return s->m_data[s->m_len]; }"
    g.put "static void " & n & "_delete(" & n &
      " *s, int64_t idx) { int64_t tail = s->m_len - idx - 1; " &
      "if (tail > 0) memmove(&s->m_data[idx], &s->m_data[idx + 1], (size_t)tail * sizeof(" &
      e & ")); s->m_len -= 1; }"
    g.put "static void " & n & "_insert(" & n &
      " *s, int64_t idx, " & e & " v) { int64_t tail = s->m_len - idx; " &
      "if (tail > 0) memmove(&s->m_data[idx + 1], &s->m_data[idx], (size_t)tail * sizeof(" &
      e & ")); s->m_data[idx] = v; s->m_len += 1; }"
    g.put "static void " & n & "_clear(" & n & " *s) { s->m_len = 0; }"
    if not t.elem.opt and t.elem.kind in {IntType, BoolType, FloatType, StringType}:
      g.emitTypeDefs(optOf(intType()))
      let optI = "NS_" & mangle(optOf(intType()))
      let eqExpr =
        if t.elem.kind == StringType:
          "ni_streq((const char *)(s->m_data[i]).m_data, (s->m_data[i]).m_len, (const char *)(v).m_data, (v).m_len)"
        else:
          "s->m_data[i] == v"
      let eqPair =
        if t.elem.kind == StringType:
          "ni_streq((const char *)(a->m_data[i]).m_data, (a->m_data[i]).m_len, (const char *)(b->m_data[i]).m_data, (b->m_data[i]).m_len)"
        else:
          "(a->m_data[i] == b->m_data[i])"
      g.put "static bool " & n & "_contains(const " & n & " *s, " & e & " v) {"
      g.put "  for (int64_t i = 0; i < s->m_len; ++i) if (" & eqExpr & ") return true; return false; }"
      g.put "static " & optI & " " & n & "_find(const " & n & " *s, " & e & " v) {"
      g.put "  " & optI & " o = {0}; for (int64_t i = 0; i < s->m_len; ++i) if (" & eqExpr & ") { o.m_val = i; o.m_ok = true; return o; } return o; }"
      g.put "static bool " & n & "_eq(const " & n & " *a, const " & n & " *b) {"
      g.put "  if (a->m_len != b->m_len) return false; for (int64_t i = 0; i < a->m_len; ++i) if (!" & eqPair & ") return false; return true; }"
  of StringType:
    let key = mangle(t)
    if key in g.emitted:
      return
    g.emitted.incl key
    let n = "NS_" & key
    g.emitTypeDefs(optOf(intType())) # find/toInt return int?
    if "forward:" & key notin g.emitted:
      g.put "typedef struct " & n & " " & n & ";"
      g.emitted.incl "forward:" & key
    g.put ""
    g.put "struct " & n & " {"
    g.put "  int64_t m_len;"
    g.put "  uint8_t m_data[" & $t.len & "];"
    g.put "};"
    g.put "static void " & n & "_adds(" & n &
      " *s, const uint8_t *d, int64_t k) { " &
      "if (k > 0) memcpy(&s->m_data[s->m_len], d, (size_t)k); " &
      "s->m_len += k; }"
    g.put "static void " & n & "_clear(" & n & " *s) { s->m_len = 0; }"
    g.put "static void " & n & "_setLen(" & n &
      " *s, int64_t k) { s->m_len = k; }"
    g.put "static void " & n & "_addByte(" & n &
      " *s, int64_t b) { s->m_data[s->m_len] = (uint8_t)b; s->m_len += 1; }"
    g.put "static int64_t " & n & "_popByte(" & n &
      " *s) { s->m_len -= 1; return (int64_t)s->m_data[s->m_len]; }"
    g.put "static void " & n & "_delete(" & n &
      " *s, int64_t idx) { int64_t tail = s->m_len - idx - 1; " &
      "if (tail > 0) memmove(&s->m_data[idx], &s->m_data[idx + 1], (size_t)tail); s->m_len -= 1; }"
    g.put "static void " & n & "_insert(" & n &
      " *s, int64_t idx, int64_t b) { int64_t tail = s->m_len - idx; " &
      "if (tail > 0) memmove(&s->m_data[idx + 1], &s->m_data[idx], (size_t)tail); " &
      "s->m_data[idx] = (uint8_t)b; s->m_len += 1; }"
    g.put "static void " & n & "_addNum(" & n & " *s, int64_t v) {"
    g.put "  char t[24]; int k = snprintf(t, sizeof t, \"%lld\", (long long)v);"
    g.put "  if (k < 0) k = 0; if (k > 20) k = 20;"
    g.put "  memcpy(&s->m_data[s->m_len], t, (size_t)k); s->m_len += k;"
    g.put "}"
    g.put "static bool " & n & "_startsWith(const " & n &
      " *s, const uint8_t *d, int64_t k) {"
    g.put "  if (k > s->m_len) return false;"
    g.put "  return k == 0 || memcmp(s->m_data, d, (size_t)k) == 0;"
    g.put "}"
    g.put "static bool " & n & "_endsWith(const " & n &
      " *s, const uint8_t *d, int64_t k) {"
    g.put "  if (k > s->m_len) return false;"
    g.put "  return k == 0 || " &
      "memcmp(&s->m_data[s->m_len - k], d, (size_t)k) == 0;"
    g.put "}"
    g.put "static int64_t " & n & "_findRaw(const " & n &
      " *s, const uint8_t *d, int64_t k) {"
    g.put "  if (k == 0) return 0;"
    g.put "  if (k > s->m_len) return -1;"
    g.put "  for (int64_t i = 0; i + k <= s->m_len; ++i)"
    g.put "    if (memcmp(&s->m_data[i], d, (size_t)k) == 0) return i;"
    g.put "  return -1;"
    g.put "}"
    g.put "static bool " & n & "_contains(const " & n &
      " *s, const uint8_t *d, int64_t k) { return " & n &
      "_findRaw(s, d, k) >= 0; }"
    g.put "static int64_t " & n & "_findByteRaw(const " & n &
      " *s, int64_t b) {"
    g.put "  for (int64_t i = 0; i < s->m_len; ++i)"
    g.put "    if (s->m_data[i] == (uint8_t)b) return i;"
    g.put "  return -1;"
    g.put "}"
    g.put "static void " & n & "_copyRange(" & n &
      " *s, const uint8_t *d, int64_t dlen, int64_t lo, int64_t hi) {"
    g.put "  // Total by clamping: any bounds give a defined result."
    g.put "  if (lo < 0) lo = 0;"
    g.put "  if (lo > dlen) lo = dlen;"
    g.put "  if (hi < lo) hi = lo;"
    g.put "  if (hi > dlen) hi = dlen;"
    g.put "  int64_t k = hi - lo;"
    g.put "  if (k > " & $t.len & "LL) k = " & $t.len & "LL;"
    g.put "  if (k > 0) memmove(s->m_data, d + lo, (size_t)k);"
    g.put "  s->m_len = k;"
    g.put "}"
    g.put "static bool " & n & "_toIntRaw(const " & n &
      " *s, int64_t *out) {"
    g.put "  int64_t i = 0, sign = 1; uint64_t v = 0;"
    g.put "  if (s->m_len == 0) return false;"
    g.put "  if (s->m_data[0] == (uint8_t)45) { sign = -1; i = 1; }"
    g.put "  if (i >= s->m_len) return false;"
    g.put "  uint64_t limit = sign < 0 ? (1ULL << 63) : INT64_MAX;"
    g.put "  for (; i < s->m_len; ++i) {"
    g.put "    uint8_t c = s->m_data[i];"
    g.put "    if (c < 48 || c > 57) return false;"
    g.put "    uint64_t digit = c - 48;"
    g.put "    if (v > (limit - digit) / 10) return false;"
    g.put "    v = v * 10 + digit;"
    g.put "  }"
    g.put "  *out = sign < 0 ? (v == (1ULL << 63) ? INT64_MIN : -(int64_t)v) : (int64_t)v;"
    g.put "  return true;"
    g.put "}"
    # find/toInt hand back optionals: absence is a value the caller must
    # consult, not a sentinel index to forget about.
    let optI = "NS_" & mangle(optOf(intType()))
    g.put "static " & optI & " " & n & "_find(const " & n &
      " *s, const uint8_t *d, int64_t k) {"
    g.put "  int64_t r = " & n & "_findRaw(s, d, k);"
    g.put "  " & optI & " o = {0}; if (r >= 0) { o.m_val = r; o.m_ok = true; }"
    g.put "  return o;"
    g.put "}"
    g.put "static " & optI & " " & n & "_findByte(const " & n &
      " *s, int64_t b) {"
    g.put "  int64_t r = " & n & "_findByteRaw(s, b);"
    g.put "  " & optI & " o = {0}; if (r >= 0) { o.m_val = r; o.m_ok = true; }"
    g.put "  return o;"
    g.put "}"
    g.put "static " & optI & " " & n & "_toInt(const " & n & " *s) {"
    g.put "  int64_t v = 0;"
    g.put "  " & optI & " o = {0};"
    g.put "  if (" & n & "_toIntRaw(s, &v)) { o.m_val = v; o.m_ok = true; }"
    g.put "  return o;"
    g.put "}"
  of QueueType:
    g.emitTypeDefs(t.elem)
    let key = mangle(t)
    if key in g.emitted:
      return
    g.emitted.incl key
    let n = "NS_" & key
    let e = cBase(t.elem)
    let cap = $t.len & "LL"
    g.put ""
    g.put "typedef struct {"
    g.put "  int64_t m_len;"
    g.put "  int64_t m_head;"
    g.put "  " & e & " m_data[" & $t.len & "];"
    g.put "} " & n & ";"
    g.put "static void " & n & "_add(" & n & " *s, " & e & " v) { " &
      "s->m_data[(s->m_head + s->m_len) % " & cap &
      "] = v; s->m_len += 1; }"
    g.put "static bool " & n & "_push(" & n & " *s, " & e & " v) { " &
      "if (s->m_len >= " & cap & ") return false; " &
      "s->m_data[(s->m_head + s->m_len) % " & cap &
      "] = v; s->m_len += 1; return true; }"
    g.put "static " & e & " " & n & "_pop(" & n & " *s) { " &
      e & " v = s->m_data[s->m_head]; " &
      "s->m_head = (s->m_head + 1) % " & cap & "; s->m_len -= 1; return v; }"
    g.put "static " & e & " " & n & "_peek(const " & n & " *s) { " &
      "return s->m_data[s->m_head]; }"
    g.put "static void " & n & "_clear(" & n &
      " *s) { s->m_len = 0; s->m_head = 0; }"
  of ChannelType:
    # The semaphore system: a ring buffer with an embedded mutex and
    # two condition variables. send blocks while full, recv blocks
    # while empty - a real OS-level sleep, not a spin - and each op
    # wakes exactly one waiter on the other side.
    g.emitTypeDefs(t.elem)
    let key = mangle(t)
    if key in g.emitted:
      return
    g.emitted.incl key
    let n = "NS_" & key
    let e = cBase(t.elem)
    let cap = $t.len & "LL"
    g.put ""
    g.put "typedef struct {"
    g.put "  pthread_mutex_t m_mtx;"
    g.put "  pthread_cond_t m_free; /* a slot opened */"
    g.put "  pthread_cond_t m_item; /* an item arrived */"
    g.put "  int64_t m_len;"
    g.put "  int64_t m_head;"
    g.put "  " & e & " m_data[" & $t.len & "];"
    g.put "} " & n & ";"
    g.put "static void " & n & "_send(" & n & " *c, " & e & " v) {"
    g.put "  pthread_mutex_lock(&c->m_mtx);"
    g.put "  while (c->m_len >= " & cap &
      ") pthread_cond_wait(&c->m_free, &c->m_mtx);"
    g.put "  c->m_data[(c->m_head + c->m_len) % " & cap & "] = v;"
    g.put "  c->m_len += 1;"
    g.put "  pthread_cond_signal(&c->m_item);"
    g.put "  pthread_mutex_unlock(&c->m_mtx);"
    g.put "}"
    g.put "static " & e & " " & n & "_recv(" & n & " *c) {"
    g.put "  pthread_mutex_lock(&c->m_mtx);"
    g.put "  while (c->m_len == 0) pthread_cond_wait(&c->m_item, &c->m_mtx);"
    g.put "  " & e & " v = c->m_data[c->m_head];"
    g.put "  c->m_head = (c->m_head + 1) % " & cap & ";"
    g.put "  c->m_len -= 1;"
    g.put "  pthread_cond_signal(&c->m_free);"
    g.put "  pthread_mutex_unlock(&c->m_mtx);"
    g.put "  return v;"
    g.put "}"
  of DenseMapType:
    g.emitTypeDefs(t.val)
    let key = mangle(t)
    if key in g.emitted:
      return
    g.emitted.incl key
    let n = "NS_" & key
    let lo = $t.elem.rlo & "LL"
    let hi = $t.elem.rhi & "LL"
    let span = t.setSize
    let words = (span + 63) div 64
    let v = cBase(t.val)
    g.put ""
    g.put "typedef struct {"
    g.put "  int64_t m_len;"
    g.put "  uint64_t m_bits[" & $words & "];"
    g.put "  " & v & " m_vals[" & $span & "];"
    g.put "} " & n & ";"
    g.put "static bool " & n & "_contains(const " & n & " *s, int64_t k) { " &
      "if (k < " & lo & " || k > " & hi & ") return false; " &
      "return (s->m_bits[(k - " & lo & ") >> 6] >> ((k - " & lo &
      ") & 63)) & 1; }"
    g.put "static void " & n & "_put(" & n & " *s, int64_t k, " & v &
      " x) { uint64_t *w = &s->m_bits[(k - " & lo & ") >> 6]; " &
      "uint64_t m = 1ULL << ((k - " & lo & ") & 63); " &
      "if (!(*w & m)) { *w |= m; s->m_len += 1; } " &
      "s->m_vals[k - " & lo & "] = x; }"
    g.put "static " & v & " " & n & "_get(" & n & " *s, int64_t k, " & v &
      " fb) { return " & n & "_contains(s, k) ? s->m_vals[k - " & lo &
      "] : fb; }"
    g.put "static void " & n & "_remove(" & n & " *s, int64_t k) { " &
      "if (k < " & lo & " || k > " & hi & ") return; " &
      "uint64_t *w = &s->m_bits[(k - " & lo & ") >> 6]; " &
      "uint64_t m = 1ULL << ((k - " & lo & ") & 63); " &
      "if (*w & m) { *w &= ~m; s->m_len -= 1; " &
      "memset(&s->m_vals[k - " & lo & "], 0, sizeof(" & v & ")); } }"
    g.put "static void " & n & "_clear(" & n &
      " *s) { memset(s, 0, sizeof(*s)); }"
    if not t.val.opt and t.val.kind in {IntType, BoolType, FloatType, StringType}:
      let eqVal =
        if t.val.kind == StringType:
          "ni_streq((const char *)(a->m_vals[i]).m_data, (a->m_vals[i]).m_len, (const char *)(b->m_vals[i]).m_data, (b->m_vals[i]).m_len)"
        else:
          "(a->m_vals[i] == b->m_vals[i])"
      g.put "static bool " & n & "_eq(const " & n & " *a, const " & n & " *b) {"
      g.put "  if (a->m_len != b->m_len) return false;"
      g.put "  for (int64_t w = 0; w < " & $words & "LL; ++w) if (a->m_bits[w] != b->m_bits[w]) return false;"
      g.put "  for (int64_t i = 0; i < " & $t.setSize & "LL; ++i) if ((a->m_bits[i >> 6] >> (i & 63)) & 1) if (!" & eqVal & ") return false;"
      g.put "  return true; }"
  of SparseMapType:
    g.emitTypeDefs(t.elem)
    g.emitTypeDefs(t.val)
    let key = mangle(t)
    if key in g.emitted:
      return
    g.emitted.incl key
    let n = "NS_" & key
    let cap = $t.len & "LL"
    let kt = cBase(t.elem)
    let query = if t.elem.kind == StringType: kt else: "int64_t"
    let v = cBase(t.val)
    g.put ""
    g.put "typedef struct {"
    g.put "  int64_t m_len;"
    g.put "  " & kt & " m_keys[" & $t.len & "];"
    g.put "  " & v & " m_vals[" & $t.len & "];"
    g.put "} " & n & ";"
    if t.elem.kind == StringType:
      g.put "static int " & n & "_cmp(" & kt & " a, " & kt & " b) { " &
        "size_t na = (size_t)a.m_len, nb = (size_t)b.m_len; " &
        "int c = memcmp(a.m_data, b.m_data, na < nb ? na : nb); " &
        "if (c) return c; return (a.m_len > b.m_len) - (a.m_len < b.m_len); }"
      g.put "static int64_t " & n & "_find(const " & n & " *s, " & kt & " k) { " &
        "int64_t lo = 0, hi = s->m_len - 1; while (lo <= hi) { " &
        "int64_t mid = (lo + hi) / 2; int c = " & n &
        "_cmp(s->m_keys[mid], k); if (c == 0) return mid; " &
        "if (c < 0) lo = mid + 1; else hi = mid - 1; } return -(lo + 1); }"
    else:
      g.put "static int64_t " & n & "_find(const " & n & " *s, " & query & " k) { " &
        "int64_t lo = 0, hi = s->m_len - 1; while (lo <= hi) { " &
        "int64_t mid = (lo + hi) / 2; if (s->m_keys[mid] == k) return mid; " &
        "if (s->m_keys[mid] < k) lo = mid + 1; else hi = mid - 1; } " &
        "return -(lo + 1); }"
    g.put "static bool " & n & "_contains(const " & n & " *s, " & query &
      " k) { return " & n & "_find(s, k) >= 0; }"
    g.put "static bool " & n & "_put(" & n & " *s, " & kt & " k, " & v &
      " x) { int64_t i = " & n & "_find(s, k); " &
      "if (i >= 0) { s->m_vals[i] = x; return true; } " &
      "if (s->m_len >= " & cap & ") return false; int64_t p = -i - 1; " &
      "memmove(&s->m_keys[p + 1], &s->m_keys[p], " &
      "(size_t)((s->m_len - p) * (int64_t)sizeof(" & kt & "))); " &
      "memmove(&s->m_vals[p + 1], &s->m_vals[p], " &
      "(size_t)((s->m_len - p) * (int64_t)sizeof(" & v & "))); " &
      "s->m_keys[p] = k; s->m_vals[p] = x; s->m_len += 1; return true; }"
    g.put "static " & v & " " & n & "_get(" & n & " *s, " & query & " k, " & v &
      " fb) { int64_t i = " & n & "_find(s, k); " &
      "return i >= 0 ? s->m_vals[i] : fb; }"
    g.put "static " & v & " " & n & "_at(" & n & " *s, " & query &
      " k) { return s->m_vals[" & n & "_find(s, k)]; }"
    g.put "static void " & n & "_remove(" & n & " *s, " & query & " k) { " &
      "int64_t i = " & n & "_find(s, k); if (i < 0) return; " &
      "memmove(&s->m_keys[i], &s->m_keys[i + 1], " &
      "(size_t)((s->m_len - i - 1) * (int64_t)sizeof(" & kt & "))); " &
      "memmove(&s->m_vals[i], &s->m_vals[i + 1], " &
      "(size_t)((s->m_len - i - 1) * (int64_t)sizeof(" & v & "))); " &
      "s->m_len -= 1; memset(&s->m_keys[s->m_len], 0, sizeof(" & kt &
      ")); memset(&s->m_vals[s->m_len], 0, sizeof(" & v & ")); }"
    g.put "static void " & n & "_clear(" & n &
      " *s) { memset(s, 0, sizeof(*s)); }"
    if not t.val.opt and t.val.kind in {IntType, BoolType, FloatType, StringType}:
      let eqKey =
        if t.elem.kind == StringType:
          "ni_streq((const char *)(a->m_keys[i]).m_data, (a->m_keys[i]).m_len, (const char *)(b->m_keys[i]).m_data, (b->m_keys[i]).m_len)"
        else:
          "(a->m_keys[i] == b->m_keys[i])"
      let eqVal =
        if t.val.kind == StringType:
          "ni_streq((const char *)(a->m_vals[i]).m_data, (a->m_vals[i]).m_len, (const char *)(b->m_vals[i]).m_data, (b->m_vals[i]).m_len)"
        else:
          "(a->m_vals[i] == b->m_vals[i])"
      g.put "static bool " & n & "_eq(const " & n & " *a, const " & n & " *b) {"
      g.put "  if (a->m_len != b->m_len) return false;"
      g.put "  for (int64_t i = 0; i < a->m_len; ++i) if (!" & eqKey & " || !" & eqVal & ") return false;"
      g.put "  return true; }"
  of SetType:
    let key = mangle(t)
    if key in g.emitted:
      return
    g.emitted.incl key
    let n = "NS_" & key
    let lo = $t.elem.rlo & "LL"
    let hi = $t.elem.rhi & "LL"
    let words = (t.setSize + 63) div 64
    g.put ""
    g.put "typedef struct {"
    g.put "  int64_t m_len;"
    g.put "  uint64_t m_bits[" & $words & "];"
    g.put "} " & n & ";"
    g.put "static void " & n & "_incl(" & n & " *s, int64_t v) { " &
      "uint64_t *w = &s->m_bits[(v - " & lo & ") >> 6]; " &
      "uint64_t m = 1ULL << ((v - " & lo & ") & 63); " &
      "if (!(*w & m)) { *w |= m; s->m_len += 1; } }"
    g.put "static void " & n & "_excl(" & n & " *s, int64_t v) { " &
      "uint64_t *w = &s->m_bits[(v - " & lo & ") >> 6]; " &
      "uint64_t m = 1ULL << ((v - " & lo & ") & 63); " &
      "if (*w & m) { *w &= ~m; s->m_len -= 1; } }"
    g.put "static bool " & n & "_contains(const " & n & " *s, int64_t v) { " &
      "if (v < " & lo & " || v > " & hi & ") return false; " &
      "return (s->m_bits[(v - " & lo & ") >> 6] >> ((v - " & lo &
      ") & 63)) & 1; }"
    g.put "static void " & n & "_clear(" & n &
      " *s) { memset(s, 0, sizeof(*s)); }"
    g.put "static " & n & " " & n & "_union(" & n & " a, " & n & " b) {"
    g.put "  " & n & " r = {0}; for (int64_t i = 0; i < " & $words & "LL; ++i) { " &
      "r.m_bits[i] = a.m_bits[i] | b.m_bits[i]; r.m_len += ni_popcount64(r.m_bits[i]); } return r; }"
    g.put "static " & n & " " & n & "_inter(" & n & " a, " & n & " b) {"
    g.put "  " & n & " r = {0}; for (int64_t i = 0; i < " & $words & "LL; ++i) { " &
      "r.m_bits[i] = a.m_bits[i] & b.m_bits[i]; r.m_len += ni_popcount64(r.m_bits[i]); } return r; }"
    g.put "static " & n & " " & n & "_diff(" & n & " a, " & n & " b) {"
    g.put "  " & n & " r = {0}; for (int64_t i = 0; i < " & $words & "LL; ++i) { " &
      "r.m_bits[i] = a.m_bits[i] & ~b.m_bits[i]; r.m_len += ni_popcount64(r.m_bits[i]); } return r; }"
    g.put "static bool " & n & "_eq(" & n & " a, " & n & " b) {"
    g.put "  if (a.m_len != b.m_len) return false; " &
      "for (int64_t i = 0; i < " & $words & "LL; ++i) { if (a.m_bits[i] != b.m_bits[i]) return false; } return true; }"
    g.put "static bool " & n & "_subset(" & n & " a, " & n & " b) {"
    g.put "  for (int64_t i = 0; i < " & $words & "LL; ++i) { if ((a.m_bits[i] & ~b.m_bits[i]) != 0) return false; } return true; }"
  else:
    discard

proc emitExprTypeDefs(g: var Gen, e: Expr) =
  if e.isNil:
    return
  g.emitTypeDefs(e.typ)
  g.emitTypeDefs(e.wrapSource)
  for child in e.kids:
    g.emitExprTypeDefs(child)

proc emitBodyTypeDefs(g: var Gen, body: seq[Stmt]) =
  for s in body:
    if s.kind in {VarStmt, LetStmt, ForEachStmt}:
      g.emitTypeDefs(s.typ)
    for e in [s.init, s.lhs, s.rhs, s.cond, s.lo, s.hi, s.value]:
      g.emitExprTypeDefs(e)
    for a in s.args:
      g.emitExprTypeDefs(a)
    g.emitBodyTypeDefs(s.body)
    for br in s.elifs:
      g.emitExprTypeDefs(br.cond)
      g.emitBodyTypeDefs(br.body)
    g.emitBodyTypeDefs(s.elseBody)

proc generatePass(m: Module, src: string,
    expressions: var Table[string, Table[pointer, int64]],
    expressionBytes: var Table[string, int64]): string =
  ## Emits C while recording only expression temporaries actually materialized.
  requireChecked(m)
  let routines = backendRoutines(m)
  var g = Gen(src: src, source: m, exprOffsets: expressions,
    exprBytes: expressionBytes, rawFloatStorage: m.exposesFloatStorage())
  for r in routines:
    g.routines[r.name] = r
  # Arena analysis: big locals leave the C stack for per-thread arenas,
  # sized by the same call-DAG walk the report uses. One bump pointer
  # per thread; constant offsets; overflow impossible by sizing.
  for r in routines:
    var offs: Table[string, int64]
    var off = 0'i64
    var hiWater = 0'i64
    collectBig(r.body, offs, off, hiWater)
    if r.externLib != "" and not g.rawFloatStorage:
      for pm in r.params:
        if not pm.isVar and pm.typ.floatBuffer:
          hiWater = sizeAdd(sizeAlign(hiWater, 8, r.line), typeSize(pm.typ), r.line)
    g.bigOffs[r.name] = offs
    if r.name notin g.exprOffsets:
      g.exprOffsets[r.name] = initTable[pointer, int64]()
      g.exprBytes[r.name] = hiWater
    g.frameOf[r.name] = sizeAlign(g.exprBytes[r.name], 16, r.line)
    var callees: HashSet[string]
    collectCallees(r.body, callees)
    var worst = 0'i64
    for c2 in callees:
      if c2 in g.needOf and g.needOf[c2] > worst:
        worst = g.needOf[c2]
    g.needOf[r.name] = sizeAdd(g.frameOf[r.name], worst, r.line)
  var
    anyArena = false
    anyArenaPointer = false
  for r in routines:
    # Unreachable routines are emitted too and may reference the bump pointer.
    if g.frameOf[r.name] > 0:
      anyArenaPointer = true
    if r.kind == ThreadRoutine and g.needOf[r.name] > 0:
      anyArena = true
  g.put "// Generated by nifty from " & src & ". Do not edit."
  g.o.add cPrelude
  g.o.add FloatSetupC
  g.o.add consoleBridgeC
  if m.semantics.usesHeap:
    g.o.add cMemoryPrelude
  if m.routines.anyIt(it.externLib != ""):
    # GCC and Clang accept asm labels in C99 mode and expose the target's
    # linker prefix, such as Mach-O's underscore or ELF's empty prefix.
    g.put "#ifndef __USER_LABEL_PREFIX__"
    g.put "#error Binary FFI requires GCC/Clang compatible asm labels"
    g.put "#endif"
    g.put "#define NI_EXTERN_STRINGIFY_INNER(value) #value"
    g.put "#define NI_EXTERN_STRINGIFY(value) NI_EXTERN_STRINGIFY_INNER(value)"
    g.put "#define NI_EXTERN_SYMBOL(name) " &
        "__asm__(NI_EXTERN_STRINGIFY(__USER_LABEL_PREFIX__) name)"
  if anyArenaPointer:
    g.put "static _Thread_local uint8_t *ni_sp;"
  var forwards: HashSet[string]
  proc forward(t: Typ) =
    if t.isNil or mangle(t) in forwards:
      return
    forwards.incl mangle(t)
    if t.opt:
      g.put "typedef struct " & cBase(t) & " " & cBase(t) & ";"
      g.emitted.incl "forward:" & mangle(t)
      forward(deOpt(t))
    elif t.kind in {ObjectType, UnionType, SeqType, StringType} or t.dynamic:
      g.put "typedef struct " & cBase(t) & " " & cBase(t) & ";"
      g.emitted.incl "forward:" & mangle(t)
      for field in t.fields:
        forward(field.typ)
      for member in t.members:
        forward(member)
      if t.kind == SeqType:
        forward(t.elem)
    elif t.kind == ArrayType:
      forward(t.elem)
  proc forwardExpr(e: Expr) =
    if e.isNil:
      return
    forward(e.typ)
    forward(e.wrapSource)
    for child in e.kids:
      forwardExpr(child)
  proc forwardBody(body: seq[Stmt]) =
    for s in body:
      if s.kind in {VarStmt, LetStmt, ForEachStmt}:
        forward(s.typ)
      for e in [s.init, s.lhs, s.rhs, s.cond, s.lo, s.hi, s.value]:
        forwardExpr(e)
      for a in s.args:
        forwardExpr(a)
      forwardBody(s.body)
      for br in s.elifs:
        forwardExpr(br.cond)
        forwardBody(br.body)
      forwardBody(s.elseBody)
  for td in m.types:
    forward(td.typ)
  for gd in m.globals:
    forward(gd.typ)
  for r in routines:
    for pm in r.params:
      forward(pm.typ)
    forward(r.ret)
    forwardBody(r.body)
  for td in m.types:
    g.emitTypeDefs(td.typ)
  for gd in m.globals:
    g.emitTypeDefs(gd.typ)
  for r in routines:
    for pm in r.params:
      g.emitTypeDefs(pm.typ)
    g.emitTypeDefs(r.ret)
    g.emitBodyTypeDefs(r.body)
  var elementIndex = 0
  while elementIndex < g.pendingElements.len:
    let element = g.pendingElements[elementIndex]
    inc elementIndex
    g.emitTypeDefs(element)
    if not hasOwned(element):
      g.emitTypeDefs(optOf(element))
  for t in g.defaultTypes:
    g.put "static void ni_init_" & initMangle(t) & "(" & cDecl("(*s)", t) & ");"
  for t in g.pendingOwners & g.pendingDynamics:
    g.put "static void ni_drop_" & mangle(t) & "(" & cDecl("(*s)", t) & ");"
    g.put "static bool ni_copy_" & mangle(t) & "(" & cDecl("(*s)", t) &
      ", const " & cDecl("(*d)", t) & ");"
  for t in g.defaultTypes:
    g.put "static void ni_init_" & initMangle(t) & "(" & cDecl("(*s)", t) & ") {"
    if t.kind == IntType:
      g.put "  *s = " & integerLiteral(defaultInt(t)) & ";"
    else:
      g.put "  memset(s, 0, sizeof(*s));"
      case t.kind
      of UnionType:
        let member = t.members[0]
        g.put "  s->m_tag = " & $member.typeId & "ULL;"
        if needsDefaultInit(member):
          g.put "  ni_init_" & initMangle(member) & "(&s->m_payload.m_" & member.name & ");"
      of ObjectType:
        for field in t.fields:
          if needsDefaultInit(field.typ):
            g.put "  ni_init_" & initMangle(field.typ) & "(&s->m_" & field.name & ");"
      of ArrayType:
        g.put "  for (int64_t i = 0; i < " & $t.len & "LL; ++i)"
        g.put "    ni_init_" & initMangle(t.elem) & "(&(*s)[i]);"
      else:
        discard
    g.put "}"
  g.emitWalkers()
  for t in g.pendingOwners:
    g.emitOwnedHelpers(t)
  for t in g.pendingDynamics:
    g.emitted.excl mangle(t)
    g.emitDynamicType(t)
  if m.consts.len > 0:
    g.put ""
    for cd in m.consts:
      if cd.literal != nil: continue # its uses are already literals
      g.put "static const int64_t C_" & cd.name & " = " & integerLiteral(cd.value) & ";"
  if m.globals.len > 0:
    g.put ""
    for gd in m.storedGlobals:
      if gd.init != nil:
        var value = "static " & cDecl("g_" & gd.name, gd.typ) & " = "
        staticValue(gd.init, gd.typ, value)
        g.put value & ";"
      elif gd.typ.kind == LockType:
        g.put "static pthread_mutex_t g_" & gd.name & " = PTHREAD_MUTEX_INITIALIZER;"
      elif gd.typ.kind == ChannelType:
        # A zeroed pthread mutex/cond is not valid on every platform
        # (Darwin's initializers carry a signature); the ring stays zero.
        g.put "static " & cBase(gd.typ) & " g_" & gd.name &
          " = { .m_mtx = PTHREAD_MUTEX_INITIALIZER, " &
          ".m_free = PTHREAD_COND_INITIALIZER, " &
          ".m_item = PTHREAD_COND_INITIALIZER };"
      else:
        g.put "static " & cDecl("g_" & gd.name, gd.typ) & ";"
  if anyArena:
    g.put ""
    for r in routines:
      if r.kind == ThreadRoutine and g.needOf[r.name] > 0:
        if r.instances > 1:
          # One arena row per instance, rows padded to keep 16-alignment.
          let row = sizeAlign(g.needOf[r.name], 16, r.line)
          discard sizeMul(row, int64(r.instances), r.line)
          g.put "static _Alignas(16) uint8_t ni_arena_" & r.name & "[" &
            $r.instances & "][" & $row & "];"
        else:
          g.put "static _Alignas(16) uint8_t ni_arena_" & r.name & "[" &
            $g.needOf[r.name] & "];"
  for r in routines:
    if r.externLib != "":
      # Private identifiers avoid conflicts with incidental runtime header
      # prototypes. The linker still resolves the declared binary symbol.
      var ps, names, prepare: seq[string]
      var scratch = 0'i64
      for i, pm in r.params:
        let mutable = m.mode(pm.binding) == MutBorrowMode
        let qualifier = if mutable: "" else: "const "
        if pm.typ.kind in {StringType, CStringType}:
          ps.add qualifier & "uint8_t *"
        elif bigRet(pm.typ) and pm.typ.passByPtr:
          ps.add "const " & cBase(pm.typ) & " *"
        elif pm.typ.kind == ArrayType:
          ps.add qualifier & cBase(pm.typ.elem) & " *"
        elif mutable:
          ps.add cBase(pm.typ) & " *"
        else:
          ps.add cBase(pm.typ)
        let arg = "a" & $i
        var name = if mutable: arg else: canonicalResult(pm.typ, arg)
        if not g.rawFloatStorage:
          if mutable and pm.typ.kind == FloatType:
            prepare.add("*" & arg & " = " & canonicalResult(pm.typ, "*" & arg) & ";")
          elif pm.typ.floatBuffer:
            let elem = pm.typ.elem
            if not mutable:
              # A read-only array may live in constant or shared memory.
              name = "copy" & $i
              scratch = sizeAlign(scratch, 8, r.line)
              prepare.add(cBase(elem) & " *" & name &
                " = (void *)(ni_sp + " & $scratch & "LL);")
              scratch = sizeAdd(scratch, typeSize(pm.typ), r.line)
            prepare.add("for (int64_t j = 0; j < " & $pm.typ.len & "LL; ++j) " &
              name & "[j] = " & canonicalResult(elem, arg & "[j]") & ";")
        names.add(name)
        ps[^1].add(" " & arg)
      let ret = if r.ret.isNil: "void" else: cBase(r.ret)
      let params = if ps.len == 0: "void" else: ps.join(", ")
      let symbol = "ni_raw_" & r.name
      g.put "extern " & ret & " " & symbol & "(" & params &
        ") NI_EXTERN_SYMBOL(" & cQuote(externName(r)) & ");"
      g.put "static inline " & ret & " " & externSym(r) & "(" & params & ") {"
      for line in prepare: g.put "  " & line
      let call = symbol & "(" & names.join(", ") & ");"
      g.put "  " & (if r.ret.isNil: call else: ret & " result = " & call)
      g.put "  ni_fp_reset();"
      if not r.ret.isNil:
        g.put "  return " & canonicalResult(r.ret, "result") & ";"
      g.put "}"
      continue
    g.curOffsets = g.bigOffs[r.name]
    g.curRoutine = r.name
    g.curArena.clear()
    g.curFrame = g.frameOf[r.name]
    g.curRet = (if r.kind == ThreadRoutine: nil else: r.ret)
    g.curThread = r.kind == ThreadRoutine
    g.put ""
    if r.kind == ThreadRoutine:
      g.put "static void *t_" & r.name & "(void *ni_arg) {"
      inc g.ind
      g.put "(void)ni_arg;"
      g.put "ni_fp_reset();"
      if g.needOf[r.name] > 0:
        # Each instance gets its own arena; main passes the base pointer.
        g.put "ni_sp = (uint8_t *)ni_arg;"
      if g.curFrame > 0:
        g.put "uint8_t *ni_base = ni_sp;"
        g.put "ni_sp += " & $g.curFrame & "LL;"
      g.genBody(r.body, r.bodyScope)
      if g.curFrame > 0:
        g.put "ni_sp = ni_base;"
      g.put "return NULL;"
      dec g.ind
      g.put "}"
    else:
      var ps: seq[string]
      for pm in r.params:
        if m.mode(pm.binding) == MutBorrowMode and pm.typ.passByPtr:
          # Parameters that may also name part of a global stay unrestricted.
          ps.add cBase(pm.typ) &
            (if pm.name in r.aliases: " * p_" else: " * restrict p_") & pm.name
        elif m.mode(pm.binding) == ReadBorrowMode and pm.typ.passByPtr:
          ps.add "const " & cBase(pm.typ) & " *p_" & pm.name
        elif bigRet(pm.typ) and pm.typ.passByPtr:
          ps.add "const " & cBase(pm.typ) & " *p_" & pm.name
        elif pm.typ.kind == ArrayType:
          # Arrays decay to pointers in C either way; const makes the C
          # compiler enforce read-only non-var params as a second line
          # of defense.
          if m.mode(pm.binding) == MutBorrowMode:
            ps.add cDecl("p_" & pm.name, pm.typ)
          else:
            ps.add "const " & cDecl("p_" & pm.name, pm.typ)
        else:
          ps.add cDecl("p_" & pm.name, pm.typ)
      if bigRet(r.ret):
        if r.ret.kind == ArrayType:
          var base = r.ret
          var dims = ""
          while base.kind == ArrayType:
            dims.add "[" & $base.len & "]"
            base = base.elem
          ps.add cBase(base) & " (*ni_ret)" & dims
        else:
          ps.add cBase(r.ret) & " *ni_ret"
      let ret = if r.ret.isNil or bigRet(r.ret): "void" else: cBase(r.ret)
      g.put "static " & ret & " f_" & r.name & "(" &
        (if ps.len == 0: "void" else: ps.join(", ")) & ") {"
      inc g.ind
      if g.curFrame > 0:
        g.put "uint8_t *ni_base = ni_sp;"
        g.put "ni_sp += " & $g.curFrame & "LL;"
      g.genBody(r.body, r.bodyScope)
      if g.curFrame > 0 and r.ret.isNil:
        g.put "ni_sp = ni_base;" # fall-off-the-end exit for void procs
      dec g.ind
      g.put "}"
  let threads = m.routines.filterIt(it.kind == ThreadRoutine)
  var total = 0
  for t in threads:
    total += t.instances
  g.put ""
  g.put "int main(void) {"
  inc g.ind
  for gd in m.globals:
    if gd.init == nil and needsDefaultInit(gd.typ):
      g.initialize("&g_" & gd.name, gd.typ)
  g.put "#ifdef _WIN32"
  g.put "if (_setmode(_fileno(stdout), _O_BINARY) < 0) ni_output_failure();"
  g.put "#else"
  g.put "if (signal(SIGPIPE, SIG_IGN) == SIG_ERR) {"
  g.put "  fputs(\"nifty: cannot ignore SIGPIPE\\n\", stderr);"
  g.put "  return 1;"
  g.put "}"
  g.put "#endif"
  g.put "pthread_t ni_threads[" & $total & "];"
  g.put "ni_start_argument ni_start_args[" & $total & "];"
  g.put "int ni_started = 0;"
  var base = 0
  for t in threads:
    if t.instances > 1:
      let arg = if g.needOf[t.name] > 0: "ni_arena_" & t.name & "[ni_i]"
        else: "NULL"
      g.put "for (int ni_i = 0; ni_i < " & $t.instances & "; ++ni_i) {"
      g.put "  ni_start_args[" & $base & " + ni_i] = " &
        "(ni_start_argument){t_" & t.name & ", " & arg & "};"
      g.put "  if (NI_START_FAIL(ni_started) || " &
        "pthread_create(&ni_threads[" & $base & " + ni_i], NULL, " &
        "ni_start_worker, &ni_start_args[" & $base &
        " + ni_i]) != 0) goto ni_start_failed;"
      g.put "  ++ni_started;"
      g.put "}"
    else:
      let arg = if g.needOf[t.name] > 0: "ni_arena_" & t.name else: "NULL"
      g.put "ni_start_args[" & $base & "] = " &
        "(ni_start_argument){t_" & t.name & ", " & arg & "};"
      g.put "if (NI_START_FAIL(ni_started) || " &
        "pthread_create(&ni_threads[" & $base & "], NULL, " &
        "ni_start_worker, &ni_start_args[" & $base &
        "]) != 0) goto ni_start_failed;"
      g.put "++ni_started;"
    base += t.instances
  g.put "ni_start_release(1);"
  g.put "for (int ni_i = 0; ni_i < " & $total & "; ++ni_i)"
  g.put "  if (pthread_join(ni_threads[ni_i], NULL) != 0)"
  g.put "    ni_runtime_failure(\"nifty: cannot join thread\\n\");"
  for binding in m.semantics.globalDrops:
    let owner = m.semantics.bindings[binding]
    g.ownerPaths[binding] = "g_" & owner.name
  g.cleanup(m.semantics.globalDrops)
  g.put "if (fflush(stdout) != 0) ni_output_failure();"
  g.put "return 0;"
  g.put "ni_start_failed:"
  g.put "ni_start_release(-1);"
  g.put "for (int ni_i = 0; ni_i < ni_started; ++ni_i)"
  g.put "  if (pthread_join(ni_threads[ni_i], NULL) != 0)"
  g.put "    ni_runtime_failure(\"nifty: cannot join thread\\n\");"
  g.put "fputs(\"nifty: failed to start thread\\n\", stderr);"
  g.put "return 1;"
  dec g.ind
  g.put "}"
  expressions = g.exprOffsets
  expressionBytes = g.exprBytes
  g.o

proc cArenaFrames*(m: Module): Table[string, int64] =
  ## Plans exact C arena frames using the same materialization as emission.
  var expressions: Table[string, Table[pointer, int64]]
  let storage = lowerEcho(m, "arena-plan")
  discard generatePass(storage, "arena-plan", expressions, result)
  for routine in backendRoutines(storage):
    result[routine.name] = sizeAlign(result[routine.name], 16, routine.line)

proc generate*(source: Module, src: string): string =
  ## Plans expression storage, then emits C with exact arena frame sizes.
  scopeFloats()
  for routine in source.routines:
    if routine.hostBinding:
      raise newException(NiftyError, "embedding callbacks require a scripting runtime")
  let m = lowerEcho(source, src)
  var
    expressions: Table[string, Table[pointer, int64]]
    expressionBytes: Table[string, int64]
  discard generatePass(m, src, expressions, expressionBytes)
  generatePass(m, src, expressions, expressionBytes)
