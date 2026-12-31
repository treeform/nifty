## Semantic checker: enforces the rules that make nifty provable.
## No recursion (declare-before-use), func purity, thread constraints,
## with-block protocol and escape rules — and the static proofs: every
## division, every array index, and every arithmetic operation must be
## proven safe at compile time. The generated C has no runtime checks.
##
## The proof engine is interval analysis: every int expression gets a
## proven [lo, hi] range (plus a separate nonzero bit, since an interval
## cannot express "anything but zero"). Declared range types are
## invariants enforced at every store; flow facts refine locals between
## tests and uses. Shared globals require a lock, and mutable owning
## parameters require an exclusive borrow before facts can attach.

import std/[algorithm, hashes, strutils, tables, sets]
import floatenv
import common, diagnostics, lexer, types, parser, semantics, progress, assignmentupdates,
  packing, mathbuiltins, callarguments, threadstacks, caselowering, borrows,
  constants, unused

type
  Fact = object
    ## What is proven about an int value at some program point.
    lo, hi: int64
    notZero: bool
  Sym = object
    kind: SymKind
    typ: Typ
    mutable: bool
    isVarParam: bool
    isBorrowLocal: bool
    borrow: Borrow # Set for a second name of an element or field.
    unknown: bool  # Its declaration was reported.
    literal: Expr  # local const: the value its name stands for
    table: string  # local const: the stored table its name stands for
  Ctx = object
    module: Module
    errors: ErrorList          # found so far; checking goes on past them
    namedTypes: Table[string, Typ]
    enumMembers: Table[string, seq[Typ]] # bare member -> the enums declaring it
    consts: Table[string, int64]
    literals: Table[string, Expr] # float, bool, and string consts
    tables: Table[string, Expr]   # const tables, also listed in globals
    globals: Table[string, Typ]
    routineTab: Table[string, Routine]
    allRoutines: HashSet[string]
    checked: HashSet[string]   # routines whose bodies passed the checker
    cur: Routine
    scopes: seq[Table[string, Sym]]
    withDepth: int
    loopWiths: seq[int]        # withDepth at entry of each enclosing loop
    facts: Table[string, Fact] # names with refined ranges at this point
    factPaths: Table[string, seq[Place]] # decoded keys, independent of flow facts
    mutBan: int                # >0 where mutating methods may not appear
    routineAccess: Table[string, HashSet[string]] # routine -> globals it touches
    cstringInitializer: Expr # Only a direct local initializer may allocate a cstring.
    propertySerial: int
    allowBigRet: bool        # true only for a call that IS a store target
    inReturnTransfer: bool   # true where local owners transfer into a return value
    movedOwners: HashSet[string] # local owners transferred on the current path
    iteratingOwners: HashSet[string] # containers borrowed by an active for-in loop
    noInitOwnedVars: HashSet[string] # default-empty owned vars eligible for return move
    heldLocks: seq[string]     # Lock names currently held (lexical with-stack)
    varDecls: Table[string, int]   # var locals/params -> declaration line
    modified: HashSet[string]      # names actually modified this routine
    sharedProt: Table[string, HashSet[string]] # shared global -> its lock(s)
    routineWrites: Table[string, HashSet[string]] # routine -> globals it may write
    unusedNames: HashSet[tuple[name: string, line: int]] # Reported as unused.
    usedNames: HashSet[string]     # every module-level name (shadow checks)
    generics: Table[string, Routine]    # generic name -> captured declaration
    instCache: Table[string, string]    # binding key -> instance name
    instances: Table[string, seq[Routine]] # generic name -> its instances
    instStack: seq[string]              # generics being instantiated (recursion)
    stackFloor: uint                    # Lowest stack address checking may reach.
    instanceTokens: int                 # source tokens copied into instances
    lockOrder: Table[string, int]       # lock name -> declaration position
    routineLocks: Table[string, HashSet[string]] # routine -> locks it may take
    routineEffects: Table[string, Table[Place, bool]] # checked routine -> global writes
    borrows: seq[Borrow]                # every borrow declared in this routine
    overloads: Table[string, seq[string]] # shared name -> unique routine names
    moduleViews: Table[string, string] # Scoped overload views -> source spelling.
    packRoutines: seq[Routine]     # Expansions of builtin pack and unpack calls.
    expandingPack: bool            # True while checking one of those routines.
    unknown: HashSet[string]       # Module names whose declaration was reported.
    unknownNames: HashSet[string]  # Reported names that nothing declares.
    doubted: HashSet[string]       # Names here whose facts were lost to an error.
    here: Stmt                     # The statement being checked.
    blind: int                     # >0 while facts or hints are known to be missing.
    failures: int                  # Errors here, shown or not.
    mistakes: int                  # Failures other than proofs that lost their facts.
    assumptions: int               # Failed proofs that checking went on from.
    failedInstances: HashSet[string] # Binding keys whose instance was reported.
    mathModule: Module                 # The builtin maths source, once used
    mathRoutines: seq[Routine]         # its routines this program needs

const
  MaxInstances* = 1024
    ## Generic instances per program; nested generics can double per level.
  MaxInstanceDepth = 32
    ## Generics being instantiated inside each other; bounds host stack use.
  MaxInstanceTokens = 4_000_000
    ## Source copied into all instances together.
  MaxTemplateScans = 200_000
    ## Generic bodies read while finding which globals they reach.
  IntLow = low(int64)
  IntHigh = high(int64)

proc fullFact(): Fact =
  Fact(lo: IntLow, hi: IntHigh, notZero: false)

proc typeFact(t: Typ): Fact =
  ## The fact implied by a declared type: its range invariant.
  if t != nil and t.kind == IntType:
    Fact(lo: t.rlo, hi: t.rhi, notZero: t.rlo > 0 or t.rhi < 0)
  else:
    fullFact()

proc rangeStr(lo, hi: int64): string =
  if lo == IntLow and hi == IntHigh: "int"
  elif lo == hi: $lo
  else: $lo & " .. " & $hi

proc rangeStr(f: Fact): string =
  rangeStr(f.lo, f.hi)

proc fits(f: Fact, t: Typ): bool =
  t.kind != IntType or t.opt or (f.lo >= t.rlo and f.hi <= t.rhi)

## Saturating Interval Arithmetic
# Each op reports whether the true result could overflow int64; the checker
# turns that into a compile error, which is the overflow proof.

proc satAdd(a, b: int64): tuple[v: int64, ov: bool] =
  if b > 0 and a > IntHigh - b: (IntHigh, true)
  elif b < 0 and a < IntLow - b: (IntLow, true)
  else: (a + b, false)

proc satSub(a, b: int64): tuple[v: int64, ov: bool] =
  if b < 0 and a > IntHigh + b: (IntHigh, true)
  elif b > 0 and a < IntLow + b: (IntLow, true)
  else: (a - b, false)

proc satMul(a, b: int64): tuple[v: int64, ov: bool] =
  if a == 0 or b == 0:
    (0'i64, false)
  elif a > 0 and b > 0:
    if a > IntHigh div b: (IntHigh, true) else: (a * b, false)
  elif a > 0 and b < 0:
    if b < IntLow div a: (IntLow, true) else: (a * b, false)
  elif a < 0 and b > 0:
    if a < IntLow div b: (IntLow, true) else: (a * b, false)
  else: # both negative
    if b < IntHigh div a: (IntHigh, true) else: (a * b, false)

proc satNeg(a: int64): tuple[v: int64, ov: bool] =
  if a == IntLow: (IntHigh, true) else: (-a, false)

proc maxMag(f: Fact): uint64 =
  ## Largest absolute value in the interval, including |int64.low|.
  if f.lo == IntLow:
    uint64(IntHigh) + 1'u64
  else:
    uint64(max(-f.lo, max(f.hi, 0'i64)))

proc addF(a, b: Fact): tuple[f: Fact, ov: bool] =
  let l = satAdd(a.lo, b.lo)
  let h = satAdd(a.hi, b.hi)
  (Fact(lo: l.v, hi: h.v), l.ov or h.ov)

proc subF(a, b: Fact): tuple[f: Fact, ov: bool] =
  let l = satSub(a.lo, b.hi)
  let h = satSub(a.hi, b.lo)
  (Fact(lo: l.v, hi: h.v), l.ov or h.ov)

proc mulF(a, b: Fact): tuple[f: Fact, ov: bool] =
  var lo = IntHigh
  var hi = IntLow
  var ov = false
  for x in [a.lo, a.hi]:
    for y in [b.lo, b.hi]:
      let r = satMul(x, y)
      ov = ov or r.ov
      lo = min(lo, r.v)
      hi = max(hi, r.v)
  (Fact(lo: lo, hi: hi), ov)

proc divF(a, b: Fact): Fact =
  ## Divisor is already proven nonzero and the int64.min / -1 case is
  ## already excluded by the caller.
  if b.lo <= b.hi and (b.lo > 0 or b.hi < 0): # Unreachable code has no range.
    var lo = IntHigh
    var hi = IntLow
    for x in [a.lo, a.hi]:
      for y in [b.lo, b.hi]:
        let r = x div y
        lo = min(lo, r)
        hi = max(hi, r)
    Fact(lo: lo, hi: hi)
  else:
    # Nonzero but sign-unknown divisor: |result| <= |dividend|.
    let m = maxMag(a)
    if m > uint64(IntHigh):
      Fact(lo: IntLow, hi: IntHigh)
    else:
      Fact(lo: -int64(m), hi: int64(m))

proc modF(a, b: Fact): Fact =
  ## Divisor proven nonzero; |result| < |divisor| and sign follows dividend.
  let m = maxMag(b)
  let bound = if m == 0: 0'i64 else: int64(m - 1'u64)
  var lo = if a.lo >= 0: 0'i64 else: -bound
  var hi = bound
  if a.lo >= 0:
    hi = min(hi, a.hi)
  Fact(lo: lo, hi: hi)

## Symbol Handling

proc isDeclared(c: Ctx, name: string): bool =
  for sc in c.scopes:
    if name in sc:
      return true
  name in c.consts or name in c.literals or name in c.globals or
    name in c.allRoutines or name in c.enumMembers

proc exprFact(e: Expr): Fact =
  Fact(lo: e.rlo, hi: e.rhi, notZero: e.rnz)

proc setFact(e: Expr, f: Fact) =
  e.rlo = f.lo
  e.rhi = f.hi
  e.rnz = f.notZero or f.lo > 0 or f.hi < 0

proc rejectOpt(t: Typ, e: Expr) =
  ## Optionals must be proven before their value is used.
  if t != nil and t.opt:
    if e.kind in {IdentExpr, FieldExpr} or e.borrow != nil:
      err(e.line, "cannot use " &
        (if e.borrow != nil: "'" & e.borrow.name & "'"
         elif e.kind == IdentExpr: "'" & e.sval & "'"
         else: "this optional") &
        " before proving it has a value; test with '.ok' first " &
        "(or use .or(fallback))")
    else:
      err(e.line, "this optional has no stable name to prove; bind it " &
        "first: let r = ...; if r.ok:")

proc coerceOpt(c: var Ctx, e: Expr, target: Typ): bool =
  ## A plain value fits an optional destination (wrapped as ok); `none`
  ## fits any optional destination.
  if target != nil and target.kind == UnionType and e.typ != nil and
      not e.typ.opt:
    let union = deOpt(target)
    var injected = false
    if e.kind == UnionProjectExpr and typeEq(e.kids[0].typ, union):
      let child = e.kids[0]
      e[] = child[]
      injected = true
    else:
      for member in union.members:
        if typeEq(member, e.typ):
          let child = Expr()
          child[] = e[]
          if hasOwned(child.typ):
            child.consumedOwner = true
          e[] = Expr(kind: UnionWrapExpr, line: e.line,
            kids: @[child], typ: union)[]
          injected = true
          break
    if injected and not target.opt:
      return true
  if target == nil or not target.opt:
    return false
  if e.kind == NoneExpr:
    e.typ = target
    return true
  if e.typ != nil and not e.typ.opt and typeEq(e.typ, deOpt(target)):
    if e.typ.kind == IntType and not exprFact(e).fits(deOpt(target)):
      err(e.sourceStart, "cannot prove value (" & rangeStr(exprFact(e)) &
        ") fits " & $deOpt(target) & "; guard or clamp first")
    e.wrapOpt = true
    e.wrapSource = e.typ
    e.typ = target
    return true
  false

proc coerceStrLit(c: Ctx, e: Expr, target: Typ): bool =
  ## A string literal fits a string[N] destination if its bytes fit.
  if target != nil and target.kind == StringType and e != nil and e.kind == StrExpr:
    if not target.dynamic and e.sval.len > target.len:
      err(e.sourceStart, "string literal (" & $e.sval.len & " bytes) does not fit " &
        $target)
    if target.opt:
      e.wrapOpt = true
      e.wrapSource = deOpt(target)
    e.typ = target
    true
  else:
    false

proc chosenText(e: Expr): int64 =
  ## The longest text an if expression over string literals can choose, or -1.
  if e.kind == StrExpr and not e.wrapOpt: return e.sval.len
  if e.kind != IfExpr or e.isCase: return -1
  let (a, b) = (chosenText(e.kids[1]), chosenText(e.kids[2]))
  if a < 0 or b < 0: -1 else: max(a, b)

proc widenText(c: Ctx, e: Expr, target: Typ) =
  ## Gives every literal of such an expression the storage of its result.
  if e.kind == StrExpr:
    discard c.coerceStrLit(e, target)
  else:
    e.typ = target
    c.widenText(e.kids[1], target)
    c.widenText(e.kids[2], target)

proc checkExpr(c: var Ctx, e: Expr): Typ
proc checkRoutine(c: var Ctx, r: Routine)
proc isNumericLiteral(e: Expr): bool
proc instantiate(c: var Ctx, e: Expr, ats: seq[Typ]): string
proc packTargets(c: Ctx, e: Expr): seq[Expr]
proc expandPacking(c: var Ctx, e: Expr)
proc checkFloatBits(c: var Ctx, e: Expr): Typ

proc coerceFloatLit(e: Expr, want: Typ): bool =
  ## A float literal has no width of its own: it takes the width its
  ## destination asks for, like int literals slot into any range.
  if e.typ.isEnum: return false
  if e == nil or want == nil or want.kind != FloatType:
    return false
  let base = deOpt(want)
  # An integer literal is a float here, when that float is exactly its value.
  let literal = if e.kind == NegExpr: e.kids[0] else: e
  if literal.kind == IntExpr and literal.ival < 1'i64 shl 62:
    let value = if base.width == 4: float64(float32(literal.ival))
      else: float64(literal.ival)
    if int64(value) == literal.ival:
      literal[] = Expr(kind: FloatExpr, line: literal.line, fval: value)[]
  if e.kind == FloatExpr:
    if e.typ != nil and e.typ.width == 4:
      if base.width != 4:
        return false
    else:
      e.typ = base
    if want.opt:
      e.wrapOpt = true
      e.wrapSource = base
      e.typ = want
    return true
  if e.kind == NegExpr and e.kids[0].kind == FloatExpr:
    if e.kids[0].typ != nil and e.kids[0].typ.width == 4:
      if base.width != 4:
        return false
    else:
      e.kids[0].typ = base
    e.typ = base
    if want.opt:
      e.wrapOpt = true
      e.wrapSource = base
      e.typ = want
    return true
  false

proc stablePathName(c: Ctx, e: Expr): string
proc unknownName(c: var Ctx, line: int, kind, name: string) {.noreturn.}

include checker_enums

proc expectVal(c: var Ctx, e: Expr): Typ =
  if e.checkedReceiver:
    e.checkedReceiver = false
    c.allowBigRet = false
    return e.typ
  result = c.checkExpr(e)
  e.checkEnumUse()
  if result != nil and result.kind == UnionType and not result.opt:
    let path = c.stablePathName(e)
    var remaining: seq[Typ]
    for member in result.members:
      if path == "" or path & "@union" & $member.typeId notin c.facts:
        remaining.add member
    if remaining.len == 1:
      let child = Expr()
      child[] = e[]
      e[] = Expr(kind: UnionProjectExpr, line: e.line,
        kids: @[child], typ: remaining[0])[]
      result = e.typ
  if result.isNil:
    err(e.line, "'" & e.sval & "' does not return a value")

proc resolveIdent(c: var Ctx, e: Expr) =
  let name = e.sval
  for i in countdown(c.scopes.len - 1, 0):
    if name in c.scopes[i]:
      let s = c.scopes[i][name]
      # What an optional or a union holds is only known from lost facts.
      if s.unknown or name in c.doubted and s.typ != nil and
          (s.typ.opt or s.typ.kind == UnionType): knownProblem()
      e.symKind = s.kind
      e.mut = s.mutable
      e.isVarParam = s.isVarParam
      e.typ = s.typ
      return
  if name in c.unknown or name == UnknownName: knownProblem()
  if name in c.consts:
    e.symKind = ConstSym
    e.mut = false
    e.typ = intType()
    return
  if name in c.globals:
    let table = name in c.tables
    if c.cur.kind == FuncRoutine and not table:
      err(e.line, "func '" & c.cur.name & "' cannot access global '" & name & "'")
    let t = c.globals[name]
    if t.kind == LockType:
      err(e.line, "'" & name & "' is a Lock; it can only be used in a with statement")
    e.symKind = GlobalSym
    e.mut = not table
    e.typ = t
    return
  if name in c.allRoutines:
    err(e.line, "'" & name & "' is a routine, not a value (call it with parentheses)")
  c.unknownName(e.line, "identifier", name)

proc pathHasMapIndex(e: Expr): bool =
  ## Map elements are values, not places: m[k] cannot appear inside an
  ## lvalue path (var arguments, foreach bases, method targets).
  var cur = e
  while cur.kind in {IndexExpr, FieldExpr, UnionProjectExpr}:
    if cur.kind == IndexExpr and cur.kids[0].typ != nil and
        cur.kids[0].typ.kind in {DenseMapType, SparseMapType}:
      return true
    cur = cur.kids[0]
  false

proc pathHasProperty(e: Expr): bool =
  ## Computed properties and container metadata are never writable places.
  var current = e
  while current.kind in {IndexExpr, FieldExpr, UnionProjectExpr}:
    if current.kind == FieldExpr and (current.isOptOk or
        current.kids[0].typ == nil or
        current.kids[0].typ.kind != ObjectType):
      return true
    current = current.kids[0]
  false

proc markModified(c: var Ctx, name: string) =
  c.modified.incl name

proc rootIdent(e: Expr): Expr =
  result = e
  while result.kind in {IndexExpr, FieldExpr, UnionProjectExpr}:
    result = result.kids[0]

proc capacityBound(t: Typ): int64 =
  ## Dynamic capacities are bounded by the runtime's signed length type.
  if t.dynamic: IntHigh else: t.len

proc containsType(container, item: Typ): bool =
  ## Searches a possibly recursive owner layout for an aliased payload.
  var visited: HashSet[pointer]
  proc visit(t: Typ): bool =
    if t == nil or item == nil or cast[pointer](t) in visited:
      return false
    visited.incl cast[pointer](t)
    if typeEq(deOpt(t), deOpt(item)):
      return true
    if item.dynamic and t.kind == item.kind:
      if item.kind == StringType:
        return true
      if item.kind == SeqType and typeEq(t.elem, item.elem) and
          t.elem.width == item.elem.width:
        return true
    if visit(t.elem) or visit(t.val):
      return true
    for field in t.fields:
      if visit(field.typ):
        return true
    for member in t.members:
      if visit(member):
        return true
    false
  visit(container)

proc validateOwnedType(t: Typ, line: int) =
  ## Rejects unsupported ownership operations in recursive layouts.
  var visited: HashSet[pointer]
  proc visit(t: Typ) =
    if t == nil or cast[pointer](t) in visited:
      return
    visited.incl cast[pointer](t)
    if t.kind in {QueueType, ChannelType, DenseMapType, SparseMapType} and
        hasOwned(t):
      err(line, "owning strings and seqs cannot be stored in queues, channels, " &
        "or tables; pass caller-owned storage instead")
    if (t.elem != nil and t.elem.kind == CStringType) or
        (t.val != nil and t.val.kind == CStringType):
      err(line, "cstring cannot be stored inside a container; keep a scoped local")
    for field in t.fields:
      if field.typ.kind == CStringType:
        err(line, "cstring cannot be stored inside an object; keep a scoped local")
    visit(t.elem)
    visit(t.val)
    for field in t.fields:
      visit(field.typ)
    for member in t.members:
      visit(member)
  visit(t)

proc foreignWritable(t: Typ): bool =
  ## Checks raw storage for range and container invariants.
  if t == nil or t.opt:
    return false
  case t.kind
  of IntType:
    if t.isEnum:
      return false
    let unsigned = t.dname.startsWith("uint") or t.dname == "char"
    if t.width == 8 and unsigned:
      return false # C uint64 can exceed nifty's signed interval domain.
    let bits = if t.width == 0: 64 else: t.width * 8
    let lo = if unsigned: 0'i64 else:
      (if bits == 64: low(int64) else: -(1'i64 shl (bits - 1)))
    let hi = if bits == 64: high(int64)
      elif unsigned: (1'i64 shl bits) - 1
      else: (1'i64 shl (bits - 1)) - 1
    t.rlo == lo and t.rhi == hi
  of FloatType, OpaqueType:
    true
  of ArrayType:
    foreignWritable(t.elem)
  of ObjectType:
    for field in t.fields:
      if not foreignWritable(field.typ):
        return false
    true
  else:
    false

proc declFactByName(c: Ctx, name: string): Fact =
  if name.len > 4 and name.endsWith(".len"):
    let parts = name[0 ..< name.len - 4].split('.')
    let root = parts[0]
    var container: Typ
    for i in countdown(c.scopes.len - 1, 0):
      if root in c.scopes[i]:
        container = c.scopes[i][root].typ
        break
    if container == nil and root in c.globals:
      container = c.globals[root]
    for i in 1 ..< parts.len:
      if container == nil:
        return Fact(lo: 0, hi: IntHigh)
      if container.opt:
        container = deOpt(container)
      if container.kind != ObjectType:
        return Fact(lo: 0, hi: IntHigh)
      var fieldType: Typ
      for field in container.fields:
        if field.name == parts[i]:
          fieldType = field.typ
      container = fieldType
    if container != nil:
      if container.kind in {SeqType, StringType, QueueType, SparseMapType}:
        return Fact(lo: 0, hi: container.capacityBound)
      if container.kind in {SetType, DenseMapType}:
        return Fact(lo: 0, hi: container.setSize)
    return Fact(lo: 0, hi: IntHigh)
  if '.' in name and '@' notin name and '[' notin name:
    let parts = name.split('.')
    let root = parts[0]
    var cur: Typ
    for i in countdown(c.scopes.len - 1, 0):
      if root in c.scopes[i]:
        cur = c.scopes[i][root].typ
        break
    if cur == nil and root in c.globals:
      cur = c.globals[root]
    for i in 1 ..< parts.len:
      if cur == nil:
        return fullFact()
      if cur.opt:
        cur = deOpt(cur)
      if cur.kind != ObjectType:
        return fullFact()
      var fieldType: Typ
      for field in cur.fields:
        if field.name == parts[i]:
          fieldType = field.typ
      cur = fieldType
    if cur != nil:
      return typeFact(cur)
    return fullFact()
  for i in countdown(c.scopes.len - 1, 0):
    if name in c.scopes[i]:
      return typeFact(c.scopes[i][name].typ)
  if name in c.globals:
    return typeFact(c.globals[name])
  fullFact()

proc curFact(c: Ctx, name: string): Fact =
  # Declaration lookup can walk object fields; only do it for a missing fact.
  c.facts.withValue(name, known):
    return known
  c.declFactByName(name)

## Facts

proc tryConstEval(c: Ctx, e: Expr): tuple[known: bool, val: int64] =
  ## Evaluate an expression at compile time if possible.
  case e.kind
  of IntExpr:
    (true, e.ival)
  of IdentExpr:
    if e.sval in c.consts:
      (true, c.consts[e.sval])
    else:
      (false, 0'i64)
  of NegExpr:
    let r = c.tryConstEval(e.kids[0])
    let negated = satNeg(r.val)
    (r.known and not negated.ov, negated.v)
  of BinExpr:
    let a = c.tryConstEval(e.kids[0])
    let b = c.tryConstEval(e.kids[1])
    if not (a.known and b.known):
      (false, 0'i64)
    else:
      case e.sval
      of "+":
        let sum = satAdd(a.val, b.val)
        (not sum.ov, sum.v)
      of "-":
        let difference = satSub(a.val, b.val)
        (not difference.ov, difference.v)
      of "*":
        let product = satMul(a.val, b.val)
        (not product.ov, product.v)
      of "/":
        if b.val == 0 or (a.val == IntLow and b.val == -1):
          (false, 0'i64)
        else:
          (true, a.val div b.val)
      of "%":
        if b.val == 0 or (a.val == IntLow and b.val == -1):
          (false, 0'i64)
        else:
          (true, a.val mod b.val)
      of "bitand":
        if a.val < 0 and b.val < 0: (false, 0'i64)
        else: (true, a.val and b.val)
      of "bitor":
        if a.val < 0 or b.val < 0: (false, 0'i64)
        else: (true, a.val or b.val)
      of "bitxor":
        if a.val < 0 or b.val < 0: (false, 0'i64)
        else: (true, a.val xor b.val)
      of "shl":
        if a.val < 0 or b.val < 0 or b.val > 62 or a.val > (IntHigh shr b.val):
          (false, 0'i64)
        else:
          (true, a.val shl b.val)
      of "shr":
        if a.val < 0 or b.val < 0 or b.val > 63:
          (false, 0'i64)
        else:
          (true, a.val shr b.val)
      else: (false, 0'i64)
  else:
    (false, 0'i64)

proc factEligibleIdent(c: Ctx, e: Expr): bool =
  ## Can flow facts attach to this identifier here? Locals and parameters
  ## always qualify (mutable borrows are exclusive). A global qualifies when
  ## it is thread-owned (accessed by at most one thread) or when the lock
  ## that protects it is currently held — in both cases no other thread can
  ## change it between a test and a use.
  if e.kind != IdentExpr:
    return false
  case e.symKind
  of LocalSym:
    true
  of ParamSym:
    true
  of GlobalSym:
    if e.sval notin c.sharedProt:
      true # thread-owned (or never written): sequential here
    else:
      for l in c.heldLocks:
        if l in c.sharedProt[e.sval]:
          return true
      false
  else:
    false

proc factName(c: Ctx, e: Expr): string =
  ## The name an int flow fact can attach to (idents, fields, and indexed elements).
  if e.typ != nil and e.typ.kind == IntType:
    if e.kind == IdentExpr and c.factEligibleIdent(e):
      return e.sval
    if e.kind == IndexExpr:
      return c.stablePathName(e)
    if e.kind == FieldExpr and not e.isOptOk and
        e.kids[0].typ != nil and e.kids[0].typ.kind == ObjectType:
      return c.stablePathName(e)
  ""


proc lenPathName(c: Ctx, e: Expr): string =
  ## "s.len" when e reads the length of a factable seq/string variable.
  if e.kind == FieldExpr and e.sval == "len" and
      e.kids[0].typ != nil and
      e.kids[0].typ.kind in {SeqType, StringType, SetType, QueueType,
        DenseMapType, SparseMapType}:
    let path = c.stablePathName(e.kids[0])
    if path != "":
      return path & ".len"
  ""

proc capPathName(c: Ctx, e: Expr): string =
  ## Names a dynamic container's capacity for a guarded foreign call.
  if e.kind == FieldExpr and e.sval == "cap" and
      e.kids[0].typ != nil and e.kids[0].typ.dynamic:
    let path = c.stablePathName(e.kids[0])
    if path != "":
      return path & ".cap"
  ""

proc capCountKey(c: Ctx, buffer, count: Expr): string =
  ## Names a proven count <= capacity relationship for two stable values.
  if count.kind != IdentExpr or c.factName(count) == "":
    return ""
  let path = c.stablePathName(buffer)
  if path == "":
    return ""
  path & "@cap@" & count.sval

proc stablePathName(c: Ctx, e: Expr): string =
  ## A provable name: an eligible ident, or a pure field chain on one
  ## ("p.fix"). Indexed paths have no stable name.
  case e.kind
  of IdentExpr:
    if c.factEligibleIdent(e): e.sval else: ""
  of UnionProjectExpr:
    c.stablePathName(e.kids[0])
  of IndexExpr:
    let
      inner = c.stablePathName(e.kids[0])
      index = c.tryConstEval(e.kids[1])
    if inner != "" and index.known and
        e.kids[0].typ.kind in {ArrayType, SeqType, StringType}:
      inner & ".[" & $index.val & "]"
    elif inner != "" and e.kids[1].kind == IdentExpr and
        c.factEligibleIdent(e.kids[1]) and
        e.kids[0].typ.kind in {ArrayType, SeqType, StringType}:
      inner & ".[@" & e.kids[1].sval & "]"
    else:
      ""
  of FieldExpr:
    let inner = c.stablePathName(e.kids[0])
    if inner != "" and not e.isOptOk: inner & "." & e.sval else: ""
  else:
    ""

proc indexOffsetExpr(c: Ctx, index: Expr): tuple[name: string, offset: int64, ok: bool] =
  ## Matches `path`, `path + const`, `const + path`, or `path - const`
  ## where `path` is a fact-eligible local variable or struct field path (`f.pos`).
  let direct = c.stablePathName(index)
  if direct != "":
    return (direct, 0'i64, true)
  if index.kind == BinExpr and index.sval in ["+", "-"]:
    let lp = c.stablePathName(index.kids[0])
    if lp != "":
      let rc = c.tryConstEval(index.kids[1])
      if rc.known:
        if index.sval == "+":
          return (lp, rc.val, true)
        elif rc.val != IntLow:
          return (lp, -rc.val, true)
    elif index.sval == "+":
      let rp = c.stablePathName(index.kids[1])
      if rp != "":
        let lc = c.tryConstEval(index.kids[0])
        if lc.known:
          return (rp, lc.val, true)
  ("", 0'i64, false)

proc resolveLenTarget(c: Ctx, e: Expr): tuple[path: string, offset: int64, ok: bool] =
  ## Matches `s.len`, a cached `let n = s.len`, or `(<lenTarget>) -/+ const`.
  if e == nil:
    return ("", 0'i64, false)
  if e.kind == FieldExpr and e.sval == "len" and e.kids[0].typ != nil and
      e.kids[0].typ.kind in {SeqType, StringType}:
    let p = c.stablePathName(e.kids[0])
    if p != "":
      return (p, 0'i64, true)
  if e.kind == IdentExpr and c.factEligibleIdent(e):
    let prefix = "@lenAlias@" & e.sval & "@"
    for k in c.facts.keys:
      if k.startsWith(prefix):
        return (k[prefix.len .. ^1], 0'i64, true)
  if e.kind == BinExpr and e.sval in ["+", "-"]:
    let lt = c.resolveLenTarget(e.kids[0])
    if lt.ok:
      let rc = c.tryConstEval(e.kids[1])
      if rc.known:
        if e.sval == "+":
          let s = satAdd(lt.offset, rc.val)
          if not s.ov:
            return (lt.path, s.v, true)
        else:
          let s = satSub(lt.offset, rc.val)
          if not s.ov:
            return (lt.path, s.v, true)
  ("", 0'i64, false)

proc recordIndexFact(c: var Ctx, path: string, index: Expr, extraShift: int64 = 0) =
  let lin = c.indexOffsetExpr(index)
  if lin.ok:
    let off = satAdd(lin.offset, extraShift)
    if not off.ov:
      let key =
        if off.v == 0: path & "@index@" & lin.name
        elif off.v > 0: path & "@index@" & lin.name & "@+" & $off.v
        else: path & "@index@" & lin.name & "@-" & $(-off.v)
      c.facts[key] = Fact(lo: 1, hi: 1)
  elif extraShift == 0:
    let constant = c.tryConstEval(index)
    if constant.known:
      c.facts[path & "@index=" & $constant.val] = Fact(lo: 1, hi: 1)

proc clearIndexFacts(c: var Ctx, base: Expr) =
  let path = c.stablePathName(base)
  if path == "":
    return
  let prefix = path & "@index"
  var stale: seq[string]
  for fk in c.facts.keys:
    if fk.startsWith(prefix):
      stale.add fk
  for fk in stale:
    c.facts.del fk

proc indexFactKey(c: Ctx, base, index: Expr): string =
  ## Index predicates retain the owner path and the index dependency.
  let path = c.stablePathName(base)
  if path == "":
    return ""
  let constant = c.tryConstEval(index)
  if constant.known:
    return path & "@index=" & $constant.val
  let lin = c.indexOffsetExpr(index)
  if lin.ok:
    if lin.offset == 0:
      return path & "@index@" & lin.name
    elif lin.offset > 0:
      return path & "@index@" & lin.name & "@+" & $lin.offset
    else:
      return path & "@index@" & lin.name & "@-" & $(-lin.offset)
  ""

proc callBounds(c: Ctx, e: Expr, name = ""): seq[Expr]

proc hasIndexFact(c: Ctx, base, index: Expr): bool =
  ## True when `index < base.len` is proven by flow facts or structure.
  let path = c.stablePathName(base)
  if path == "":
    return false
  let key = c.indexFactKey(base, index)
  if key != "" and key in c.facts:
    return true
  if index.kind == CallExpr:
    # xs[min(i, xs.len - 1)] is below the length when either argument is.
    for bound in c.callBounds(index):
      if c.hasIndexFact(base, bound):
        return true
  # `base.len - k` for constant k >= 1 is always strictly below `base.len`.
  if index.kind == BinExpr and index.sval == "-" and
      index.kids[0].kind == FieldExpr and index.kids[0].sval == "len" and
      c.stablePathName(index.kids[0].kids[0]) == path:
    let k = c.tryConstEval(index.kids[1])
    if k.known and k.val >= 1:
      return true
  # If `id + m < base.len` is proven, then `id + offset < base.len` for offset <= m.
  let lin = c.indexOffsetExpr(index)
  if lin.ok:
    let prefix = path & "@index@" & lin.name
    if lin.offset <= 0 and prefix in c.facts:
      return true
    let plusPrefix = prefix & "@+"
    for k in c.facts.keys:
      if k.startsWith(plusPrefix):
        try:
          let m = parseBiggestInt(k[plusPrefix.len .. ^1])
          if lin.offset <= m:
            return true
        except ValueError:
          discard
  false

proc sumFactKey(a, b: string): string =
  if a <= b: a & "@sum@" & b else: b & "@sum@" & a

proc prodFactKey(a, b: string): string =
  if a <= b: a & "@prod@" & b else: b & "@prod@" & a

proc mapFactKey(c: Ctx, m: Expr, k: Expr): string =
  ## The containment-predicate key "m@k" for a stable map/key pair, or ""
  ## when either side cannot carry a fact.
  let mp = c.stablePathName(m)
  if mp == "":
    return ""
  let kv = c.tryConstEval(k)
  if kv.known:
    return mp & "@=" & $kv.val
  if k.kind == StrExpr:
    return mp & "@=s" & k.sval
  if k.kind == IdentExpr and c.factEligibleIdent(k):
    return mp & "@" & k.sval
  ""

proc factOrLenName(c: Ctx, e: Expr): string =
  result = c.factName(e)
  if result == "":
    result = c.lenPathName(e)
  if result == "":
    result = c.capPathName(e)

proc optTokenDepends(token, name: string): bool =
  token == name or token.startsWith(name & ".") or ("[@" & name & "]") in token

proc optKeyDepends(key, name: string): bool =
  if not key.startsWith("@opt@"):
    return false
  let bar = key.find('|')
  if bar < 0:
    return false
  for token in key[bar + 1 .. ^1].split('|'):
    if optTokenDepends(token, name):
      return true
  false

proc optDiffKey(a, b: string): string =
  "@opt@diff|" & a & "|" & b

proc optSumDiffKey(a, b, cName: string): string =
  if a <= b: "@opt@sumdiff|" & a & "|" & b & "|" & cName
  else: "@opt@sumdiff|" & b & "|" & a & "|" & cName

proc refineOptFact(c: var Ctx, key: string, lo = IntLow, hi = IntHigh,
    nz = false) =
  var d = c.facts.getOrDefault(key, fullFact())
  d.lo = max(d.lo, lo)
  d.hi = min(d.hi, hi)
  if nz or d.lo > 0 or d.hi < 0:
    d.notZero = true
  c.facts[key] = d

proc setOptPairDiff(c: var Ctx, a, b: string, lo = IntLow, hi = IntHigh,
    nz = false) =
  if a == "" or b == "" or a == b:
    return
  c.refineOptFact(optDiffKey(a, b), lo, hi, nz)
  let negLo = if hi == IntHigh: IntLow elif hi == IntLow: IntHigh else: -hi
  let negHi = if lo == IntLow: IntHigh elif lo == IntHigh: IntLow else: -lo
  c.refineOptFact(optDiffKey(b, a), negLo, negHi, nz)

proc dropFacts(c: var Ctx, writes: openArray[Place],
    keep: openArray[string] = [], prefix = "")

proc delFacts(c: var Ctx, name: string) =
  ## Forget everything about a variable: its own fact, its length fact,
  ## and any containment predicates it appears in (either side).
  if c.cur != nil and c.cur.aliases.len > 0:
    c.dropFacts([name.split('.')]) # Also the other names of this storage.
  c.facts.del name
  c.facts.del name & ".len"
  c.facts.del name & ".cap"
  var stale: seq[string]
  for k in c.facts.keys:
    if optKeyDepends(k, name) or
        k.startsWith(name & "@") or k.startsWith(name & ".") or
        k.endsWith("@" & name) or ("@" & name & "]") in k or
        ("@" & name & "@") in k or ("@" & name & ".") in k or
        ("@diff@" & name) in k or ("@sum@" & name) in k or
        ("@prod@" & name) in k:
      stale.add k
  for k in stale:
    c.facts.del k

proc flipCmp(op: string): string =
  case op
  of "<": ">"
  of "<=": ">="
  of ">": "<"
  of ">=": "<="
  else: op

proc negateCmp(op: string): string =
  case op
  of "==": "!="
  of "!=": "=="
  of "<": ">="
  of "<=": ">"
  of ">": "<="
  of ">=": "<"
  else: op

proc linearFactExpr(c: Ctx, e: Expr): tuple[name: string, offset: int64, ok: bool] =
  let n = c.factOrLenName(e)
  if n != "":
    return (n, 0'i64, true)
  if e.kind == BinExpr and e.sval in ["+", "-"]:
    let ln = c.factOrLenName(e.kids[0])
    let rc = c.tryConstEval(e.kids[1])
    if ln != "" and rc.known:
      if e.sval == "+":
        return (ln, rc.val, true)
      elif rc.val != IntLow:
        return (ln, -rc.val, true)
    let lc = c.tryConstEval(e.kids[0])
    let rn = c.factOrLenName(e.kids[1])
    if e.sval == "+" and rn != "" and lc.known:
      return (rn, lc.val, true)
  ("", 0'i64, false)

proc cmpFact(c: Ctx, e: Expr): tuple[name: string, op: string, k: int64] =
  ## Normalize a comparison to (localName op constant); name is "" otherwise.
  result = ("", "", 0'i64)
  if e.kind != BinExpr or e.sval notin ["==", "!=", "<", "<=", ">", ">="]:
    return
  let lc = c.tryConstEval(e.kids[0])
  let rc = c.tryConstEval(e.kids[1])
  let ll = c.linearFactExpr(e.kids[0])
  let rl = c.linearFactExpr(e.kids[1])
  if ll.ok and rc.known:
    let adj = satSub(rc.val, ll.offset)
    if not adj.ov:
      result = (ll.name, e.sval, adj.v)
  elif rl.ok and lc.known:
    let adj = satSub(lc.val, rl.offset)
    if not adj.ov:
      result = (rl.name, flipCmp(e.sval), adj.v)

proc applyCmpFact(c: var Ctx, name, op: string, k: int64) =
  var f = c.curFact(name)
  case op
  of "<": f.hi = min(f.hi, satSub(k, 1).v)
  of "<=": f.hi = min(f.hi, k)
  of ">": f.lo = max(f.lo, satAdd(k, 1).v)
  of ">=": f.lo = max(f.lo, k)
  of "==":
    f.lo = max(f.lo, k)
    f.hi = min(f.hi, k)
  of "!=":
    if k == 0:
      f.notZero = true
    if k == f.lo and f.lo < f.hi:
      f.lo = satAdd(f.lo, 1).v
    if k == f.hi and f.lo < f.hi:
      f.hi = satSub(f.hi, 1).v
  else:
    discard
  if f.lo > 0 or f.hi < 0:
    f.notZero = true
  c.facts[name] = f

proc collectAssignedExpr(c: Ctx, e: Expr, s: var HashSet[string])
proc applyCaseFacts(c: var Ctx, facts: CaseFacts, negated: bool)

proc addCondFacts(c: var Ctx, e: Expr, negated = false) =
  ## Record what is proven when `e` is true (or false, if negated).
  if e.caseFacts != nil:
    c.applyCaseFacts(e.caseFacts, negated)
    return
  if e.kind == BinExpr and e.sval in ["==", "!="] and
      e.kids[0].kind == TypeIdExpr and e.kids[1].kind == TypeIdExpr:
    var touched: HashSet[string]
    c.collectAssignedExpr(e, touched)
    if touched.len > 0:
      return
    var left = e.kids[0]
    var right = e.kids[1]
    if left.kids.len == 0 and right.kids.len > 0:
      swap(left, right)
    if left.kids.len > 0 and right.ival != 0:
      var value = left.kids[0]
      if value.kind == UnionProjectExpr:
        value = value.kids[0]
      if value.typ != nil and value.typ.kind == UnionType:
        let path = c.stablePathName(value)
        if path != "":
          let equal = (e.sval == "==") != negated
          for member in value.typ.members:
            if (member.typeId != right.ival) == equal:
              c.facts[path & "@union" & $member.typeId] = Fact(lo: 1, hi: 1)
    return
  if e.kind == NotExpr:
    c.addCondFacts(e.kids[0], not negated)
    return
  if e.kind == MethodExpr and e.sval in ["reserve", "resize"] and
      not negated and e.kids.len == 2 and e.kids[0].typ.dynamic:
    let path = c.stablePathName(e.kids[0])
    if path != "":
      let size = exprFact(e.kids[1])
      let old = c.curFact(path & ".cap")
      let lo = if e.sval == "reserve": max(old.lo, size.lo)
        else: size.lo
      c.facts[path & ".cap"] = Fact(lo: lo, hi: IntHigh)
      let key = c.capCountKey(e.kids[0], e.kids[1])
      if key != "":
        c.facts[key] = Fact(lo: 1, hi: 1)
  if e.kind == FieldExpr and e.isOptOk and not negated:
    let pn = c.stablePathName(e.kids[0])
    if pn != "":
      c.facts[pn & "@ok"] = Fact(lo: 1, hi: 1)
    return
  if e.kind == MethodExpr and e.sval == "contains" and not negated and
      e.kids.len == 2 and e.kids[0].typ.kind in
      {DenseMapType, SparseMapType}:
    let key = c.mapFactKey(e.kids[0], e.kids[1])
    if key != "":
      c.facts[key] = Fact(lo: 1, hi: 1)
    return
  if e.kind == MethodExpr and e.kids[0].typ != nil and
      e.kids[0].typ.dynamic and not negated:
    let base = c.stablePathName(e.kids[0])
    if base != "" and e.sval in ["resize", "setLen"]:
      c.facts[base & ".len"] = exprFact(e.kids[1])
      let targetName = c.factOrLenName(e.kids[1])
      if targetName != "":
        c.setOptPairDiff(base & ".len", targetName, lo = 0, hi = 0)
    return
  if e.kind == CallExpr and e.sval in ["@in", "@in<"] and not negated:
    # Exactly the facts of `x >= lo and x <= hi`.
    var touched: HashSet[string]
    c.collectAssignedExpr(e, touched)
    if touched.len == 0:
      c.addCondFacts(Expr(kind: BinExpr, line: e.line, sval: ">=",
        kids: @[e.kids[0], e.kids[1]]))
      c.addCondFacts(Expr(kind: BinExpr, line: e.line,
        sval: (if e.sval == "@in": "<=" else: "<"),
        kids: @[e.kids[0], e.kids[2]]))
    return
  if e.kind != BinExpr:
    return
  if not negated and e.sval == "and":
    c.addCondFacts(e.kids[0])
    var touched: HashSet[string]
    c.collectAssignedExpr(e.kids[1], touched)
    for name in touched:
      c.delFacts name
    c.addCondFacts(e.kids[1])
    return
  if negated and e.sval == "or":
    c.addCondFacts(e.kids[0], true)
    var touched: HashSet[string]
    c.collectAssignedExpr(e.kids[1], touched)
    for name in touched:
      c.delFacts name
    c.addCondFacts(e.kids[1], true)
    return
  # A comparison that mutates an operand cannot refine its current value.
  var touched: HashSet[string]
  c.collectAssignedExpr(e, touched)
  if touched.len > 0:
    return
  var left = e.kids[0]
  var right = e.kids[1]
  var relation = if negated: negateCmp(e.sval) else: e.sval
  if relation in ["<=", "<"]:
    if right.kind == FieldExpr and right.sval == "cap":
      let key = c.capCountKey(right.kids[0], left)
      if key != "":
        c.facts[key] = Fact(lo: 1, hi: 1)
  elif relation in [">=", ">"]:
    if left.kind == FieldExpr and left.sval == "cap":
      let key = c.capCountKey(left.kids[0], right)
      if key != "":
        c.facts[key] = Fact(lo: 1, hi: 1)
  if relation == ">":
    swap(left, right)
    relation = "<"
  elif relation == ">=":
    swap(left, right)
    relation = "<="
  if relation in ["<", "<="]:
    let lt = c.resolveLenTarget(right)
    if lt.ok and lt.offset <= 0:
      if relation == "<":
        let maxShift = min(-lt.offset, 4'i64)
        for sh in 0'i64 .. maxShift:
          c.recordIndexFact(lt.path, left, sh)
        # The furthest offset also proves every offset before it.
        if maxShift == 4:
          c.recordIndexFact(lt.path, left, -lt.offset)
      elif lt.offset == 0:
        c.recordIndexFact(lt.path, left, -1)
      else:
        let maxShift = min(-lt.offset - 1, 4'i64)
        for sh in 0'i64 .. maxShift:
          c.recordIndexFact(lt.path, left, sh)
        if maxShift == 4:
          c.recordIndexFact(lt.path, left, -lt.offset - 1)
  # Record relational difference bounds between two fact-eligible values
  # (e.g., `c >= w` proves `c - w >= 0`).
  let
    ln = c.factOrLenName(left)
    rn = c.factOrLenName(right)
  if ln != "" and rn != "" and ln != rn:
    proc refineDiff(c: var Ctx, key: string, lo = IntLow, hi = IntHigh,
        nz = false) =
      var d = c.facts.getOrDefault(key, fullFact())
      d.lo = max(d.lo, lo)
      d.hi = min(d.hi, hi)
      if nz or d.lo > 0 or d.hi < 0:
        d.notZero = true
      c.facts[key] = d
    case relation
    of ">=":
      c.refineDiff(ln & "@diff@" & rn, lo = 0)
      c.refineDiff(rn & "@diff@" & ln, hi = 0)
    of ">":
      c.refineDiff(ln & "@diff@" & rn, lo = 1, nz = true)
      c.refineDiff(rn & "@diff@" & ln, hi = -1, nz = true)
    of "<=":
      c.refineDiff(rn & "@diff@" & ln, lo = 0)
      c.refineDiff(ln & "@diff@" & rn, hi = 0)
    of "<":
      c.refineDiff(rn & "@diff@" & ln, lo = 1, nz = true)
      c.refineDiff(ln & "@diff@" & rn, hi = -1, nz = true)
    of "==":
      c.refineDiff(ln & "@diff@" & rn, lo = 0, hi = 0)
      c.refineDiff(rn & "@diff@" & ln, lo = 0, hi = 0)
    of "!=":
      c.refineDiff(ln & "@diff@" & rn, nz = true)
      c.refineDiff(rn & "@diff@" & ln, nz = true)
    else:
      discard
  # Propagate endpoint bounds for two-variable and linear comparisons
  # (e.g., `cur < target` narrows `cur.hi <= target.hi - 1` and `target.lo >= cur.lo + 1`).
  if relation in ["<", "<=", ">", ">=", "=="]:
    let
      ll = c.linearFactExpr(left)
      rl = c.linearFactExpr(right)
      efL = exprFact(left)
      efR = exprFact(right)
      cfL = if ln != "": c.curFact(ln) else: efL
      cfR = if rn != "": c.curFact(rn) else: efR
      lf = Fact(lo: max(cfL.lo, efL.lo), hi: min(cfL.hi, efL.hi),
        notZero: cfL.notZero or efL.notZero)
      rf = Fact(lo: max(cfR.lo, efR.lo), hi: min(cfR.hi, efR.hi),
        notZero: cfR.notZero or efR.notZero)
    if ll.ok and not c.tryConstEval(right).known:
      case relation
      of "<", "<=":
        let adj = satSub(rf.hi, ll.offset)
        if not adj.ov:
          c.applyCmpFact(ll.name, relation, adj.v)
      of ">", ">=":
        let adj = satSub(rf.lo, ll.offset)
        if not adj.ov:
          c.applyCmpFact(ll.name, relation, adj.v)
      of "==":
        let adjLo = satSub(rf.lo, ll.offset)
        let adjHi = satSub(rf.hi, ll.offset)
        if not adjLo.ov:
          c.applyCmpFact(ll.name, ">=", adjLo.v)
        if not adjHi.ov:
          c.applyCmpFact(ll.name, "<=", adjHi.v)
      else:
        discard
    if rl.ok and not c.tryConstEval(left).known:
      let rev = flipCmp(relation)
      case rev
      of "<", "<=":
        let adj = satSub(lf.hi, rl.offset)
        if not adj.ov:
          c.applyCmpFact(rl.name, rev, adj.v)
      of ">", ">=":
        let adj = satSub(lf.lo, rl.offset)
        if not adj.ov:
          c.applyCmpFact(rl.name, rev, adj.v)
      of "==":
        let adjLo = satSub(lf.lo, rl.offset)
        let adjHi = satSub(lf.hi, rl.offset)
        if not adjLo.ov:
          c.applyCmpFact(rl.name, ">=", adjLo.v)
        if not adjHi.ov:
          c.applyCmpFact(rl.name, "<=", adjHi.v)
      else:
        discard
  # Record relational sum, difference, and product bounds:
  # - `a <= K - b` or `a + b <= K` proves `a + b <= K`
  # - `K + b <= a` (from `a >= K + b`) proves `a - b >= K`
  # - `a <= K / b` (with `a >= 0, b > 0, K >= 0`) proves `a * b <= K`
  proc extractConstMinusVar(c: Ctx, ex: Expr): tuple[ok: bool, k: int64, name: string] =
    if ex.kind == BinExpr and ex.sval == "-":
      let kc = c.tryConstEval(ex.kids[0])
      let vn = c.factOrLenName(ex.kids[1])
      if kc.known and vn != "":
        return (true, kc.val, vn)
    (false, 0'i64, "")
  proc extractConstPlusVar(c: Ctx, ex: Expr): tuple[ok: bool, k: int64, name: string] =
    if ex.kind == BinExpr and ex.sval == "+":
      let lc = c.tryConstEval(ex.kids[0])
      let rn2 = c.factOrLenName(ex.kids[1])
      if lc.known and rn2 != "":
        return (true, lc.val, rn2)
      let rc = c.tryConstEval(ex.kids[1])
      let ln2 = c.factOrLenName(ex.kids[0])
      if rc.known and ln2 != "":
        return (true, rc.val, ln2)
    (false, 0'i64, "")
  proc extractConstDivVar(c: Ctx, ex: Expr): tuple[ok: bool, k: int64, name: string] =
    if ex.kind == BinExpr and ex.sval == "/":
      let kc = c.tryConstEval(ex.kids[0])
      let vn = c.factOrLenName(ex.kids[1])
      if kc.known and kc.val >= 0 and vn != "" and exprFact(ex.kids[1]).lo > 0:
        return (true, kc.val, vn)
    (false, 0'i64, "")
  proc extractVarPlusVar(c: Ctx, ex: Expr): tuple[ok: bool, a, b: string] =
    if ex.kind == BinExpr and ex.sval == "+":
      let an = c.factOrLenName(ex.kids[0])
      let bn = c.factOrLenName(ex.kids[1])
      if an != "" and bn != "":
        return (true, an, bn)
    (false, "", "")
  if relation in ["<", "<=", ">", ">=", "==", "!="]:
    let rm = extractConstMinusVar(c, right)
    let lm = extractConstMinusVar(c, left)
    let rcp = extractConstPlusVar(c, right)
    let lcp = extractConstPlusVar(c, left)
    let rdiv = extractConstDivVar(c, right)
    let lp = extractVarPlusVar(c, left)
    let rp = extractVarPlusVar(c, right)
    let lc = c.tryConstEval(left)
    let rc = c.tryConstEval(right)
    if ln != "" and rm.ok:
      c.applyCmpFact(sumFactKey(ln, rm.name), relation, rm.k)
    elif rn != "" and lm.ok:
      c.applyCmpFact(sumFactKey(lm.name, rn), flipCmp(relation), lm.k)
    elif lp.ok and rc.known:
      c.applyCmpFact(sumFactKey(lp.a, lp.b), relation, rc.val)
    elif rp.ok and lc.known:
      c.applyCmpFact(sumFactKey(rp.a, rp.b), flipCmp(relation), lc.val)
    if rn != "" and lcp.ok:
      c.applyCmpFact(rn & "@diff@" & lcp.name, flipCmp(relation), lcp.k)
    elif ln != "" and rcp.ok:
      c.applyCmpFact(ln & "@diff@" & rcp.name, relation, rcp.k)
    if ln != "" and rdiv.ok and relation in ["<=", "<"] and exprFact(left).lo >= 0:
      c.applyCmpFact(prodFactKey(ln, rdiv.name), "<=", rdiv.k)
    let
      llOpt = c.linearFactExpr(left)
      rlOpt = c.linearFactExpr(right)
    if llOpt.ok and rlOpt.ok and llOpt.name != rlOpt.name:
      let delta = satSub(rlOpt.offset, llOpt.offset)
      if not delta.ov:
        case relation
        of "<":
          let bound = satSub(delta.v, 1)
          if not bound.ov:
            c.setOptPairDiff(llOpt.name, rlOpt.name, hi = bound.v,
              nz = bound.v < 0)
        of "<=":
          c.setOptPairDiff(llOpt.name, rlOpt.name, hi = delta.v)
        of ">":
          let bound = satAdd(delta.v, 1)
          if not bound.ov:
            c.setOptPairDiff(llOpt.name, rlOpt.name, lo = bound.v,
              nz = bound.v > 0)
        of ">=":
          c.setOptPairDiff(llOpt.name, rlOpt.name, lo = delta.v)
        of "==":
          c.setOptPairDiff(llOpt.name, rlOpt.name, lo = delta.v, hi = delta.v,
            nz = delta.v != 0)
        of "!=":
          if delta.v == 0:
            c.setOptPairDiff(llOpt.name, rlOpt.name, nz = true)
        else: discard
    if ln != "" and right.kind == BinExpr and right.sval == "-":
      let
        r0 = c.factOrLenName(right.kids[0])
        r1 = c.factOrLenName(right.kids[1])
      if r0 != "" and r1 != "":
        c.applyCmpFact(optSumDiffKey(ln, r1, r0), relation, 0)
    elif rn != "" and left.kind == BinExpr and left.sval == "-":
      let
        l0 = c.factOrLenName(left.kids[0])
        l1 = c.factOrLenName(left.kids[1])
      if l0 != "" and l1 != "":
        c.applyCmpFact(optSumDiffKey(rn, l1, l0), flipCmp(relation), 0)
    elif rn != "" and lp.ok:
      c.applyCmpFact(optSumDiffKey(lp.a, lp.b, rn), relation, 0)
    elif ln != "" and rp.ok:
      c.applyCmpFact(optSumDiffKey(rp.a, rp.b, ln), flipCmp(relation), 0)
  let f = c.cmpFact(e)
  if f.name == "":
    return
  let op = if negated: negateCmp(f.op) else: f.op
  c.applyCmpFact(f.name, op, f.k)

proc joinFacts(c: Ctx, tabs: seq[Table[string, Fact]]): Table[string, Fact] =
  ## The hull of the facts along several joining paths. A name missing on
  ## one path falls back to its declared range there.
  var names: HashSet[string]
  for t in tabs:
    for k in t.keys:
      names.incl k
  for n in names:
    if "@" in n:
      # Predicates and relational/indexed facts are kept only if proven
      # on every joining path.
      var everywhere = true
      for t in tabs:
        if n notin t:
          everywhere = false
      if everywhere:
        var f = tabs[0][n]
        for i in 1 ..< tabs.len:
          let g = tabs[i][n]
          f.lo = min(f.lo, g.lo)
          f.hi = max(f.hi, g.hi)
          f.notZero = f.notZero and g.notZero
        result[n] = f
      continue
    var
      f, declared: Fact
      hasDeclared = false
    for i in 0 ..< tabs.len:
      var g: Fact
      tabs[i].withValue(n, known):
        g = known
      do:
        # The declared range is fixed for this merge; resolve it only if
        # some path lacks the fact, and reuse it for other missing paths.
        if not hasDeclared:
          declared = c.declFactByName(n)
          hasDeclared = true
        g = declared
      if i == 0:
        f = g
      else:
        f.lo = min(f.lo, g.lo)
        f.hi = max(f.hi, g.hi)
        f.notZero = f.notZero and g.notZero
    result[n] = f

include checker_arguments

iterator possibleCalls(e: Expr): string =
  ## Before type checking, include potential property calls just like
  ## overloaded calls. Only a component update needs both accessors.
  if e.kind == CallExpr or (e.kind == MethodExpr and e.sval notin builtinMethods):
    yield e.sval
  elif e.kind == MethodExpr and e.dotHooks != nil:
    yield e.dotHooks.routine
  elif e.kind == FieldExpr and e.dotHooks != nil:
    if e.propertyUse != WriteProperty and e.dotHooks.getter != "":
      yield e.dotHooks.getter
    if e.propertyUse != ReadProperty and e.dotHooks.setter != "":
      yield e.dotHooks.setter

proc collectAssignedExpr(c: Ctx, e: Expr, s: var HashSet[string]) =
  if e.isNil:
    return
  if e.kind == MethodExpr and e.sval in mutMethods:
    let root = e.kids[0].rootIdent
    if root.kind == IdentExpr:
      s.incl root.sval
  if e.kind == CallExpr and e.sval == "swap":
    for arg in e.kids:
      let root = arg.rootIdent
      if root.kind == IdentExpr:
        s.incl root.sval
  for target in c.packTargets(e):
    let root = target.rootIdent
    if root.kind == IdentExpr:
      s.incl root.sval
  for call in e.possibleCalls:
    let callees = c.overloads.getOrDefault(call, @[call])
    for name in callees:
      let r = c.declaration(name)
      if r != nil:
        for i, arg in e.kids:
          let at = r.parameterIndex(e, i)
          if at >= 0 and r.params[at].isVar:
            let root = arg.rootIdent
            if root.kind == IdentExpr:
              s.incl root.sval
      if name in c.routineWrites:
        for g in c.routineWrites[name]:
          s.incl g
      if name in c.generics: c.collectPassedWrites(e, s)
  for k in e.kids:
    c.collectAssignedExpr(k, s)

proc directOptDiff(c: Ctx, a, b: string, found: var bool): Fact =
  result = fullFact()
  found = false
  if a == b:
    found = true
    return Fact(lo: 0, hi: 0)
  for key in [a & "@diff@" & b, optDiffKey(a, b)]:
    if key in c.facts:
      let d = c.facts[key]
      result.lo = max(result.lo, d.lo)
      result.hi = min(result.hi, d.hi)
      result.notZero = result.notZero or d.notZero or result.lo > 0 or result.hi < 0
      found = true

proc addOptDiff(a, b: Fact): Fact =
  let lo =
    if a.lo == IntLow or b.lo == IntLow: (v: IntLow, ov: true)
    else: satAdd(a.lo, b.lo)
  let hi =
    if a.hi == IntHigh or b.hi == IntHigh: (v: IntHigh, ov: true)
    else: satAdd(a.hi, b.hi)
  result.lo =
    if not lo.ov: lo.v
    elif a.lo > 0 and b.lo > 0: IntHigh
    else: IntLow
  result.hi =
    if not hi.ov: hi.v
    elif a.hi < 0 and b.hi < 0: IntLow
    else: IntHigh
  if result.lo > result.hi:
    return fullFact()
  result.notZero = result.lo > 0 or result.hi < 0

proc queryOptDiff(c: Ctx, a, b: string): Fact =
  if a == "" or b == "":
    return fullFact()
  if a == b:
    return Fact(lo: 0, hi: 0)
  var directFound = false
  result = c.directOptDiff(a, b, directFound)
  let sub = subF(c.curFact(a), c.curFact(b))
  if not sub.ov:
    result.lo = max(result.lo, sub.f.lo)
    result.hi = min(result.hi, sub.f.hi)
    if result.lo > 0 or result.hi < 0:
      result.notZero = true
  var
    outEdges: seq[tuple[mid: string, f: Fact]]
    inEdges: seq[tuple[mid: string, f: Fact]]
  let
    outOptPrefix = "@opt@diff|" & a & "|"
    outStdPrefix = a & "@diff@"
    inOptSuffix = "|" & b
    inStdSuffix = "@diff@" & b
  for k, f in c.facts:
    if k.startsWith(outOptPrefix):
      outEdges.add((k[outOptPrefix.len .. ^1], f))
    elif not k.startsWith("@") and k.startsWith(outStdPrefix):
      outEdges.add((k[outStdPrefix.len .. ^1], f))
    if k.startsWith("@opt@diff|") and k.endsWith(inOptSuffix):
      let mid = k["@opt@diff|".len ..< k.len - inOptSuffix.len]
      if "|" notin mid:
        inEdges.add((mid, f))
    elif not k.startsWith("@") and k.endsWith(inStdSuffix):
      let mid = k[0 ..< k.len - inStdSuffix.len]
      if "@" notin mid:
        inEdges.add((mid, f))
  for oe in outEdges:
    for ie in inEdges:
      if oe.mid == ie.mid:
        let s = addOptDiff(oe.f, ie.f)
        result.lo = max(result.lo, s.lo)
        result.hi = min(result.hi, s.hi)
      else:
        var midFound = false
        let mf = c.directOptDiff(oe.mid, ie.mid, midFound)
        if midFound:
          let s2 = addOptDiff(addOptDiff(oe.f, mf), ie.f)
          result.lo = max(result.lo, s2.lo)
          result.hi = min(result.hi, s2.hi)
  if result.lo > 0 or result.hi < 0:
    result.notZero = true

proc recordOptBindingFacts(c: var Ctx, name: string, init: Expr) =
  if name == "" or init.isNil:
    return
  if init.kind == CallExpr:
    # `let n = min(a, b)` also proves n <= a and n <= b.
    for bound in c.callBounds(init, name):
      c.addCondFacts(Expr(kind: BinExpr, line: init.line, sval: "<=",
        kids: @[Expr(kind: IdentExpr, sval: name, symKind: LocalSym,
          typ: intType(), rlo: init.rlo, rhi: init.rhi, rnz: init.rnz),
          bound]))
    return
  var touched: HashSet[string]
  c.collectAssignedExpr(init, touched)
  if touched.len > 0:
    return
  let lin = c.linearFactExpr(init)
  if lin.ok and lin.name != name and lin.offset != IntLow:
    c.setOptPairDiff(name, lin.name, lo = lin.offset, hi = lin.offset,
      nz = lin.offset != 0)
    return
  if init.kind == BinExpr and init.sval in ["+", "-"]:
    let
      an = c.factOrLenName(init.kids[0])
      bn = c.factOrLenName(init.kids[1])
      af = exprFact(init.kids[0])
      bf = exprFact(init.kids[1])
    if an == "" or bn == "":
      return
    if init.sval == "+":
      c.setOptPairDiff(name, an, lo = bf.lo, hi = bf.hi, nz = bf.notZero)
      c.setOptPairDiff(name, bn, lo = af.lo, hi = af.hi, nz = af.notZero)
      var derived: seq[tuple[target: string, lo, hi: int64, nz: bool]]
      for k, sf in c.facts:
        if not k.startsWith("@opt@sumdiff|"):
          continue
        let parts = k["@opt@sumdiff|".len .. ^1].split('|')
        if parts.len != 3:
          continue
        let
          u = parts[0]
          v = parts[1]
          target = parts[2]
        if (u == an and v == bn) or (u == bn and v == an):
          derived.add((target, sf.lo, sf.hi, sf.notZero))
        else:
          for pair in [(an, bn, u, v), (an, bn, v, u),
              (bn, an, u, v), (bn, an, v, u)]:
            if pair[0] == pair[2]:
              let d = c.queryOptDiff(pair[1], pair[3])
              if d.lo > IntLow or d.hi < IntHigh:
                let s = addOptDiff(d, sf)
                if s.lo > IntLow or s.hi < IntHigh:
                  derived.add((target, s.lo, s.hi, s.notZero))
      for item in derived:
        c.setOptPairDiff(name, item.target, lo = item.lo, hi = item.hi,
          nz = item.nz)
    else:
      c.setOptPairDiff(an, name, lo = bf.lo, hi = bf.hi, nz = bf.notZero)
      let
        negLo = if bf.hi == IntHigh or bf.hi == IntLow: IntLow else: -bf.hi
        negHi = if bf.lo == IntLow: IntHigh else: -bf.lo
        srcMinusAn = Fact(lo: negLo, hi: negHi, notZero: negLo > 0 or negHi < 0)
        anPrefix = "@opt@diff|" & an & "|"
      var subDerived: seq[tuple[target: string, lo, hi: int64, nz: bool]]
      for k, df in c.facts:
        if k.startsWith(anPrefix):
          let target = k[anPrefix.len .. ^1]
          if target != name and "|" notin target:
            let s = addOptDiff(srcMinusAn, df)
            if s.lo > IntLow or s.hi < IntHigh:
              subDerived.add((target, s.lo, s.hi, s.notZero))
      for item in subDerived:
        c.setOptPairDiff(name, item.target, lo = item.lo, hi = item.hi,
          nz = item.nz)
      let d = c.queryOptDiff(an, bn)
      if d.lo > IntLow or d.hi < IntHigh:
        c.refineOptFact("@opt@val|" & name, lo = d.lo, hi = d.hi,
          nz = d.notZero)

proc hasPathIndexFact(c: Ctx, path: string, index: Expr): bool =
  if path == "":
    return false
  let constant = c.tryConstEval(index)
  if constant.known and (path & "@index=" & $constant.val) in c.facts:
    return true
  let lin = c.indexOffsetExpr(index)
  if lin.ok:
    let key =
      if lin.offset == 0: path & "@index@" & lin.name
      elif lin.offset > 0: path & "@index@" & lin.name & "@+" & $lin.offset
      else: path & "@index@" & lin.name & "@-" & $(-lin.offset)
    if key in c.facts:
      return true
    let prefix = path & "@index@" & lin.name
    if lin.offset <= 0 and prefix in c.facts:
      return true
    let plusPrefix = prefix & "@+"
    for k in c.facts.keys:
      if k.startsWith(plusPrefix):
        try:
          let m = parseBiggestInt(k[plusPrefix.len .. ^1])
          if lin.offset <= m:
            return true
        except ValueError:
          discard
  false

proc recordProvenComparison(c: Ctx, e: Expr) =
  if e.isNil or e.kind != BinExpr or e.kids.len != 2:
    return
  var touched: HashSet[string]
  c.collectAssignedExpr(e, touched)
  if touched.len > 0:
    return
  let
    left = e.kids[0]
    right = e.kids[1]
    ln = c.factOrLenName(left)
    rn = c.factOrLenName(right)
  var
    af = exprFact(left)
    bf = exprFact(right)
  if ln != "" and ("@opt@val|" & ln) in c.facts:
    let vf = c.facts["@opt@val|" & ln]
    af.lo = max(af.lo, vf.lo)
    af.hi = min(af.hi, vf.hi)
    af.notZero = af.notZero or vf.notZero or af.lo > 0 or af.hi < 0
  if rn != "" and ("@opt@val|" & rn) in c.facts:
    let vf = c.facts["@opt@val|" & rn]
    bf.lo = max(bf.lo, vf.lo)
    bf.hi = min(bf.hi, vf.hi)
    bf.notZero = bf.notZero or vf.notZero or bf.lo > 0 or bf.hi < 0
  var yes, no = false
  proc evalRel(op: string, lo, hi: int64, nz: bool, yes, no: var bool) =
    case op
    of "<":
      if hi < 0: yes = true
      elif lo >= 0: no = true
    of "<=":
      if hi <= 0: yes = true
      elif lo > 0: no = true
    of ">":
      if lo > 0: yes = true
      elif hi <= 0: no = true
    of ">=":
      if lo >= 0: yes = true
      elif hi < 0: no = true
    of "==":
      if lo == 0 and hi == 0: yes = true
      elif hi < 0 or lo > 0 or nz: no = true
    of "!=":
      if hi < 0 or lo > 0 or nz: yes = true
      elif lo == 0 and hi == 0: no = true
    else: discard
  let sub = subF(af, bf)
  if not sub.ov:
    evalRel(e.sval, sub.f.lo, sub.f.hi,
      sub.f.lo > 0 or sub.f.hi < 0 or
        (af.notZero and bf.lo == 0 and bf.hi == 0) or
        (bf.notZero and af.lo == 0 and af.hi == 0), yes, no)
  else:
    case e.sval
    of "<":
      yes = af.hi < bf.lo
      no = af.lo >= bf.hi
    of "<=":
      yes = af.hi <= bf.lo
      no = af.lo > bf.hi
    of ">":
      yes = af.lo > bf.hi
      no = af.hi <= bf.lo
    of ">=":
      yes = af.lo >= bf.hi
      no = af.hi < bf.lo
    of "==":
      yes = af.lo == af.hi and bf.lo == bf.hi and af.lo == bf.lo
      no = af.hi < bf.lo or bf.hi < af.lo
    of "!=":
      no = af.lo == af.hi and bf.lo == bf.hi and af.lo == bf.lo
      yes = af.hi < bf.lo or bf.hi < af.lo
    else: discard
  if not (yes or no):
    let rlt = c.resolveLenTarget(right)
    if rlt.ok and rlt.offset == 0 and c.hasPathIndexFact(rlt.path, left):
      evalRel(e.sval, IntLow, -1, true, yes, no)
    let llt = c.resolveLenTarget(left)
    if not (yes or no) and llt.ok and llt.offset == 0 and
        c.hasPathIndexFact(llt.path, right):
      evalRel(e.sval, 1, IntHigh, true, yes, no)
  if not (yes or no):
    let
      ll = c.linearFactExpr(left)
      rl = c.linearFactExpr(right)
    if ll.ok and rl.ok:
      let
        d = c.queryOptDiff(ll.name, rl.name)
        off = satSub(ll.offset, rl.offset)
      if not off.ov and (d.lo > IntLow or d.hi < IntHigh or d.notZero):
        let
          lo = if d.lo == IntLow: (v: IntLow, ov: true) else: satAdd(d.lo, off.v)
          hi = if d.hi == IntHigh: (v: IntHigh, ov: true) else: satAdd(d.hi, off.v)
        let
          effLo = if lo.ov: IntLow else: lo.v
          effHi = if hi.ov: IntHigh else: hi.v
          effNz = effLo > 0 or effHi < 0 or (off.v == 0 and d.notZero)
        evalRel(e.sval, effLo, effHi, effNz, yes, no)
  if yes or no:
    e.provenBoolKnown = true
    e.provenBool = yes

proc collectAssigned(c: Ctx, body: seq[Stmt], s: var HashSet[string]) =
  ## Names a body might change: assignment targets, var arguments, and
  ## with targets. Facts about them cannot survive a loop iteration.
  for st in body:
    for e in [st.init, st.lhs, st.rhs, st.cond, st.lo, st.hi, st.value]:
      c.collectAssignedExpr(e, s)
    for a in st.args:
      c.collectAssignedExpr(a, s)
    if st.kind == AssignStmt:
      let root = st.lhs.rootIdent
      if root.kind == IdentExpr:
        s.incl root.sval
    if st.kind == WithStmt:
      s.incl st.name
      if st.name notin c.globals or c.globals[st.name].kind != LockType:
        # Resource entry and exit may change globals between iterations.
        for protocol in st.resourceHooks:
          for callee in c.overloads.getOrDefault(protocol, @[protocol]):
            for global in c.routineWrites.getOrDefault(callee):
              s.incl global
    c.collectAssigned(st.body, s)
    for br in st.elifs:
      c.collectAssignedExpr(br.cond, s)
      c.collectAssigned(br.body, s)
    c.collectAssigned(st.elseBody, s)

proc alwaysReturns(body: seq[Stmt]): bool =
  if body.len == 0:
    return false
  let s = body[^1]
  case s.kind
  of ReturnStmt:
    true
  of IfStmt:
    if s.elseBody.len == 0:
      return false
    for br in s.elifs:
      if not alwaysReturns(br.body):
        return false
    alwaysReturns(s.elseBody)
  of BlockStmt:
    alwaysReturns(s.body)
  else:
    false

proc alwaysExits(body: seq[Stmt]): bool =
  ## Does this body always leave the enclosing block (return, break, or continue)?
  body.len > 0 and (body[^1].kind in {ReturnStmt, BreakStmt, ContinueStmt} or
    alwaysReturns(body))

proc hasLoopBreak(body: seq[Stmt]): bool =
  ## Is there a break that targets the enclosing loop (not a nested one)?
  for st in body:
    case st.kind
    of BreakStmt:
      return true
    of WhileStmt, ForStmt, LoopStmt, ForEachStmt:
      # A break in there targets the inner loop, but not in a while's else.
      if hasLoopBreak(st.elseBody):
        return true
    of IfStmt:
      for br in st.elifs:
        if hasLoopBreak(br.body):
          return true
      if hasLoopBreak(st.elseBody):
        return true
    of WithStmt, BlockStmt:
      if hasLoopBreak(st.body):
        return true
    else:
      discard

## Accumulator Widening

proc containsIdent(e: Expr, v: string): bool =
  if e.isNil:
    return false
  if e.kind == IdentExpr and e.sval == v:
    return true
  for k in e.kids:
    if containsIdent(k, v):
      return true

proc dispatchKey(t: Typ): string =
  ## The "kind" of a first parameter or argument, for overload
  ## resolution: overloads of one name must differ in this, so a call
  ## picks its routine by what its first argument is. Coarse on
  ## purpose - ranges, capacities, and widths never take part.
  if t == nil or t.opt:
    return ""
  case t.kind
  of IntType: (if t.isEnum: t.name else: "an int")
  of FloatType: "a float"
  of BoolType: "a bool"
  of StringType, StringLitType: "a string"
  of CStringType: "a cstring"
  of ArrayType: "an array"
  of SeqType: "a seq"
  of QueueType: "a queue"
  of SetType: "a set"
  of DenseMapType, SparseMapType: "a table"
  of ObjectType, UnionType, OpaqueType:
    if t.genericName != "": t.genericName else: t.name
  of TypeVarType: "$T"
  else: ""

proc storedField(base: Typ, name: string): Typ =
  if base != nil and base.kind == ObjectType:
    for f in base.fields:
      if f.name == name: return f.typ

proc declTypeOf(c: Ctx, e: Expr): Typ =
  ## The type of a value expression from declarations only (no checking).
  case e.kind
  of IdentExpr:
    for i in countdown(c.scopes.len - 1, 0):
      if e.sval in c.scopes[i]:
        return c.scopes[i][e.sval].typ
    if e.sval in c.globals:
      return c.globals[e.sval]
    nil
  of IndexExpr:
    let b = c.declTypeOf(e.kids[0])
    if b != nil and b.kind == ArrayType: b.elem else: nil
  of FieldExpr:
    c.declTypeOf(e.kids[0]).storedField(e.sval)
  else:
    nil

proc declRangeCall(c: Ctx, e: Expr, loopVar: string, loopFact: Fact):
  tuple[ok: bool, f: Fact]
include checker_borrows

proc declFact(c: Ctx, e: Expr, loopVar: string, loopFact: Fact):
    tuple[ok: bool, f: Fact] =
  ## Interval of an expression from declared ranges, consts, and the loop
  ## variable only — no flow facts, so it is valid on every iteration.
  result = (false, fullFact())
  case e.kind
  of IntExpr:
    result = (true, Fact(lo: e.ival, hi: e.ival))
  of IdentExpr:
    if e.sval == loopVar:
      result = (true, loopFact)
    elif e.sval in c.consts:
      let v = c.consts[e.sval]
      result = (true, Fact(lo: v, hi: v))
    else:
      let t = c.declTypeOf(e)
      if t != nil and t.kind == IntType:
        result = (true, typeFact(t))
  of NegExpr:
    let a = c.declFact(e.kids[0], loopVar, loopFact)
    if a.ok:
      let l = satNeg(a.f.hi)
      let h = satNeg(a.f.lo)
      if not (l.ov or h.ov):
        result = (true, Fact(lo: l.v, hi: h.v))
  of BinExpr:
    let a = c.declFact(e.kids[0], loopVar, loopFact)
    let b = c.declFact(e.kids[1], loopVar, loopFact)
    if a.ok and b.ok:
      case e.sval
      of "+":
        let r = addF(a.f, b.f)
        if not r.ov: result = (true, r.f)
      of "-":
        let r = subF(a.f, b.f)
        if not r.ov: result = (true, r.f)
      of "*":
        let r = mulF(a.f, b.f)
        if not r.ov: result = (true, r.f)
      of "/", "%":
        if (b.f.lo > 0 or b.f.hi < 0) and
            not (a.f.lo == IntLow and b.f.lo <= -1 and b.f.hi >= -1):
          if e.sval == "/":
            result = (true, divF(a.f, b.f))
          else:
            result = (true, modF(a.f, b.f))
      else:
        discard
  of IndexExpr, FieldExpr:
    let t = c.declTypeOf(e)
    if t != nil and t.kind == IntType:
      result = (true, typeFact(t))
  of CallExpr:
    if e.sval in c.routineTab and e.sval notin c.overloads:
      let rt = c.routineTab[e.sval].ret
      if rt != nil and rt.kind == IntType:
        result = (true, typeFact(rt))
    else:
      result = c.declRangeCall(e, loopVar, loopFact)
  else:
    discard

proc accumWiden(c: Ctx, s: Stmt, assigned: HashSet[string],
    loopFact: Fact, entry: Table[string, Fact],
    trips: int64): Table[string, Fact] =
  ## Induction for accumulators in a counted for loop: a local assigned
  ## ONLY as v = v + e / v = v - e (e independent of v, not inside a
  ## nested loop) keeps a widened fact instead of losing everything:
  ## its entry value plus trips * the per-iteration delta. Inside the
  ## body at most trips - 1 additions have run, so callers pass a
  ## smaller bound for the in-body fact than for the after-loop fact.
  ## Negative trips mean a finite count that may not fit an int64.
  for candidate in assigned:
    let v = candidate
    var declTyp: Typ = nil
    for i in countdown(c.scopes.len - 1, 0):
      if v in c.scopes[i]:
        if c.scopes[i][v].kind == LocalSym:
          declTyp = c.scopes[i][v].typ
        break
    if declTyp == nil or declTyp.kind != IntType:
      continue
    var sites: seq[tuple[sign: int, e: Expr]]
    var ok = true

    # Pass c along. Capturing it would copy the checker's whole state.
    proc walk(c: Ctx, body: seq[Stmt], nested: bool) =
      for st in body:
        var touched: HashSet[string]
        for e in [st.init, st.lhs, st.rhs, st.cond, st.lo, st.hi, st.value]:
          c.collectAssignedExpr(e, touched)
        for a in st.args:
          c.collectAssignedExpr(a, touched)
        for br in st.elifs:
          c.collectAssignedExpr(br.cond, touched)
        if v in touched or (st.kind == WithStmt and st.name == v):
          ok = false
        if st.kind == AssignStmt and st.lhs.kind == IdentExpr and st.lhs.sval == v:
          if nested:
            ok = false
          else:
            let r = st.rhs
            if r.kind == BinExpr and r.sval in ["+", "-"] and
                r.kids[0].kind == IdentExpr and r.kids[0].sval == v and
                not containsIdent(r.kids[1], v):
              sites.add (sign: (if r.sval == "+": 1 else: -1), e: r.kids[1])
            else:
              ok = false
        let deeper = nested or st.kind in {WhileStmt, ForStmt, LoopStmt, ForEachStmt}
        walk(c, st.body, deeper)
        for br in st.elifs:
          walk(c, br.body, deeper)
        walk(c, st.elseBody, deeper)

    walk(c, s.body, false)
    if not ok or sites.len == 0:
      continue
    # Per-iteration delta: each site runs at most once per iteration.
    var dLo = 0'i64
    var dHi = 0'i64
    var dLoOverflow = false
    var dHiOverflow = false
    var good = true
    for site in sites:
      let r = c.declFact(site.e, s.name, loopFact)
      if not r.ok:
        good = false
        break
      var lo = r.f.lo
      var hi = r.f.hi
      if site.sign < 0:
        let nl = satNeg(hi)
        let nh = satNeg(lo)
        if nl.ov or nh.ov:
          good = false
          break
        lo = nl.v
        hi = nh.v
      let
        lowerStep = satAdd(dLo, min(0'i64, lo))
        upperStep = satAdd(dHi, max(0'i64, hi))
      dLoOverflow = dLoOverflow or lowerStep.ov
      dHiOverflow = dHiOverflow or upperStep.ov
      dLo = lowerStep.v
      dHi = upperStep.v
    if not good:
      continue
    # Saturation only widens the interval, which stays sound; the declared
    # range is an invariant, so the intersection is sound and tighter.
    let v0 = entry.getOrDefault(v, c.declFactByName(v))
    let dt = typeFact(declTyp)
    let
      known = max(trips, 0)
      lowerDelta = satMul(known, dLo)
      upperDelta = satMul(known, dHi)
      lower = if (trips > 0 and dLoOverflow) or lowerDelta.ov or
          (trips < 0 and dLo < 0): IntLow
        else: satAdd(v0.lo, lowerDelta.v).v
      upper = if (trips > 0 and dHiOverflow) or upperDelta.ov or
          (trips < 0 and dHi > 0): IntHigh
        else: satAdd(v0.hi, upperDelta.v).v
    result[v] = Fact(lo: max(lower, dt.lo), hi: min(upper, dt.hi))

include checker_loops

## Range Compatibility

proc typeRangeEq(a, b: Typ): bool =
  if a != nil and b != nil and (a.width != b.width): return false
  ## Exact range match, required for var parameters (writes flow both ways).
  if a.kind != b.kind or a.dynamic != b.dynamic:
    return false
  case a.kind
  of IntType: a.rlo == b.rlo and a.rhi == b.rhi
  of ArrayType, SeqType, QueueType: a.len == b.len and typeRangeEq(a.elem, b.elem)
  of DenseMapType: typeRangeEq(a.val, b.val)
  of SparseMapType: a.len == b.len and typeRangeEq(a.elem, b.elem) and
    typeRangeEq(a.val, b.val)
  else: true

proc typeRangeFits(a, b: Typ): bool =
  ## a is usable where b is expected read-only (a's ranges inside b's).
  if a.kind != b.kind or a.dynamic != b.dynamic:
    return false
  case a.kind
  of IntType: a.rlo >= b.rlo and a.rhi <= b.rhi
  of ArrayType, SeqType, QueueType: a.len == b.len and typeRangeFits(a.elem, b.elem)
  of DenseMapType: typeRangeFits(a.val, b.val)
  of SparseMapType: a.len == b.len and typeRangeFits(a.elem, b.elem) and
    typeRangeFits(a.val, b.val)
  else: true

proc markConsumedOwner(e: Expr) =
  ## Marks an owned rvalue as claimed by its destination owner.
  if e.isNil or not hasOwned(e.typ):
    return
  e.consumedOwner = true
  if e.kind == UnionProjectExpr and e.kids.len > 0:
    markConsumedOwner(e.kids[0])

proc freshOwnedValue(e: Expr): bool =
  ## Allows construction and return transfer of owners while forbidding copies.
  if not hasOwned(e.typ):
    return true
  if e.freshHostValue:
    return true
  if e.typ.kind == CStringType:
    return e.kind == NoneExpr or
      (e.typ.opt and e.kind in {MethodExpr, FieldExpr} and
        e.sval == "toCString")
  case e.kind
  of NoneExpr:
    true
  of IdentExpr:
    e.movedLocal
  of UnionProjectExpr, UnionWrapExpr:
    freshOwnedValue(e.kids[0])
  of ObjectExpr, ArrayExpr:
    for child in e.kids:
      if not freshOwnedValue(child):
        return false
    true
  of CallExpr:
    true
  of MethodExpr, FieldExpr:
    e.sval == "pop" and e.kids.len > 0 and e.kids[0].typ != nil and
      e.kids[0].typ.kind == SeqType and e.kids[0].typ.dynamic
  else:
    false

proc checkCopyRange(e: Expr, target: Typ) =
  ## Copied payloads must preserve ranges; plain ints use flow facts instead.
  if (target.opt or target.kind != IntType) and
      not typeRangeFits(e.typ, target):
    err(e.sourceStart, "cannot copy: ranges of " & $e.typ &
      " do not fit " & $target)

proc zeroOk(t: Typ): bool =
  ## Can this type be zero-initialized without violating a range?
  if t.opt:
    return true # zero-init means none
  case t.kind
  of CStringType: false
  of IntType: true
  of ArrayType: zeroOk(t.elem)
  of ObjectType:
    for f in t.fields:
      if not zeroOk(f.typ):
        return false
    true
  of UnionType:
    t.members.len > 0 and zeroOk(t.members[0])
  else: true

proc rejectOwnerEffects(c: Ctx, owner, expr: Expr, borrowedView = false) =
  ## An evaluated address must stay valid while later expressions run.
  let root = owner.rootIdent
  if root.kind != IdentExpr or (not hasOwned(root.typ) and
      root.typ.kind != UnionType and not borrowedView):
    return
  var touched: HashSet[string]
  c.collectAssignedExpr(expr, touched)
  var reached = root.sval in touched
  if not reached and c.cur.aliases.len > 0:
    for name in touched:
      reached = reached or c.mayOverlap(@[name], c.placeOf(owner))
  if reached:
    err(expr.line, "cannot modify '" & root.sval &
      "' while an argument or element of its allocation is borrowed")

proc checkDynamicMethod(c: var Ctx, e: Expr, bt: Typ): Typ =
  ## Growable operations are fallible boundaries on caller-owned storage.
  let count = e.kids.len - 1
  let root = e.kids[0].rootIdent
  let path = c.stablePathName(e.kids[0])
  let key = if path != "": path & ".len" else: ""
  let length = if key != "": c.curFact(key) else: Fact(lo: 0, hi: IntHigh)
  if e.sval in mutMethods:
    if c.cur.kind == FuncRoutine:
      err(e.line, "growable storage can only be mutated in a proc or thread")
    let keepOptOk = e.kids[0].unwrapOpt and (path & "@ok") in c.facts
    c.dropFacts([c.placeOf(e.kids[0])])
    if keepOptOk:
      c.facts[path & "@ok"] = Fact(lo: 1, hi: 1)
  template arity(n: int) =
    if count != n:
      err(e.line, e.sval & " takes " & $n & " argument(s)")
  template integer(i: int) =
    if c.expectVal(e.kids[i]).kind != IntType:
      err(e.kids[i].line, e.sval & " needs an integer argument")
  template stringArg(i: int) =
    let argumentType = c.expectVal(e.kids[i])
    if argumentType.kind notin {StringType, StringLitType}:
      err(e.kids[i].line, e.sval & " needs a string argument")
  case e.sval
  of "resize", "setLen", "reserve":
    arity(1)
    integer(1)
    if exprFact(e.kids[1]).lo < 0:
      err(e.kids[1].line, "cannot prove the requested size is nonnegative")
    if e.sval != "reserve" and bt.kind == SeqType and not zeroOk(bt.elem):
      err(e.line, "resize requires a zero-initializable element type; " &
        "use add or push to initialize elements")
    result = Typ(kind: BoolType)
  of "clear":
    arity(0)
    if key != "":
      c.facts[key] = Fact(lo: 0, hi: 0)
  of "copyFrom":
    arity(1)
    if bt.kind == StringType:
      stringArg(1)
    else:
      let source = c.expectVal(e.kids[1])
      if source.kind != SeqType or not typeEq(source.elem, bt.elem) or
          source.elem.width != bt.elem.width or
          not typeRangeFits(source.elem, bt.elem):
        err(e.line, "copyFrom needs a sequence with compatible elements")
      e.kids[1].borrowedView = not source.dynamic
    result = Typ(kind: BoolType)
  of "add", "push":
    arity(1)
    if bt.kind == StringType:
      stringArg(1)
    else:
      var at: Typ
      if e.kids[1].kind == NoneExpr:
        if not bt.elem.opt:
          err(e.line, "none needs an optional element type")
        e.kids[1].typ = bt.elem
        at = bt.elem
      else:
        at = c.expectVal(e.kids[1])
        if c.coerceOpt(e.kids[1], bt.elem) or
            c.coerceStrLit(e.kids[1], bt.elem) or
            coerceFloatLit(e.kids[1], bt.elem):
          at = bt.elem
      if not typeEq(at, bt.elem) or
          (bt.elem.kind != IntType and not typeRangeFits(at, bt.elem)):
        err(e.line, "cannot add " & $at & " to " & $bt)
      if bt.elem.kind == IntType and not exprFact(e.kids[1]).fits(bt.elem):
        err(e.line, "cannot prove value fits element range " & $bt.elem)
      checkCopyRange(e.kids[1], bt.elem)
      if hasOwned(bt.elem) and freshOwnedValue(e.kids[1]):
        markConsumedOwner(e.kids[1])
        e.moveAppend = true
    result = Typ(kind: BoolType)
  of "delete":
    arity(1)
    if bt.kind notin {SeqType, StringType}:
      err(e.line, "delete requires a sequence or string")
    integer(1)
    let idxFact = exprFact(e.kids[1])
    if idxFact.lo < 0:
      err(e.kids[1].line, "cannot prove delete index is nonnegative")
    let indexKey = c.indexFactKey(e.kids[0], e.kids[1])
    if not (idxFact.hi < length.lo or (indexKey != "" and indexKey in c.facts)):
      err(e.line, "cannot prove delete index (" & rangeStr(idxFact) &
        ") is below the length (length is at least " & $length.lo & "); test .len first")
    if key != "":
      c.facts[key] = Fact(lo: max(length.lo - 1, 0'i64), hi: max(length.hi - 1, 0'i64))
    c.clearIndexFacts(e.kids[0])
    result = nil
  of "popByte":
    arity(0)
    if bt.kind != StringType:
      err(e.line, "popByte requires a string")
    if length.lo < 1:
      err(e.line, "cannot prove the string is not empty; test .len first")
    if key != "":
      c.facts[key] = Fact(lo: length.lo - 1, hi: length.hi - 1)
    result = intType(0, 255)
    e.setFact Fact(lo: 0, hi: 255)
  of "insert":
    arity(2)
    integer(1)
    let idxFact = exprFact(e.kids[1])
    if idxFact.lo < 0:
      err(e.kids[1].line, "cannot prove insert index is nonnegative")
    let indexKey = c.indexFactKey(e.kids[0], e.kids[1])
    if not (idxFact.hi <= length.lo or (indexKey != "" and indexKey in c.facts)):
      err(e.line, "cannot prove insert index (" & rangeStr(idxFact) &
        ") is <= length (length is at least " & $length.lo & "); test .len first")
    if bt.kind == StringType:
      integer(2)
      let bf = exprFact(e.kids[2])
      if bf.lo < 0 or bf.hi > 255:
        err(e.kids[2].line, "cannot prove the byte is 0 .. 255")
    else:
      var at: Typ
      if e.kids[2].kind == NoneExpr:
        if not bt.elem.opt:
          err(e.line, "none needs an optional element type")
        e.kids[2].typ = bt.elem
        at = bt.elem
      else:
        at = c.expectVal(e.kids[2])
        if c.coerceOpt(e.kids[2], bt.elem) or
            c.coerceStrLit(e.kids[2], bt.elem) or
            coerceFloatLit(e.kids[2], bt.elem):
          at = bt.elem
      if not typeEq(at, bt.elem) or
          (bt.elem.kind != IntType and not typeRangeFits(at, bt.elem)):
        err(e.line, "cannot insert " & $at & " into " & $bt)
      if bt.elem.kind == IntType and not exprFact(e.kids[2]).fits(bt.elem):
        err(e.line, "cannot prove value fits element range " & $bt.elem)
      checkCopyRange(e.kids[2], bt.elem)
      if hasOwned(bt.elem):
        err(e.line, "insert on owning seq elements is not supported; use push")
    c.clearIndexFacts(e.kids[0])
    result = Typ(kind: BoolType)
  of "pop":
    arity(0)
    if bt.kind != SeqType:
      err(e.line, "pop requires a sequence")
    if bigRet(bt.elem):
      err(e.line, "pop cannot copy a large element; use guarded indexing " &
        "and pass the element to a child procedure")
    if length.lo < 1:
      err(e.line, "cannot prove the sequence is not empty; test .len first")
    if key != "":
      c.facts[key] = Fact(lo: length.lo - 1, hi: length.hi - 1)
    result = bt.elem
    e.setFact typeFact(result)
  of "get":
    arity(1)
    integer(1)
    let elem = if bt.kind == StringType: intType(0, 255) else: bt.elem
    if hasOwned(elem) or elem.opt:
      err(e.line, "get requires a non-owning, non-optional element type")
    result = optOf(elem)
  of "addByte", "addNum":
    arity(1)
    if bt.kind != StringType:
      err(e.line, e.sval & " requires a string")
    integer(1)
    let value = exprFact(e.kids[1])
    if e.sval == "addByte" and (value.lo < 0 or value.hi > 255):
      err(e.line, "cannot prove the byte is 0 .. 255")
    result = Typ(kind: BoolType)
  of "copyRange":
    arity(3)
    if bt.kind != StringType:
      err(e.line, "copyRange requires a string")
    stringArg(1)
    integer(2)
    integer(3)
    result = Typ(kind: BoolType)
  of "startsWith", "endsWith":
    arity(1)
    if bt.kind != StringType:
      err(e.line, e.sval & " requires a string")
    stringArg(1)
    result = Typ(kind: BoolType)
  of "contains", "find":
    arity(1)
    if bt.kind == StringType:
      stringArg(1)
      result = if e.sval == "find": optOf(intType(0, IntHigh - 1))
        else: Typ(kind: BoolType)
    elif bt.kind == SeqType:
      if bt.elem.opt or bt.elem.kind notin {IntType, BoolType, FloatType, StringType}:
        err(e.line, e.sval & " requires comparable seq elements (int, bool, float, or string)")
      var at = c.expectVal(e.kids[1])
      if c.coerceStrLit(e.kids[1], bt.elem) or coerceFloatLit(e.kids[1], bt.elem):
        at = bt.elem
      if not typeEq(at, bt.elem):
        err(e.kids[1].line, e.sval & " expects " & $bt.elem & ", got " & $at)
      result = if e.sval == "find": optOf(intType(0, IntHigh - 1))
        else: Typ(kind: BoolType)
    else:
      err(e.line, e.sval & " requires a string or sequence")
  of "findByte":
    arity(1)
    if bt.kind != StringType:
      err(e.line, "findByte requires a string")
    integer(1)
    result = optOf(intType(0, IntHigh - 1))
  of "toInt":
    arity(0)
    if bt.kind != StringType:
      err(e.line, "toInt requires a string")
    result = optOf(intType())
  else:
    err(e.line, $bt & " has no method '" & e.sval & "'")
  for i in 1 ..< e.kids.len:
    c.rejectOwnerEffects(e.kids[0], e.kids[i])
    if hasOwned(e.kids[i].typ) or e.kids[i].typ.kind == StringType:
      for j in i + 1 ..< e.kids.len:
        c.rejectOwnerEffects(e.kids[i], e.kids[j], borrowedView = true)
    let argument = e.kids[i].rootIdent
    if e.sval in mutMethods and argument.kind == IdentExpr and
        argument.sval == root.sval and
        (hasOwned(e.kids[i].typ) or e.kids[i].typ.kind == StringType):
      err(e.line, "cannot borrow '" & root.sval &
        "' as both mutation target and source; use separate storage")
  if e.sval in mutMethods and key != "" and
      e.sval notin ["clear", "pop"]:
    c.facts[key] = Fact(lo: 0, hi: IntHigh)

## Expression Checking

include checker_dispatch
include checker_maths
include checker_ranges

proc expandCaseExpr(c: var Ctx, e: Expr)

proc checkArrayLit(c: var Ctx, e: Expr, target: Typ): Typ =
  ## Checks an ArrayExpr against an expected ArrayType destination.
  if int64(e.kids.len) != target.len:
    err(e.line, "array literal has " & $e.kids.len & " elements, expected " &
      $target.len)
  let elemT = target.elem
  for i, child in e.kids:
    if child.kind == NoneExpr:
      if not elemT.opt:
        err(child.sourceStart, "none needs an optional element type")
      child.typ = elemT
    elif child.kind == ArrayExpr and elemT.kind == ArrayType:
      discard c.checkArrayLit(child, elemT)
    else:
      c.hintEnum(child, elemT)
      var actual = c.expectVal(child)
      if c.coerceOpt(child, elemT) or
          c.coerceStrLit(child, elemT) or
          coerceFloatLit(child, elemT):
        actual = elemT
      if not typeEq(actual, elemT):
        err(child.sourceStart, "array element " & $i & " expects " & $elemT &
          ", got " & $actual)
      if elemT.kind == IntType and not elemT.opt and
          not exprFact(child).fits(elemT):
        err(child.sourceStart, "cannot prove array element (" &
          rangeStr(exprFact(child)) & ") fits " & $elemT &
          "; guard or clamp first")
      checkCopyRange(child, elemT)
      if hasOwned(elemT):
        if not freshOwnedValue(child):
          err(child.sourceStart, "cannot copy owning element into array literal")
        markConsumedOwner(child)
  e.typ = target
  target

proc secondKey(r: Routine): string =
  ## The kind of the second parameter, when it can pick an overload.
  if r.params.len > 1 and r.params[1].typ.kind != TypeVarType:
    result = dispatchKey(r.params[1].typ)

proc sameOverload(a, b: Routine): bool =
  ## Whether no call can choose between two routines. Overloads differ in the kind of the first parameter, or in the second.
  let first = dispatchKey(a.params[0].typ)
  let ka = a.secondKey
  let kb = b.secondKey
  first == dispatchKey(b.params[0].typ) and
    (ka == "" or kb == "" or ka == kb or first == "$T")

proc resolveOverload(c: Ctx, name: string, first: Typ, line: int,
    args: seq[Expr] = @[]): string =
  ## Calls and property write-back must select exactly the same receiver.
  template ambiguousImport() =
    err(line, "ambiguous imported name '" & c.moduleViews.getOrDefault(name, name) &
      "'; qualify it with a module name or add an alias")
  if first == nil:
    err(line, "cannot resolve overloaded '" & name &
      "': it needs a first argument to pick an overload by")
  let key = dispatchKey(first)
  if key == "":
    err(line, "cannot resolve overloaded '" & name & "': " &
      $first & " does not pick an overload")
  var found = ""
  var matches: seq[Routine]
  proc collect(c: Ctx, key: string) =
    for cn in c.overloads[name]:
      let cand =
        if cn in c.routineTab: c.routineTab[cn]
        elif cn in c.generics: c.generics[cn]
        else: nil
      if cand != nil and cand.params.len > 0 and
          dispatchKey(cand.params[0].typ) == key:
        matches.add cand
  c.collect(key)
  if matches.len == 0 and args.len > 0 and args[0].kind == IntExpr:
    c.collect("a float") # The literal fits either kind.
  var bySecond = false
  for cand in matches: bySecond = bySecond or not cand.sameOverload(matches[0])
  if bySecond:
    # The first argument leaves several routines: the second one decides.
    if args.len < 2 or args[1].typ == nil:
      err(line, "cannot resolve overloaded '" & name & "' on " & key &
        " by its first argument alone")
    let candidates = matches
    var second = dispatchKey(args[1].typ)
    matches = @[]
    for attempt in 0 .. 1:
      for cand in candidates:
        if cand.secondKey == second: matches.add cand
      if matches.len > 0 or not args[1].isNumericLiteral: break
      second = "a float"
    if matches.len == 0:
      err(line, "no overload of '" & name & "' takes " & key & " and " &
        $args[1].typ & " as its first two arguments")
  if matches.len > 1: ambiguousImport()
  if matches.len == 1: found = matches[0].name
  if found == "" and first.kind == ObjectType:
    for candidate in c.overloads[name]:
      if candidate notin c.routineTab:
        continue
      let routine = c.routineTab[candidate]
      if routine.params.len == 0 or routine.params[0].typ.kind != UnionType:
        continue
      for member in routine.params[0].typ.members:
        if typeEq(member, first):
          if found != "":
            err(line, "ambiguous union overload of '" & name & "'")
          found = candidate
  if found == "":
    for cn in c.overloads[name]:
      if cn in c.generics and c.generics[cn].params.len > 0 and
          c.generics[cn].params[0].signature.isNil and
          c.generics[cn].params[0].typ.kind == TypeVarType:
        if found.len > 0:
          if name in c.moduleViews: ambiguousImport()
          err(line, "ambiguous generic overload of '" & name & "'")
        found = cn
  if found == "":
    if first.kind == UnionType:
      err(line, c.unionDispatchProblem(name, first))
    err(line, "no overload of '" & name & "' takes " & key &
      " as its first argument")
  found

include checker_routineargs

include checker_recovery

proc guardStack(c: Ctx, line: int) {.inline.} =
  ## Untrusted source can nest expressions inside nested generics. Report that
  ## before it exhausts the stack of the program that embeds the compiler.
  var marker {.volatile.}: byte
  if cast[uint](addr marker) < c.stackFloor:
    err(line, "this code is nested too deeply to check on this thread's stack")


include checker_constants

proc checkObjectValue(c: var Ctx, e: Expr, target: Typ, i: int) =
  ## Keep this helper outside checkExpr: capturing its expression there makes
  ## every expression check allocate a closure environment, even for literals.
  let field = target.fields[e.constructorField(i)]
  if field.typ.hasBroken:
    c.checkBlind(e.kids[i])
    return
  c.inReturnTransfer = hasOwned(field.typ)
  var actual: Typ
  if e.kids[i].kind == NoneExpr:
    if not field.typ.opt:
      err(e.kids[i].line, "none needs an optional destination")
    e.kids[i].typ = field.typ
    actual = field.typ
  elif e.kids[i].kind == ArrayExpr and field.typ.kind == ArrayType:
    actual = c.checkArrayLit(e.kids[i], field.typ)
  else:
    c.hintEnum(e.kids[i], field.typ)
    actual = c.expectVal(e.kids[i])
  c.inReturnTransfer = false
  if c.coerceOpt(e.kids[i], field.typ) or
      c.coerceStrLit(e.kids[i], field.typ) or
      coerceFloatLit(e.kids[i], field.typ):
    actual = field.typ
  if not typeEq(actual, field.typ):
    err(e.kids[i].sourceStart, "field '" & field.name & "' expects " & $field.typ)
  if field.typ.kind == IntType and
      not exprFact(e.kids[i]).fits(field.typ):
    c.unproven(e.kids[i].sourceStart,
      "cannot prove constructor value fits field '" & field.name & "'", e.kids[i])
    e.kids[i].assumeFits(field.typ)
  checkCopyRange(e.kids[i], field.typ)
  if hasOwned(field.typ):
    if not freshOwnedValue(e.kids[i]):
      err(e.kids[i].sourceStart, "cannot copy owning field '" & field.name & "'")
    markConsumedOwner(e.kids[i])

proc checkExpr(c: var Ctx, e: Expr): Typ =
  c.guardStack(e.line)
  if e.borrow != nil and e.borrow.failed: knownProblem()
  let transferHere = c.inReturnTransfer
  c.inReturnTransfer = false
  case e.kind
  of ObjectExpr:
    let target = e.typ
    if e.kids.len == 0:
      if not zeroOk(target):
        err(e.line, "default constructor '" & target.name &
          "()' requires zero-initializable fields; pass all field values")
      return target
    if e.argNames.len > 0:
      var supplied = initHashSet[int]()
      e.fieldIndices = @[]
      for i, name in e.argNames:
        if name == "":
          err(e.kids[i].line, "cannot mix named and positional constructor values")
        var index = -1
        for j, field in target.fields:
          if field.name == name:
            index = j
            break
        if index < 0:
          err(e.kids[i].line, "unknown constructor field '" & name & "' for " & target.name)
        if index in supplied:
          err(e.kids[i].line, "duplicate constructor field '" & name & "'")
        supplied.incl index
        e.fieldIndices.add index
      for i, field in target.fields:
        if i notin supplied and not zeroOk(field.typ):
          err(e.line, "missing constructor field '" & field.name &
            "' has no default value; supply it explicitly")
    elif e.kids.len != target.fields.len:
      err(e.line, "object constructor needs one value per field")
    var failed = false
    for i in 0 ..< e.kids.len:
      if not c.survives(c.checkObjectValue(e, target, i)): failed = true
    if failed: knownProblem()
  of ArrayExpr:
    if e.kids.len == 0:
      err(e.line, "array literal cannot be empty")
    for child in e.kids:
      if child.kind == NoneExpr:
        err(child.sourceStart, "none needs an explicit array element type")
    var failed = false
    for child in e.kids:
      if not c.values(child): failed = true
    if failed: knownProblem()
    for child in e.kids:
      if child.typ.kind == FloatType:
        # One float makes the integer literals beside it floats.
        for literal in e.kids:
          if literal.isNumericLiteral and literal.typ.kind == IntType:
            discard coerceFloatLit(literal, child.typ)
        break
    var elemT = e.kids[0].typ
    if elemT.kind == IntType and not elemT.opt and not elemT.isEnum:
      var lo = exprFact(e.kids[0]).lo
      var hi = exprFact(e.kids[0]).hi
      var sameWidth = elemT.width
      var sameName = elemT.dname
      for i in 1 ..< e.kids.len:
        let ct = e.kids[i].typ
        if ct.kind != IntType or ct.opt or ct.isEnum:
          err(e.kids[i].line, "array literal elements must have the same type, got " &
            $ct & " after " & $elemT)
        let f = exprFact(e.kids[i])
        lo = min(lo, f.lo)
        hi = max(hi, f.hi)
        if ct.width != sameWidth:
          sameWidth = 0
          sameName = ""
      elemT = if sameWidth > 0: sizedInt(lo, hi, sameWidth, sameName)
        else: intType(lo, hi)
    elif elemT.kind == StringLitType:
      var maxLen = 1
      for child in e.kids:
        if child.typ.kind != StringLitType:
          err(child.sourceStart, "array literal elements must have the same type")
        if child.sval.len > maxLen:
          maxLen = child.sval.len
      elemT = Typ(kind: StringType, len: int64(maxLen))
      for child in e.kids:
        discard c.coerceStrLit(child, elemT)
    else:
      for i in 1 ..< e.kids.len:
        var ct = e.kids[i].typ
        if coerceFloatLit(e.kids[i], elemT):
          ct = elemT
        elif elemT.kind == FloatType and e.kids[0].kind == FloatExpr and
            coerceFloatLit(e.kids[0], ct):
          elemT = ct
        if not typeEq(ct, elemT):
          err(e.kids[i].line, "array literal elements must have the same type, got " &
            $ct & " after " & $elemT)
      if hasOwned(elemT):
        for child in e.kids:
          if not freshOwnedValue(child):
            err(child.sourceStart, "cannot copy owning element into array literal")
          markConsumedOwner(child)
    e.typ = Typ(kind: ArrayType, len: int64(e.kids.len), elem: elemT)
  of IfExpr:
    if e.isCase:
      c.expandCaseExpr(e)
      return c.expectVal(e)
    let ct = c.expectVal(e.kids[0])
    if ct.kind != BoolType:
      err(e.kids[0].line, "if condition must be bool, got " & $ct)
    let saved = c.facts
    let savedMoved = c.movedOwners
    c.addCondFacts(e.kids[0])
    let t1 =
      if e.kids[1].kind == NoneExpr: nil
      else: c.expectVal(e.kids[1])
    let f1 = if t1 != nil: exprFact(e.kids[1]) else: Fact(lo: 0, hi: 0)
    let moved1 = c.movedOwners
    c.facts = saved
    c.movedOwners = savedMoved
    c.addCondFacts(e.kids[0], negated = true)
    let t2 =
      if e.kids[2].kind == NoneExpr: nil
      else: c.expectVal(e.kids[2])
    let f2 = if t2 != nil: exprFact(e.kids[2]) else: Fact(lo: 0, hi: 0)
    c.facts = saved
    c.movedOwners = moved1 + c.movedOwners
    if t1 == nil and t2 == nil:
      err(e.line, "if expression cannot have 'none' in both branches without a type")
    var resT: Typ
    if t1 == nil:
      resT = if t2.opt: t2 else: optOf(t2)
      e.kids[1].typ = resT
      discard c.coerceOpt(e.kids[2], resT)
    elif t2 == nil:
      resT = if t1.opt: t1 else: optOf(t1)
      e.kids[2].typ = resT
      discard c.coerceOpt(e.kids[1], resT)
    elif t1.kind == IntType and t2.kind == IntType and typeEq(t1, t2) and
        not t1.opt and not t2.opt:
      let lo = min(f1.lo, f2.lo)
      let hi = max(f1.hi, f2.hi)
      resT = if t1.isEnum: t1 else: intType(lo, hi)
      e.rlo = lo
      e.rhi = hi
      e.rnz = f1.notZero and f2.notZero
    elif t1.kind == FloatType and t2.kind == IntType and not t1.opt and
        coerceFloatLit(e.kids[2], t1):
      resT = t1
    elif t2.kind == FloatType and t1.kind == IntType and not t2.opt and
        coerceFloatLit(e.kids[1], t2):
      resT = t2
    elif t1.kind == FloatType and t2.kind == FloatType and not t1.opt and not t2.opt:
      if e.kids[1].kind == FloatExpr and t1.width != t2.width:
        discard coerceFloatLit(e.kids[1], t2)
        resT = t2
      elif e.kids[2].kind == FloatExpr and t1.width != t2.width:
        discard coerceFloatLit(e.kids[2], t1)
        resT = t1
      elif t1.width == t2.width:
        resT = t1
      else:
        err(e.line, "if expression branches must have the same type, got " &
          $t1 & " and " & $t2)
    elif e.chosenText >= 0:
      # A literal has no storage of its own, so the result needs its own.
      resT = Typ(kind: StringType, len: max(1, e.chosenText))
      c.widenText(e, resT)
    elif t1.kind == StringType and not t1.opt and not t1.dynamic and
        c.coerceStrLit(e.kids[2], t1):
      resT = t1
    elif t2.kind == StringType and not t2.opt and not t2.dynamic and
        c.coerceStrLit(e.kids[1], t2):
      resT = t2
    elif typeEq(t1, t2):
      resT = t1
    elif t1.opt and not t2.opt and typeEq(deOpt(t1), t2):
      discard c.coerceOpt(e.kids[2], t1)
      resT = t1
    elif t2.opt and not t1.opt and typeEq(deOpt(t2), t1):
      discard c.coerceOpt(e.kids[1], t2)
      resT = t2
    else:
      err(e.line, "if expression branches must have the same type, got " &
        $t1 & " and " & $t2)
    if hasOwned(resT):
      err(e.line, "if expression cannot return an owning value; use an if statement instead")
    doAssert resT.kind != StringLitType, "a chosen text has no storage"
    e.typ = resT
  of UnionWrapExpr, UnionProjectExpr, TypeIdExpr:
    discard
  of FloatExpr:
    if e.typ == nil:
      e.typ = floatType(8, "float64") # unsuffixed literals default to float64
  of IntExpr:
    if not e.typ.isEnum:
      e.typ = intType()
    e.setFact Fact(lo: e.ival, hi: e.ival, notZero: e.ival != 0)
  of BoolExpr:
    e.typ = Typ(kind: BoolType)
  of NoneExpr:
    err(e.line, "none needs an optional destination " &
      "(var x: int? = none / x = none / return none)")
  of StrExpr:
    if e.typ == nil or e.typ.kind != StringType:
      e.typ = Typ(kind: StringLitType)
  of IdentExpr:
    if c.checkMathConstant(e): return e.typ
    if e.sval in c.namedTypes:
      let target = c.namedTypes[e.sval]
      e.kind = TypeIdExpr
      e.ival = c.module.ensureTypeId(target)
      e.typ = intType()
      e.setFact Fact(lo: e.ival, hi: e.ival)
      return e.typ
    if c.resolveEnumMember(e):
      return e.typ
    if c.expandConst(e):
      return c.checkExpr(e)
    c.resolveIdent(e)
    if e.symKind == LocalSym and e.sval in c.movedOwners:
      err(e.line, "cannot use '" & e.sval & "' after its ownership was transferred")
    var isBorrowLocal = false
    if e.symKind == LocalSym:
      for i in countdown(c.scopes.len - 1, 0):
        if e.sval in c.scopes[i]:
          isBorrowLocal = c.scopes[i][e.sval].isBorrowLocal
          break
    if transferHere and hasOwned(e.typ) and e.typ.kind != CStringType and
        e.symKind == LocalSym and not isBorrowLocal:
      if e.sval in c.iteratingOwners:
        err(e.line, "cannot move '" & e.sval & "' while it is borrowed by iteration")
      e.movedLocal = true
      c.movedOwners.incl e.sval
      if e.sval in c.noInitOwnedVars:
        c.modified.incl e.sval
    if e.typ != nil and e.typ.opt and c.factEligibleIdent(e) and
        (e.sval & "@ok") in c.facts:
      # Proven present: the name acts as its base type from here.
      e.typ = deOpt(e.typ)
      e.unwrapOpt = true
    if e.typ.kind == IntType and not e.typ.opt:
      if e.symKind == ConstSym:
        let v = c.consts[e.sval]
        e.setFact Fact(lo: v, hi: v, notZero: v != 0)
      elif c.factName(e) != "":
        e.setFact c.curFact(e.sval)
      else:
        # Unowned globals outside their lock and var params: only the
        # declared range invariant holds.
        e.setFact typeFact(e.typ)
  of NegExpr:
    let bigOk = c.allowBigRet
    c.allowBigRet = false
    let nt = c.expectVal(e.kids[0])
    rejectOpt(nt, e.kids[0])
    if c.checkOperator(e, bigOk): return e.typ
    if nt.kind == FloatType:
      e.typ = nt
      return e.typ
    if nt.kind != IntType:
      err(e.line, "unary '-' needs an int or float operand")
    let a = exprFact(e.kids[0])
    let l = satNeg(a.hi)
    let h = satNeg(a.lo)
    if l.ov or h.ov:
      c.unproven(e.line, "cannot prove unary '-' does not overflow (operand is " &
        rangeStr(a) & ")", e)
    e.typ = intType()
    e.setFact Fact(lo: l.v, hi: h.v, notZero: a.notZero)
  of NotExpr:
    if c.expectVal(e.kids[0]).kind != BoolType:
      err(e.line, "'not' needs a bool operand")
    e.typ = Typ(kind: BoolType)
  of BinExpr:
    case e.sval
    of "and", "or":
      let known = c.survives:
        if c.expectVal(e.kids[0]).kind != BoolType:
          err(e.line, "'" & e.sval & "' needs bool operands")
      if not known:
        c.checkBlind(e.kids[1])
        knownProblem()
      # Short-circuit: the right side is only evaluated when the left side
      # already held (and) or failed (or) — check it under those facts.
      let saved = c.facts
      c.addCondFacts(e.kids[0], negated = e.sval == "or")
      inc c.mutBan # the right side may be skipped at runtime
      if c.expectVal(e.kids[1]).kind != BoolType:
        err(e.line, "'" & e.sval & "' needs bool operands")
      dec c.mutBan
      c.facts = saved
      # The right side MAY have run: anything it can change is unknown now.
      var rhsTouched: HashSet[string]
      c.collectAssignedExpr(e.kids[1], rhsTouched)
      for n in rhsTouched:
        c.delFacts n
      e.typ = Typ(kind: BoolType)
    else:
      let bigOk = c.allowBigRet
      c.allowBigRet = false
      var a: Typ
      if not c.values(e.kids[0], a):
        c.checkBlind(e.kids[1])
        knownProblem()
      if e.enumCast:
        e.setFact exprFact(e.kids[0])
        return e.typ
      c.hintEnum(e.kids[1], a)
      let b = c.expectVal(e.kids[1])
      rejectOpt(a, e.kids[0])
      rejectOpt(b, e.kids[1])
      if c.checkOperator(e, bigOk): return e.typ
      e.checkEnumOperands(a, b)
      if a.kind notin {IntType, FloatType} or b.kind notin {IntType, FloatType}:
        e.checkNumericUpdate(false)
      var fa = a
      var fb = b
      if a.kind == OpaqueType or b.kind == OpaqueType:
        if e.sval notin ["==", "!="] or not typeEq(a, b):
          err(e.line, "opaque handles support only == and != with the same " &
            "opaque type, got " & $a & " and " & $b)
        e.typ = Typ(kind: BoolType)
        return e.typ
      if fa.kind == FloatType or fb.kind == FloatType:
        # Float literals take the width of the other side.
        if coerceFloatLit(e.kids[1], fa):
          fb = fa
        elif coerceFloatLit(e.kids[0], fb):
          fa = fb
        if fa.kind != FloatType or fb.kind != FloatType or fa.width != fb.width:
          err(e.line, "'" & e.sval & "' cannot mix " & $fa & " and " & $fb &
            "; convert explicitly (float64(x), float32(x), or x.toInt)")
        case e.sval
        of "+", "-", "*", "/":
          c.errors.attempt: e.checkNumericUpdate(true)
          # IEEE never traps: x / 0.0 is inf, overflow is inf, 0.0 / 0.0
          # is NaN - all values, no exits. Floats carry no proofs.
          e.typ = fa
        of "%", "bitand", "bitor", "bitxor", "shl", "shr":
          err(e.line, "'" & e.sval & "' is not defined for floats")
        of "<", "<=", ">", ">=", "==", "!=":
          e.typ = Typ(kind: BoolType) # NaN compares false; == is IEEE ==
        else:
          err(e.line, "internal: unknown operator " & e.sval)
        return e.typ
      case e.sval
      of "+", "-", "*", "/", "%":
        if e.sval in ["+", "-", "*"] and a.kind == SetType and b.kind == SetType and
            not a.opt and not b.opt and typeEq(a, b):
          e.typ = a
          return e.typ
        if a.kind != IntType or b.kind != IntType:
          err(e.line, "'" & e.sval & "' needs int operands, got " & $a & " and " & $b)
        c.errors.attempt: e.checkNumericUpdate(true)
        let af = exprFact(e.kids[0])
        var bf = exprFact(e.kids[1])
        case e.sval
        of "+":
          var r = addF(af, bf)
          let
            ln = c.factOrLenName(e.kids[0])
            rn = c.factOrLenName(e.kids[1])
          if ln != "" and rn != "":
            let sk = sumFactKey(ln, rn)
            if sk in c.facts:
              let sf = c.facts[sk]
              if sf.lo > r.f.lo: r.f.lo = sf.lo
              if sf.hi < r.f.hi: r.f.hi = sf.hi
              if sf.notZero or r.f.lo > 0 or r.f.hi < 0:
                r.f.notZero = true
              if r.ov and af.lo >= 0 and bf.lo >= 0 and sf.hi <= IntHigh:
                r.ov = false
          if r.ov:
            c.unproven(e.line, "cannot prove '+' does not overflow: " & rangeStr(af) &
              " + " & rangeStr(bf) & "; narrow the ranges or guard first", e)
          e.setFact r.f
        of "-":
          var r = subF(af, bf)
          let
            ln = c.factOrLenName(e.kids[0])
            rn = c.factOrLenName(e.kids[1])
          if ln != "" and rn != "" and (ln & "@diff@" & rn) in c.facts:
            let df = c.facts[ln & "@diff@" & rn]
            if df.lo > r.f.lo: r.f.lo = df.lo
            if df.hi < r.f.hi: r.f.hi = df.hi
            if df.notZero or r.f.lo > 0 or r.f.hi < 0:
              r.f.notZero = true
            if r.ov and df.lo > IntLow and df.hi < IntHigh:
              r.ov = false
          if r.ov:
            c.unproven(e.line, "cannot prove '-' does not overflow: " & rangeStr(af) &
              " - " & rangeStr(bf) & "; narrow the ranges or guard first", e)
          e.setFact r.f
        of "*":
          var r = mulF(af, bf)
          let
            ln = c.factOrLenName(e.kids[0])
            rn = c.factOrLenName(e.kids[1])
          if ln != "" and ln == rn:
            if r.f.lo < 0:
              r.f.lo = 0
            if af.notZero:
              if r.f.lo < 1: r.f.lo = 1
              r.f.notZero = true
          if ln != "" and rn != "":
            let pk = prodFactKey(ln, rn)
            if pk in c.facts:
              let pf = c.facts[pk]
              if pf.lo > r.f.lo: r.f.lo = pf.lo
              if pf.hi < r.f.hi: r.f.hi = pf.hi
              if pf.notZero or r.f.lo > 0 or r.f.hi < 0:
                r.f.notZero = true
              if r.ov and af.lo >= 0 and bf.lo >= 0 and pf.hi <= IntHigh:
                r.ov = false
          if r.ov:
            c.unproven(e.line, "cannot prove '*' does not overflow: " & rangeStr(af) &
              " * " & rangeStr(bf) & "; narrow the ranges or guard first", e)
          e.setFact r.f
        else: # "/" and "%": prove the divisor nonzero, then no overflow.
          let d = e.kids[1]
          let word = if e.sval == "/": "division" else: "modulo"
          if not (bf.notZero or bf.lo > 0 or bf.hi < 0):
            if bf.lo == 0 and bf.hi == 0:
              err(e.kids[1].sourceStart, word & " by zero")
            elif d.kind == IdentExpr and c.factName(d) != "":
              c.unproven(e.kids[1].sourceStart, "cannot prove '" & d.sval &
                "' is not zero here; guard the division with 'if " & d.sval &
                " != 0:'", d)
              c.applyCmpFact(c.factName(d), "!=", 0)
            else:
              c.unproven(e.kids[1].sourceStart, "cannot prove the divisor is not zero; put it in a " &
                "local first and guard with 'if x != 0:'", d)
            bf.notZero = true
            if bf.lo == 0: bf.lo = 1
            if bf.hi == 0: bf.hi = -1
          if af.lo == IntLow and bf.lo <= -1 and bf.hi >= -1:
            err(e.line, "cannot prove '" & e.sval & "' does not overflow: " &
              "the dividend may be the smallest int64 and the divisor may be -1")
          if e.sval == "/":
            e.setFact divF(af, bf)
          else:
            e.setFact modF(af, bf)
        e.typ = intType()
      of "bitand", "bitor", "bitxor", "shl", "shr":
        if a.kind != IntType or b.kind != IntType:
          err(e.line, "'" & e.sval & "' needs int operands, got " & $a & " and " & $b)
        let af = exprFact(e.kids[0])
        let bf = exprFact(e.kids[1])
        if (af.lo < 0 or bf.lo < 0) and
            (e.sval != "bitand" or (af.lo < 0 and bf.lo < 0)):
          err(e.line, "'" & e.sval & "' requires non-negative operands, got " &
            rangeStr(af) & " and " & rangeStr(bf) & "; guard >= 0 first")
        proc bitMask(v: int64): int64 =
          var m = uint64(v)
          m = m or (m shr 1)
          m = m or (m shr 2)
          m = m or (m shr 4)
          m = m or (m shr 8)
          m = m or (m shr 16)
          m = m or (m shr 32)
          int64(min(m, uint64(IntHigh)))
        case e.sval
        of "bitand":
          # A negative mask, such as bitnot 16, only clears bits.
          e.setFact Fact(lo: 0, hi: if af.lo < 0: bf.hi
            elif bf.lo < 0: af.hi else: min(af.hi, bf.hi))
        of "bitor":
          let lo = max(af.lo, bf.lo)
          let hi = bitMask(max(af.hi, bf.hi))
          e.setFact Fact(lo: lo, hi: hi, notZero: lo > 0)
        of "bitxor":
          let hi = bitMask(max(af.hi, bf.hi))
          e.setFact Fact(lo: 0, hi: hi)
        of "shr":
          if bf.hi > 63:
            err(e.kids[1].sourceStart, "cannot prove 'shr' shift amount (" & rangeStr(bf) &
              ") fits 0 .. 63; narrow or guard first")
          let lo = af.lo shr bf.hi
          let hi = af.hi shr bf.lo
          e.setFact Fact(lo: lo, hi: hi, notZero: lo > 0)
        else: # "shl"
          if bf.hi > 62 and af.hi > 0:
            err(e.line, "cannot prove 'shl' does not overflow: " & rangeStr(af) &
              " shl " & rangeStr(bf) & "; narrow the ranges or guard first")
          if bf.hi > 63:
            err(e.kids[1].sourceStart, "cannot prove 'shl' shift amount (" & rangeStr(bf) &
              ") fits 0 .. 62; narrow or guard first")
          if af.hi > 0 and af.hi > (IntHigh shr bf.hi):
            err(e.line, "cannot prove 'shl' does not overflow: " & rangeStr(af) &
              " shl " & rangeStr(bf) & "; narrow the ranges or guard first")
          let lo = if af.lo == 0: 0'i64 else: af.lo shl bf.lo
          let hi = if af.hi == 0: 0'i64 else: af.hi shl bf.hi
          e.setFact Fact(lo: lo, hi: hi, notZero: lo > 0)
        e.typ = intType()
      of "<", "<=", ">", ">=":
        let bothStrings = a.kind in {StringType, StringLitType} and
          b.kind in {StringType, StringLitType} and not a.opt and not b.opt
        let bothSets = a.kind == SetType and b.kind == SetType and
          not a.opt and not b.opt and typeEq(a, b)
        if not bothStrings and not bothSets and (a.kind != IntType or b.kind != IntType):
          err(e.line, "'" & e.sval & "' needs int, string, or set operands, got " &
            $a & " and " & $b)
        e.typ = Typ(kind: BoolType)
        if a.kind == IntType and b.kind == IntType and not a.opt and not b.opt:
          c.recordProvenComparison(e)
      of "==", "!=":
        let bothStrings = a.kind in {StringType, StringLitType} and
          b.kind in {StringType, StringLitType} and not a.opt and not b.opt
        let bothSets = a.kind == SetType and b.kind == SetType and
          not a.opt and not b.opt and typeEq(a, b)
        let bothSeqs = a.kind == SeqType and b.kind == SeqType and
          not a.opt and not b.opt and typeEq(a, b) and not a.elem.opt and
          a.elem.kind in {IntType, BoolType, FloatType, StringType}
        let bothArrays = a.kind == ArrayType and b.kind == ArrayType and
          not a.opt and not b.opt and typeEq(a, b) and not a.elem.opt and
          a.elem.kind in {IntType, BoolType, FloatType, StringType}
        let bothMaps = a.kind in {DenseMapType, SparseMapType} and
          b.kind == a.kind and not a.opt and not b.opt and typeEq(a, b) and
          not a.val.opt and a.val.kind in {IntType, BoolType, FloatType, StringType}
        if not bothStrings and not bothSets and not bothSeqs and
            not bothArrays and not bothMaps and
            (not typeEq(a, b) or a.kind notin {IntType, BoolType}):
          err(e.line, "'" & e.sval & "' needs two ints, bools, strings, sets, seqs, arrays, or tables, got " &
            $a & " and " & $b)
        e.typ = Typ(kind: BoolType)
        if a.kind == IntType and b.kind == IntType and not a.opt and not b.opt:
          c.recordProvenComparison(e)
      else:
        err(e.line, "internal: unknown operator " & e.sval)
  of IndexExpr:
    var base: Typ
    if not c.values(e.kids[0], base):
      c.checkBlind(e.kids[1])
      knownProblem()
    if base.kind in {DenseMapType, SparseMapType}:
      # Reading m[k] must be proven present: a contains test, a strict
      # write, or iteration provides the fact.
      c.hintEnum(e.kids[1], base.elem)
      var kt = c.expectVal(e.kids[1])
      if base.kind == DenseMapType:
        e.kids[1].checkEnumKey(base.elem, "map key")
      if base.kind == SparseMapType and c.coerceStrLit(e.kids[1], base.elem):
        kt = base.elem
      if (base.kind == DenseMapType and kt.kind != IntType) or
          (base.kind == SparseMapType and not typeEq(kt, base.elem)):
        err(e.kids[1].line, "table key must be " & $base.elem & ", got " & $kt)
      let key = c.mapFactKey(e.kids[0], e.kids[1])
      if key == "" or key notin c.facts:
        c.unproven(e.kids[1].sourceStart, "cannot prove the key is present; test with 'if " &
          (if e.kids[0].kind == IdentExpr: e.kids[0].sval else: "m") &
          ".contains(k):' first, or use .get(k, fallback)", e)
        if key != "": c.facts[key] = Fact(lo: 1, hi: 1)
      e.typ = base.val
      e.setFact typeFact(base.val)
      return e.typ
    if base.kind notin {ArrayType, SeqType, StringType}:
      err(e.line, "'[]' needs an array, seq, string, or table, got " & $base)
    c.hintEnum(e.kids[1], base.index)
    if c.expectVal(e.kids[1]).kind != IntType:
      err(e.kids[1].sourceStart, "index must be an int")
    e.kids[1].checkEnumKey(base.index, "index")
    c.rejectOwnerEffects(e.kids[0], e.kids[1])
    let f = exprFact(e.kids[1])
    if (not base.dynamic and f.lo > base.len - 1) or f.hi < 0:
      err(e.kids[1].sourceStart, "index " & rangeStr(f) & " is always out of bounds for " &
        $base)
    if base.kind == ArrayType:
      # The index proof: the index interval must fit inside 0 ..< len.
      if f.lo < 0 or f.hi > base.len - 1:
        c.unproven(e.kids[1].sourceStart, "cannot prove index is inside 0 ..< " &
          $base.len & " (index is " & rangeStr(f) & "); test it first", e)
        let name = c.factName(e.kids[1])
        if name != "":
          c.applyCmpFact(name, ">=", 0)
          c.applyCmpFact(name, "<=", base.len - 1)
      e.typ = base.elem
    else:
      # Only the live part 0 ..< len of a seq/string is readable/writable.
      var lf = Fact(lo: 0, hi: base.capacityBound)
      let path = c.stablePathName(e.kids[0])
      if path != "":
        lf = c.facts.getOrDefault(path & ".len", lf)
      # A generated loop index stays below a length that its body cannot
      # change, even for a global whose lock the caller holds.
      let visited = path == "" and e.borrow != nil and e.borrow.loop
      if f.lo < 0 or (f.hi > lf.lo - 1 and not visited and
          not c.hasIndexFact(e.kids[0], e.kids[1])):
        c.unproven(e.kids[1].sourceStart, "cannot prove index is below the length (index is " &
          rangeStr(f) & ", length is at least " & $lf.lo &
          "); test .len first", e)
        let name = c.factName(e.kids[1])
        if name != "": c.applyCmpFact(name, ">=", 0)
        let key = c.indexFactKey(e.kids[0], e.kids[1])
        if key != "": c.facts[key] = Fact(lo: 1, hi: 1)
      e.typ = if base.kind == SeqType: base.elem else: intType(0, 255)
    let idxPath = c.stablePathName(e)
    if e.typ.opt and idxPath != "" and (idxPath & "@ok") in c.facts:
      e.typ = deOpt(e.typ)
      e.unwrapOpt = true
    var tf = typeFact(e.typ)
    if e.typ.kind == IntType and idxPath != "" and idxPath in c.facts:
      let cf = c.facts[idxPath]
      tf.lo = max(tf.lo, cf.lo)
      tf.hi = min(tf.hi, cf.hi)
      if cf.notZero or tf.lo > 0 or tf.hi < 0:
        tf.notZero = true
    e.setFact tf
    c.rejectNamedPlace(e)
  of FieldExpr:
    if c.resolveEnumField(e):
      return e.typ
    if e.sval in ["lo", "hi"] and c.namesRange(e.kids[0]):
      let t = c.rangeNamed(e.kids[0])
      e[] = Expr(kind: IntExpr, line: e.line,
        ival: (if e.sval == "lo": t.rlo else: t.rhi))[]
      return c.checkExpr(e)
    let bigOk = c.allowBigRet
    c.allowBigRet = false
    var base = c.expectVal(e.kids[0])
    if e.sval == "ok" and e.kids[0].kind == UnionProjectExpr and
        e.kids[0].kids[0].unwrapOpt:
      e.kids[0] = e.kids[0].kids[0]
      base = e.kids[0].typ
    if e.sval == "ok" and (base.opt or e.kids[0].unwrapOpt):
      # Reading the presence flag never needs a proof; undo any strip so
      # codegen reads the flag, not the value.
      if e.kids[0].unwrapOpt:
        e.kids[0].unwrapOpt = false
        if e.kids[0].kind == IdentExpr:
          e.kids[0].typ = c.declTypeOf(e.kids[0])
        elif e.kids[0].typ != nil:
          e.kids[0].typ = optOf(e.kids[0].typ)
      e.isOptOk = true
      e.typ = Typ(kind: BoolType)
      return e.typ
    rejectOpt(base, e.kids[0])
    if base.kind == OpaqueType and e.sval == "isNull":
      e.typ = Typ(kind: BoolType)
      return e.typ
    if base.kind == StringType and e.sval == "toCString":
      if c.cstringInitializer != e:
        err(e.line, "toCString() must initialize a scoped local directly")
      if c.cur.kind == FuncRoutine:
        err(e.line, "toCString() allocates storage; use a proc or thread")
      e.typ = optOf(Typ(kind: CStringType, dynamic: true))
      return e.typ
    if base.kind == StringType and e.sval == "toInt":
      # Parse a decimal number, or none: absence is a value to consult.
      e.typ = optOf(intType())
      return e.typ
    if e.loopLen:
      if base.kind == ArrayType:
        e[] = Expr(kind: IntExpr, line: e.line, ival: base.len)[]
        return c.checkExpr(e)
      if base.kind notin {SeqType, StringType}:
        err(e.line, "for var needs an array, seq, or string: elements of " &
          $base & " have no fixed place")
    if base.kind in {SeqType, StringType, SetType, QueueType, DenseMapType, SparseMapType}:
      if e.sval == "cap" and base.dynamic:
        e.typ = intType(0, IntHigh)
        let key = c.capPathName(e)
        if key == "":
          e.setFact typeFact(e.typ)
        else:
          e.setFact c.facts.getOrDefault(key, typeFact(e.typ))
        return e.typ
      if e.sval != "len":
        err(e.line, $base & " has no property '" & e.sval &
          (if base.kind == StringType: "' (only .len and .toInt)"
           else: "' (only .len)"))
      e.typ = intType(0,
        (if base.kind in {SetType, DenseMapType}: base.setSize
         else: base.capacityBound))
      var tf = typeFact(e.typ)
      let key = c.lenPathName(e)
      let lookupKey =
        if key != "": key
        else:
          let path = c.stablePathName(e.kids[0])
          if path != "": path & ".len" else: ""
      if lookupKey != "" and lookupKey in c.facts:
        let cf = c.facts[lookupKey]
        tf.lo = max(tf.lo, cf.lo)
        tf.hi = min(tf.hi, cf.hi)
        if cf.notZero or tf.lo > 0 or tf.hi < 0:
          tf.notZero = true
      e.setFact tf
    elif base.kind == ObjectType or (base.kind == UnionType and e.dotHooks != nil):
      if base.broken: knownProblem()
      e.typ = base.storedField(e.sval)
      if e.typ.hasBroken: knownProblem()
      if e.typ == nil and e.dotHooks != nil:
        if e.dotHooks.getter == "":
          err(e.line, "property '" & e.sval & "' is write-only")
        e.kind = CallExpr
        e.sval = e.dotHooks.getter
        e.dotHooks = nil
        e.kids[0].checkedReceiver = true
        c.allowBigRet = bigOk
        result = c.checkExpr(e)
        if result == nil:
          err(e.line, "property getter '" & e.sval & "' must return a value")
        return
      e.dotHooks = nil
      if e.typ.isNil:
        var names: seq[string]
        for field in base.fields: names.add field.name
        err(e.line, "type " & base.name & " has no field '" & e.sval & "'" &
          suggestion(e.sval, names))
      if e.typ.opt:
        # A proven optional field acts as its base type, like idents.
        let pn = c.stablePathName(e)
        if pn != "" and (pn & "@ok") in c.facts:
          e.typ = deOpt(e.typ)
          e.unwrapOpt = true
      var tf = typeFact(e.typ)
      if e.typ.kind == IntType:
        let pn = c.stablePathName(e)
        if pn != "" and pn in c.facts:
          let cf = c.facts[pn]
          tf.lo = max(tf.lo, cf.lo)
          tf.hi = min(tf.hi, cf.hi)
          if cf.notZero or tf.lo > 0 or tf.hi < 0:
            tf.notZero = true
      e.setFact tf
      c.rejectNamedPlace(e)
    elif base.kind == FloatType:
      if e.sval != "toInt":
        err(e.line, $base & " has no property '" & e.sval & "' (only .toInt)")
      # Saturating and NaN-safe (NaN -> 0): the one float -> int door.
      # Full-range result: guard before using it as an index or length.
      e.typ = intType()
      e.setFact fullFact()
    else:
      err(e.line, "'.' needs an object, seq, or string, got " & $base)
  of MethodExpr:
    if e.sval == "contains" and e.kids.len == 2 and c.namesRange(e.kids[0]):
      # `x in RangeType` is `x in lo .. hi`.
      let t = c.rangeNamed(e.kids[0])
      e[] = Expr(kind: CallExpr, line: e.line, sval: "@in",
        kids: @[e.kids[1]] & rangeEnds(t, e.line))[]
      return c.checkExpr(e)
    # b.a(c, d) already has the argument layout of a(b, c, d).
    if e.sval.startsWith("@"):
      e.kind = CallExpr
      return c.checkExpr(e)
    if e.sval notin builtinMethods and
        (e.sval in c.routineTab or e.sval in c.generics or
         e.sval in c.overloads or e.sval in PackRoutines):
      e.kind = CallExpr
      return c.checkExpr(e)
    let bigOk = c.allowBigRet
    c.allowBigRet = false
    var bt = c.expectVal(e.kids[0])
    if e.dotHooks != nil:
      let routine = e.dotHooks.routine
      e.dotHooks = nil
      if not bt.opt and bt.kind in {ObjectType, UnionType}:
        # Reuse the receiver just like a property getter. In particular a
        # pop() or a property read here must affect the proofs only once.
        e.kind = CallExpr
        e.sval = routine
        e.kids[0].checkedReceiver = true
        c.allowBigRet = bigOk
        c.inReturnTransfer = transferHere
        return c.checkExpr(e)
    if e.argNames.len > 0:
      err(e.line, "'" & e.sval & "' takes no named arguments")
    let nArgs = e.kids.len - 1
    for i in 1 .. nArgs: discard c.expandConst(e.kids[i])
    if e.sval == "or":
      # Total read of an optional: the value, or the fallback.
      if nArgs != 1:
        err(e.line, "or takes one fallback argument")
      if e.kids[0].kind == UnionProjectExpr and
          e.kids[0].kids[0].unwrapOpt:
        e.kids[0] = e.kids[0].kids[0]
        bt = e.kids[0].typ
      if e.kids[0].unwrapOpt:
        # Presence proofs unwrap identifiers and object fields. or() still
        # consumes the optional representation, including its presence flag.
        e.kids[0].unwrapOpt = false
        bt = if e.kids[0].kind == IdentExpr: c.declTypeOf(e.kids[0])
          else: optOf(bt)
        e.kids[0].typ = bt
      if bt == nil or not bt.opt:
        err(e.line, "or() needs an optional value")
      if hasOwned(bt):
        err(e.line, "or() cannot copy an owning value")
      c.hintEnum(e.kids[1], bt)
      var ft = c.expectVal(e.kids[1])
      if c.coerceOpt(e.kids[1], deOpt(bt)) or
          c.coerceStrLit(e.kids[1], deOpt(bt)) or
          coerceFloatLit(e.kids[1], deOpt(bt)):
        ft = deOpt(bt)
      if not typeEq(ft, deOpt(bt)):
        err(e.kids[1].line, "fallback must be " & $deOpt(bt) & ", got " & $ft)
      if deOpt(bt).kind == IntType:
        let pf = typeFact(deOpt(bt))
        let ff = exprFact(e.kids[1])
        let hull = Fact(lo: min(pf.lo, ff.lo), hi: max(pf.hi, ff.hi),
          notZero: pf.notZero and ff.notZero)
        if ff.fits(deOpt(bt)):
          e.typ = deOpt(bt)
          e.setFact pf
        else:
          e.typ = intType(hull.lo, hull.hi)
          e.setFact hull
      else:
        e.typ = deOpt(bt)
        e.setFact typeFact(e.typ)
      return e.typ
    rejectOpt(bt, e.kids[0])
    for i in 1 .. nArgs:
      c.hintEnum(e.kids[i], methodDomain(bt, e.sval, i))
    if bt != nil and bt.kind == CStringType:
      err(e.line, "cstring is immutable and exposes no methods")
    if bt != nil and bt.kind == StringType and e.sval == "toCString":
      if nArgs != 0:
        err(e.line, "toCString takes no arguments")
      if c.cstringInitializer != e:
        err(e.line, "toCString() must initialize a scoped local directly")
      if c.cur.kind == FuncRoutine:
        err(e.line, "toCString() allocates storage; use a proc or thread")
      e.typ = optOf(Typ(kind: CStringType, dynamic: true))
      return e.typ
    if bt != nil and bt.kind == FloatType:
      if e.sval.mathName.isMathName:
        e.kind = CallExpr
        e.kids[0].checkedReceiver = true
        return c.checkExpr(e)
      if e.sval != "toInt":
        err(e.line, $bt & " has no method '" & e.sval & "'")
      if nArgs != 0:
        err(e.line, "toInt takes no arguments")
      # Saturating and NaN-safe (NaN becomes 0): a bare C cast of an
      # out-of-range or NaN float is undefined behavior, so nifty never
      # emits one. The result is a full-range int: guard before use.
      e.typ = intType()
      e.setFact fullFact()
      return e.typ
    if e.sval in mutMethods:
      if c.mutBan > 0:
        err(e.line, "a mutating method cannot appear here: this position " &
          "may not run exactly once (loop conditions re-run; elif and " &
          "and/or right sides may be skipped); do it in its own statement")
      let mutationRoot = e.kids[0].rootIdent
      if mutationRoot.kind != IdentExpr or pathHasMapIndex(e.kids[0]):
        err(e.line, "mutate container storage through a variable path")
      if not mutationRoot.mut:
        err(e.line, "cannot mutate immutable '" & mutationRoot.sval &
          "' (declared with let; make it var if it must change)")
      c.markPlace(e.kids[0])
      let receiver = c.placeOf(e.kids[0])
      c.guardBorrows(receiver, e.line)
      let recvPath = c.stablePathName(e.kids[0])
      let keepLen = if recvPath != "": recvPath & ".len" else: ""
      let keepCap = if recvPath != "": recvPath & ".cap" else: ""
      let keepIdxPrefix =
        if e.sval in ["delete", "insert"] and recvPath != "":
          recvPath & "@index"
        else: ""
      # The mutated variable may be serving as a map KEY in a containment
      # fact ("m@base"): that predicate is about its old value. Keep the
      # receiver's own .len/.cap (and the delete/insert index predicates)
      # until the method checks and updates them. Containers around the
      # receiver, and other fields, are out of its reach.
      if e.sval in ["add", "push", "put", "addByte", "addNum", "incl"]:
        c.dropGrown(receiver, [keepLen, keepCap])
      else:
        c.dropFacts([receiver], [keepLen, keepCap, recvPath & "@ok"],
          keepIdxPrefix)
    if bt.dynamic:
      e.typ = c.checkDynamicMethod(e, bt)
      if bigRet(e.typ) and not bigOk:
        err(e.line, "get returns a large value; store it straight into " &
          "a variable before using it")
      return e.typ
    var key = ""
    let recvPath = c.stablePathName(e.kids[0])
    if recvPath != "":
      key = recvPath & ".len"
    var lf = Fact(lo: 0, hi: (
      if bt.kind in {SeqType, StringType, QueueType, SparseMapType}: bt.len
      elif bt.kind in {SetType, DenseMapType}: bt.setSize
      else: 0))
    if key != "" and key in c.facts:
      let cf = c.facts[key]
      lf.lo = max(lf.lo, cf.lo)
      lf.hi = min(lf.hi, cf.hi)
    case bt.kind
    of SeqType, QueueType:
      if hasOwned(bt.elem) and e.sval in ["add", "push", "pop"]:
        err(e.line, "fixed containers cannot copy owning elements; " &
          "use a growable seq or mutate an existing element")
      case e.sval
      of "add", "push":
        if nArgs != 1:
          err(e.line, e.sval & " takes one argument")
        var at: Typ = nil
        if e.kids[1].kind == NoneExpr:
          if not bt.elem.opt:
            err(e.kids[1].line, "none needs an optional destination")
          e.kids[1].typ = bt.elem
          at = bt.elem
        else:
          at = c.expectVal(e.kids[1])
          if c.coerceOpt(e.kids[1], bt.elem):
            at = bt.elem
          elif c.coerceStrLit(e.kids[1], bt.elem):
            at = bt.elem
          elif coerceFloatLit(e.kids[1], bt.elem):
            at = bt.elem
        if not typeEq(at, bt.elem):
          err(e.kids[1].line, "cannot add " & $at & " to " & $bt)
        if bt.elem.kind == IntType and not exprFact(e.kids[1]).fits(bt.elem):
          err(e.kids[1].line, "cannot prove value (" &
            rangeStr(exprFact(e.kids[1])) & ") fits element range " &
            $bt.elem & "; guard or clamp first")
        checkCopyRange(e.kids[1], bt.elem)
        if e.sval == "add":
          if lf.hi > bt.len - 1:
            err(e.line, "cannot prove '" & e.kids[0].sval & "' has room " &
              "(length is up to " & $lf.hi & " of " & $bt.len & "); guard " &
              "with 'if " & e.kids[0].sval & ".len < " & $bt.len &
              ":' or use push (returns false when full)")
          if key != "":
            c.facts[key] = Fact(lo: min(lf.lo + 1, bt.len),
              hi: min(lf.hi + 1, bt.len))
          e.typ = nil
        else:
          if key != "":
            c.facts[key] = Fact(lo: lf.lo, hi: min(lf.hi + 1, bt.len))
          e.typ = Typ(kind: BoolType)
      of "insert":
        if bt.kind != SeqType:
          err(e.line, $bt & " has no method 'insert'")
        if nArgs != 2:
          err(e.line, "insert takes an index and a value")
        if c.expectVal(e.kids[1]).kind != IntType:
          err(e.kids[1].line, "insert index must be an int")
        let idxFact = exprFact(e.kids[1])
        if idxFact.lo < 0:
          err(e.kids[1].line, "cannot prove insert index is nonnegative")
        let indexKey = c.indexFactKey(e.kids[0], e.kids[1])
        if not (idxFact.hi <= lf.lo or (indexKey != "" and indexKey in c.facts)):
          err(e.line, "cannot prove insert index (" & rangeStr(idxFact) &
            ") is <= length (length is at least " & $lf.lo & "); test .len first")
        if lf.hi > bt.len - 1:
          err(e.line, "cannot prove '" & e.kids[0].sval & "' has room (length is up to " &
            $lf.hi & " of " & $bt.len & "); guard .len < " & $bt.len & " first")
        var at: Typ = nil
        if e.kids[2].kind == NoneExpr:
          if not bt.elem.opt:
            err(e.kids[2].line, "none needs an optional destination")
          e.kids[2].typ = bt.elem
          at = bt.elem
        else:
          at = c.expectVal(e.kids[2])
          if c.coerceOpt(e.kids[2], bt.elem) or
              c.coerceStrLit(e.kids[2], bt.elem) or
              coerceFloatLit(e.kids[2], bt.elem):
            at = bt.elem
        if not typeEq(at, bt.elem):
          err(e.kids[2].line, "cannot insert " & $at & " into " & $bt)
        if bt.elem.kind == IntType and not exprFact(e.kids[2]).fits(bt.elem):
          err(e.kids[2].line, "cannot prove value fits element range " & $bt.elem)
        checkCopyRange(e.kids[2], bt.elem)
        if key != "":
          c.facts[key] = Fact(lo: min(lf.lo + 1, bt.len),
            hi: min(lf.hi + 1, bt.len))
        c.clearIndexFacts(e.kids[0])
        e.typ = nil
      of "contains", "find":
        if bt.kind != SeqType:
          err(e.line, $bt & " has no method '" & e.sval & "'")
        if nArgs != 1:
          err(e.line, e.sval & " takes one argument")
        if bt.elem.opt or bt.elem.kind notin {IntType, BoolType, FloatType, StringType}:
          err(e.line, e.sval & " requires comparable seq elements")
        var at = c.expectVal(e.kids[1])
        if c.coerceStrLit(e.kids[1], bt.elem) or coerceFloatLit(e.kids[1], bt.elem):
          at = bt.elem
        if not typeEq(at, bt.elem):
          err(e.kids[1].line, e.sval & " expects " & $bt.elem & ", got " & $at)
        e.typ = if e.sval == "find": optOf(intType(0, max(bt.len - 1, 0)))
          else: Typ(kind: BoolType)
      of "peek":
        if bt.kind != QueueType:
          err(e.line, $bt & " has no method 'peek'")
        if nArgs != 0:
          err(e.line, "peek takes no arguments")
        if lf.lo < 1:
          err(e.line, "cannot prove '" & e.kids[0].sval & "' is not empty; guard .len > 0 first")
        e.typ = bt.elem
        e.setFact typeFact(bt.elem)
      of "delete":
        if bt.kind != SeqType:
          err(e.line, $bt & " has no method 'delete'")
        if nArgs != 1:
          err(e.line, "delete takes one argument")
        if c.expectVal(e.kids[1]).kind != IntType:
          err(e.kids[1].line, "delete index must be an int")
        let idxFact = exprFact(e.kids[1])
        if idxFact.lo < 0:
          err(e.kids[1].line, "cannot prove delete index is nonnegative")
        let indexKey = c.indexFactKey(e.kids[0], e.kids[1])
        if not (idxFact.hi < lf.lo or (indexKey != "" and indexKey in c.facts)):
          err(e.line, "cannot prove delete index (" & rangeStr(idxFact) &
            ") is below the length (length is at least " & $lf.lo & "); test .len first")
        if key != "":
          c.facts[key] = Fact(lo: max(lf.lo - 1, 0'i64), hi: max(lf.hi - 1, 0'i64))
        c.clearIndexFacts(e.kids[0])
        e.typ = nil
      of "pop":
        if nArgs != 0:
          err(e.line, "pop takes no arguments")
        if lf.lo < 1:
          err(e.line, "cannot prove '" & e.kids[0].sval & "' is not " &
            "empty; guard with 'if " & e.kids[0].sval & ".len > 0:'")
        if key != "":
          c.facts[key] = Fact(lo: lf.lo - 1, hi: max(lf.hi - 1, 0'i64))
        e.typ = bt.elem
        e.setFact typeFact(bt.elem)
      of "clear":
        if nArgs != 0:
          err(e.line, "clear takes no arguments")
        if key != "":
          c.facts[key] = Fact(lo: 0, hi: 0)
        e.typ = nil
      else:
        err(e.line, $bt & " has no method '" & e.sval & "'")
    of ChannelType:
      # The semaphore system: send blocks until there is room, recv
      # blocks until there is an item - a real OS-level sleep
      # (pthread condition variables), fused with the data it hands
      # over. No proofs needed: blocking IS the backpressure, and the
      # channel synchronizes itself (no with, no lock).
      case e.sval
      of "send":
        if nArgs != 1:
          err(e.line, "send takes one argument")
        var at: Typ = nil
        if e.kids[1].kind == NoneExpr:
          if not bt.elem.opt:
            err(e.kids[1].line, "none needs an optional destination")
          e.kids[1].typ = bt.elem
          at = bt.elem
        else:
          at = c.expectVal(e.kids[1])
          if c.coerceOpt(e.kids[1], bt.elem):
            at = bt.elem
          elif c.coerceStrLit(e.kids[1], bt.elem):
            at = bt.elem
          elif coerceFloatLit(e.kids[1], bt.elem):
            at = bt.elem
        if not typeEq(at, bt.elem):
          err(e.kids[1].line, "cannot send " & $at & " into " & $bt)
        if bt.elem.kind == IntType and not exprFact(e.kids[1]).fits(bt.elem):
          err(e.kids[1].line, "cannot prove value (" &
            rangeStr(exprFact(e.kids[1])) & ") fits element range " &
            $bt.elem & "; guard or clamp first")
        checkCopyRange(e.kids[1], bt.elem)
        e.typ = nil
      of "recv":
        if nArgs != 0:
          err(e.line, "recv takes no arguments")
        e.typ = bt.elem
        e.setFact typeFact(bt.elem)
      else:
        err(e.line, $bt & " has no method '" & e.sval &
          "' (channels have exactly send and recv)")
    of StringType:
      case e.sval
      of "add":
        if nArgs != 1:
          err(e.line, "add takes one argument")
        let a = e.kids[1]
        var addLo, addHi: int64
        if a.kind == StrExpr:
          discard c.checkExpr(a)
          addLo = a.sval.len
          addHi = a.sval.len
        else:
          if a.kind notin {IdentExpr, FieldExpr, IndexExpr}:
            err(a.line, "put the appended string in a variable first")
          let at = c.expectVal(a)
          if at.kind != StringType:
            err(a.line, "can only add a string literal or a string, got " & $at)
          var alf = Fact(lo: 0, hi: at.capacityBound)
          if a.kind == IdentExpr and c.factEligibleIdent(a):
            alf = c.curFact(a.sval & ".len")
          addLo = alf.lo
          addHi = alf.hi
        let total = satAdd(lf.hi, addHi)
        if total.ov or total.v > bt.len:
          err(e.line, "cannot prove '" & e.kids[0].sval & "' has room for " &
            "up to " & $addHi & " more bytes (length is up to " & $lf.hi &
            " of " & $bt.len & "); test .len first")
        if key != "":
          c.facts[key] = Fact(lo: min(satAdd(lf.lo, addLo).v, bt.len),
            hi: min(satAdd(lf.hi, addHi).v, bt.len))
        e.typ = nil
      of "popByte":
        if nArgs != 0:
          err(e.line, "popByte takes no arguments")
        if lf.lo < 1:
          err(e.line, "cannot prove '" & e.kids[0].sval & "' is not empty; test .len > 0 first")
        if key != "":
          c.facts[key] = Fact(lo: lf.lo - 1, hi: max(lf.hi - 1, 0'i64))
        e.typ = intType(0, 255)
        e.setFact Fact(lo: 0, hi: 255)
      of "delete":
        if nArgs != 1:
          err(e.line, "delete takes one argument")
        if c.expectVal(e.kids[1]).kind != IntType:
          err(e.kids[1].line, "delete index must be an int")
        let idxFact = exprFact(e.kids[1])
        if idxFact.lo < 0:
          err(e.kids[1].line, "cannot prove delete index is nonnegative")
        let indexKey = c.indexFactKey(e.kids[0], e.kids[1])
        if not (idxFact.hi < lf.lo or (indexKey != "" and indexKey in c.facts)):
          err(e.line, "cannot prove delete index (" & rangeStr(idxFact) &
            ") is below the length (length is at least " & $lf.lo & "); test .len first")
        if key != "":
          c.facts[key] = Fact(lo: max(lf.lo - 1, 0'i64), hi: max(lf.hi - 1, 0'i64))
        c.clearIndexFacts(e.kids[0])
        e.typ = nil
      of "insert":
        if nArgs != 2:
          err(e.line, "insert takes an index and a byte")
        if c.expectVal(e.kids[1]).kind != IntType:
          err(e.kids[1].line, "insert index must be an int")
        let idxFact = exprFact(e.kids[1])
        if idxFact.lo < 0:
          err(e.kids[1].line, "cannot prove insert index is nonnegative")
        let indexKey = c.indexFactKey(e.kids[0], e.kids[1])
        if not (idxFact.hi <= lf.lo or (indexKey != "" and indexKey in c.facts)):
          err(e.line, "cannot prove insert index (" & rangeStr(idxFact) &
            ") is <= length (length is at least " & $lf.lo & "); test .len first")
        if lf.hi + 1 > bt.len:
          err(e.line, "cannot prove '" & e.kids[0].sval & "' has room for one more byte; test .len first")
        let bt2 = c.expectVal(e.kids[2])
        if bt2.kind != IntType:
          err(e.kids[2].line, "insert needs a byte (char or 0 .. 255)")
        let bf = exprFact(e.kids[2])
        if bf.lo < 0 or bf.hi > 255:
          err(e.kids[2].line, "cannot prove the byte (" & rangeStr(bf) & ") is 0 .. 255")
        if key != "":
          c.facts[key] = Fact(lo: min(lf.lo + 1, bt.len), hi: min(lf.hi + 1, bt.len))
        c.clearIndexFacts(e.kids[0])
        e.typ = nil
      of "addByte":
        # Append one byte: the char/byte building block.
        if nArgs != 1:
          err(e.line, "addByte takes one argument")
        let bt2 = c.expectVal(e.kids[1])
        if bt2.kind != IntType:
          err(e.kids[1].line, "addByte needs a byte (char or 0 .. 255)")
        let bf = exprFact(e.kids[1])
        if bf.lo < 0 or bf.hi > 255:
          err(e.kids[1].line, "cannot prove the byte (" & rangeStr(bf) &
            ") is 0 .. 255; guard or clamp first")
        if lf.hi + 1 > bt.len:
          err(e.line, "cannot prove '" & e.kids[0].sval &
            "' has room for one more byte (length is up to " & $lf.hi &
            " of " & $bt.len & "); test .len first")
        if key != "":
          c.facts[key] = Fact(lo: min(lf.lo + 1, bt.len),
            hi: min(lf.hi + 1, bt.len))
        e.typ = nil
      of "addNum":
        # Append a decimal number: up to 20 bytes (int64.min).
        if nArgs != 1:
          err(e.line, "addNum takes one argument")
        let nt2 = c.expectVal(e.kids[1])
        if nt2.kind != IntType:
          err(e.kids[1].line, "addNum needs an int")
        if lf.hi + 20 > bt.len:
          err(e.line, "cannot prove '" & e.kids[0].sval & "' has room for " &
            "a number (up to 20 bytes; length is up to " & $lf.hi & " of " &
            $bt.len & "); test .len first")
        if key != "":
          c.facts[key] = Fact(lo: lf.lo, hi: min(lf.hi + 20, bt.len))
        e.typ = nil
      of "setLen":
        # After C wrote into the buffer: set the live length, proven to
        # fit the capacity. Any byte value is a valid string byte, so
        # this cannot expose anything unsound.
        if nArgs != 1:
          err(e.line, "setLen takes one argument")
        let nt = c.expectVal(e.kids[1])
        if nt.kind != IntType:
          err(e.kids[1].line, "setLen needs an int")
        let nf = exprFact(e.kids[1])
        if nf.lo < 0 or nf.hi > bt.len:
          err(e.kids[1].line, "cannot prove the new length (" &
            rangeStr(nf) & ") fits 0 .. " & $bt.len &
            "; guard the value first")
        if key != "":
          c.facts[key] = Fact(lo: nf.lo, hi: nf.hi)
        e.typ = nil
      of "clear":
        if nArgs != 0:
          err(e.line, "clear takes no arguments")
        if key != "":
          c.facts[key] = Fact(lo: 0, hi: 0)
        e.typ = nil
      of "startsWith", "endsWith", "contains":
        # Total: a needle longer than the haystack is simply false.
        if nArgs != 1:
          err(e.line, e.sval & " takes one argument")
        let a = e.kids[1]
        if a.kind == StrExpr:
          discard c.checkExpr(a)
        else:
          let at = c.expectVal(a)
          if at.kind != StringType:
            err(a.line, e.sval & " needs a string literal or a string, got " &
              $at)
        e.typ = Typ(kind: BoolType)
      of "find":
        # The index of the needle, or none: absence is a value, and the
        # optional forces the caller to consult it.
        if nArgs != 1:
          err(e.line, "find takes one argument")
        let a = e.kids[1]
        if a.kind == StrExpr:
          discard c.checkExpr(a)
        else:
          let at = c.expectVal(a)
          if at.kind != StringType:
            err(a.line, "find needs a string literal or a string, got " & $at)
        e.typ = optOf(intType(0, max(bt.len - 1, 0)))
      of "findByte":
        if nArgs != 1:
          err(e.line, "findByte takes one argument")
        let bt2 = c.expectVal(e.kids[1])
        if bt2.kind != IntType:
          err(e.kids[1].line, "findByte needs a byte (char or 0 .. 255)")
        e.typ = optOf(intType(0, max(bt.len - 1, 0)))
      of "copyRange":
        # Total by clamping: any lo/hi give a defined result (possibly
        # empty), so slicing needs no proof at every call site.
        if nArgs != 3:
          err(e.line, "copyRange takes a source, a start, and an end")
        let st = c.expectVal(e.kids[1])
        if st.kind != StringType:
          err(e.kids[1].line, "copyRange needs a string source, got " & $st)
        for i in 2 .. 3:
          if c.expectVal(e.kids[i]).kind != IntType:
            err(e.kids[i].line, "copyRange bounds must be ints")
        if key != "":
          c.facts[key] = Fact(lo: 0, hi: bt.len)
        e.typ = nil
      of "toInt":
        # Parse a decimal number, or none when the string is not one.
        if nArgs != 0:
          err(e.line, "toInt takes no arguments")
        e.typ = optOf(intType())
      else:
        err(e.line, $bt & " has no method '" & e.sval & "'")
    of ArrayType:
      case e.sval
      of "contains", "find":
        if nArgs != 1:
          err(e.line, e.sval & " takes one argument")
        if bt.elem.opt or bt.elem.kind notin {IntType, BoolType, FloatType, StringType}:
          err(e.line, e.sval & " requires comparable array elements")
        var at = c.expectVal(e.kids[1])
        if c.coerceStrLit(e.kids[1], bt.elem) or coerceFloatLit(e.kids[1], bt.elem):
          at = bt.elem
        if not typeEq(at, bt.elem):
          err(e.kids[1].line, e.sval & " expects " & $bt.elem & ", got " & $at)
        e.typ = if e.sval == "find": optOf(intType(0, max(bt.len - 1, 0)))
          else: Typ(kind: BoolType)
      else:
        err(e.line, $bt & " has no method '" & e.sval & "'")
    of SetType:
      case e.sval
      of "incl", "excl":
        if nArgs != 1:
          err(e.line, e.sval & " takes one argument")
        if c.expectVal(e.kids[1]).kind != IntType:
          err(e.kids[1].line, e.sval & " needs an int value")
        if not exprFact(e.kids[1]).fits(bt.elem):
          err(e.kids[1].line, "cannot prove value (" &
            rangeStr(exprFact(e.kids[1])) & ") is inside " & $bt &
            "; guard or clamp first")
        if key != "":
          if e.sval == "incl":
            c.facts[key] = Fact(lo: lf.lo, hi: min(lf.hi + 1, bt.setSize))
          else:
            c.facts[key] = Fact(lo: max(lf.lo - 1, 0'i64), hi: lf.hi)
        e.typ = nil
      of "contains":
        if nArgs != 1:
          err(e.line, "contains takes one argument")
        if e.kids[0].kind notin {IdentExpr, FieldExpr, IndexExpr}:
          err(e.line, "put the set in a variable first")
        if c.expectVal(e.kids[1]).kind != IntType:
          err(e.kids[1].line, "contains needs an int value")
        # Total: out-of-range values are simply not in the set.
        e.typ = Typ(kind: BoolType)
      of "clear":
        if nArgs != 0:
          err(e.line, "clear takes no arguments")
        if key != "":
          c.facts[key] = Fact(lo: 0, hi: 0)
        e.typ = nil
      else:
        err(e.line, $bt & " has no method '" & e.sval & "'")
    of DenseMapType, SparseMapType:
      let dense = bt.kind == DenseMapType
      case e.sval
      of "put":
        if nArgs != 2:
          err(e.line, "put takes a key and a value")
        var kt = c.expectVal(e.kids[1])
        if not dense and c.coerceStrLit(e.kids[1], bt.elem):
          kt = bt.elem
        if dense:
          if kt.kind != IntType:
            err(e.kids[1].line, "table key must be an int")
          if not exprFact(e.kids[1]).fits(bt.elem):
            err(e.kids[1].line, "cannot prove key (" &
              rangeStr(exprFact(e.kids[1])) & ") is inside " & $bt.elem &
              "; guard or clamp first")
        else:
          if not typeEq(kt, bt.elem):
            err(e.kids[1].line, "table key must be " & $bt.elem & ", got " & $kt)
          if bt.elem.kind == IntType and
              not exprFact(e.kids[1]).fits(bt.elem):
            err(e.kids[1].line, "cannot prove key fits " & $bt.elem)
        var vt: Typ = nil
        if e.kids[2].kind == NoneExpr:
          if not bt.val.opt:
            err(e.kids[2].line, "none needs an optional destination")
          e.kids[2].typ = bt.val
          vt = bt.val
        else:
          vt = c.expectVal(e.kids[2])
          if c.coerceOpt(e.kids[2], bt.val):
            vt = bt.val
          elif c.coerceStrLit(e.kids[2], bt.val):
            vt = bt.val
          elif coerceFloatLit(e.kids[2], bt.val):
            vt = bt.val
        if not typeEq(vt, bt.val):
          err(e.kids[2].line, "table value must be " & $bt.val & ", got " & $vt)
        if bt.val.kind == IntType and not exprFact(e.kids[2]).fits(bt.val):
          err(e.kids[2].line, "cannot prove value (" &
            rangeStr(exprFact(e.kids[2])) & ") fits " & $bt.val)
        checkCopyRange(e.kids[2], bt.val)
        let cap = if dense: bt.setSize else: bt.len
        if key != "":
          c.facts[key] = Fact(lo: lf.lo, hi: min(lf.hi + 1, cap))
        if dense:
          # Total: there is a slot for every possible key.
          let pk = c.mapFactKey(e.kids[0], e.kids[1])
          if pk != "":
            c.facts[pk] = Fact(lo: 1, hi: 1)
          e.typ = nil
        else:
          e.typ = Typ(kind: BoolType)
      of "get":
        if nArgs != 2:
          err(e.line, "get takes a key and a fallback")
        var kt = c.expectVal(e.kids[1])
        if not dense and c.coerceStrLit(e.kids[1], bt.elem):
          kt = bt.elem
        if (dense and kt.kind != IntType) or
            (not dense and not typeEq(kt, bt.elem)):
          err(e.kids[1].line, "table key must be " & $bt.elem & ", got " & $kt)
        var ft: Typ = nil
        if e.kids[2].kind == NoneExpr:
          if not bt.val.opt:
            err(e.kids[2].line, "none needs an optional destination")
          e.kids[2].typ = bt.val
          ft = bt.val
        else:
          ft = c.expectVal(e.kids[2])
          if c.coerceOpt(e.kids[2], bt.val):
            ft = bt.val
          elif c.coerceStrLit(e.kids[2], bt.val):
            ft = bt.val
          elif coerceFloatLit(e.kids[2], bt.val):
            ft = bt.val
        if not typeEq(ft, bt.val):
          err(e.kids[2].line, "fallback must be " & $bt.val & ", got " & $ft)
        if bt.val.kind == IntType and not exprFact(e.kids[2]).fits(bt.val):
          err(e.kids[2].line, "cannot prove fallback fits " & $bt.val)
        checkCopyRange(e.kids[2], bt.val)
        e.typ = bt.val
        e.setFact typeFact(bt.val)
      of "contains":
        if nArgs != 1:
          err(e.line, "contains takes one argument")
        if e.kids[0].kind notin {IdentExpr, FieldExpr, IndexExpr}:
          err(e.line, "put the table in a variable first")
        var kt = c.expectVal(e.kids[1])
        if not dense and c.coerceStrLit(e.kids[1], bt.elem):
          kt = bt.elem
        if (dense and kt.kind != IntType) or
            (not dense and not typeEq(kt, bt.elem)):
          err(e.kids[1].line, "table key must be " & $bt.elem & ", got " & $kt)
        e.typ = Typ(kind: BoolType)
      of "remove":
        if nArgs != 1:
          err(e.line, "remove takes one argument")
        var kt = c.expectVal(e.kids[1])
        if not dense and c.coerceStrLit(e.kids[1], bt.elem):
          kt = bt.elem
        if (dense and kt.kind != IntType) or
            (not dense and not typeEq(kt, bt.elem)):
          err(e.kids[1].line, "table key must be " & $bt.elem & ", got " & $kt)
        if key != "":
          c.facts[key] = Fact(lo: max(lf.lo - 1, 0'i64), hi: lf.hi)
        # Any containment could be gone now.
        var stale: seq[string]
        for fk in c.facts.keys:
          if fk.startsWith(e.kids[0].sval & "@"):
            stale.add fk
        for fk in stale:
          c.facts.del fk
        e.typ = nil
      of "clear":
        if nArgs != 0:
          err(e.line, "clear takes no arguments")
        if key != "":
          c.facts[key] = Fact(lo: 0, hi: 0)
        var stale: seq[string]
        for fk in c.facts.keys:
          if fk.startsWith(e.kids[0].sval & "@"):
            stale.add fk
        for fk in stale:
          c.facts.del fk
        e.typ = nil
      else:
        err(e.line, $bt & " has no method '" & e.sval & "'")
    else:
      err(e.line, "'." & e.sval &
        "()' needs a seq, string, set, queue, or table, got " & $bt)
  of CallExpr:
    let bigOk = c.allowBigRet
    c.allowBigRet = false # arguments are not store targets
    var name = e.sval
    if name in c.unknown or name == UnknownName:
      for arg in e.kids: c.checkBlind(arg)
      knownProblem()
    if name in c.moduleViews and c.overloads[name].len == 1:
      name = c.overloads[name][0]
      e.sval = name
    elif name in c.moduleViews and e.kids.len == 0:
      var matches: seq[string]
      for candidate in c.overloads[name]:
        if candidate in c.routineTab and c.routineTab[candidate].params.len == 0:
          matches.add candidate
      if matches.len > 1:
        err(e.line, "ambiguous imported name '" & c.moduleViews[name] &
          "'; qualify it with a module name or add an alias")
      if matches.len == 1:
        name = matches[0]
        e.sval = name
    if name in c.namedTypes and c.namedTypes[name].kind == ObjectType:
      e.kind = ObjectExpr
      e.typ = c.namedTypes[name]
      c.inReturnTransfer = transferHere
      return c.checkExpr(e)
    if e.argNames.len > 0 and (name.startsWith("@") or
        (name notin c.allRoutines and
          (name in ["type", "swap", "int", "float32", "float64"] or
            c.namedTypes.getOrDefault(name).isEnum or
            c.namesRange(Expr(kind: IdentExpr, sval: name))))):
      err(e.line, "'" & name.strip(chars = {'@'}) & "' takes no named arguments")
    if name.startsWith("@"):
      return c.checkRangeCall(e)
    if c.convertEnum(e, name):
      return e.typ
    if name notin c.allRoutines and
        c.namesRange(Expr(kind: IdentExpr, sval: name)):
      return c.checkRangeConversion(e)
    if name == "type":
      if e.kids.len != 1:
        err(e.line, "type expects one value")
      let target = c.expectVal(e.kids[0])
      rejectOpt(target, e.kids[0])
      if e.kids[0].kind == UnionProjectExpr:
        e.kids[0] = e.kids[0].kids[0]
      e.kind = TypeIdExpr
      e.ival = (if target.kind == UnionType: 0
        else: c.module.ensureTypeId(target))
      e.typ = intType()
      e.setFact fullFact()
      return e.typ
    if name in ["float32", "float64"]:
      if e.kids.len != 1:
        err(e.line, name & "(x) takes exactly one argument")
      let at = c.expectVal(e.kids[0])
      rejectOpt(at, e.kids[0])
      if at.kind notin {IntType, FloatType}:
        err(e.line, name & "(x) converts ints and floats, got " & $at)
      e.typ = floatType((if name == "float32": 4 else: 8), name)
      return e.typ
    if name == "swap" and name notin c.allRoutines:
      if e.kids.len != 2:
        err(e.line, "swap(a, b) takes exactly two arguments")
      for idx in 0 .. 1:
        if e.kids[idx].kind notin {IdentExpr, IndexExpr, FieldExpr}:
          err(e.kids[idx].line, "swap argument must be a mutable variable, field, or element")
      var t0 = c.expectVal(e.kids[0])
      var t1 = c.expectVal(e.kids[1])
      if e.kids[0].unwrapOpt:
        e.kids[0].unwrapOpt = false
        t0 = optOf(t0)
        e.kids[0].typ = t0
      if e.kids[1].unwrapOpt:
        e.kids[1].unwrapOpt = false
        t1 = optOf(t1)
        e.kids[1].typ = t1
      if e.kids[0].kind == UnionProjectExpr:
        e.kids[0] = e.kids[0].kids[0]
        t0 = e.kids[0].typ
      if e.kids[1].kind == UnionProjectExpr:
        e.kids[1] = e.kids[1].kids[0]
        t1 = e.kids[1].typ
      for idx in 0 .. 1:
        let arg = e.kids[idx]
        if arg.kind == IndexExpr and arg.kids[0].typ != nil and
            arg.kids[0].typ.kind in {DenseMapType, SparseMapType}:
          err(arg.sourceStart, "cannot swap table entries directly")
        if arg.pathHasProperty:
          err(arg.sourceStart, "cannot swap a read-only property")
        let root = arg.rootIdent
        if root.kind != IdentExpr or not root.mut:
          err(arg.sourceStart, "cannot swap immutable '" & root.sval & "'; declare it with var")
        if c.cur.kind == FuncRoutine and root.symKind != LocalSym:
          err(arg.sourceStart, "func cannot mutate '" & root.sval & "' via swap")
        c.markPlace(arg)
        if t0.hasSequence:
          c.guardBorrows(c.placeOf(arg), arg.line)
      if t0.kind in {LockType, ChannelType}:
        err(e.line, "cannot swap a " & $t0)
      if not typeEq(t0, t1) or
          (t0.kind == IntType and (t0.rlo != t1.rlo or t0.rhi != t1.rhi or t0.width != t1.width)) or
          not typeRangeFits(t0, t1) or not typeRangeFits(t1, t0):
        err(e.line, "swap requires matching types and ranges, got " & $t0 & " and " & $t1)
      for idx in 0 .. 1:
        c.dropFacts([c.placeOf(e.kids[idx])])
      e.typ = nil
      return nil
    if name in FloatBits:
      return c.checkFloatBits(e)
    if name in PackRoutines and name notin c.allRoutines:
      c.expandPacking(e)
      name = e.sval
    if c.checkMathCall(e): return e.typ
    if name notin c.allRoutines:
      discard c.survives(c.unknownName(e.line, "func or proc", name))
      for arg in e.kids: c.checkBlind(arg)
      knownProblem()
    if name == c.cur.name:
      err(e.line, "recursion is not allowed: '" & name & "' calls itself")
    if name notin c.checked and name notin c.moduleViews:
      err(e.line, "'" & name & "' is called before its declaration " &
        "(declare-before-use keeps the call graph recursion-free)")
    # Every argument is typed exactly once, in source order, up front:
    # a generic callee needs the types to bind its $names.
    var ats = newSeq[Typ](e.kids.len)
    let takesRoutines = c.takesRoutines(name)
    let known = if name in c.overloads: nil else: c.routineTab.getOrDefault(name)
    var failed = false
    for i, arg in e.kids:
      let at = if known == nil: -1 else: known.parameterIndex(e, i)
      let fine = c.survives:
        if at >= 0:
          c.hintEnum(arg, known.params[at].typ)
        if arg.kind != NoneExpr and
            not (takesRoutines and c.routineCandidates(arg).len > 0):
          ats[i] = c.expectVal(arg)
      if not fine: failed = true
    if failed: knownProblem()
    if name in c.overloads and not e.directCall:
      # Overload resolution: the kinds of the first two arguments pick
      # the routine, and from here on the call is the plain one.
      if e.argNames.len > 0 and e.argNames[0] != "":
        err(e.line, "'" & name & "' is overloaded; pass its first argument " &
          "by position, since that argument picks the overload")
      # A named second argument may belong to any parameter, so it cannot pick.
      let deciding = if e.argNames.len > 1 and e.argNames[1] != "": e.kids[0 .. 0]
        else: e.kids
      name = c.resolveOverload(name, if ats.len > 0: ats[0] else: nil, e.line,
        deciding)
      e.sval = name
      if name == c.cur.name:
        err(e.line, "recursion is not allowed: '" & name & "' calls itself")
      if name notin c.checked:
        err(e.line, "'" & name & "' is called before its declaration " &
          "(declare-before-use keeps the call graph recursion-free)")
    if name in c.generics:
      let generic = c.generics[name]
      c.arrange(e, generic, name, ats)
      name = c.instantiate(e, ats)
      e.dropRoutineArguments(generic)
    let r = c.routineTab[name]
    if r.kind == ThreadRoutine:
      err(e.line, "threads start at program start; they cannot be called")
    if c.cur.kind == FuncRoutine and r.kind != FuncRoutine:
      err(e.line, "func '" & c.cur.name & "' can only call other funcs; '" &
        name & "' is a " & $r.kind)
    c.arrange(e, r, name, ats)
    if e.propertyUse == WriteProperty and r.params.len == 2 and r.params[1].isVar:
      err(e.line, "a property setter must take its new value by value")
    if r.externLib != "":
      for i, pm in r.params:
        if pm.boundedBy == "":
          continue
        var countIndex = -1
        for j, candidate in r.params:
          if candidate.name == pm.boundedBy:
            countIndex = j
        let count = if countIndex >= 0: exprFact(e.kids[countIndex])
          elif pm.boundedBy in c.consts:
            Fact(lo: c.consts[pm.boundedBy], hi: c.consts[pm.boundedBy])
          else:
            let n = parseBiggestInt(pm.boundedBy)
            Fact(lo: n, hi: n)
        let buffer = e.kids[i]
        let capRelation =
          if countIndex >= 0 and pm.isVar and pm.typ.kind == StringType:
            let key = c.capCountKey(buffer, e.kids[countIndex])
            key != "" and key in c.facts and c.facts[key].lo >= 1
          else:
            false
        let followsLength =
          if countIndex >= 0 and not pm.isVar and
              e.kids[countIndex].kind == FieldExpr and
              e.kids[countIndex].sval == "len":
            let base = e.kids[countIndex].kids[0]
            let left = c.stablePathName(base)
            left != "" and left == c.stablePathName(buffer)
          else:
            false
        let available =
          if pm.typ.kind == ArrayType:
            pm.typ.len
          elif pm.isVar and not pm.typ.dynamic:
            pm.typ.len
          elif buffer.kind == StrExpr and not pm.isVar:
            int64(buffer.sval.len)
          else:
            let path = c.stablePathName(buffer)
            if path == "": 0'i64
            elif pm.isVar:
              c.facts.getOrDefault(path & ".cap",
                Fact(lo: 0, hi: IntHigh)).lo
            else: c.curFact(path & ".len").lo
        if count.lo < 0 or
            (not followsLength and not capRelation and count.hi > available):
          err(e.line, "cannot prove foreign buffer '" & pm.name &
            "' has " & rangeStr(count) & " accessible bytes or elements " &
            "(available at least " & $available & "); resize or guard first")
    for i in 0 ..< e.kids.len:
      let pt = r.params[i]
      if pt.isVar and pt.typ.kind == UnionType and
          e.kids[i].kind == UnionProjectExpr:
        e.kids[i] = e.kids[i].kids[0]
      let arg = e.kids[i]
      if pt.isVar and pt.typ.opt and arg.unwrapOpt:
        arg.unwrapOpt = false
        arg.typ = optOf(arg.typ)
      var at: Typ = arg.typ
      if arg.kind == NoneExpr:
        if not pt.typ.opt:
          err(arg.sourceStart, "none needs an optional parameter")
        arg.typ = pt.typ
        at = pt.typ
      elif pt.typ.kind == CStringType and not pt.typ.opt and arg.kind == StrExpr:
        if '\0' in arg.sval:
          err(arg.sourceStart, "cstring literal cannot contain an embedded NUL byte")
        arg.typ = pt.typ
        at = pt.typ
      else:
        if not pt.isVar and c.coerceOpt(arg, pt.typ):
          at = pt.typ
        elif c.coerceStrLit(arg, pt.typ):
          at = pt.typ
        elif coerceFloatLit(arg, pt.typ):
          at = pt.typ
      let borrowedView = not pt.isVar and pt.typ.dynamic and
        not at.dynamic and at.kind == pt.typ.kind and
        (pt.typ.kind == StringType or (pt.typ.kind == SeqType and
          typeEq(at.elem, pt.typ.elem) and
          at.elem.width == pt.typ.elem.width and
          typeRangeFits(at.elem, pt.typ.elem)))
      arg.borrowedView = borrowedView
      if not typeEq(at, pt.typ) and not borrowedView:
        err(arg.sourceStart, "argument " & $(i + 1) & " of '" & name & "': expected " &
          $pt.typ & ", got " & $at)
      if pt.isVar:
        if arg.kind notin {IdentExpr, IndexExpr, FieldExpr, UnionProjectExpr}:
          err(arg.sourceStart, "argument for var parameter '" & pt.name &
            "' must be a variable")
        if pathHasMapIndex(arg):
          err(arg.sourceStart, "a table element cannot be passed as var; copy it " &
            "out, change it, and put it back")
        if pathHasProperty(arg):
          err(arg.sourceStart, "container properties are read-only; " &
            "use container methods")
        let root = arg.rootIdent
        if root.kind == IdentExpr:
          c.markPlace(arg)
          if pt.typ.hasSequence:
            c.guardBorrows(c.placeOf(arg), arg.line)
        if root.kind != IdentExpr or not root.mut:
          err(arg.sourceStart, "argument for var parameter '" & pt.name &
            "' must be mutable")
        if not typeRangeEq(at, pt.typ):
          err(arg.sourceStart, "argument for var parameter '" & pt.name &
            "' must have exactly the range " & $pt.typ & " (got " & $at & ")")
        if name in c.routineAccess:
          if root.symKind == GlobalSym and root.sval in c.routineAccess[name] and
              not c.sharesGlobal(arg, r, i, root.sval):
            err(arg.sourceStart, "cannot pass global '" & root.sval &
              "' as a var argument to '" & name & "': it also accesses '" &
              root.sval & "' directly, and writes through the parameter " &
              "would make its facts lie (aliasing)")
          for source in c.cur.aliases.getOrDefault(root.sval):
            if source[0] in c.routineAccess[name] and
                not c.sharesGlobal(arg, r, i, source[0]):
              err(arg.line, "cannot forward var parameter '" & root.sval &
                "' to '" & name & "': it accesses global '" & source[0] &
                "', which '" & root.sval & "' may name an element of")
          if root.symKind == ParamSym and root.isVarParam:
            for gname in c.routineAccess[name]:
              if gname in c.globals and typeEq(c.globals[gname], root.typ):
                err(arg.sourceStart, "cannot forward var parameter '" & root.sval &
                  "' to '" & name & "': it accesses global '" & gname &
                  "' of the same type, which '" & root.sval &
                  "' might alias")
        let path = c.stablePathName(arg)
        let keepOptOk = arg.unwrapOpt and not pt.typ.opt and
          (path & "@ok") in c.facts and c.keepsIndexes(c.placeOf(arg), path)
        c.dropFacts([c.placeOf(arg)])
        if keepOptOk:
          c.facts[path & "@ok"] = Fact(lo: 1, hi: 1)
      else:
        if pt.typ.opt and at != nil and at.opt and
            not typeRangeFits(at, pt.typ):
          err(arg.sourceStart, "argument " & $(i + 1) & " of '" & name & "': " &
            $at & " does not fit " & $pt.typ)
        if pt.typ.kind == IntType and not pt.typ.opt:
          if not exprFact(arg).fits(pt.typ):
            c.unproven(arg.sourceStart, "cannot prove argument " & $(i + 1) & " of '" &
              name & "' (" & rangeStr(exprFact(arg)) & ") fits parameter '" &
              pt.name & "' (" & $pt.typ & "); guard or clamp first", arg)
        elif not borrowedView and not typeRangeFits(at, pt.typ):
          err(arg.sourceStart, "argument " & $(i + 1) & " of '" & name &
            "': element ranges of " & $at & " do not fit " & $pt.typ)
    var order: seq[int]
    for i in e.argumentOrder: order.add i
    for position, i in order:
      let arg = e.kids[i]
      let parameter = r.params[i]
      let borrowed = parameter.isVar or hasOwned(parameter.typ) or
        parameter.typ.kind == ArrayType
      if not borrowed:
        continue
      let root = arg.rootIdent
      if root.kind != IdentExpr:
        continue
      for j in order[position + 1 .. ^1]:
        c.rejectOwnerEffects(arg, e.kids[j],
          borrowedView = hasOwned(parameter.typ) or
            parameter.typ.kind == ArrayType)
        let other = e.kids[j].rootIdent
        let otherParam = r.params[j]
        let otherBorrowed = otherParam.isVar or hasOwned(otherParam.typ) or
          otherParam.typ.kind == ArrayType
        if other.kind == IdentExpr and otherBorrowed and
            (parameter.isVar or otherParam.isVar) and
            (root.sval == other.sval or (c.cur.aliases.len > 0 and
              c.mayOverlap(c.placeOf(arg), c.placeOf(e.kids[j])))):
          err(e.line, "overlapping borrows of '" & root.sval &
            "': a mutable borrow must be exclusive")
      if borrowed:
        let accesses = if parameter.isVar:
            c.routineAccess.getOrDefault(name)
          else: c.routineWrites.getOrDefault(name)
        for global in accesses:
          if global notin c.globals:
            continue
          if parameter.isVar and c.sharesGlobal(arg, r, i, global):
            continue
          for source in c.cur.aliases.getOrDefault(root.sval):
            if source[0] == global:
              err(e.line, "borrowed parameter '" & root.sval &
                "' might alias global '" & global & "' accessed by '" &
                name & "'")
          if root.symKind == GlobalSym and root.sval == global:
            err(e.line, "borrowed global '" & global &
              "' is also accessed through another path by '" & name & "'")
          if root.symKind == ParamSym and
              (hasOwned(c.globals[global]) or hasOwned(root.typ) or
                root.typ.kind in {ArrayType, UnionType}) and
              containsType(c.globals[global], root.typ):
            err(e.line, "borrowed parameter '" & root.sval &
              "' might alias owning global '" & global &
              "' accessed by '" & name & "'")
    if c.heldLocks.len > 0 and name in c.routineLocks:
      for xl in c.routineLocks[name]:
        for hl in c.heldLocks:
          if xl == hl:
            err(e.line, "deadlock: '" & name & "' acquires lock '" & xl &
              "', which is already held here")
          if c.lockOrder[xl] <= c.lockOrder[hl]:
            err(e.line, "deadlock risk: '" & name & "' acquires lock '" &
              xl & "' while '" & hl & "' is held; locks must be acquired " &
              "in declaration order")
    # The callee may write globals; facts about them are now stale.
    var effects: Writes
    c.addCallee(effects, name)
    for place, resizes in effects:
      if resizes:
        c.guardBorrows(place, e.line, name)
    if effects.len > 0:
      c.dropFacts(effects.places)
    if bigRet(r.ret) and not bigOk:
      err(e.line, "'" & name & "' returns " & $r.ret & " (" &
        $typeSize(r.ret) & " bytes); a value this big must be stored " &
        "straight into a variable: var x = " & name & "(...)")
    e.typ = r.ret
    e.freshHostValue = r.hostBinding and hasOwned(r.ret)
    if r.ret != nil and r.ret.kind == IntType:
      e.setFact typeFact(r.ret)
  if e.kind == MethodExpr:
    for i, argument in e.kids:
      if hasOwned(argument.typ) or argument.typ.kind == StringType:
        for j in i + 1 ..< e.kids.len:
          c.rejectOwnerEffects(argument, e.kids[j], borrowedView = true)
  if e.kind in {IndexExpr, FieldExpr} and e.typ != nil and
      e.typ.kind == IntType and not e.typ.opt:
    let value = c.tableValue(e)
    if value != nil and value.kind == IntExpr and not value.wrapOpt:
      e.setFact Fact(lo: value.ival, hi: value.ival, notZero: value.ival != 0)
  e.typ

## Statement Checking

include checker_properties
include checker_cases

proc checkBody(c: var Ctx, body: seq[Stmt]) =
  c.scopes.add initTable[string, Sym]()
  c.checkStmts(body)
  for name in c.scopes[^1].keys:
    c.delFacts name
    c.movedOwners.excl name
    c.noInitOwnedVars.excl name
  discard c.scopes.pop

proc checkStmt(c: var Ctx, s: Stmt, topLevel: bool) =
  watchCompile()
  c.guardStack(s.line)
  if s.borrow != nil and s.kind == BlockStmt:
    c.checkBorrow(s)
    return
  case s.kind
  of VarStmt, LetStmt:
    if s.typ.hasBroken:
      c.checkBlind(s.init)
      knownProblem()
    validateOwnedType(s.typ, s.line)
    if s.constant:
      c.checkLocalConst(s)
      return
    if s.typ != nil and s.typ.kind in {LockType, ChannelType}:
      err(s.line, "a " & (if s.typ.kind == LockType: "Lock" else: "channel") &
        " must be a global")
    var t = s.typ
    var initFact = Fact(lo: 0, hi: 0, notZero: false)
    if s.init != nil and s.init.kind == NoneExpr:
      if t == nil or not t.opt:
        err(s.init.line, "none needs an optional destination " &
          "(e.g. var x: int? = none)")
      s.init.typ = t
    elif s.init != nil and s.init.kind == ArrayExpr and t != nil and
        t.kind == ArrayType:
      discard c.checkArrayLit(s.init, t)
    elif s.init != nil:
      if s.init.kind in {CallExpr, MethodExpr, FieldExpr, BinExpr, NegExpr}:
        c.allowBigRet = true
      c.cstringInitializer = s.init
      c.hintEnum(s.init, t)
      var it = c.expectVal(s.init)
      c.cstringInitializer = nil
      if c.coerceOpt(s.init, t):
        it = t
      elif c.coerceStrLit(s.init, t):
        it = t
      elif coerceFloatLit(s.init, t):
        it = t
      elif it.kind == StringLitType:
        err(s.init.sourceStart, "string literals need a string[N] destination " &
          "(e.g. var s: string[20] = \"hi\")")
      if t == nil:
        t = it
      elif not typeEq(t, it):
        err(s.init.sourceStart, "type mismatch: declared " & $t & ", initializer is " & $it)
      if t.kind in {ArrayType, SeqType, QueueType, DenseMapType,
          SparseMapType} and not typeRangeFits(it, t):
        err(s.init.sourceStart, "cannot copy: element ranges of " & $it &
          " do not fit " & $t)
      initFact = exprFact(s.init)
      if t.kind == IntType and not initFact.fits(t):
        c.unproven(s.init.sourceStart, "cannot prove initializer (" & rangeStr(initFact) &
          ") fits '" & s.name & "' (" & $t & "); guard or clamp first", s.init)
        s.init.assumeFits(t)
        initFact = exprFact(s.init)
      checkCopyRange(s.init, t)
    else:
      if s.kind == LetStmt:
        err(s.line, "let requires an initializer")
      if t == nil:
        err(s.line, "variable needs a type or an initializer")
      if not zeroOk(t):
        err(s.line, "'" & s.name & "' has no default value (" &
          $t & "); add an initializer")
      if t.kind == IntType and not t.opt:
        let d = defaultInt(t)
        initFact = Fact(lo: d, hi: d, notZero: d != 0)
    validateOwnedType(t, s.line)
    if hasOwned(t) and s.init != nil:
      if not freshOwnedValue(s.init):
        err(s.init.sourceStart, "owning strings and seqs cannot be copied or initialized " &
          "from a value; declare empty storage and use copyFrom")
      markConsumedOwner(s.init)
    if t.kind == UnionType and (not t.opt or
        (s.init != nil and (s.init.wrapOpt or s.init.unwrapOpt))):
      let selected = if s.init == nil: t.members[0]
        elif s.init.kind == UnionWrapExpr: s.init.kids[0].typ
        else: nil
      if selected != nil:
        for member in t.members:
          if not typeEq(member, selected):
            c.facts[s.name & "@union" & $member.typeId] = Fact(lo: 1, hi: 1)
    if c.isDeclared(s.name):
      err(s.line, "'" & s.name & "' is already declared (shadowing is not allowed)")
    s.typ = t
    c.scopes[^1][s.name] = Sym(kind: LocalSym, typ: t, mutable: s.kind == VarStmt)
    if s.kind == VarStmt:
      c.varDecls[s.name] = s.line
      if s.init == nil and hasOwned(t):
        c.noInitOwnedVars.incl s.name
    if t.opt:
      # Only a DEFINITE initializer grants ok: a wrapped plain value or a
      # proven optional. An unproven optional (or none) grants nothing.
      if s.init != nil and (s.init.wrapOpt or s.init.unwrapOpt):
        c.facts[s.name & "@ok"] = Fact(lo: 1, hi: 1)
        if t.kind == IntType:
          c.facts[s.name] = initFact
    elif t.kind == IntType:
      c.facts[s.name] = initFact
      if s.init != nil:
        c.recordOptBindingFacts(s.name, s.init)
      if s.kind == LetStmt and s.init != nil:
        let lt = c.resolveLenTarget(s.init)
        if lt.ok and lt.offset == 0:
          c.facts["@lenAlias@" & s.name & "@" & lt.path] = Fact(lo: 1, hi: 1)
    elif t.kind in {SeqType, StringType, SetType, QueueType, DenseMapType, SparseMapType}:
      if s.init == nil:
        c.facts[s.name & ".len"] = Fact(lo: 0, hi: 0) # zero-init = empty
      elif s.init.kind == StrExpr:
        c.facts[s.name & ".len"] =
          Fact(lo: s.init.sval.len, hi: s.init.sval.len)
      elif s.init.kind == IdentExpr and c.factEligibleIdent(s.init):
        c.facts[s.name & ".len"] = c.curFact(s.init.sval & ".len")
    if s.capturedIndex:
      c.capturedIndexFacts(s)
  of AssignStmt:
    if s.updateOp != "" and c.expandIndexedUpdate(s):
      c.checkStmt(s, topLevel)
      return
    if s.lhs.kind == FieldExpr and c.expandPropertyWrite(s):
      c.checkStmt(s, topLevel)
      return
    if s.lhs.kind == IndexExpr:
      let bt = c.expectVal(s.lhs.kids[0])
      if bt.kind in {DenseMapType, SparseMapType}:
        # m[k] = v: strict insert-or-update. Dense: the key must fit the
        # range (there is a slot for every key). Sparse: prove presence
        # (update) or room (insert). Either way the key is present after.
        let mapRoot = s.lhs.kids[0].rootIdent
        if s.lhs.kids[0].kind notin {IdentExpr, FieldExpr} or mapRoot.kind != IdentExpr:
          err(s.lhs.line, "write a table through a variable or field path")
        if not mapRoot.mut:
          err(s.lhs.line, "cannot mutate immutable '" & mapRoot.sval & "'")
        var kt = c.expectVal(s.lhs.kids[1])
        if bt.kind == SparseMapType and c.coerceStrLit(s.lhs.kids[1], bt.elem):
          kt = bt.elem
        if bt.kind == DenseMapType:
          if kt.kind != IntType:
            err(s.lhs.kids[1].line, "table key must be an int")
          s.lhs.kids[1].checkEnumKey(bt.elem, "table key")
          if not exprFact(s.lhs.kids[1]).fits(bt.elem):
            err(s.lhs.kids[1].line, "cannot prove key (" &
              rangeStr(exprFact(s.lhs.kids[1])) & ") is inside " &
              $bt.elem & "; guard or clamp first")
        else:
          if not typeEq(kt, bt.elem):
            err(s.lhs.kids[1].line, "table key must be " & $bt.elem &
              ", got " & $kt)
          if bt.elem.kind == IntType and
              not exprFact(s.lhs.kids[1]).fits(bt.elem):
            err(s.lhs.kids[1].line, "cannot prove key fits " & $bt.elem)
        var vt: Typ = nil
        if s.rhs.kind == NoneExpr:
          if not bt.val.opt:
            err(s.rhs.line, "none needs an optional destination")
          s.rhs.typ = bt.val
          vt = bt.val
        else:
          c.hintEnum(s.rhs, bt.val)
          vt = c.expectVal(s.rhs)
          if c.coerceOpt(s.rhs, bt.val):
            vt = bt.val
          elif c.coerceStrLit(s.rhs, bt.val):
            vt = bt.val
          elif coerceFloatLit(s.rhs, bt.val):
            vt = bt.val
        if not typeEq(vt, bt.val):
          err(s.rhs.sourceStart, "table value must be " & $bt.val & ", got " & $vt)
        if bt.val.kind == IntType and not exprFact(s.rhs).fits(bt.val):
          err(s.rhs.sourceStart, "cannot prove value (" & rangeStr(exprFact(s.rhs)) &
            ") fits " & $bt.val)
        checkCopyRange(s.rhs, bt.val)
        let mname = s.lhs.kids[0].sval
        c.markPlace(s.lhs.kids[0])
        let pk = c.mapFactKey(s.lhs.kids[0], s.lhs.kids[1])
        var lkey = ""
        let mp = c.stablePathName(s.lhs.kids[0])
        if mp != "":
          lkey = mp & ".len"
        let cap = if bt.kind == DenseMapType: bt.setSize else: bt.len
        var lf = Fact(lo: 0, hi: cap)
        if lkey != "":
          lf = c.curFact(lkey)
        if bt.kind == SparseMapType:
          if not ((pk != "" and pk in c.facts) or lf.hi < bt.len):
            err(s.lhs.sourceStart, "cannot prove this write fits: prove '" & mname &
              ".contains(k)' (update) or '" & mname & ".len < " & $bt.len &
              "' (insert) first, or use put (returns false when full)")
        c.dropGrown(c.placeOf(s.lhs.kids[0]), [])
        if lkey != "":
          c.facts[lkey] = Fact(lo: lf.lo, hi: min(lf.hi + 1, cap))
        if pk != "":
          c.facts[pk] = Fact(lo: 1, hi: 1)
        s.lhs.typ = bt.val
        return
    # An assignment target denotes the whole place, including its tag.
    if not c.values(s.lhs):
      c.checkBlind(s.rhs)
      knownProblem()
    if s.lhs.kind == UnionProjectExpr:
      s.lhs = s.lhs.kids[0]
    if s.lhs.unwrapOpt:
      s.lhs.unwrapOpt = false
      s.lhs.typ = if s.lhs.kind == IdentExpr: c.declTypeOf(s.lhs)
        else: optOf(s.lhs.typ)
    let lt = s.lhs.typ
    if pathHasProperty(s.lhs):
      err(s.lhs.line, "container properties are read-only; use container methods")
    # A fresh constructor replaces storage after the old owner is dropped.
    # Descriptor copies still require an explicit copyFrom operation.

    if lt != nil and lt.kind == ChannelType:
      err(s.lhs.line, "a channel cannot be assigned or copied; " &
        "use send and recv")
    let root = s.lhs.rootIdent
    if root.kind != IdentExpr:
      err(s.lhs.line, "cannot assign to this expression")
    if not root.mut:
      if root.symKind == ParamSym:
        if c.cur.kind == FuncRoutine:
          err(s.lhs.line, "cannot assign to parameter '" & root.sval &
            "' (func params are read-only; use a proc with a var parameter)")
        err(s.lhs.line, "cannot assign to parameter '" & root.sval &
          "' (make it a var parameter if it must change)")
      if root.sval in c.tables:
        err(s.lhs.line, "cannot assign to const '" & root.sval & "'")
      err(s.lhs.line, "cannot assign to immutable '" & root.sval &
        "' (declared with let or a loop variable; make it var)")

    var rt: Typ = nil
    if s.rhs.kind == NoneExpr:
      if lt == nil or not lt.opt:
        err(s.rhs.line, "none needs an optional destination")
      s.rhs.typ = lt
      rt = lt
    elif s.rhs.kind == ArrayExpr and lt != nil and lt.kind == ArrayType:
      rt = c.checkArrayLit(s.rhs, lt)
    else:
      if s.rhs.kind in {CallExpr, MethodExpr, FieldExpr, BinExpr, NegExpr}:
        c.allowBigRet = true
      c.hintEnum(s.rhs, lt)
      rt = c.expectVal(s.rhs)
      if c.coerceOpt(s.rhs, lt):
        rt = lt
      elif c.coerceStrLit(s.rhs, lt):
        rt = lt
      elif coerceFloatLit(s.rhs, lt):
        rt = lt
    if s.lhs.kind in {IndexExpr, FieldExpr}:
      c.rejectOwnerEffects(s.lhs, s.rhs)
    if s.rhs.kind == CallExpr and bigRet(rt):
      # The callee fills the destination directly; it must not also be
      # reading that destination as a global, or its facts would lie.
      let callee = s.rhs.sval
      if callee in c.routineAccess:
        if root.symKind == GlobalSym and root.sval in c.routineAccess[callee]:
          err(s.rhs.sourceStart, "cannot assign '" & callee & "(...)' straight into " &
            "global '" & root.sval & "': '" & callee & "' also accesses '" &
            root.sval & "'; store to a local first")
        if root.symKind == ParamSym and root.isVarParam:
          for gname in c.routineAccess[callee]:
            if gname in c.globals and typeEq(c.globals[gname], root.typ):
              err(s.rhs.sourceStart, "cannot assign '" & callee & "(...)' straight " &
                "into var parameter '" & root.sval & "': '" & callee &
                "' accesses global '" & gname & "' of the same type, " &
                "which '" & root.sval & "' might alias; store to a local first")
        let target = c.placeOf(s.lhs)
        for place in c.views(target):
          if place != target and place[0] in c.routineAccess[callee]:
            err(s.line, "cannot assign '" & callee & "(...)' straight into '" &
              root.sval & "': it may name part of '" & place[0] & "', which '" &
              callee & "' uses; store to a local first")
      if c.cur.aliases.len > 0:
        for arg in s.rhs.kids:
          let other = arg.rootIdent
          if other.kind == IdentExpr and other.sval != root.sval and
              c.mayOverlap(c.placeOf(s.lhs), c.placeOf(arg)):
            err(s.line, "cannot assign '" & callee & "(...)' straight into '" &
              root.sval & "': its argument '" & other.sval &
              "' may name the same storage; store to a local first")
    if hasOwned(lt):
      if not freshOwnedValue(s.rhs):
        err(s.rhs.sourceStart, "owning strings and seqs cannot be assigned; use copyFrom")
      markConsumedOwner(s.rhs)
    if not typeEq(lt, rt):
      err(s.rhs.sourceStart, "type mismatch: cannot assign " & $rt & " to " & $lt)
    if lt.kind in {ArrayType, SeqType, QueueType, DenseMapType,
        SparseMapType} and not typeRangeFits(rt, lt):
      err(s.rhs.sourceStart, "cannot copy: element ranges of " & $rt &
        " do not fit " & $lt)
    if lt.opt and rt != nil and rt.opt and not typeRangeFits(rt, lt):
      err(s.rhs.sourceStart, "cannot assign: " & $rt & " does not fit " & $lt)
    # The store proof: the value must fit the declared range invariant.
    if lt.kind == IntType:
      let rf = exprFact(s.rhs)
      if not rf.fits(lt):
        c.unproven(s.rhs.sourceStart, "cannot prove value (" & rangeStr(rf) & ") fits " &
          $lt & "; guard or clamp first", s.rhs)
        s.rhs.assumeFits(lt)
    c.markPlace(s.lhs)
    if lt.hasSequence:
      c.guardBorrows(c.placeOf(s.lhs), s.line)
    if s.lhs.kind == IdentExpr:
      c.delFacts s.lhs.sval
      if lt.kind == UnionType and s.rhs.kind == UnionWrapExpr:
        for member in lt.members:
          if not typeEq(member, s.rhs.kids[0].typ):
            c.facts[s.lhs.sval & "@union" & $member.typeId] = Fact(lo: 1, hi: 1)
      if lt != nil and lt.opt and c.factEligibleIdent(s.lhs):
        # A definite value (wrapped plain or a proven optional) grants ok.
        if s.rhs.wrapOpt or s.rhs.unwrapOpt:
          c.facts[s.lhs.sval & "@ok"] = Fact(lo: 1, hi: 1)
          if lt.kind == IntType:
            c.facts[s.lhs.sval] = exprFact(s.rhs)
      elif c.factName(s.lhs) != "":
        c.facts[s.lhs.sval] = exprFact(s.rhs)
        c.recordOptBindingFacts(s.lhs.sval, s.rhs)
    else:
      # A write reaches every index that may be equal, but neither the
      # containers around its place nor their lengths.
      let path = c.stablePathName(s.lhs)
      c.dropFacts([c.placeOf(s.lhs)])
      let known = path != "" and c.keepsIndexes(c.placeOf(s.lhs), path)
      if known and not lt.opt and lt.kind == IntType:
        c.facts[path] = exprFact(s.rhs)
      if lt != nil and lt.opt and known:
        if path != "" and (s.rhs.wrapOpt or s.rhs.unwrapOpt):
          c.facts[path & "@ok"] = Fact(lo: 1, hi: 1)
  of IfStmt:
    if s.isCase and s.value != nil:
      c.expandCase(s)
      c.checkStmt(s, topLevel)
      return
    let baseMoved = c.movedOwners
    var negAcc = c.facts
    var branchFacts: seq[Table[string, Fact]]
    for i, br in s.elifs:
      c.facts = negAcc
      c.movedOwners = baseMoved
      if i > 0:
        inc c.mutBan # elif conditions may be skipped at runtime
      let known = c.survives:
        if c.expectVal(br.cond).kind != BoolType:
          err(br.cond.line, "condition must be a bool")
      if not known: c.doubt(br.cond) # What it tested stays unknown.
      if i > 0:
        dec c.mutBan
      # Condition side effects persist for everything after: the first
      # condition always runs; later ones only invalidate facts (their
      # mutations are banned), and forgetting early is always sound.
      negAcc = c.facts
      if known: c.addCondFacts(br.cond)
      else: inc c.blind # The test may have guarded anything in this branch.
      c.checkBody(br.body)
      if not known: dec c.blind
      if not alwaysExits(br.body):
        branchFacts.add c.facts
      c.facts = negAcc
      c.movedOwners = baseMoved
      if known: c.addCondFacts(br.cond, negated = true)
      negAcc = c.facts
    if s.elseBody.len > 0:
      c.facts = negAcc
      c.movedOwners = baseMoved
      c.checkBody(s.elseBody)
      if not alwaysExits(s.elseBody):
        branchFacts.add c.facts
    else:
      branchFacts.add negAcc # the fall-through path
    c.movedOwners = baseMoved
    if branchFacts.len == 0:
      c.facts = negAcc # everything after is unreachable
    elif branchFacts.len == 1:
      c.facts = branchFacts[0]
    else:
      c.facts = c.joinFacts(branchFacts)
  of WhileStmt:
    # A run-time cap is evaluated once, before the first test.
    if s.hi != nil:
      inc c.mutBan
      let capType = c.expectVal(s.hi)
      dec c.mutBan
      rejectOpt(capType, s.hi)
      if capType.kind != IntType:
        err(s.hi.line, "max bound must be an int, got " & $capType)
      if s.hi.rhi < 1:
        err(s.hi.line, "max bound must be at least 1")
      var written: HashSet[string]
      c.collectAssignedExpr(s.hi, written)
      if written.len > 0:
        err(s.hi.line, "a max bound cannot change variables; it runs " &
          "before the condition, so compute it in a 'let' first")
    # Facts about anything the body can change do not survive an iteration
    # (except widened accumulators); facts from the condition are
    # re-established on every entry.
    let entry = c.facts
    var assigned: HashSet[string]
    c.collectAssigned(s.body, assigned)
    var writes: Writes
    c.collectWrites(s.body, writes)
    c.dropFacts(writes.places)
    var conditionWrites: HashSet[string]
    c.collectAssignedExpr(s.cond, conditionWrites)
    var widenCandidates: HashSet[string]
    for name in assigned:
      if name notin conditionWrites:
        widenCandidates.incl name
    # What holds after any number of passes also holds in the condition:
    # an index that only grows stays at or above its first value.
    for n, f in c.accumWiden(s, widenCandidates, fullFact(), entry, -1):
      c.facts[n] = f
    inc c.mutBan # the condition re-runs every iteration
    if c.expectVal(s.cond).kind != BoolType:
      err(s.cond.line, "condition must be a bool")
    dec c.mutBan
    # The termination proof: progress on every path back to the condition,
    # or an explicit cap. Its trip bound feeds accumulator widening. Steps
    # that need the body's own facts are proven after the body is checked.
    let capped = s.maxTrips > 0 or s.hi != nil
    let head = c.facts
    var proof = c.proveWhile(s, entry, assigned, DeclaredSteps)
    var pending, endless = false
    if capped:
      let cap = if s.hi == nil: s.maxTrips else: s.hi.rhi
      if not proof.proven or proof.trips < 0 or proof.trips > cap:
        proof = LoopVerdict(proven: true, trips: cap)
    elif not proof.proven:
      pending = c.proveWhile(s, entry, assigned, GuessedSteps).proven
      if pending:
        proof.trips = -1
      else:
        # Reported below, unless the block turns out to be the reason.
        endless = true
        proof.trips = -1
    s.tripBound = if proof.trips < 0: IntHigh else: proof.trips
    let widenedIn = c.accumWiden(s, widenCandidates, fullFact(), entry,
      (if proof.trips < 0: -1'i64 else: max(0'i64, proof.trips - 1)))
    let widenedOut = c.accumWiden(s, widenCandidates, fullFact(), entry,
      proof.trips)
    for n, f in widenedIn:
      c.facts[n] = f
    var dropped = c.facts
    for n, f in widenedOut:
      dropped[n] = f
    c.addCondFacts(s.cond)
    let savedMoved = c.movedOwners
    let
      mistakes = c.mistakes
      doubted = c.doubted
    c.loopWiths.add c.withDepth
    if endless: inc c.blind
    c.checkBody(s.body)
    if endless:
      dec c.blind
      if c.mistakes > mistakes: knownProblem()
      c.doubted = doubted # Proofs in the block failed because of this loop.
      err(s.line, unprovenWhile(proof.reason))
    discard c.loopWiths.pop
    c.movedOwners = savedMoved
    if pending and c.mistakes == mistakes:
      c.facts = head
      proof = c.proveWhile(s, entry, assigned, CheckedSteps)
      if not proof.proven:
        err(s.line, unprovenWhile(proof.reason))
      s.tripBound = if proof.trips < 0: IntHigh else: proof.trips
    c.facts = dropped
    var atCap: Table[string, Fact]
    if s.elseBody.len > 0:
      # Only a condition that is still true at the cap leads here.
      c.addCondFacts(s.cond)
      c.checkBody(s.elseBody)
      c.movedOwners = savedMoved
      atCap = c.facts
      c.facts = dropped
    # After the loop the condition is false - but only if the loop cannot
    # leave any other way (break, or a cap without an else).
    if (not capped or s.elseBody.len > 0) and not hasLoopBreak(s.body):
      c.addCondFacts(s.cond, negated = true)
    if s.elseBody.len > 0 and not alwaysExits(s.elseBody):
      c.facts = c.joinFacts(@[c.facts, atCap])
  of ForStmt:
    # The bound of a generated loop folds to a number, so look at it first.
    let container = if s.hi.kind == FieldExpr and s.hi.loopLen: s.hi.kids[0] else: nil
    let loT = c.expectVal(s.lo)
    let hiT = c.expectVal(s.hi)
    if container != nil:
      c.nameEnumIndex(s, container.typ)
    rejectOpt(loT, s.lo)
    rejectOpt(hiT, s.hi)
    if loT.isEnum or hiT.isEnum:
      err(s.line, "for loop bounds must be ints; use 'for x in " &
        $(if loT.isEnum: loT else: hiT) & ":' to visit every member")
    if loT.kind != IntType or hiT.kind != IntType:
      err((if loT.kind != IntType: s.lo else: s.hi).sourceStart, "for loop bounds must be ints")
    if c.isDeclared(s.name):
      err(s.line, "'" & s.name & "' is already declared (shadowing is not allowed)")
    let lof = exprFact(s.lo)
    let hif = exprFact(s.hi)
    var iHi = hif.hi
    if s.descending:
      if lof.lo == IntLow:
        err(s.lo.sourceStart, "cannot prove the descending loop bound stays above " &
          "int64.min; use a ranged lower bound")
    elif s.inclusive:
      if iHi == IntHigh:
        err(s.hi.sourceStart, "cannot prove the inclusive loop bound stays below " &
          "int64.max; use ..< or a ranged bound")
    else:
      iHi = satSub(iHi, 1).v
    let
      span = satSub(iHi, lof.lo)
      count = satAdd(span.v, 1)
      finiteTrips = not span.ov and not count.ov
    s.tripBound =
      if span.ov and iHi < lof.lo: 0'i64
      elif finiteTrips: max(0'i64, count.v)
      else: IntHigh
    let loopFact = Fact(lo: lof.lo, hi: iHi)
    var assigned: HashSet[string]
    c.collectAssigned(s.body, assigned)
    var writes: Writes
    c.collectWrites(s.body, writes)
    if s.body.len > 0 and s.body[0].borrow != nil and s.hi.kind == FieldExpr:
      for written, resizes in writes:
        if resizes and c.mayReach(written, c.placeOf(s.hi.kids[0])):
          err(s.line, "cannot change the length of '" &
            placeText(c.placeOf(s.hi.kids[0])) & "' while iterating it")
    # Simple accumulators keep a widened fact instead of losing everything.
    let widenedIn =
      if finiteTrips:
        c.accumWiden(s, assigned, loopFact, c.facts,
          max(0'i64, s.tripBound - 1))
      else:
        initTable[string, Fact]()
    let widenedOut =
      if finiteTrips:
        c.accumWiden(s, assigned, loopFact, c.facts, s.tripBound)
      else:
        initTable[string, Fact]()
    c.dropFacts(writes.places)
    var dropped = c.facts
    for n, f in widenedOut:
      dropped[n] = f
    for n, f in widenedIn:
      c.facts[n] = f
    c.scopes.add initTable[string, Sym]()
    c.scopes[^1][s.name] = Sym(kind: LocalSym, typ: intType(), mutable: false)
    c.facts[s.name] = loopFact
    if c.rests(s.lo) or c.rests(s.hi): c.doubt(s.name)
    let loBoundName = c.factOrLenName(s.lo)
    if loBoundName != "" and not c.pathWritten(writes, loBoundName):
      c.facts[s.name & "@diff@" & loBoundName] = Fact(lo: 0, hi: IntHigh)
      c.facts[loBoundName & "@diff@" & s.name] = Fact(lo: IntLow, hi: 0)
      c.setOptPairDiff(s.name, loBoundName, lo = 0, hi = IntHigh)
    let hiBoundName = c.factOrLenName(s.hi)
    if hiBoundName != "" and not c.pathWritten(writes, hiBoundName):
      if s.inclusive or s.descending:
        c.facts[hiBoundName & "@diff@" & s.name] = Fact(lo: 0, hi: IntHigh)
        c.facts[s.name & "@diff@" & hiBoundName] = Fact(lo: IntLow, hi: 0)
        c.setOptPairDiff(hiBoundName, s.name, lo = 0, hi = IntHigh)
      else:
        c.facts[hiBoundName & "@diff@" & s.name] = Fact(lo: 1, hi: IntHigh, notZero: true)
        c.facts[s.name & "@diff@" & hiBoundName] = Fact(lo: IntLow, hi: -1, notZero: true)
        c.setOptPairDiff(hiBoundName, s.name, lo = 1, hi = IntHigh, nz = true)
    # Counting down starts at the upper bound, so it holds there too.
    let lt = c.resolveLenTarget(s.hi)
    if lt.ok and lt.offset <= 0:
      if not c.pathWritten(writes, lt.path):
        let index = Expr(kind: IdentExpr, sval: s.name, typ: intType(),
          symKind: LocalSym)
        if s.inclusive:
          if lt.offset == 0:
            c.recordIndexFact(lt.path, index, -1)
          else:
            let maxShift = min(-lt.offset - 1, 4'i64)
            for sh in 0'i64 .. maxShift:
              c.recordIndexFact(lt.path, index, sh)
        else:
          let maxShift = min(-lt.offset, 4'i64)
          for sh in 0'i64 .. maxShift:
            c.recordIndexFact(lt.path, index, sh)
    let savedMoved = c.movedOwners
    c.loopWiths.add c.withDepth
    c.checkStmts(s.body)
    discard c.loopWiths.pop
    discard c.scopes.pop
    c.movedOwners = savedMoved
    c.facts = dropped
    c.facts.del s.name
  of LoopStmt:
    if c.cur.kind != ThreadRoutine or not topLevel:
      err(s.line, "loop is only allowed at the top level of a thread body")
    var writes: Writes
    c.collectWrites(s.body, writes)
    c.dropFacts(writes.places)
    let dropped = c.facts
    let savedMoved = c.movedOwners
    c.loopWiths.add c.withDepth
    c.checkBody(s.body)
    discard c.loopWiths.pop
    c.movedOwners = savedMoved
    c.facts = dropped
  of BlockStmt:
    c.checkBody(s.body)
  of ForEachStmt:
    if c.expandEnumLoop(s):
      c.checkStmt(s, topLevel)
      return
    let source = if s.name2 != "": copyUpdateExpr(s.value) else: nil
    let t = c.expectVal(s.value)
    if source != nil and t.kind in {ArrayType, SeqType, StringType}:
      s.value = source
      if source.rootIdent.kind != IdentExpr:
        err(s.line, "iterate a container through a variable path")
      c.expandIndexedLoop(s)
      c.checkStmt(s, topLevel)
      return
    if t.kind notin {ArrayType, SeqType, StringType, SetType, QueueType, DenseMapType, SparseMapType}:
      err(s.value.sourceStart, "for-in needs an array, seq, string, set, queue, or table to " &
        "iterate, got " & $t)
    if s.name2.len > 0 and t.kind notin {DenseMapType, SparseMapType}:
      err(s.line, "a " & $t & " has no index or key; iterate with one variable")
    let root = s.value.rootIdent
    if root.kind != IdentExpr:
      err(s.value.sourceStart, "iterate a container through a variable path")
    if pathHasMapIndex(s.value):
      err(s.value.sourceStart, "a table element cannot be iterated in place; copy it out")
    if c.isDeclared(s.name):
      err(s.line, "'" & s.name & "' is already declared (shadowing is not allowed)")
    var assigned: HashSet[string]
    c.collectAssigned(s.body, assigned)
    var writes: Writes
    c.collectWrites(s.body, writes)
    c.checkIterated(s, t, writes)
    s.tripBound = if t.dynamic: -1
      elif t.kind == SetType: t.setSize else: t.len
    let elemT =
      if t.kind in {ArrayType, SeqType, QueueType}: t.elem
      elif t.kind in {SetType, DenseMapType, SparseMapType}: t.elem
      else: intType(0, 255)
    s.typ = elemT # recorded for codegen
    if t.kind in {DenseMapType, SparseMapType}:
      s.typ2 = t.val
    # Accumulators widen here too: the element variable is the loop
    # variable, bounded by the element type.
    let wideningBound = if t.dynamic: IntHigh else: s.tripBound
    let widenedIn = c.accumWiden(s, assigned, typeFact(elemT), c.facts,
      max(0'i64, wideningBound - 1))
    let widenedOut = c.accumWiden(s, assigned, typeFact(elemT), c.facts,
      wideningBound)
    c.dropFacts(writes.places)
    var dropped = c.facts
    for n, f in widenedOut:
      dropped[n] = f
    for n, f in widenedIn:
      c.facts[n] = f
    c.scopes.add initTable[string, Sym]()
    c.scopes[^1][s.name] = Sym(kind: LocalSym, typ: elemT, mutable: false,
      isBorrowLocal: hasOwned(elemT))
    if s.name2.len > 0:
      if c.isDeclared(s.name2):
        err(s.line, "'" & s.name2 & "' is already declared")
      c.scopes[^1][s.name2] = Sym(kind: LocalSym, typ: t.val, mutable: false,
        isBorrowLocal: hasOwned(t.val))
    if t.kind in {DenseMapType, SparseMapType} and s.value.kind == IdentExpr and
        c.factEligibleIdent(s.value):
      # The loop key is contained by construction, and the map cannot
      # change during iteration.
      c.facts[s.value.sval & "@" & s.name] = Fact(lo: 1, hi: 1)
    let savedMoved = c.movedOwners
    let addedIter = root.sval notin c.iteratingOwners
    c.iteratingOwners.incl root.sval
    c.loopWiths.add c.withDepth
    c.checkStmts(s.body)
    if addedIter:
      c.iteratingOwners.excl root.sval
    c.movedOwners = savedMoved
    c.collectWrites(s.body, writes)
    c.checkIterated(s, t, writes)
    discard c.loopWiths.pop
    discard c.scopes.pop
    c.facts = dropped
    c.facts.del s.name
  of WithStmt:
    if c.cur.kind == FuncRoutine:
      err(s.line, "with is not allowed in func (start/end are side effects)")
    c.markModified(s.name) # start/end write the target through var
    c.delFacts s.name
    if s.name in c.globals and c.globals[s.name].kind == ChannelType:
      err(s.line, "a channel is not a with resource; it synchronizes " &
        "itself (use send and recv)")
    if s.name in c.globals and c.globals[s.name].kind == LockType:
      # Builtin protocol: start = acquire the mutex, end = release it.
      s.typ = c.globals[s.name]
    else:
      # User protocol: with x calls start(x) on entry and end(x) on exit.
      let t = c.expectVal(s.lhs)
      if not s.lhs.mut:
        err(s.line, "with target '" & s.name & "' must be mutable")
      let want = "proc name(x: var " & $t & ")"
      var hooks = s.resourceHooks
      for i in 0 ..< 2:
        var pn = hooks[i]
        if pn in c.moduleViews:
          var matches: seq[string]
          for candidate in c.overloads[pn]:
            if candidate in c.routineTab:
              let routine = c.routineTab[candidate]
              if routine.params.len == 1 and typeEq(routine.params[0].typ, t):
                matches.add candidate
          if matches.len > 1:
            err(s.line, "ambiguous imported name '" & c.moduleViews[pn] &
              "'; qualify it with an alias")
          if matches.len == 1: pn = matches[0]
        hooks[i] = pn
        if pn notin c.allRoutines:
          err(s.line, "with on a " & $t & " needs a '" & pn & "' proc: " & want)
        if pn notin c.checked:
          err(s.line, "'" & pn & "' must be declared before this with statement")
        if pn notin c.routineTab:
          err(s.line, "with on a " & $t & " needs a concrete '" & pn & "' proc: " & want)
        let r = c.routineTab[pn]
        if r.kind != ProcRoutine or r.params.len != 1 or not r.params[0].isVar or
            not typeEq(r.params[0].typ, t) or not typeRangeEq(r.params[0].typ, t) or
            not r.ret.isNil:
          err(s.line, "with on a " & $t & " needs '" & pn & "' to be: " & want)
        discard c.checkExpr(Expr(kind: CallExpr, sval: pn,
          kids: @[s.lhs], line: s.line))
      s.hooks = @[hooks[0], hooks[1]]
      for pn in s.resourceHooks:
        var effects: Writes
        c.addCallee(effects, pn)
        c.dropFacts(effects.places)
        if c.heldLocks.len > 0 and pn in c.routineLocks:
          for xl in c.routineLocks[pn]:
            for hl in c.heldLocks:
              if c.lockOrder[xl] <= c.lockOrder[hl]:
                err(s.line, "deadlock risk: '" & pn & "' acquires lock '" &
                  xl & "' while '" & hl & "' is held; locks must be " &
                  "acquired in declaration order")
      s.typ = t
    let isLock = s.typ != nil and s.typ.kind == LockType
    if isLock:
      # Deadlock freedom by total order: locks may only be acquired in
      # declaration order, so a cycle of waiters cannot exist.
      for hl in c.heldLocks:
        if s.name == hl:
          err(s.line, "deadlock: lock '" & s.name & "' is already held")
        if c.lockOrder[s.name] <= c.lockOrder[hl]:
          err(s.line, "deadlock risk: locks must be acquired in " &
            "declaration order; '" & s.name & "' is declared before '" &
            hl & "', which is already held (swap the with blocks, or " &
            "swap the two lock declarations)")
      c.heldLocks.add s.name
    inc c.withDepth
    c.checkBody(s.body)
    dec c.withDepth
    if not isLock:
      # end(x) runs after the body and may write globals too.
      c.delFacts s.name
      for pn in s.resourceHooks:
        var effects: Writes
        c.addCallee(effects, pn)
        c.dropFacts(effects.places)
    if isLock:
      discard c.heldLocks.pop
      # Facts proven under the lock die with it: another thread may take
      # the lock and write before we ever hold it again.
      var stale: seq[string]
      for k in c.facts.keys:
        if k.startsWith("@opt@"):
          let bar = k.find('|')
          if bar >= 0:
            for token in k[bar + 1 .. ^1].split('|'):
              let root = token.split(".")[0]
              if root in c.sharedProt and s.name in c.sharedProt[root]:
                stale.add k
                break
          continue
        let root = k.split("@")[0].split(".")[0]
        let dependency = if "@" in k: k.split("@")[^1] else: ""
        if (root in c.sharedProt and s.name in c.sharedProt[root]) or
            (dependency in c.sharedProt and
              s.name in c.sharedProt[dependency]):
          stale.add k
      for k in stale:
        c.facts.del k
  of ReturnStmt:
    if c.withDepth > 0:
      err(s.line, "cannot return inside a with block (its end would never run)")
    if c.cur.kind == ThreadRoutine:
      err(s.line, "threads do not return; let the body end instead")
    if c.cur.ret.hasBroken or (c.cur.ret.isNil and c.cur.kind == FuncRoutine):
      c.checkBlind(s.value)
      knownProblem()
    if c.cur.ret.isNil:
      if s.value != nil:
        err(s.value.sourceStart, "'" & c.cur.name & "' has no return type")
    else:
      if s.value == nil:
        err(s.line, "return needs a value of type " & $c.cur.ret)
      var t: Typ = nil
      if s.value.kind == NoneExpr:
        if not c.cur.ret.opt:
          err(s.value.sourceStart, "none needs an optional return type")
        s.value.typ = c.cur.ret
        t = c.cur.ret
      elif s.value.kind == ArrayExpr and c.cur.ret.kind == ArrayType:
        t = c.checkArrayLit(s.value, c.cur.ret)
      else:
        if s.value.kind in {CallExpr, MethodExpr, FieldExpr, BinExpr, NegExpr}:
          c.allowBigRet = true
        c.inReturnTransfer = hasOwned(c.cur.ret)
        c.hintEnum(s.value, c.cur.ret)
        t = c.expectVal(s.value)
        c.inReturnTransfer = false
        if c.coerceOpt(s.value, c.cur.ret):
          t = c.cur.ret
        elif coerceFloatLit(s.value, c.cur.ret):
          t = c.cur.ret
        elif c.coerceStrLit(s.value, c.cur.ret):
          t = c.cur.ret
        elif coerceFloatLit(s.value, c.cur.ret):
          t = c.cur.ret
      if not typeEq(t, c.cur.ret):
        err(s.value.sourceStart, "return type mismatch: got " & $t & ", expected " & $c.cur.ret)
      if c.cur.ret.kind == IntType:
        let rf = exprFact(s.value)
        if not rf.fits(c.cur.ret):
          c.unproven(s.value.sourceStart, "cannot prove return value (" & rangeStr(rf) &
            ") fits " & $c.cur.ret & "; guard or clamp first", s.value)
      checkCopyRange(s.value, c.cur.ret)
      if hasOwned(c.cur.ret):
        if not freshOwnedValue(s.value):
          var target = s.value
          while target.kind in {UnionWrapExpr, UnionProjectExpr} and
              target.kids.len > 0:
            target = target.kids[0]
          if target.kind == IdentExpr:
            case target.symKind
            of ParamSym:
              err(s.value.sourceStart, "borrowed parameter '" & target.sval &
                "' cannot be returned")
            of GlobalSym:
              err(s.value.sourceStart, "global owner '" & target.sval &
                "' cannot be moved or returned")
            else:
              err(s.value.sourceStart, "borrowed value '" & target.sval &
                "' cannot be returned")
          if target.kind == StrExpr:
            err(s.value.sourceStart, "cannot return a string literal as an owning string; " &
              "allocate into a local string first")
          if target.kind in {FieldExpr, IndexExpr}:
            let root = target.rootIdent
            let owner = if root.kind == IdentExpr: "'" & root.sval & "'"
              else: "an owner"
            err(s.value.sourceStart, "cannot move a field or element out of " & owner &
              "; return the whole owner or copy with copyFrom")
          err(s.value.sourceStart, "cannot copy owning value on return; " &
            "return a local owner or fresh value")
        markConsumedOwner(s.value)
  of BreakStmt:
    if c.loopWiths.len == 0:
      err(s.line, "break outside a loop")
    if c.withDepth != c.loopWiths[^1]:
      err(s.line, "cannot break out of a with block (its end would never run)")
  of ContinueStmt:
    if c.loopWiths.len == 0:
      err(s.line, "continue outside a loop")
    if c.withDepth != c.loopWiths[^1]:
      err(s.line, "cannot continue out of a with block (its end would never run)")
  of EchoStmt:
    if c.cur.kind == FuncRoutine:
      err(s.line, "echo is a side effect; not allowed in func")
    var failed = false
    for a in s.args:
      let fine = c.survives:
        let at = c.expectVal(a)
        rejectOpt(at, a)
        if at.kind notin {IntType, BoolType, StringLitType, StringType,
            FloatType}:
          err(a.line, "cannot echo a " & $a.typ)
      if not fine: failed = true
    if failed: knownProblem()
    for i, a in s.args:
      if hasOwned(a.typ):
        for j in i + 1 ..< s.args.len:
          c.rejectOwnerEffects(a, s.args[j])
  of DiscardStmt:
    discard c.checkExpr(s.value)
    s.value.checkEnumUse()
  of CallStmt:
    let name = s.value.sval.strip(chars = {'@'})
    let t = c.checkExpr(s.value)
    s.value.checkEnumUse()
    if not t.isNil:
      err(s.line, "return value of '" & name &
        "' is discarded (use discard or assign it)")

## Smallest-Scope Enforcement (Power of 10, rule 6)

proc stmtUsesName(s: Stmt, name: string): bool =
  if s.kind == WithStmt and s.name == name:
    return true
  for e in [s.init, s.lhs, s.rhs, s.cond, s.lo, s.hi, s.value]:
    if containsIdent(e, name):
      return true
  for a in s.args:
    if containsIdent(a, name):
      return true
  for st in s.body:
    if stmtUsesName(st, name):
      return true
  for br in s.elifs:
    if containsIdent(br.cond, name):
      return true
    for st in br.body:
      if stmtUsesName(st, name):
        return true
  for st in s.elseBody:
    if stmtUsesName(st, name):
      return true

proc mayReadFirst(body: seq[Stmt], name: string, written: var bool): bool =
  ## Could this body observe `name`'s value from before it runs?
  ## Conservative: true means "possibly"; false is a proof that every
  ## path fully overwrites the location before any read.
  for s in body:
    if written:
      return false
    case s.kind
    of AssignStmt:
      if containsIdent(s.rhs, name):
        return true
      if s.lhs.kind == IdentExpr and s.lhs.sval == name:
        written = true
      elif containsIdent(s.lhs, name):
        return true # a partial write keeps the rest of the old value
    of VarStmt, LetStmt:
      if containsIdent(s.init, name):
        return true
    of IfStmt:
      var allWrote = s.elseBody.len > 0
      for br in s.elifs:
        if containsIdent(br.cond, name):
          return true
        var w = written
        if mayReadFirst(br.body, name, w):
          return true
        if not w:
          allWrote = false
      var w = written
      if mayReadFirst(s.elseBody, name, w):
        return true
      if not w:
        allWrote = false
      if allWrote:
        written = true
    of WhileStmt:
      if containsIdent(s.cond, name) or containsIdent(s.hi, name):
        return true
      var w = written
      if mayReadFirst(s.body, name, w):
        return true # zero iterations possible: body writes don't count
      w = written
      if mayReadFirst(s.elseBody, name, w):
        return true
    of ForStmt:
      if containsIdent(s.lo, name) or containsIdent(s.hi, name):
        return true
      var w = written
      if mayReadFirst(s.body, name, w):
        return true
    of ForEachStmt:
      if containsIdent(s.value, name):
        return true
      var w = written
      if mayReadFirst(s.body, name, w):
        return true
    of LoopStmt:
      var w = written
      if mayReadFirst(s.body, name, w):
        return true
    of WithStmt:
      if s.name == name or containsIdent(s.lhs, name):
        return true
      if mayReadFirst(s.body, name, written):
        return true
    of BlockStmt:
      if mayReadFirst(s.body, name, written):
        return true
    of ReturnStmt:
      if containsIdent(s.value, name):
        return true
      return false # this path ends without reading
    of BreakStmt, ContinueStmt:
      return false
    of EchoStmt:
      for a in s.args:
        if containsIdent(a, name):
          return true
    of DiscardStmt, CallStmt:
      if containsIdent(s.value, name):
        return true
  false

proc narrowTarget(u: Stmt, name: string): string =
  ## If every use of a local lives inside this one statement, can (and
  ## therefore must) the declaration move inside it? Returns the error
  ## text, or "" when moving would change meaning.
  case u.kind
  of BlockStmt:
    if u.isCase:
      # The subject is read before any arm runs.
      if containsIdent(u.body[0].init, name): return ""
      return narrowTarget(u.body[1], name)
    if u.syntheticBlock: return ""
    "'" & name & "' is only used inside the block at line " &
      $u.line.lineNumber & "; declare it inside the block"
  of WithStmt:
    if u.name == name or containsIdent(u.lhs, name):
      return ""
    "'" & name & "' is only used inside the with block at line " &
      $u.line.lineNumber & "; declare it there"
  of IfStmt:
    var inBranches = 0
    for br in u.elifs:
      if containsIdent(br.cond, name):
        return ""
      var found = false
      for st in br.body:
        if stmtUsesName(st, name):
          found = true
      if found:
        inBranches.inc
    var inElse = false
    for st in u.elseBody:
      if stmtUsesName(st, name):
        inElse = true
    if inElse:
      inBranches.inc
    if inBranches != 1:
      return ""
    let (part, whole) = if u.isCase: ("arm", "case") else: ("branch", "if")
    "'" & name & "' is only used inside one " & part & " of the " & whole &
      " at line " & $u.line.lineNumber & "; declare it in that " & part
  of WhileStmt, ForStmt, ForEachStmt, LoopStmt:
    for e in [u.cond, u.lo, u.hi, u.value]:
      if containsIdent(e, name):
        return ""
    for st in u.elseBody:
      if stmtUsesName(st, name):
        return "" # Used at the cap, after the loop.
    var w = false
    if mayReadFirst(u.body, name, w):
      return "" # carries a value across iterations; must stay outside
    "'" & name & "' is only used inside the loop at line " &
      $u.line.lineNumber & " and never carries a value across " &
      "iterations; declare it inside the loop"
  else:
    ""

proc checkSmallestScope(c: Ctx, body: seq[Stmt]) =
  ## A local declared wider than its use must move in. Only literal or
  ## missing initializers are considered: their evaluation is timing-
  ## independent, so moving the declaration provably changes nothing.
  for i, s in body:
    if s.kind in {VarStmt, LetStmt} and
        (s.init == nil or s.init.kind in {IntExpr, FloatExpr, BoolExpr,
          StrExpr}):
      var users: seq[int]
      for j in (i + 1) ..< body.len:
        if stmtUsesName(body[j], s.name):
          users.add j
      if users.len == 1:
        let msg = narrowTarget(body[users[0]], s.name)
        if msg != "" and not c.excused(s.name):
          c.errors.noteStyle(s.line, msg)
    c.checkSmallestScope(s.body)
    for br in s.elifs:
      c.checkSmallestScope(br.body)
    c.checkSmallestScope(s.elseBody)

proc checkRoutine(c: var Ctx, r: Routine) =
  if r.ret != nil and r.ret.kind == CStringType:
    err(r.line, "cstring cannot be returned; " &
      "convert with toCString() in the calling scope")
  validateOwnedType(r.ret, r.line)
  c.cur = r
  c.withDepth = 0
  c.loopWiths = @[]
  c.facts = initTable[string, Fact]()
  c.factPaths = default(Table[string, seq[Place]])
  c.heldLocks = @[]
  c.varDecls = initTable[string, int]()
  c.modified = initHashSet[string]()
  c.allowBigRet = false
  c.inReturnTransfer = false
  c.movedOwners = initHashSet[string]()
  c.iteratingOwners = initHashSet[string]()
  c.noInitOwnedVars = initHashSet[string]()
  c.borrows = @[]
  c.doubted = initHashSet[string]()
  c.here = nil
  c.blind = 0
  c.failures = 0
  case r.kind
  of ThreadRoutine:
    if r.params.len > 0:
      err(r.line, "threads take no parameters")
    if not r.ret.isNil:
      err(r.line, "threads do not return a value")
  of FuncRoutine:
    if r.ret.isNil:
      c.errors.note(r.line, "func must have a return type (use proc for side effects)")
      c.unknown.incl r.name
  of ProcRoutine:
    discard
  c.checkDefaults(r)
  var paramScope = initTable[string, Sym]()
  proc declare(c: var Ctx, pm: Param) =
    let place = if pm.line > 0: pm.line else: r.line
    validateOwnedType(pm.typ, place)
    if pm.typ.kind in {LockType, ChannelType}:
      err(place, "a " & (if pm.typ.kind == LockType: "Lock" else: "channel") &
        " cannot be a parameter; name the global directly")
    if pm.isVar and r.kind == FuncRoutine:
      err(place, "func parameters are read-only; var parameters are not allowed")
    if pm.name in paramScope or pm.name in c.usedNames:
      err(place, "duplicate or shadowing parameter name: '" & pm.name & "'")
    if pm.isVar:
      c.varDecls[pm.name] = place
    paramScope[pm.name] = Sym(kind: ParamSym, typ: pm.typ,
      mutable: pm.isVar, isVarParam: pm.isVar)
  for pm in r.params.mitems:
    if pm.typ.hasBroken or not c.survives(c.declare(pm)):
      # Already reported; callers of a func need not pass variables.
      if r.kind == FuncRoutine: pm.isVar = false
      paramScope[pm.name] = Sym(kind: ParamSym, typ: intType(), unknown: true,
        mutable: pm.isVar, isVarParam: pm.isVar)
  c.scopes = @[paramScope, initTable[string, Sym]()]
  c.checkStmts(r.body, topLevel = true)
  if not r.ret.isNil and c.failures == 0 and not alwaysReturns(r.body):
    err(r.line, "'" & r.name & "': not all code paths return a value")
  # Mutability is strategic: var means it changes. A var that never
  # changes must be a let (or a plain parameter).
  for vname, vline in c.varDecls:
    if vname notin c.modified and (vname, vline) notin c.unusedNames and
        not c.excused(vname):
      var isParam = false
      for pm in r.params:
        if pm.name == vname:
          isParam = true
      if isParam:
        if r.name in ["start", "end"] or r.sourceName in ["start", "end"]:
          continue # the with protocol imposes the var signature
        c.errors.noteStyle(vline, "var parameter '" & vname & "' is never modified in '" &
          r.name & "'; remove var")
      else:
        c.errors.noteStyle(vline, "'" & vname & "' is never modified; declare it with " &
          "let instead of var")
  c.checkBorrowsWritten()
  c.checkSmallestScope(r.body)
  c.recordEffects(r)
  c.checked.incl r.name

## Generic Instantiation

proc mangleVal(v: int64): string =
  if v < 0: "m" & $(0'u64 - cast[uint64](v)) else: $v

proc mangleTyp(t: Typ): string =
  result =
    case t.kind
    of IntType:
      if t.dname != "": t.dname
      elif t.isFullRange: "int"
      else: mangleVal(t.rlo) & "_" & mangleVal(t.rhi)
    of FloatType: t.dname
    of BoolType: "bool"
    of CStringType: "cstring"
    of StringType: (if t.dynamic: "strdyn" else: "str" & $t.len)
    of SeqType:
      (if t.dynamic: "seqdyn_" else: "seq" & $t.len & "_") &
        mangleTyp(t.elem)
    of ObjectType, UnionType, OpaqueType: t.name
    of ArrayType:
      "arr" & (if t.index != nil: t.index.name else: $t.len) & "_" &
        mangleTyp(t.elem)
    else: "x"
  if t.opt:
    result.add "opt"

proc bindingKey(t: Typ): string =
  ## Retains exact widths in addition to the canonical semantic identity.
  if t.isNil:
    return "nil"
  result = typeIdentity(t) & ";width=" & $t.width
  for child in [t.elem, t.val, t.index]:
    let key = bindingKey(child)
    result.add ";" & $key.len & ":" & key

proc isNumericLiteral(e: Expr): bool =
  if e.isNil or e.typ.isEnum: return false
  if e.kind in {IntExpr, FloatExpr}: return true
  if e.kind == NegExpr and e.kids.len == 1 and e.kids[0].kind in {IntExpr, FloatExpr}:
    return true
  false

proc unifyPat(c: Ctx, pat, at: Typ, sizes: var Table[string, int64],
    typs: var Table[string, Typ], order: var seq[string],
    line: int, gname: string, argExpr: Expr = nil) =
  ## Match a $-pattern against a concrete argument type, binding every
  ## $name on first sight and demanding agreement after that.
  if pat.isNil or at.isNil:
    return
  if pat.kind == IntType and pat.genericRange:
    if at.kind != IntType or pat.opt != at.opt:
      err(line, "generic '" & gname & "': expected " & $pat & ", got " & $at)
    return
  if pat.kind == TypeVarType:
    if pat.gname in typs:
      let prev = typs[pat.gname]
      if argExpr != nil and isNumericLiteral(argExpr):
        if prev.kind == IntType and not prev.opt and at.kind == IntType and not at.opt:
          return
        if prev.kind == FloatType and not prev.opt and at.kind in {IntType, FloatType} and
            not at.opt:
          return
      if not (typeEq(prev, at) and typeRangeEq(prev, at) and
          prev.opt == at.opt):
        err(line, "generic '" & gname & "': $" & pat.gname &
          " is bound to both " & $prev & " and " & $at)
    else:
      typs[pat.gname] = at
      order.add pat.gname
    return
  if pat.genericName != "":
    if at.genericName != pat.genericName or at.genericArgs.len != pat.genericArgs.len or
        pat.opt != at.opt:
      err(line, "generic '" & gname & "': expected " & $pat & ", got " & $at)
    for idx, pa in pat.genericArgs:
      let aa = at.genericArgs[idx]
      if pa.isSize:
        if not aa.isSize:
          err(line, "generic '" & gname & "': expected size argument in " & pat.genericName)
        if pa.sizeVar != "":
          if pa.sizeVar in sizes:
            if sizes[pa.sizeVar] != aa.sizeVal:
              err(line, "generic '" & gname & "': $" & pa.sizeVar &
                " is bound to both " & $sizes[pa.sizeVar] & " and " & $aa.sizeVal)
          else:
            sizes[pa.sizeVar] = aa.sizeVal
            order.add pa.sizeVar
        elif pa.sizeVal != aa.sizeVal:
          err(line, "generic '" & gname & "': expected " & $pa.sizeVal & ", got " & $aa.sizeVal)
      else:
        if aa.isSize:
          err(line, "generic '" & gname & "': expected type argument in " & pat.genericName)
        c.unifyPat(pa.typ, aa.typ, sizes, typs, order, line, gname)
    return
  if pat.kind != at.kind:
    err(line, "generic '" & gname & "': expected " & $pat & ", got " & $at)
  if pat.dynamic != at.dynamic:
    err(line, "generic '" & gname & "': expected " & $pat & ", got " & $at)
  if pat.lenVar != "":
    if pat.lenVar in sizes:
      if sizes[pat.lenVar] != at.len:
        err(line, "generic '" & gname & "': $" & pat.lenVar &
          " is bound to both " & $sizes[pat.lenVar] & " and " & $at.len)
    else:
      sizes[pat.lenVar] = at.len
      order.add pat.lenVar
  c.unifyPat(pat.elem, at.elem, sizes, typs, order, line, gname)
  c.unifyPat(pat.val, at.val, sizes, typs, order, line, gname)

proc typToToks(t: Typ, line: int, gname: string): seq[Token] =
  ## Spell a bound type back out as source tokens for substitution.
  proc op(s: string): Token = Token(kind: OpToken, text: s, line: line)
  proc idt(s: string): Token = Token(kind: IdentToken, text: s, line: line)
  proc num(v: int64): seq[Token] =
    if v < 0: @[op("-"), Token(kind: IntToken, text: $(-v), line: line)]
    else: @[Token(kind: IntToken, text: $v, line: line)]
  case t.kind
  of IntType:
    if t.dname != "": result = @[idt(t.dname)]
    elif t.isFullRange: result = @[idt("int")]
    else: result = num(t.rlo) & @[op("..")] & num(t.rhi)
  of FloatType:
    result = @[idt(t.dname)]
  of BoolType:
    result = @[idt("bool")]
  of CStringType:
    result = @[idt("cstring")]
  of StringType:
    result = @[idt("string")]
    if not t.dynamic:
      result.add @[op("["), Token(kind: IntToken, text: $t.len,
        line: line), op("]")]
  of SeqType:
    result = @[idt("seq"), op("[")]
    if not t.dynamic:
      result.add @[Token(kind: IntToken, text: $t.len, line: line), op(",")]
    result.add typToToks(t.elem, line, gname) & @[op("]")]
  of ObjectType, UnionType, OpaqueType:
    result = @[idt(t.name)]
  of ArrayType:
    result = @[idt("array"), op("["),
      (if t.index != nil: idt(t.index.name)
       else: Token(kind: IntToken, text: $t.len, line: line)), op(",")] &
      typToToks(t.elem, line, gname) & @[op("]")]
  else:
    err(line, "generic '" & gname & "': cannot substitute " & $t &
      " for a $ type variable")
  if t.opt:
    result.add op("?")

proc directExpr(e: Expr, globals: Table[string, Typ], rname: string,
    direct: var Table[string, HashSet[string]]) =
  if e.isNil:
    return
  if e.kind == IdentExpr and e.sval in globals:
    direct.mgetOrPut(e.sval, initHashSet[string](2)).incl rname
  for k in e.kids:
    directExpr(k, globals, rname, direct)

proc directStmt(s: Stmt, globals: Table[string, Typ], rname: string,
    direct: var Table[string, HashSet[string]]) =
  if s.kind == WithStmt and s.name in globals:
    direct.mgetOrPut(s.name, initHashSet[string](2)).incl rname
  for e in [s.init, s.lhs, s.rhs, s.cond, s.lo, s.hi, s.value]:
    directExpr(e, globals, rname, direct)
  for a in s.args:
    directExpr(a, globals, rname, direct)
  for st in s.body:
    directStmt(st, globals, rname, direct)
  for br in s.elifs:
    directExpr(br.cond, globals, rname, direct)
    for st in br.body:
      directStmt(st, globals, rname, direct)
  for st in s.elseBody:
    directStmt(st, globals, rname, direct)

proc instantiate(c: var Ctx, e: Expr, ats: seq[Typ]): string =
  ## Bind a generic's $names from the argument types, splice the
  ## bindings into the captured tokens, reparse, and check the result
  ## as an ordinary routine - once per distinct binding.
  let gname = e.sval
  let gr = c.generics[gname]
  if gname in c.instStack:
    err(e.line, "recursion is not allowed: generic '" & gname &
      "' calls itself (even at another binding)")
  if c.instStack.len >= MaxInstanceDepth:
    err(e.line, "generic instances are nested too deeply (limit " &
      $MaxInstanceDepth & ")")
  var sizes: Table[string, int64]
  var typs: Table[string, Typ]
  var order: seq[string]
  var targets: Table[string, string]
  # Parameters without $names need no binding; the instance checks them.
  for i, pm in gr.params:
    if pm.signature != nil or not hasTypeVar(pm.typ): continue
    if ats[i] == nil:
      err(e.kids[i].line, "cannot infer generic $names from none; " &
        "pass a typed value")
    if not isNumericLiteral(e.kids[i]):
      c.unifyPat(pm.typ, ats[i], sizes, typs, order, e.kids[i].line, gname, e.kids[i])
  for i, pm in gr.params:
    if pm.signature != nil:
      if pm.name in c.usedNames:
        err(gr.line, "duplicate or shadowing parameter name: '" & pm.name & "'")
      for other in 0 ..< i:
        if gr.params[other].name == pm.name:
          err(gr.line, "duplicate or shadowing parameter name: '" & pm.name & "'")
      targets[pm.name] = c.bindRoutine(gname, pm, e.kids[i], sizes, typs, order)
  for i, pm in gr.params:
    if pm.signature.isNil and hasTypeVar(pm.typ) and isNumericLiteral(e.kids[i]):
      c.unifyPat(pm.typ, ats[i], sizes, typs, order, e.kids[i].line, gname, e.kids[i])
  var parts: seq[string]
  var keys: seq[string]
  var binds: seq[string]
  for nm in order:
    if nm in sizes:
      parts.add mangleVal(sizes[nm])
      keys.add "size:" & $sizes[nm]
      binds.add "$" & nm & " = " & $sizes[nm]
    else:
      parts.add mangleTyp(typs[nm])
      keys.add bindingKey(typs[nm])
      binds.add "$" & nm & " = " & $typs[nm]
  for pm in gr.params:
    if pm.signature != nil:
      parts.add targets[pm.name]
      keys.add "routine:" & targets[pm.name]
      binds.add pm.label & " = " & targets[pm.name]
  let key = gname & "|" & keys.join("|")
  if key in c.instCache:
    e.sval = c.instCache[key]
    return e.sval
  if key in c.failedInstances: knownProblem()
  var mangled = gname & "__" & parts.join("_")
  while mangled in c.usedNames or mangled in c.allRoutines:
    mangled.add "_"
  symbolNames[mangled] = symbolNames.getOrDefault(gname, gname) # For messages.
  # Only substituted type tokens see these fresh aliases. An undefined type
  # written in the generic body must never bind to a caller's declaration.
  if c.instCache.len >= MaxInstances:
    err(e.line, "too many generic instances (limit " & $MaxInstances & ")")
  c.instanceTokens += gr.toks.len
  if c.instanceTokens > MaxInstanceTokens:
    err(e.line, "generic instances are too large together (limit " &
      $MaxInstanceTokens & " tokens)")
  # Copy only the names this generic's own tokens use, so the cost of an
  # instance follows its size, not the size of the whole module.
  var
    instanceTypes: Table[string, Typ]
    instanceConsts: Table[string, int64]
    instanceLiterals: Table[string, Expr]
    instanceTables: HashSet[string]
    nominalAliases: Table[string, string]
    occupied: HashSet[string]
  for token in gr.toks:
    if token.kind != IdentToken:
      continue
    occupied.incl token.text
    if gr.scope != nil:
      if token.text in gr.scope.types:
        instanceTypes[token.text] = gr.scope.types[token.text]
      if token.text in gr.scope.order and
          gr.scope.order[token.text] < gr.constCount:
        if token.text in gr.scope.literals:
          instanceLiterals[token.text] = gr.scope.literals[token.text]
        elif token.text in gr.scope.tables:
          instanceTables.incl token.text
        else:
          instanceConsts[token.text] = gr.scope.consts[token.text]
  var aliasSerial = 0
  proc bindType(typ: Typ) =
    if typ == nil: return
    if (typ.kind in {ObjectType, UnionType, OpaqueType} or typ.isEnum) and
        typ.name notin nominalAliases:
      var alias = ""
      while alias.len == 0 or alias in occupied or
          (gr.scope != nil and alias in gr.scope.types):
        inc aliasSerial
        alias = "niftyGenericType" & $aliasSerial
      occupied.incl alias
      nominalAliases[typ.name] = alias
      var base = typ
      if typ.opt:
        new(base)
        base[] = typ[]
        base.opt = false
      instanceTypes[alias] = base
    bindType(typ.elem)
    bindType(typ.val)
    bindType(typ.index)
  for typ in typs.values: bindType(typ)
  var toks: seq[Token]
  var i = 0
  while i < gr.toks.len:
    let tk = gr.toks[i]
    if i == 1:
      toks.add Token(kind: IdentToken, text: mangled, line: tk.line)
      inc i
    elif tk.kind == OpToken and tk.text == "$":
      if i + 1 >= gr.toks.len or gr.toks[i + 1].kind != IdentToken:
        err(tk.line, "a name must follow '$'")
      let nm = gr.toks[i + 1].text
      if nm in typs and i + 3 < gr.toks.len and
          gr.toks[i + 2].kind == OpToken and gr.toks[i + 2].text == "." and
          gr.toks[i + 3].kind == IdentToken and
          gr.toks[i + 3].text in ["lo", "hi"]:
        let bt = typs[nm]
        if bt.kind != IntType or bt.opt or bt.isEnum:
          err(tk.line, "$" & nm & "." & gr.toks[i + 3].text &
            " needs an int type; $" & nm & " is " & $bt)
        let v = if gr.toks[i + 3].text == "lo": bt.rlo else: bt.rhi
        if v < 0:
          toks.add Token(kind: OpToken, text: "-", line: tk.line)
          toks.add Token(kind: IntToken, text: $(-v), line: tk.line)
        else:
          toks.add Token(kind: IntToken, text: $v, line: tk.line)
        i += 4
      elif nm in sizes:
        toks.add Token(kind: IntToken, text: $sizes[nm], line: tk.line)
        i += 2
      elif nm in typs:
        for token in typToToks(typs[nm], tk.line, gname):
          var bound = token
          if bound.kind == IdentToken and bound.text in nominalAliases:
            bound.text = nominalAliases[bound.text]
          toks.add bound
        i += 2
      else:
        err(tk.line, "'$" & nm & "' is not bound by any parameter of '" &
          gname & "'")
    else:
      toks.add tk
      inc i
  toks.add Token(kind: EofToken, line: gr.toks[^1].line)
  var genObjs = if gr.scope != nil: gr.scope.genericObjects else: initTable[string, GenericObjDef]()
  var genInsts = if gr.scope != nil: gr.scope.genericInsts else: initTable[string, Typ]()
  var newTypes: seq[TypeDef]
  let inst = parseInstance(toks, instanceConsts, instanceTypes, genObjs, genInsts, newTypes,
    instanceLiterals, instanceTables)
  if gr.scope != nil:
    gr.scope.genericInsts = genInsts
  for td in newTypes:
    if td.name notin c.namedTypes:
      validateOwnedType(td.typ, td.line)
      c.namedTypes[td.name] = td.typ
      c.module.types.add td
      discard c.module.ensureTypeId(td.typ)
  var parameters: seq[Param]
  for i, pm in inst.params:
    if pm.signature != nil: continue
    parameters.add pm
    parameters[^1].label = gr.params[i].label
  inst.params = parameters
  if targets.len > 0: bindCalls(inst.body, targets)
  for target in targets.values: inst.given.add target
  var constants: HashSet[string]
  for name in instanceConsts.keys:
    constants.incl name
  inst.expandBorrows(constantLookup(constants))
  c.allRoutines.incl mangled
  c.routineTab[mangled] = inst
  if gname notin c.routineAccess:
    err(e.line, "generic '" & gname & "' was not analyzed before this call")
  # The generic's footprint was found before any type was known. It covers
  # every overload its body might pick; the routines it was given add theirs.
  proc footprint(table: var Table[string, HashSet[string]]) =
    var names = table.getOrDefault(gname)
    for target in targets.values: names.incl table.getOrDefault(target)
    table[mangled] = names
  footprint(c.routineAccess)
  footprint(c.routineWrites)
  footprint(c.routineLocks)
  # Check the instance re-entrantly, with the caller's state parked.
  let savedCur = c.cur
  let savedScopes = c.scopes
  let savedWith = c.withDepth
  let savedLoopW = c.loopWiths
  let savedFacts = c.facts
  let savedMutBan = c.mutBan
  let savedHeld = c.heldLocks
  let savedVarDecls = c.varDecls
  let savedModified = c.modified
  let savedBigRet = c.allowBigRet
  let savedReturnTransfer = c.inReturnTransfer
  let savedMoved = c.movedOwners
  let savedIterating = c.iteratingOwners
  let savedNoInit = c.noInitOwnedVars
  let savedBorrows = c.borrows
  let savedDoubted = c.doubted
  let savedHere = c.here
  let savedBlind = c.blind
  let savedFailures = c.failures
  c.instStack.add gname
  let
    earlier = c.errors.len
    origin = "  while instantiating '" & gname & "' with " &
      binds.join(", ") & " at " & locOf(e.line)
  try:
    c.checkRoutine(inst)
    c.errors.addNote(earlier, origin)
  except NiftyError as ex:
    c.errors.addNote(earlier, origin)
    ex.addNote(origin)
    c.failedInstances.incl key
    raise ex
  finally:
    discard c.instStack.pop
    c.cur = savedCur
    c.scopes = savedScopes
    c.withDepth = savedWith
    c.loopWiths = savedLoopW
    c.facts = savedFacts
    c.mutBan = savedMutBan
    c.heldLocks = savedHeld
    c.varDecls = savedVarDecls
    c.modified = savedModified
    c.allowBigRet = savedBigRet
    c.inReturnTransfer = savedReturnTransfer
    c.movedOwners = savedMoved
    c.iteratingOwners = savedIterating
    c.noInitOwnedVars = savedNoInit
    c.borrows = savedBorrows
    c.doubted = savedDoubted
    c.here = savedHere
    c.blind = savedBlind
    c.failures = savedFailures
  inst.instanceKey = key
  c.instCache[key] = mangled
  c.instances.mgetOrPut(gname, @[]).add inst
  e.sval = mangled
  mangled

include checker_packing

proc orderRoutines(routines: seq[Routine]): seq[Routine] =
  ## Restores callee-first order after deferred generic instantiation.
  var
    indices: Table[string, int]
    active, finished: HashSet[string]
    ordered: seq[Routine]
  for i, routine in routines:
    indices[routine.name] = i

  proc visit(name: string)

  proc expression(e: Expr) =
    ## Visits resolved calls in a checked expression.
    if e.isNil:
      return
    for child in e.kids:
      expression(child)
    if e.kind == CallExpr:
      visit(e.sval)

  proc body(statements: seq[Stmt]) =
    ## Includes calls made implicitly by custom resource hooks.
    for s in statements:
      for e in [s.init, s.lhs, s.rhs, s.cond, s.lo, s.hi, s.value]:
        expression(e)
      for e in s.args:
        expression(e)
      if s.kind == WithStmt and s.typ.kind != LockType:
        for name in s.resourceHooks: visit(name)
      body(s.body)
      for branch in s.elifs:
        expression(branch.cond)
        body(branch.body)
      body(s.elseBody)

  proc visit(name: string) =
    ## Appends each routine only after all of its resolved callees.
    if name notin indices or name in finished:
      return
    let routine = routines[indices[name]]
    if name in active:
      err(routine.line, "recursion is not allowed: call cycle involving '" &
        name & "'")
    active.incl(name)
    body(routine.body)
    active.excl(name)
    finished.incl(name)
    ordered.add(routine)

  for routine in routines:
    visit(routine.name)
  ordered

proc checkModule(m: Module, skipChecked: HashSet[string], errors: ErrorList) =
  ## Reports what it can into `errors` and raises when it cannot go on.
  m.semantics = nil
  var lockReport: seq[LockProof]
  var c = Ctx(module: m, errors: errors, unknown: m.broken)
  let remaining = remainingStack()
  if remaining > 0:
    # Leave room for helpers that walk an expression without this check.
    let reserve = min(256 * 1024, remaining div 2)
    c.stackFloor = cast[uint](addr remaining) - uint(remaining - reserve)
  m.assignTypeIds()
  c.namedTypes["int"] = intType()
  c.namedTypes["bool"] = Typ(kind: BoolType)
  c.namedTypes["float64"] = floatType(8, "float64")
  c.namedTypes["float32"] = floatType(4, "float32")
  for name, typ in c.namedTypes:
    discard m.ensureTypeId(typ)
  for definition in m.types:
    c.namedTypes[definition.name] = definition.typ
  var used: HashSet[string]
  for td in m.types:
    if not td.typ.hasBroken:
      errors.attempt: validateOwnedType(td.typ, td.line)
    if td.name in used:
      errors.note(td.line, "duplicate name: '" & td.name & "'")
    used.incl td.name
  for td in m.types:
    if td.typ.isEnum and td.typ.name == td.name:
      for member in td.typ.enums.keys:
        if member in used and member notin c.enumMembers:
          errors.note(td.line, "duplicate name: '" & member & "'")
          c.unknown.incl member
        used.incl member
        c.enumMembers.mgetOrPut(member, @[]).add td.typ
  for cd in m.consts:
    if cd.name in used:
      errors.note(cd.line, "duplicate name: '" & cd.name & "'")
      c.unknown.incl cd.name
    used.incl cd.name
    let before = errors.blocked
    if not cd.typ.hasBroken:
      errors.attempt: checkConstType(cd)
    if errors.blocked > before or cd.typ.hasBroken: c.unknown.incl cd.name
    if cd.literal.isNil: c.consts[cd.name] = cd.value
    else: c.literals[cd.name] = cd.literal
  for i in countdown(m.globals.high, 0):
    # A routine that is checked again declares its local constants again.
    if m.globals[i].owner.len > 0 and m.globals[i].owner notin skipChecked:
      m.globals.delete(i)
  for gd in m.globals.mitems:
    if gd.typ.hasBroken: c.unknown.incl gd.name
    else:
      errors.attempt: validateOwnedType(gd.typ, gd.line)
    if gd.name in used:
      errors.note(gd.line, "duplicate name: '" & gd.name & "'")
      c.unknown.incl gd.name
    used.incl gd.name
    if gd.name in c.unknown: discard
    elif gd.init != nil:
      if not c.survives(c.checkModuleValue(gd)):
        c.scopes.setLen(0)
        c.unknown.incl gd.name
    elif not zeroOk(gd.typ):
      errors.note(gd.line, "global '" & gd.name & "' is zero-initialized, but 0 is " &
        "not in " & $gd.typ)
    if gd.typ == nil: gd.typ = intType() # Its value was reported.
    if gd.typ.kind == LockType:
      c.lockOrder[gd.name] = c.lockOrder.len
    c.globals[gd.name] = gd.typ
  var anyThread = false
  var rejected: HashSet[string]
  proc declare(c: var Ctx, r: Routine) =
    if r.kind == ThreadRoutine:
      anyThread = true
    # A call cannot be judged against a parameter list that is not known.
    var known = not r.ret.hasBroken
    for parameter in r.params: known = known and not parameter.typ.hasBroken
    if not known:
      c.unknown.incl r.name
      if r.name in used: r.name.add "__broken"
    if r.name in used:
      # Overloading: routines may share a name when each one can be
      # told apart by the kind of its first parameter - close(file)
      # and close(socket) are two routines with one good name. The
      # later declarations get unique internal names; calls resolve
      # by their first argument and are rewritten to those.
      let src = r.name
      let first =
        if src in c.routineTab: c.routineTab[src]
        elif src in c.generics: c.generics[src]
        else: nil
      if first == nil or first.kind == ThreadRoutine or
          r.kind == ThreadRoutine or src in ["start", "end"]:
        err(r.line, "duplicate name: '" & r.name & "'")
      if src notin c.overloads:
        c.overloads[src] = @[src]
      if r.params.len == 0:
        err(r.line, "cannot overload '" & src & "': an overload needs a " &
          "first parameter to be picked by")
      let key = if r.params[0].signature != nil: ""
        else: dispatchKey(r.params[0].typ)
      if key == "":
        err(r.line, "cannot overload '" & src & "' on a first parameter " &
          "of type " & $r.params[0].typ)
      for cn in c.overloads[src]:
        let other = if cn in c.routineTab: c.routineTab[cn] else: c.generics[cn]
        if other.params.len == 0:
          err(r.line, "cannot overload '" & src & "': the declaration at " &
            "line " & $other.line.lineNumber & " takes no parameters")
        if other.sameOverload(r):
          err(r.line, "ambiguous overload: '" & src & "' declared at " &
            "line " & $other.line.lineNumber & " also takes " & key & " first")
      if r.externLib != "" and r.cname == "":
        r.cname = src # keep linking against the C symbol, not our suffix
      r.name = src & "__" & $(c.overloads[src].len + 1)
      c.overloads[src].add r.name
    used.incl r.name
    c.allRoutines.incl r.name
    if r.generic:
      c.generics[r.name] = r
    else:
      c.routineTab[r.name] = r
      if r.instanceKey.len > 0 and r.name in skipChecked:
        c.instCache[r.instanceKey] = r.name
  for i, r in m.routines:
    if not c.survives(c.declare(r)):
      # Which of the two a call means is a guess, so its uses stay quiet.
      c.unknown.incl r.name
      r.name.add "__duplicate" & $i
      rejected.incl r.name
  if rejected.len > 0:
    for i in countdown(m.routines.high, 0):
      if m.routines[i].name in rejected: m.routines.delete(i)
  # Namespace views merge overloads without introducing wrapper procedures.
  # Locals override only matching dispatch keys; imports never override imports.
  var groups: Table[string, seq[string]]
  for routine in m.routines:
    let group = if routine.groupName.len > 0: routine.groupName else: routine.name
    groups.mgetOrPut(group, @[]).add routine.name
  # Reused routines already have unique internal names. They bypass the
  # duplicate-name pass above, but a newly parsed caller still needs the
  # original overload set, even when it imports just one module.
  if skipChecked.len > 0:
    for group, names in groups:
      if names.len > 1 and group notin c.overloads:
        c.overloads[group] = names
  var definitions: Table[string, ModuleLookup]
  for definition in m.moduleLookups: definitions[definition.name] = definition
  var installing: HashSet[string]
  proc members(name: string): seq[string]
  proc install(name: string) =
    if name in c.moduleViews: return
    if name in installing: err(1, "module alias cycle")
    installing.incl name
    let definition = definitions[name]
    var local, imported: seq[string]
    proc declared(member: string): bool =
      ## A reported declaration leaves the choice between the others open.
      result = member in c.routineTab or member in c.generics
      if not result: c.unknown.incl name
    for target in definition.local:
      for member in members(target):
        if member notin local and member.declared: local.add member
    for target in definition.imports:
      for member in members(target):
        if member notin imported and member.declared: imported.add member
    proc replaces(local, imported: string): bool =
      proc routine(name: string): Routine =
        if name in c.routineTab: c.routineTab[name] else: c.generics[name]
      let a = routine(local)
      let b = routine(imported)
      if a.params.len == 0 or b.params.len == 0: a.params.len == b.params.len
      else: a.sameOverload(b)
    var candidates = local
    for member in imported:
      var hidden = member in candidates
      for other in local: hidden = hidden or replaces(other, member)
      if not hidden: candidates.add member
    c.overloads[name] = candidates
    c.moduleViews[name] = definition.display
    c.allRoutines.incl name
    used.incl name
    installing.excl name
  proc members(name: string): seq[string] =
    if name in definitions:
      install(name)
      return c.overloads[name]
    groups.getOrDefault(name, @[name])
  for name in definitions.keys: install(name)
  let unusedNames = m.findUnused(skipChecked, c.overloads, errors)
  for item in unusedNames: c.unusedNames.incl (item.name, item.line)
  var constants: HashSet[string]
  for constant in m.consts:
    constants.incl constant.name
  let immutable = constantLookup(constants)
  for r in m.routines:
    if not r.generic and r.name notin skipChecked:
      r.expandBorrows(immutable)
  c.synthesizeUnionDispatchers(m, used)
  c.usedNames = used
  # Errors that rest on every use of a name are only sound when each routine
  # was understood; a misspelled name must not make its target look unused.
  var sound = anyThread
  if not anyThread and errors.blocked == 0:
    errors.note(1, "a nifty program needs at least one thread (thread name() = ...)")

  ## Thread Ownership and Lock Protection
  # For every routine, compute (a) which globals it may touch and which
  # locks are held at EVERY such access (including transitively through
  # calls), and (b) which globals it may write. Then: a global accessed by
  # one thread is thread-owned. A global accessed by 2+ threads with at
  # least one writer is shared: all threads must agree on one common lock,
  # for reads too (a read outside the lock could see a torn or mid-update
  # value, and two reads could disagree). This is all computable because
  # threads are declared, the call graph is a DAG, and names cannot shadow.
  var access: Table[string, Table[string, HashSet[string]]]
  var writes: Table[string, HashSet[string]]
  var acc: Table[string, HashSet[string]]
  var wr: HashSet[string]

  proc isPlainGlobal(name: string): bool =
    name in c.globals and c.globals[name].kind != LockType and
      name notin c.tables

  var lockGlobals: Table[string, HashSet[string]] # lock -> globals under it
  var lockEcho: HashSet[string]                   # locks held around an echo
  var routineEcho: Table[string, bool]
  var routineLocks: Table[string, HashSet[string]]
  var routineSends: Table[string, HashSet[string]] # channels it may send on
  var routineRecvs: Table[string, HashSet[string]] # channels it may recv on
  var curEcho = false
  var curLocks: HashSet[string]
  var curSends: HashSet[string]
  var curRecvs: HashSet[string]
  # A generic has no types yet, so its body is scanned with placeholders.
  # Every overload it might pick counts, which is the sound direction.
  # Calls of its routine parameters are kept apart: `all` holds the locks
  # taken around every such call, `any` those around at least one.
  type ParameterCalls = Table[string, tuple[all, any: HashSet[string]]]
  var parameterCalls: Table[string, ParameterCalls]
  var curCalls: ParameterCalls
  var curSignatures: Table[string, Routine]
  var templateBodies: Table[string, seq[Stmt]]
  var templatePosition: Table[string, int] # caller a scan was made for
  var finalTemplates: HashSet[string]      # every callee was declared by then
  var reached: seq[string]
  var position, templateScans: int
  var scanningTemplates, changed, missing: bool

  proc note(g: string, held: HashSet[string]) =
    ## Keeps the locks held at every access to a global.
    ## Empty sets are left unallocated, since most globals see no lock.
    if g in acc:
      if acc[g].len > 0:
        if held.len == 0:
          acc[g] = default(HashSet[string])
        else:
          acc[g] = acc[g] * held
    else:
      acc[g] = held
    for lk in held:
      lockGlobals.mgetOrPut(lk, initHashSet[string]()).incl g

  proc noteEcho(held: HashSet[string]) =
    curEcho = true
    for lk in held:
      lockEcho.incl lk

  proc noteBlock(ch: string, op: string, held: HashSet[string], line: int) =
    # Blocking never happens while a lock is held: a blocked thread
    # would keep every signaler out of the lock - the lock/channel
    # deadlock, excluded statically the way lock order excludes the
    # lock/lock one.
    if held.len > 0:
      for hl in held:
        err(line, "cannot " & op & " on channel '" & ch & "' while " &
          "holding lock '" & hl & "': blocking while holding a lock " &
          "can deadlock; move the channel operation outside the with " &
          "block")
    if op == "send":
      curSends.incl ch
    else:
      curRecvs.incl ch

  proc mergeCallee(callee: string, held, mayHold: HashSet[string], line: int) =
    ## `held` is certain at this call; `mayHold` adds locks held on some paths.
    if callee in access:
      for g, ls in access[callee]:
        if held.len == 0:
          note(g, ls)
        else:
          note(g, held + ls)
      for g in writes.getOrDefault(callee):
        wr.incl g
    if routineEcho.getOrDefault(callee, false):
      noteEcho(mayHold)
    for lk in routineLocks.getOrDefault(callee):
      curLocks.incl lk
    for ch in routineSends.getOrDefault(callee):
      if mayHold.len > 0:
        for hl in mayHold:
          err(line, "'" & callee & "' may block sending on channel '" &
            ch & "' and lock '" & hl & "' is held here; blocking while " &
            "holding a lock can deadlock")
      curSends.incl ch
    for ch in routineRecvs.getOrDefault(callee):
      if mayHold.len > 0:
        for hl in mayHold:
          err(line, "'" & callee & "' may block receiving on channel '" &
            ch & "' and lock '" & hl & "' is held here; blocking while " &
            "holding a lock can deadlock")
      curRecvs.incl ch

  proc noteParameterCall(name: string, held, mayHold: HashSet[string]) =
    if name in curCalls:
      curCalls[name].all = curCalls[name].all * held
      curCalls[name].any.incl mayHold
    else:
      curCalls[name] = (held, mayHold)

  proc noteVarArguments(r: Routine, e: Expr, held: HashSet[string]) =
    for i, arg in e.kids:
      let at = r.parameterIndex(e, i)
      if at >= 0 and r.params[at].isVar:
        let root = arg.rootIdent
        if root.kind == IdentExpr and isPlainGlobal(root.sval):
          note(root.sval, held)
          wr.incl root.sval

  proc scanTemplate(name: string, line: int)

  proc mergeArguments(callee: Routine, e: Expr, held: HashSet[string]) =
    ## Runs the routines given to a generic where that generic calls them.
    let calls = parameterCalls.getOrDefault(callee.name)
    for i, arg in e.kids:
      let at = callee.parameterIndex(e, i)
      if at < 0 or callee.params[at].name notin calls: continue
      let (all, any) = calls[callee.params[at].name]
      if arg.kind == IdentExpr and arg.sval in curSignatures:
        noteParameterCall(arg.sval, held + all, held + any)
      else:
        for name in c.routineCandidates(arg):
          if name notin access: missing = true
          mergeCallee(name, held + all, held + any, e.line)

  proc scanE(e: Expr, held: HashSet[string]) =
    if e.isNil:
      return
    if e.kind == IdentExpr and isPlainGlobal(e.sval):
      note(e.sval, held)
    if e.kind == MethodExpr and e.sval in mutMethods:
      let root = e.kids[0].rootIdent
      if root.kind == IdentExpr and isPlainGlobal(root.sval):
        note(root.sval, held)
        wr.incl root.sval
        if e.sval in ["send", "recv"] and root.sval in c.globals and
            c.globals[root.sval].kind == ChannelType:
          noteBlock(root.sval, e.sval, held, e.line)
    if e.kind == CallExpr and e.sval == "swap":
      for arg in e.kids:
        let root = arg.rootIdent
        if root.kind == IdentExpr and isPlainGlobal(root.sval):
          note(root.sval, held)
          wr.incl root.sval
    for target in c.packTargets(e):
      let root = target.rootIdent
      if root.kind == IdentExpr and isPlainGlobal(root.sval):
        note(root.sval, held)
        wr.incl root.sval
    for call in e.possibleCalls:
      if call in curSignatures:
        noteParameterCall(call, held, held)
        noteVarArguments(curSignatures[call], e, held)
        continue
      if call notin c.routineTab and call notin c.overloads and
          call notin c.generics: continue
      # This pass runs before types are known, so an overloaded call
      # merges every candidate - an over-approximation, which is the
      # sound direction for ownership, locks, and blocking.
      var callees = @[call]
      if call in c.overloads:
        callees = c.overloads[call]
      for callee in callees:
        let r2 = c.declaration(callee)
        if r2.isNil:
          continue
        if r2.generic: scanTemplate(callee, e.line)
        elif callee notin access: missing = true
        mergeCallee(callee, held, held, e.line)
        noteVarArguments(r2, e, held)
        if r2.generic: mergeArguments(r2, e, held)
    for k in e.kids:
      scanE(k, held)

  proc scanS(s: Stmt, held: HashSet[string]) =
    for e in [s.init, s.lhs, s.rhs, s.cond, s.lo, s.hi, s.value]:
      scanE(e, held)
    for a in s.args:
      scanE(a, held)
    var bodyHeld = held
    if s.kind == EchoStmt:
      noteEcho(held)
    case s.kind
    of AssignStmt:
      let root = s.lhs.rootIdent
      if root.kind == IdentExpr and isPlainGlobal(root.sval):
        note(root.sval, held)
        wr.incl root.sval
    of WithStmt:
      if s.name in c.globals and c.globals[s.name].kind == LockType:
        bodyHeld = held + [s.name].toHashSet
        curLocks.incl s.name
      else:
        if isPlainGlobal(s.name):
          note(s.name, held)
          wr.incl s.name
        for hook in s.resourceHooks:
          for name in c.overloads.getOrDefault(hook, @[hook]):
            if name in c.routineTab and name notin access: missing = true
            mergeCallee(name, held, held, s.line)
    else:
      discard
    for st in s.body:
      scanS(st, bodyHeld)
    for br in s.elifs:
      scanE(br.cond, held)
      for st in br.body:
        scanS(st, held)
    for st in s.elseBody:
      scanS(st, held)

  proc scanTemplate(name: string, line: int) =
    ## Finds the footprints of a generic and of all generics it may call.
    ## They may call each other through overloads, so repeat until stable.
    ## A callee declared after this caller is unknown; later callers rescan.
    if name in finalTemplates: return
    if templatePosition.getOrDefault(name, -1) == position:
      missing = true
      return
    if scanningTemplates:
      if name notin reached:
        reached.add name
        changed = true
      return
    let saved = (acc, wr, curEcho, curLocks, curSends, curRecvs, missing)
    scanningTemplates = true
    reached = @[name]
    missing = false
    changed = true
    while changed:
      changed = false
      var next = 0
      while next < reached.len:
        let generic = c.generics[reached[next]]
        inc next
        inc templateScans
        if templateScans > MaxTemplateScans:
          err(line, "generic routines depend on each other in too many ways")
        watchCompile()
        if generic.name notin templateBodies:
          templateBodies[generic.name] = parseTemplateBody(generic, errors)
        acc = initTable[string, HashSet[string]]()
        wr = default(HashSet[string])
        curEcho = false
        curLocks = default(HashSet[string])
        curSends = default(HashSet[string])
        curRecvs = default(HashSet[string])
        curCalls = default(ParameterCalls)
        curSignatures.clear()
        for parameter in generic.params:
          if parameter.signature != nil:
            curSignatures[parameter.name] = parameter.signature
        for st in templateBodies[generic.name]:
          scanS(st, default(HashSet[string]))
        if generic.name notin access or access[generic.name] != acc or
            writes[generic.name] != wr or
            routineEcho[generic.name] != curEcho or
            routineLocks[generic.name] != curLocks or
            routineSends[generic.name] != curSends or
            routineRecvs[generic.name] != curRecvs or
            parameterCalls[generic.name] != curCalls:
          changed = true
          access[generic.name] = acc
          writes[generic.name] = wr
          routineEcho[generic.name] = curEcho
          routineLocks[generic.name] = curLocks
          routineSends[generic.name] = curSends
          routineRecvs[generic.name] = curRecvs
          parameterCalls[generic.name] = curCalls
    for item in reached:
      templatePosition[item] = position
      if not missing: finalTemplates.incl item
    curSignatures.clear()
    scanningTemplates = false
    (acc, wr, curEcho, curLocks, curSends, curRecvs, missing) = saved

  for r in m.routines:
    inc position
    if r.generic: continue # scanned when first called
    acc = initTable[string, HashSet[string]]()
    wr = default(HashSet[string])
    curEcho = false
    curLocks = default(HashSet[string])
    curSends = default(HashSet[string])
    curRecvs = default(HashSet[string])
    let known = errors.len
    errors.attempt:
      for st in r.body:
        scanS(st, default(HashSet[string]))
    if errors.len > known: sound = false
    # Move, not copy: these tables hold one entry per global.
    access[r.name] = move acc
    writes[r.name] = move wr
    routineEcho[r.name] = curEcho
    routineLocks[r.name] = move curLocks
    routineSends[r.name] = move curSends
    routineRecvs[r.name] = move curRecvs
  c.routineLocks = routineLocks
  c.routineWrites = writes
  for rname, accTab in access:
    var names: HashSet[string]
    for g in accTab.keys:
      names.incl g
    c.routineAccess[rname] = names

  var accThreads: Table[string, seq[string]]
  var accInstances: Table[string, int] # thread 4 w() counts as 4 accessors
  var lockProt: Table[string, HashSet[string]]
  var writeThreads: Table[string, HashSet[string]]
  for r in m.routines:
    if r.kind != ThreadRoutine:
      continue
    for g, ls in access[r.name]:
      if g notin accThreads:
        accThreads[g] = @[]
        accInstances[g] = 0
        lockProt[g] = ls
      else:
        lockProt[g] = lockProt[g] * ls
      accThreads[g].add (if r.instances > 1: r.name & " x" & $r.instances
        else: r.name)
      accInstances[g] = accInstances[g] + r.instances
    for g in writes[r.name]:
      if g notin writeThreads:
        writeThreads[g] = initHashSet[string]()
      writeThreads[g].incl r.name
  # Channels synchronize themselves, so they are exempt from the lock
  # rule - but they must have both sides: a thread that sends and a
  # thread that receives (a counted thread's instances count separately).
  var sendInst: Table[string, int]
  var recvInst: Table[string, int]
  for r in m.routines:
    if r.kind != ThreadRoutine:
      continue
    for ch in routineSends[r.name]:
      sendInst[ch] = sendInst.getOrDefault(ch, 0) + r.instances
    for ch in routineRecvs[r.name]:
      recvInst[ch] = recvInst.getOrDefault(ch, 0) + r.instances
  var oneSided: seq[ref NiftyError]
  for gd in m.globals:
    if gd.typ.kind == ChannelType:
      if sendInst.getOrDefault(gd.name, 0) == 0 or
          recvInst.getOrDefault(gd.name, 0) == 0 or
          accInstances.getOrDefault(gd.name, 0) < 2:
        oneSided.add diagnose(gd.line, "channel '" & gd.name & "' needs a thread that " &
          "sends and a thread that receives (" &
          $sendInst.getOrDefault(gd.name, 0) & " sending, " &
          $recvInst.getOrDefault(gd.name, 0) & " receiving); a channel " &
          "without both sides waits forever")
      continue
    if gd.typ.kind == LockType:
      continue
    let g = gd.name
    if g in accThreads and accInstances[g] >= 2 and g in writeThreads:
      if lockProt[g].len == 0:
        sound = false
        errors.note(gd.line, "shared global '" & g & "' is accessed by threads " &
          accThreads[g].join(", ") & " but not consistently protected; " &
          "every access (reads too) must be inside a with block holding " &
          "one common lock")
        # Its uses are checked as if they were protected, or each of them
        # would fail again for want of stable facts.
        continue
      c.sharedProt[g] = lockProt[g]

  for name in skipChecked:
    if name in c.routineTab:
      c.checked.incl name
  c.recordAliases(m)
  proc checkDeclared(r: Routine) =
    if r.generic:
      c.checked.incl r.name
      return
    if r.name in skipChecked and not r.hostBinding and r.externLib == "":
      c.checked.incl r.name
      c.recordEffects(r)
      return
    if r.hostBinding:
      # Safe embedding callbacks exchange copied values, not the C ABI.
      for pm in r.params:
        if pm.isVar or pm.typ.opt or pm.typ.kind notin
            {IntType, FloatType, BoolType, StringType}:
          err(r.line, "unsupported embedding callback parameter")
      if r.ret != nil and (r.ret.opt or r.ret.kind notin
          {IntType, FloatType, BoolType, StringType}):
        err(r.line, "unsupported embedding callback result")
      c.checked.incl r.name
      return
    if r.externLib != "":
      # Binary FFI: we declared the shape; validate it is expressible.
      for pm in r.params:
        validateOwnedType(pm.typ, r.line)
        if hasOwned(pm.typ) and pm.typ.kind notin {StringType, CStringType}:
          err(r.line, "extern '" & r.name &
            "' cannot access owning descriptors; pass string bytes instead")
        case pm.typ.kind
        of IntType, FloatType, OpaqueType:
          discard # by value (or by pointer when var)
        of StringType, CStringType, ArrayType:
          discard # a data pointer; var makes it writable
        of ObjectType:
          if not pm.isVar:
            err(r.line, "extern '" & r.name & "': pass objects as var " &
              "(a pointer); by-value struct ABIs are not supported")
        else:
          err(r.line, "extern '" & r.name & "': " & $pm.typ &
            " cannot cross the C boundary; use sized ints, floats, " &
            "string[N] buffers, arrays, or var objects")
        if pm.typ.kind == CStringType and pm.isVar:
          err(r.line, "extern cstring parameters are immutable borrowed inputs")
        if pm.typ.opt:
          err(r.line, "extern '" & r.name & "': optionals cannot cross " &
            "the C boundary")
        # A top-level string passes only its payload bytes. Strings inside
        # aggregates expose length metadata that raw writes cannot preserve.
        if pm.isVar and pm.typ.kind != StringType and
            not foreignWritable(pm.typ):
          err(r.line, "extern '" & r.name & "': writable parameter '" &
            pm.name & "' has a range or container invariant foreign code " &
            "can violate")
        if pm.isVar and pm.typ.kind in {StringType, ArrayType} and
            pm.boundedBy == "":
          err(r.line, "extern '" & r.name & "': writable buffer '" &
            pm.name & "' needs boundedBy count")
        if pm.boundedBy != "":
          if pm.typ.kind notin {StringType, ArrayType}:
            err(r.line, "extern '" & r.name & "': boundedBy requires " &
              "a string or array buffer")
          var found = pm.boundedBy in c.consts or
            (pm.boundedBy.len > 0 and pm.boundedBy[0] in {'0' .. '9'})
          for other in r.params:
            if other.name == pm.boundedBy:
              found = other.typ.kind == IntType
          if not found:
            err(r.line, "extern '" & r.name & "': boundedBy '" &
              pm.boundedBy & "' needs an integer count parameter or const")
      if r.ret != nil and r.ret.opt:
        err(r.line, "extern '" & r.name & "': optionals cannot cross " &
          "the C boundary")
      if r.ret != nil and r.ret.kind notin {IntType, FloatType, OpaqueType}:
        err(r.line, "extern '" & r.name & "' can only return ints, floats, " &
          "or opaque handles (fill a var buffer for data)")
      if r.ret != nil and r.ret.kind == IntType and
          not foreignWritable(r.ret):
        err(r.line, "extern '" & r.name &
          "': result range is not guaranteed by the foreign ABI")
      c.checked.incl r.name
      return
    c.checkRoutine(r)
  for r in m.routines:
    try: checkDeclared(r)
    except CompileStopped, StaleCheckError: raise
    except NiftyError as error:
      r.explainAliases(error)
      errors.add error
      # Its callers are still checked against its declaration.
      c.checked.incl r.name
      if r.externLib != "": c.unknown.incl r.name # Here that is all it has.
      if r.kind == FuncRoutine:
        # Already reported; its callers need not pass variables.
        for pm in r.params.mitems: pm.isVar = false
      c.mutBan = 0
      c.cstringInitializer = nil
      c.expandingPack = false
      c.instStack.setLen(0)
      c.borrows.setLen(0)
  if errors.blocked > 0: sound = false
  if sound: c.checkMathRoutines()
  var idle: HashSet[string]
  for item in unusedNames:
    if sound and item.kind == UnusedRoutine: idle.incl item.name
  for item in unusedNames:
    if item.owner in idle: continue # Removing the routine removes these too.
    # A routine may be used by one that was not understood. What a routine
    # leaves unused inside is certain, unless it misspelled the name.
    if sound or item.kind != UnusedRoutine and not c.misspelled(item.name):
      errors.noteStyle(item.line, item.message)
  if not sound: errors.finish()
  for error in oneSided: errors.add error
  var flat: seq[Routine]
  for r in m.routines:
    if r.generic:
      for inst in c.instances.getOrDefault(r.name, @[]):
        flat.add inst
    else:
      flat.add r
  flat.add c.packRoutines
  flat.add c.mathRoutines
  m.routines = orderRoutines(flat)
  # Reused routines keep proofs about their callees' effects. Those proofs hold
  # while no effect is added. Effects may shrink: `node.position = p` counts as
  # a write to `node` until the first check resolves it to a setter call.
  var footprints: Table[string, HashSet[string]]
  for r in m.routines:
    let footprint = c.footprint(r.name)
    if skipChecked.len > 0 and r.name in m.footprints and
        not (footprint <= m.footprints[r.name]):
      raise newException(StaleCheckError, "global effects changed")
    footprints[r.name] = footprint
  m.footprints = footprints

  # Smallest scope for globals (Power of 10, rule 6): a global is only
  # honest if its width is needed - by several routines, or by state
  # that must survive between calls.
  # Instances of one generic are one routine here: they share its source.
  var direct: Table[string, HashSet[string]]
  var firstInstance: Table[string, string]
  for r in m.routines:
    let user = if r.instanceKey.len == 0: r.name
      else: firstInstance.mgetOrPut(r.instanceKey.split('|')[0], r.name)
    for s in r.body:
      directStmt(s, c.globals, user, direct)
  proc checkUse(gd: var GlobalDef) =
    let users = direct.getOrDefault(gd.name)
    if gd.constant:
      gd.unused = users.len == 0
    elif users.len == 0:
      errors.noteStyle(gd.line, "global '" & gd.name & "' is never used; remove it")
    elif users.len == 1:
      var rn = ""
      for u in users:
        rn = u
      let rr = c.routineTab[rn]
      # A counted thread (thread 4 w()) is several threads: a global or
      # lock used only by it is still shared between its instances.
      if rr.kind == ThreadRoutine and rr.instances == 1:
        if gd.typ.kind == LockType:
          errors.noteStyle(gd.line, "lock '" & gd.name & "' is only used by thread '" &
            rn & "'; a lock held by a single thread protects nothing - " &
            "remove it")
        else:
          errors.noteStyle(gd.line, "global '" & gd.name & "' is only used by thread '" &
            rn & "'; declare it inside the thread")
        return
      # The embedding observer only reads, so it never overwrites first.
      if rr.kind == ProcRoutine and not rr.observer and
          gd.typ.kind != LockType:
        var w = false
        if not mayReadFirst(rr.body, gd.name, w):
          errors.noteStyle(gd.line, "global '" & gd.name & "' is only used by '" & rn &
            "', which always overwrites it before reading; declare it " &
            "as a local there")
          return
    var effUsers = 0
    for u in users:
      let ur = c.routineTab[u]
      effUsers += (if ur.kind == ThreadRoutine: ur.instances else: 1)
    if gd.typ.kind == LockType and effUsers >= 2:
      # A lock earns its place by guarding shared state (or, at minimum,
      # serializing output). Otherwise it only costs cycles.
      var guards: seq[string]
      for g in lockGlobals.getOrDefault(gd.name, initHashSet[string]()):
        if g in c.sharedProt and gd.name in c.sharedProt[g]:
          guards.add g
      guards.sort()
      if guards.len == 0 and gd.name notin lockEcho:
        errors.noteStyle(gd.line, "lock '" & gd.name & "' does not protect anything " &
          "shared: nothing accessed while it is held is used by more " &
          "than one thread; remove it")
        return
      var us: seq[string]
      for u in users:
        us.add u
      us.sort()
      lockReport.add LockProof(name: gd.name, guards: guards, users: us)
  for gd in m.globals.mitems:
    errors.attempt: checkUse(gd)
  errors.finish()
  m.assignTypeIds()
  let channelProgress = checkProgress(m)
  for r in m.routines:
    var serial = 0
    balanceCases(r.body, serial)
  prepareSemantics(m)
  m.semantics.locks = lockReport
  m.semantics.channelProgress = channelProgress
  m.moduleLookups.setLen(0) # All scoped views are now resolved to real callees.

proc check*(m: Module, skipChecked: HashSet[string] = initHashSet[string]()) =
  ## Check the module and publish its shared semantic plan on success.
  ## Otherwise raise one NiftyError that lists every error found.
  scopeFloats()
  let errors = if m.errors == nil: newErrorList() else: m.errors
  m.errors = nil # A live edit checks this module again.
  try:
    checkModule(m, skipChecked, errors)
    errors.finish()
  except CompileStopped: raise
  except NiftyError as error:
    errors.add error
    errors.finish()
