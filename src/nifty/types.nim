## The AST and type representation shared by the parser, checker, and codegen.

import std/[sets, tables]
import lexer, common, diagnostics

type
  TypKind* = enum
    IntType, BoolType, StringLitType, LockType, ArrayType, ObjectType, SeqType, StringType, SetType,
    QueueType, DenseMapType, SparseMapType, # dense map[range, V]; sorted sparse map[N, K, V]
    ChannelType, # channel[N, T]: a blocking bounded queue (the semaphore system)
    TypeVarType, # a generic $T waiting to be bound at instantiation
    FloatType, # IEEE float32/float64: data values, outside the proof engine
    UnionType, # A tagged union of nominal object alternatives.
    OpaqueType, # nominal foreign pointer; only null testing and equality
    CStringType # Immutable owned NUL-terminated bytes; borrowed pointer at FFI.
  Field* = object
    name*: string
    typ*: Typ
  GenericArg* = object
    isSize*: bool
    sizeVal*: int64
    sizeVar*: string
    typ*: Typ
  GenericObjDef* = object
    name*: string
    params*: seq[string]
    paramIsSize*: seq[bool]
    toks*: seq[Token]
    line*: int
    constCount*: int
  EnumDef* = ref object
    names*: seq[string]  # Members as written, by ordinal.
    keys*: seq[string]   # Module-unique spellings of the same members.
  CaseRange* = tuple[lo, hi: int64]
  CaseFacts* = ref object
    ## What one arm of a case proves about its subject.
    path*: string        # "" when no fact can attach.
    hit*, rest*: CaseRange # Hull of the arm's values, and of what follows it.
    hitNz*, restNz*: bool
    hitKeys*, restKeys*: seq[string] # Union members each side rules out.
  Typ* = ref object
    kind*: TypKind
    len*: int64          # ArrayType/SeqType/StringType: capacity
    dynamic*: bool       # Growable seq/string: len is not a static capacity.
    elem*: Typ           # ArrayType/SeqType; SetType: the range element type
    name*: string        # ObjectType/OpaqueType: nominal identity
    fields*: seq[Field]  # ObjectType
    members*: seq[Typ]   # UnionType alternatives in declaration order.
    typeId*: int64       # Canonical identity within the checked program.
    val*: Typ            # DenseMapType/SparseMapType: the value type
    rlo*, rhi*: int64    # IntType: declared range; full range = plain int
    opt*: bool           # T?: an optional (value + ok flag)
    gname*: string       # TypeVarType: the $name
    lenVar*: string      # containers: a $name standing in for the size
    genericRange*: bool  # IntType: range bound mentions a $size variable
    genericName*: string # Generic object base name (e.g. "RingBuf")
    genericArgs*: seq[GenericArg] # Generic object concrete or pattern args
    width*: int          # storage bytes for hardware types (0 = natural 8)
    dname*: string       # display name for named hardware types
    enums*: EnumDef      # IntType: a nominal enum, called `name`
    index*: Typ          # ArrayType: the enum that indexes it, or nil
    broken*: bool        # Its declaration was reported; only a stand-in.

  SymKind* = enum
    ConstSym, GlobalSym, LocalSym, ParamSym

  BindingMode* = enum
    UnplannedMode, ValueMode, OwnerMode, ReadBorrowMode, MutBorrowMode
  BindingId* = int
  SemanticBinding* = object
    name*, routine*: string
    line*: int
    typ*: Typ
    mode*: BindingMode
    kind*: SymKind
    transferred*: bool
  SemanticScope* = object
    drops*: seq[BindingId]
  LockProof* = object
    name*: string
    guards*, users*: seq[string]
  SemanticPlan* = ref object
    bindings*: seq[SemanticBinding]
    scopes*: seq[SemanticScope]
    globalDrops*: seq[BindingId]
    usesHeap*: bool
    locks*: seq[LockProof]
    channelProgress*: string

  ExprKind* = enum
    IntExpr, FloatExpr, BoolExpr, StrExpr, IdentExpr, BinExpr, NotExpr, NegExpr, IndexExpr, CallExpr,
    FieldExpr, MethodExpr, # MethodExpr: builtin op on a container, kids[0] = base
    NoneExpr, # The absent optional value; typed by its destination.
    ObjectExpr, # Constructor payloads in source evaluation order.
    ArrayExpr, # Array literal elements [e0, e1, ...].
    IfExpr, # Conditional expression: if cond: thenExpr else: elseExpr.
    UnionWrapExpr, # kids[0] is the concrete payload; typ is the union.
    UnionProjectExpr, # Proven concrete payload view into kids[0].
    TypeIdExpr # kids[0] is evaluated; ival=0 loads a union tag.
  Place* = seq[string]
    ## A storage path: a root name, then fields and "[index]" steps.
  Borrow* = ref object
    ## A second name for one field or element, shared by all of its uses.
    name*: string
    line*: int
    mutable*, loop*, written*: bool
    failed*: bool # Its declaration was reported, so its uses stay quiet.
    captures*: seq[tuple[name, source: string]] # Saved index -> its variable.
    containers*: seq[Place] # Sequences whose length must hold while it lives.
  PropertyUse* = enum
    ReadProperty, WriteProperty, UpdateProperty
  Expr* = ref object
    kind*: ExprKind
    line*: int
    ival*: int64
    fval*: float64
    bval*: bool
    sval*: string   # StrExpr text, IdentExpr name, BinExpr operator, CallExpr name,
                    # FieldExpr field name
    kids*: seq[Expr]
    argNames*: seq[string] # Labels parallel to kids; "" marks a positional value.
    evalOrder*: seq[int] # Call arguments written out of parameter order.
    fieldIndices*: seq[int] # Checked named constructor destinations, parallel to kids.
    dotHooks*: DotHooks # Candidates on an unchecked dotted name.
    propertyUse*: PropertyUse
    checkedReceiver*: bool # Reuse an already checked receiver or index once.
    borrow*: Borrow # This node stands for a borrowed name.
    inPlace*: bool # Part of a borrowed place rather than written out here.
    loopLen*: bool # Bound of a generated loop: an array's size or .len.
    numericUpdate*: bool # Arithmetic generated by a compound assignment.
    expandedUpdate*: bool # Source repeats the same stable assignment target.
    typ*: Typ       # set by the checker
    binding*: BindingId # Resolved declaration; zero for non-binding nodes.
    borrowedView*: bool # Checked fixed storage to growable readonly view.
    directCall*: bool # Synthesized call already has a resolved callee.
    freshHostValue*: bool # An owning value copied from a trusted Nim callback.
    movedLocal*: bool # Return transfers this local owner's storage to the caller.
    consumedOwner*: bool # Enclosing owner destination claims this rvalue.
    moveAppend*: bool # Growable seq add/push moves an owned rvalue in place.
    symKind*: SymKind
    isVarParam*: bool
    mut*: bool
    rlo*, rhi*: int64 # proven value range, set by the checker for int exprs
    rnz*: bool        # proven nonzero, set by the checker for int exprs
    provenBoolKnown*: bool # checker proved comparison result at this point
    provenBool*: bool      # proven boolean comparison result
    pow2Divisor*: bool     # proven positive power-of-two runtime divisor
    wrapOpt*: bool    # codegen: wrap this value into an optional
    wrapSource*: Typ  # Original value type before optional coercion.
    unwrapOpt*: bool  # codegen: read .m_val (ident proven ok)
    enumCast*: bool   # Checked int(side) or Side(n), stored as `kid + 0`.
    isCase*: bool     # Unchecked case: kids = subject, labels, value, ...
                      # and a final else value when bval is set.
    caseFacts*: CaseFacts # Generated case condition.
    isOptOk*: bool    # codegen: this FieldExpr reads the optional's ok flag
    assumed*: bool    # A failed proof about this value was reported.

  StmtKind* = enum
    VarStmt, LetStmt, AssignStmt, IfStmt, WhileStmt, ForStmt, LoopStmt, WithStmt,
    ReturnStmt, BreakStmt, ContinueStmt, EchoStmt, DiscardStmt, CallStmt,
    ForEachStmt, # for x in s: over a seq/string; value = s, name = x
    BlockStmt # block: - a scope inside a routine; sibling blocks share arena
  Elif* = object
    cond*: Expr
    body*: seq[Stmt]
    scope*: int
  CaseSegment* = tuple[lo, hi: int64, arm: int] # arm == elifs.len is the else
  Stmt* = ref object
    kind*: StmtKind
    line*: int
    name*: string      # var/let/for/with
    name2*: string     # for k, v in m: - the value variable
    binding*, binding2*: BindingId
    typ*: Typ          # var/let declared or inferred type
    typ2*: Typ         # foreach over a map: the value variable's type
    init*: Expr        # var/let initializer
    lhs*, rhs*: Expr   # assign
    updateOp*: string # Source compound assignment, normalized for loop proofs.
    cond*: Expr        # while
    maxTrips*: int64   # while: explicit `max N` bound (0 = none)
    tripBound*: int64  # while/for: proven worst-case iterations (checker)
    lo*, hi*: Expr     # for
    inclusive*: bool   # for: .. vs ..<
    descending*: bool  # for: countdown(hi, lo) / hi downto lo
    value*: Expr       # return/discard/call
    args*: seq[Expr]   # echo
    body*: seq[Stmt]
    elifs*: seq[Elif]  # if: all condition branches, first is the `if`
    elseBody*: seq[Stmt]
    isCase*: bool      # if/block: written as a case. An unchecked case holds
                       # its subject in `value` and its labels in elifs.cond.
    caseSegments*: seq[CaseSegment] # Sorted values of a checked long case.
    bodyScope*, elseScope*: int
    nonowningTemp*: bool # Compiler-generated readonly descriptor snapshot.
    syntheticBlock*: bool # An expansion of one source statement.
    capturedIndex*: bool # Preserve existing bounds for a saved index value.
    borrow*: Borrow # Parsed borrow; later the block holding its place in value.
    drops*: seq[BindingId] # Ordered owners released by return or break.
    constant*: bool # let: a local const whose value is not an int
    localConst*: bool # let: written as const, so its uses may be folded away
    hooks*: seq[string] # Lexically resolved start/end for a custom with block.
    skipped*: seq[string] # Names in a statement that did not parse.
    entered*: bool # The checker reached the body that starts here.

  RoutineKind* = enum
    FuncRoutine = "func", ProcRoutine = "proc", ThreadRoutine = "thread"
  Param* = object
    name*: string
    typ*: Typ
    isVar*: bool
    label*: string     # The source spelling that named arguments use.
    default*: Expr     # Unchecked constant that each call copies when omitted.
    signature*: Routine # A compile-time routine argument: its required shape.
    boundedBy*: string # Foreign buffer's named element or byte count.
    line*: int # Zero for parameters that the compiler makes.
    binding*: BindingId
  SymbolScope* = ref object
    ## Module consts and types, shared by every generic in the module.
    ## A generic sees the consts declared before it, by order.
    consts*: Table[string, int64]
    literals*: Table[string, Expr]
    tables*: HashSet[string]
    order*: Table[string, int]
    types*: Table[string, Typ]
    genericObjects*: Table[string, GenericObjDef]
    genericInsts*: Table[string, Typ]
  Routine* = ref object
    kind*: RoutineKind
    name*: string
    groupName*: string # Original overload group, retained across checking.
    sourceName*: string
    line*: int
    count*: int                # threads: instances declared (thread 4 w());
                               # 0 or 1 means one
    params*: seq[Param]
    ret*: Typ # nil = no return value
    body*: seq[Stmt]
    bodyScope*: int
    externLib*: string         # extern routines: the library ("libc", ...)
    cname*: string             # extern routines: the C symbol, if renamed
    hostBinding*: bool        # Set by the Nim embedding API, never by source.
    unionDispatcher*: bool    # Synthesized exhaustive union overload.
    observer*: bool           # Embedding API reader of every global.
    generic*: bool             # has $ variables; body kept as tokens
    instanceKey*: string       # binding key for an already checked specialization
    given*: seq[string]        # instance only: the routines it received
    aliases*: Table[string, seq[Place]] # var param -> global places it may name
    toks*: seq[Token]          # generic only: the whole declaration
    bodyStart*: int            # generic only: first token after the header
    scope*: SymbolScope        # generic only: module names, shared
    constCount*: int           # generic only: consts declared before it

  ConstDef* = object
    name*: string
    value*: int64
    literal*: Expr             # float, bool, or string value; nil for ints
    typ*: Typ                  # declared type, if any
    line*: int
  GlobalDef* = object
    name*: string
    typ*: Typ
    line*: int
    init*: Expr                # starting value; a literal tree once checked
    checked*: bool             # init already passed the checker
    constant*: bool            # read-only table declared with const
    unused*: bool              # constant that no routine reads
    owner*: string             # routine that declared a local constant
    binding*: BindingId
  TypeDef* = object
    name*: string
    typ*: Typ
    line*: int
  Module* = ref object
    library*: bool             # Only support routines; programs add the callers.
    errors*: ErrorList         # Reported before checking; check adds its own.
    broken*: HashSet[string]   # Names whose declaration was reported.
    externLibs*: seq[string]   # every extern library, for link flags
    consts*: seq[ConstDef]
    globals*: seq[GlobalDef]
    types*: seq[TypeDef]
    routines*: seq[Routine]
    supportCount*: int        # Trailing backend support routines.
    semantics*: SemanticPlan # Present only after all source checks pass.
    moduleLookups*: seq[ModuleLookup]
    sourceNames*: Table[string, string]
    files*: seq[string]
    typeIds*: Table[string, int64] # Build-local, collision-free identities.
    footprints*: Table[string, HashSet[string]] # Global effects that callers relied on.

const mutMethods* = ["add", "push", "pop", "popByte", "delete", "insert",
  "clear", "incl", "excl", "put", "remove", "setLen", "addByte", "addNum",
  "copyRange", "send", "recv", "reserve", "resize", "copyFrom"]

# Preserve builtin spellings until the checker knows the receiver type.
const builtinMethods* = @mutMethods & @["or", "get", "contains",
  "startsWith", "endsWith", "find", "findByte", "toInt",
  "len", "ok", "lo", "hi", "isNull", "toCString", "peek"]

proc constructorField*(e: Expr, child: int): int =
  ## Maps source-order constructor values to declaration-order storage.
  if e.fieldIndices.len == 0: child else: e.fieldIndices[child]

iterator argumentOrder*(e: Expr): int =
  ## Child positions of a call in the order the source wrote them.
  for i in 0 ..< e.kids.len:
    yield (if e.evalOrder.len == 0: i else: e.evalOrder[i])

proc instances*(r: Routine): int =
  ## How many OS threads a thread declaration starts (thread 4 w()).
  max(1, r.count)

proc deOpt*(t: Typ): Typ =
  ## The base type of an optional (a copy with the flag cleared).
  if t == nil or not t.opt:
    return t
  Typ(kind: t.kind, len: t.len, elem: t.elem, name: t.name,
    fields: t.fields, members: t.members, val: t.val,
    rlo: t.rlo, rhi: t.rhi, opt: false,
    width: t.width, dname: t.dname, dynamic: t.dynamic,
    gname: t.gname, lenVar: t.lenVar, genericRange: t.genericRange,
    genericName: t.genericName, genericArgs: t.genericArgs,
    enums: t.enums, index: t.index)

proc optOf*(t: Typ): Typ =
  ## The optional flavor of a type (a copy with the flag set).
  Typ(kind: t.kind, len: t.len, elem: t.elem, name: t.name,
    fields: t.fields, members: t.members, val: t.val,
    rlo: t.rlo, rhi: t.rhi, opt: true,
    width: t.width, dname: t.dname, dynamic: t.dynamic,
    gname: t.gname, lenVar: t.lenVar, genericRange: t.genericRange,
    genericName: t.genericName, genericArgs: t.genericArgs,
    enums: t.enums, index: t.index)

proc hasOwned*(t: Typ): bool =
  ## Whether a value owns heap storage directly or through its contents.
  var seen: HashSet[pointer]
  # Explicit traversal state avoids allocating a closure for every query.
  proc visit(current: Typ, seen: var HashSet[pointer]): bool {.nimcall.} =
    ## Walks recursive type graphs without following a node twice.
    if current.isNil:
      return false
    if current.dynamic:
      return true
    # Scalars and empty objects have no owned children or cycles to follow.
    # Most queries end here; do not allocate a visited set for these leaves.
    if current.elem == nil and current.val == nil and
        current.fields.len == 0 and current.members.len == 0:
      return false
    if cast[pointer](current) in seen:
      return false
    seen.incl(cast[pointer](current))
    if visit(current.elem, seen) or visit(current.val, seen):
      return true
    for field in current.fields:
      if visit(field.typ, seen):
        return true
    for member in current.members:
      if visit(member, seen):
        return true
    false
  visit(t, seen)

proc producesHeapOwner*(e: Expr): bool =
  ## Whether evaluating `e` produces a live heap-capable owner value that
  ## must either be claimed (`consumedOwner`) or dropped as a temporary.
  if e.isNil or not hasOwned(e.typ):
    return false
  case e.kind
  of NoneExpr, StrExpr:
    false
  of IdentExpr:
    e.movedLocal
  of UnionProjectExpr, UnionWrapExpr:
    e.kids.len > 0 and producesHeapOwner(e.kids[0])
  of IfExpr:
    (e.kids.len > 1 and producesHeapOwner(e.kids[1])) or
      (e.kids.len > 2 and producesHeapOwner(e.kids[2]))
  of ObjectExpr, ArrayExpr:
    for child in e.kids:
      if producesHeapOwner(child):
        return true
    false
  of CallExpr:
    true
  of MethodExpr, FieldExpr:
    (e.sval == "pop" and e.kids.len > 0 and e.kids[0].typ != nil and
      e.kids[0].typ.kind == SeqType and e.kids[0].typ.dynamic) or
    (e.sval == "toCString" and e.typ.kind == CStringType)
  else:
    false

proc intType*(lo = low(int64), hi = high(int64)): Typ =
  ## An int type, optionally restricted to a declared range.
  Typ(kind: IntType, rlo: lo, rhi: hi)

proc sizedInt*(lo, hi: int64, width: int, dname: string): Typ =
  ## A hardware integer: an ordinary range with a storage width.
  Typ(kind: IntType, rlo: lo, rhi: hi, width: width, dname: dname)

proc enumType*(name: string, members: EnumDef): Typ =
  ## A nominal range 0 ..< members in the smallest unsigned storage.
  Typ(kind: IntType, name: name, dname: name, enums: members,
    rhi: int64(members.names.len - 1),
    width: (if members.names.len <= 256: 1 else: 2))

proc isEnum*(t: Typ): bool =
  t != nil and t.enums != nil

proc enumSignature*(t: Typ): string =
  ## Identifies an enum by its members, so stored ordinals keep their meaning.
  if not t.isEnum: return ""
  result = t.name & "{"
  for name in t.enums.names:
    result.add name & ","
  result.add "}"

proc floatType*(width: int, dname: string): Typ =
  ## float32 or float64: IEEE data values, no ranges, no proofs.
  Typ(kind: FloatType, width: width, dname: dname)

proc isFullRange*(t: Typ): bool =
  t.rlo == low(int64) and t.rhi == high(int64)

proc setSize*(t: Typ): int64 =
  ## Number of possible values of a set's (or dense map's) element range.
  t.elem.rhi - t.elem.rlo + 1

const arenaThreshold* = 256'i64 # locals bigger than this go to the arena

proc resourceHooks*(statement: Stmt): array[2, string] =
  if statement.hooks.len == 2: [statement.hooks[0], statement.hooks[1]]
  else: ["start", "end"]

proc sizeAdd*(a, b: int64, line = 0): int64 =
  ## Adds nonnegative storage sizes without returning a false bound.
  if a < 0 or b < 0 or a > high(int64) - b:
    err(line, "static storage size exceeds int64")
  a + b

proc sizeMul*(a, b: int64, line = 0): int64 =
  ## Multiplies nonnegative storage sizes with an explicit overflow error.
  if a < 0 or b < 0 or (a != 0 and b > high(int64) div a):
    err(line, "static storage size exceeds int64")
  a * b

proc sizeAlign*(bytes, alignment: int64, line = 0): int64 =
  ## Rounds storage up without overflowing an already aligned size.
  if bytes < 0 or alignment <= 0:
    err(line, "invalid static storage size or alignment")
  let remainder = bytes mod alignment
  if remainder == 0: bytes
  else: sizeAdd(bytes, alignment - remainder, line)

proc typeLayout(t: Typ, line = 0): tuple[bytes, alignment: int64] =
  ## Computes finite inline layouts while allowing growable indirection.
  var
    visiting: HashSet[pointer]
    done: Table[pointer, tuple[bytes, alignment: int64]]
  proc layout(current: Typ): tuple[bytes, alignment: int64] =
    ## Rejects only cycles that require infinitely large inline storage.
    if current.isNil:
      return (0'i64, 1'i64)
    let key = cast[pointer](current)
    # Shared subtypes are measured once, so diamond shapes stay linear.
    if key in done:
      return done[key]
    if key in visiting:
      err(line, "recursive type requires a growable seq indirection")
    visiting.incl(key)
    defer:
      visiting.excl(key)
      done[key] = result
    if current.opt:
      let base = layout(deOpt(current))
      return (sizeAlign(sizeAdd(base.bytes, 1, line),
        base.alignment, line), base.alignment)
    case current.kind
    of BoolType:
      result = (1'i64, 1'i64)
    of IntType, FloatType:
      let width = if current.width > 0: int64(current.width) else: 8'i64
      result = (width, width)
    of OpaqueType:
      result = (8'i64, 8'i64)
    of CStringType:
      result = (24'i64, 8'i64)
    of ArrayType:
      let item = layout(current.elem)
      result = (sizeMul(current.len, item.bytes, line), item.alignment)
    of SeqType, StringType:
      result.alignment = 8
      if current.dynamic:
        result.bytes = 24
      else:
        let bytes =
          if current.kind == StringType: current.len
          else: sizeMul(current.len, layout(current.elem).bytes, line)
        result.bytes = sizeAlign(sizeAdd(8, bytes, line), 8, line)
    of SetType:
      result = (sizeAdd(8,
        sizeMul(sizeAdd(current.setSize, 63, line) div 64, 8, line),
        line), 8'i64)
    of QueueType, ChannelType:
      let header = if current.kind == ChannelType: 176'i64 else: 16'i64
      result = (sizeAlign(sizeAdd(header,
        sizeMul(current.len, layout(current.elem).bytes, line), line),
        8, line), 8'i64)
    of DenseMapType:
      let bytes = sizeAdd(sizeAdd(8,
        sizeMul(sizeAdd(current.setSize, 63, line) div 64, 8, line), line),
        sizeMul(current.setSize, layout(current.val).bytes, line), line)
      result = (sizeAlign(bytes, 8, line), 8'i64)
    of SparseMapType:
      let bytes = sizeAdd(8, sizeAdd(
        sizeMul(current.len, layout(current.elem).bytes, line),
        sizeMul(current.len, layout(current.val).bytes, line), line), line)
      result = (sizeAlign(bytes, 8, line), 8'i64)
    of ObjectType:
      result.alignment = 1
      for field in current.fields:
        let item = layout(field.typ)
        result.alignment = max(result.alignment, item.alignment)
        result.bytes = sizeAlign(result.bytes, item.alignment, line)
        result.bytes = sizeAdd(result.bytes, item.bytes, line)
      result.bytes = sizeAlign(max(1'i64, result.bytes),
        result.alignment, line)
    of UnionType:
      result.alignment = 8
      var payload = 0'i64
      for member in current.members:
        let item = layout(member)
        result.alignment = max(result.alignment, item.alignment)
        payload = max(payload, item.bytes)
      result.bytes = sizeAlign(sizeAdd(
        sizeAlign(8, result.alignment, line), payload, line),
        result.alignment, line)
    else:
      result = (0'i64, 8'i64)
  layout(t)

proc typeAlign*(t: Typ): int64 =
  ## Returns the common alignment used by all compiler backends.
  typeLayout(t).alignment

proc sourceStart*(e: Expr): int =
  ## Where an expression begins. An operator, field or method keeps the place
  ## of its own name in `line`, which is behind its left operand.
  if e.isNil: return
  result = e.line
  for kid in e.kids:
    let start = kid.sourceStart
    if start.columnNumber > 0 and start.sourceBefore(result) and
        start.fileIndex == result.fileIndex:
      result = start

proc typeSize*(t: Typ, line = 0): int64 =
  ## Computes representable storage size, including checked padding.
  typeLayout(t, line).bytes

proc unionPayloadOffset*(t: Typ): int64 =
  ## Locates the inline payload immediately after its 64-bit tag.
  sizeAlign(8, typeAlign(t))

proc unionMember*(union, member: Typ): bool =
  ## Tests membership by nominal type identity, never by payload shape.
  if union.isNil or member.isNil or union.kind != UnionType:
    return false
  for candidate in union.members:
    if candidate.kind == member.kind and candidate.name == member.name and
        candidate.opt == member.opt:
      return true
  false

proc bigRet*(t: Typ): bool
  ## Identifies returns that require a caller-provided destination.

proc sameStorage(a, b: Typ): bool =
  ## Match scalar carriers inside otherwise compatible aggregate types.
  if a.kind == IntType and b.kind == IntType:
    let
      aWidth = if a.width > 0: a.width else: 8
      bWidth = if b.width > 0: b.width else: 8
      aUnsigned = a.width > 0 and a.rlo >= 0
      bUnsigned = b.width > 0 and b.rlo >= 0
    return aWidth == bWidth and aUnsigned == bUnsigned
  a.width == b.width

proc typeEq*(a, b: Typ): bool =
  if a.isNil or b.isNil:
    return a.isNil and b.isNil
  if a.opt != b.opt:
    return false
  if a.kind != b.kind or a.dynamic != b.dynamic:
    return false
  if a.isEnum or b.isEnum:
    return a.isEnum and b.isEnum and a.name == b.name
  if a.opt and a.kind == IntType:
    # Optional payloads are copied as aggregates without scalar conversion.
    return sameStorage(a, b)
  if a.kind == FloatType:
    return a.width == b.width
  if a.kind in {ArrayType, SeqType, QueueType}:
    # Elements must also match in storage width: the memory layouts of
    # array[4, uint8] and array[4, 0 .. 255] are different things.
    if a.index != nil or b.index != nil:
      if a.index == nil or b.index == nil or not typeEq(a.index, b.index):
        return false
    return a.len == b.len and typeEq(a.elem, b.elem) and
      sameStorage(a.elem, b.elem)
  if a.kind == StringType:
    return a.len == b.len
  if a.kind in {SetType, DenseMapType} and
      (a.elem.isEnum or b.elem.isEnum) and not typeEq(a.elem, b.elem):
    return false
  if a.kind == SetType:
    return a.elem.rlo == b.elem.rlo and a.elem.rhi == b.elem.rhi
  if a.kind == DenseMapType:
    return a.elem.rlo == b.elem.rlo and a.elem.rhi == b.elem.rhi and
      typeEq(a.val, b.val) and sameStorage(a.val, b.val)
  if a.kind == SparseMapType:
    return a.len == b.len and typeEq(a.elem, b.elem) and
      sameStorage(a.elem, b.elem) and
      typeEq(a.val, b.val) and sameStorage(a.val, b.val)
  if a.kind in {ObjectType, UnionType, OpaqueType}:
    return a.name == b.name
  if a.kind == ChannelType:
    return false # channels are never copied or compared
  true

proc sizeStr(t: Typ): string =
  if t.index != nil: t.index.dname
  elif t.lenVar != "": "$" & t.lenVar
  else: $t.len

proc `$`*(t: Typ): string =
  if t.isNil:
    return "void"
  if t.opt:
    return $deOpt(t) & "?"
  case t.kind
  of IntType:
    if t.dname != "": t.dname
    elif t.isFullRange: "int"
    else: $t.rlo & " .. " & $t.rhi
  of FloatType: t.dname
  of BoolType: "bool"
  of StringLitType: "string"
  of CStringType: "cstring"
  of LockType: "Lock"
  of ArrayType: "array[" & t.sizeStr & ", " & $t.elem & "]"
  of SeqType:
    if t.dynamic: "seq[" & $t.elem & "]"
    else: "seq[" & t.sizeStr & ", " & $t.elem & "]"
  of StringType:
    if t.dynamic: "string"
    else: "string[" & t.sizeStr & "]"
  of SetType: "set[" & $t.elem & "]"
  of QueueType: "queue[" & t.sizeStr & ", " & $t.elem & "]"
  of ChannelType: "channel[" & t.sizeStr & ", " & $t.elem & "]"
  of DenseMapType: "table[" & $t.elem & ", " & $t.val & "]"
  of SparseMapType: "table[" & $t.len & ", " & $t.elem & ", " & $t.val & "]"
  of ObjectType, UnionType, OpaqueType: t.name
  of TypeVarType: "$" & t.gname

proc bigRet*(t: Typ): bool =
  t != nil and (t.kind == ArrayType or typeSize(t) > arenaThreshold)

proc defaultInt*(t: Typ): int64 =
  ## Default value for an integer type: 0 when in range, otherwise t.rlo.
  if t.rlo <= 0 and t.rhi >= 0: 0'i64
  else: t.rlo

proc needsDefaultInit*(t: Typ): bool =
  ## Finds inline default values that need a valid nonzero tag or range lower bound.
  var seen: HashSet[pointer]
  proc visit(current: Typ): bool =
    ## Empty containers and absent optionals have no active payloads.
    if current.isNil or current.opt or current.dynamic or
        cast[pointer](current) in seen:
      return false
    seen.incl(cast[pointer](current))
    case current.kind
    of IntType:
      return current.rlo > 0 or current.rhi < 0
    of UnionType:
      return true
    of ObjectType:
      for field in current.fields:
        if visit(field.typ):
          return true
    of ArrayType:
      return visit(current.elem)
    else:
      discard
    false
  visit(t)

proc typeIdentity*(t: Typ): string =
  ## Canonicalizes program-local identities without relying on hashes.
  if t.isNil:
    return "void"
  if t.opt:
    return "optional[" & typeIdentity(deOpt(t)) & "]"
  case t.kind
  of ObjectType:
    "object:" & t.name
  of OpaqueType:
    "opaque:" & t.name
  of UnionType:
    "union:" & t.name
  of IntType:
    if t.isEnum: "enum:" & t.name
    else: "int[" & $(if t.width == 0: 8 else: t.width) & "," &
      $t.rlo & "," & $t.rhi & "]"
  of FloatType:
    "float[" & $t.width & "]"
  of TypeVarType:
    "variable:" & t.gname
  of ArrayType, SeqType, StringType, SetType, QueueType, ChannelType,
      DenseMapType, SparseMapType:
    $t.kind & "[" & $t.dynamic & "," & $t.len & "," & t.lenVar &
      "," & typeIdentity(t.elem) & "," & typeIdentity(t.val) &
      (if t.index != nil: "," & typeIdentity(t.index) else: "") & "]"
  else:
    $t.kind

proc ensureTypeId*(m: Module, t: Typ): int64 =
  ## Assigns a unique identity shared by all equivalent type nodes.
  if t.isNil:
    return 0
  let key = typeIdentity(t)
  if key notin m.typeIds:
    m.typeIds[key] = int64(m.typeIds.len + 1)
  result = m.typeIds[key]
  t.typeId = result

proc assignTypeIds*(m: Module) =
  ## Interns every type reachable from parsed or checked declarations.
  var seen: HashSet[pointer]
  # Literal and inferred ranges often have distinct nodes but the same
  # identity. Avoid rebuilding their strings on every visit. Keep this cache
  # local: types can change during checking and IDs belong to this module.
  var integerIds: Table[tuple[optional: bool, width: int, lo, hi: int64], int64]
  proc visit(t: Typ) =
    ## Assigns identity before traversing recursive nominal definitions.
    if t.isNil or cast[pointer](t) in seen:
      return
    seen.incl(cast[pointer](t))
    if t.kind == IntType and not t.isEnum:
      let key = (t.opt, (if t.width == 0: 8 else: t.width), t.rlo, t.rhi)
      let known = integerIds.getOrDefault(key)
      if known != 0:
        t.typeId = known
      else:
        integerIds[key] = m.ensureTypeId(t)
    else:
      discard m.ensureTypeId(t)
    visit(t.elem)
    visit(t.val)
    for field in t.fields:
      visit(field.typ)
    for member in t.members:
      visit(member)
  proc expression(e: Expr) =
    ## Includes inferred and synthesized expression types after checking.
    if e.isNil:
      return
    visit(e.typ)
    visit(e.wrapSource)
    for child in e.kids:
      expression(child)
  proc statements(body: seq[Stmt]) =
    ## Includes local annotations and nested checked expression types.
    for s in body:
      visit(s.typ)
      visit(s.typ2)
      for e in [s.init, s.lhs, s.rhs, s.cond, s.lo, s.hi, s.value]:
        expression(e)
      for e in s.args:
        expression(e)
      statements(s.body)
      for branch in s.elifs:
        expression(branch.cond)
        statements(branch.body)
      statements(s.elseBody)
  for definition in m.types:
    visit(definition.typ)
  for global in m.globals:
    visit(global.typ)
  for routine in m.routines:
    for parameter in routine.params:
      visit(parameter.typ)
    visit(routine.ret)
    statements(routine.body)
