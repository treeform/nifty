## Recognizes checked byte-copy, forward-match, and zero-fill for-loops.

import std/[math, sets, tables]
import types

type
  BulkLoopKind* = enum
    NoBulkLoop,
    BulkCrossCopy,
    BulkSelfForwardCopy,
    BulkZeroFill

  BulkIndexMode* = enum
    LoopVarIndex,       # iv
    OffsetLoopVarIndex, # base + iv
    SteppedCursorIndex  # local cursor incremented once after copy

  BulkIndexSpec* = object
    mode*: BulkIndexMode
    baseExpr*: Expr      # OffsetLoopVarIndex: invariant base expression
    cursorIdent*: Expr   # SteppedCursorIndex: mutable local cursor IdentExpr

  BulkLoopPlan* = object
    kind*: BulkLoopKind
    dst*: Expr           # IdentExpr of destination container
    src*: Expr           # IdentExpr of source container (BulkCrossCopy)
    dstIndex*: BulkIndexSpec
    srcIndex*: BulkIndexSpec
    distance*: Expr      # BulkSelfForwardCopy: invariant distance expression
    elemBytes*: int      # BulkZeroFill: primitive element byte width
    hasExitGuards*: bool # True when runtime bounds-exit guards need versioning

  WordScanWhilePlan* = object
    valid*: bool
    idxIdent*: Expr       # Mutable local integer cursor (stepped by +4)
    limitExpr*: Expr      # Loop-invariant limit in `idx <= limit` / `idx < limit`
    limitInclusive*: bool # True for `<=`, false for `<`
    containerA*: Expr     # IdentExpr of first string container
    containerB*: Expr     # IdentExpr of second string container
    baseA*: Expr          # Invariant base expression (nil when 0)
    baseB*: Expr          # Invariant base expression (nil when 0)
    maxPosBound*: int64   # Upper pos cap enforced by word helper (e.g. 4294967295)
    hasIdxCap*: bool      # True when loop body has `if idx > K: return ...`
    maxAllowedIdx*: int64 # Maximum `idx` that does not trigger the return guard

proc rootIdent(e: Expr): Expr =
  result = e
  while result != nil and result.kind in {IndexExpr, FieldExpr, UnionProjectExpr}:
    result = result.kids[0]

proc pureScalarExpr(e: Expr): bool =
  ## Accepts side-effect-free scalar expressions without calls or methods.
  if e.isNil or e.typ.isNil or e.typ.opt or e.wrapOpt or e.unwrapOpt:
    return false
  case e.kind
  of IntExpr, BoolExpr, FloatExpr:
    true
  of IdentExpr:
    e.symKind in {ConstSym, LocalSym, ParamSym, GlobalSym} and e.binding >= 0
  of NegExpr, NotExpr:
    pureScalarExpr(e.kids[0])
  of FieldExpr:
    not e.isOptOk and e.sval notin ["toCString", "toInt"] and
      (e.kids[0].typ != nil and
        e.kids[0].typ.kind in {StringType, SeqType, ArrayType, ObjectType}) and
      (if e.kids[0].typ.kind in {StringType, SeqType, ArrayType}:
        e.kids[0].kind == IdentExpr and not e.kids[0].typ.opt
       else: pureScalarExpr(e.kids[0]))
  of BinExpr:
    e.sval notin ["/", "%"] and
      pureScalarExpr(e.kids[0]) and pureScalarExpr(e.kids[1])
  else:
    false

proc exprMentionsBindings(e: Expr, bindings: HashSet[BindingId],
    loopName: string): bool =
  if e.isNil:
    return false
  if e.kind == IdentExpr and
      (e.binding in bindings or (loopName.len > 0 and e.sval == loopName)):
    return true
  for k in e.kids:
    if exprMentionsBindings(k, bindings, loopName):
      return true
  false

proc flattenBody(source: Module, body: seq[Stmt], scope: int,
    outStmts: var seq[Stmt]): bool =
  ## Flattens nested scopes only when no scoped owner drops exist.
  if scope >= 0 and scope < source.semantics.scopes.len and
      source.semantics.scopes[scope].drops.len > 0:
    return false
  for st in body:
    if st.kind == BlockStmt:
      if not flattenBody(source, st.body, st.bodyScope, outStmts):
        return false
    else:
      outStmts.add(st)
  true

proc primitiveZeroRhs(elemTyp: Typ, rhs: Expr, elemBytes: var int): bool =
  if elemTyp.isNil or elemTyp.opt or rhs.isNil or rhs.wrapOpt or rhs.unwrapOpt:
    return false
  case elemTyp.kind
  of IntType:
    if rhs.kind == IntExpr and rhs.ival == 0:
      elemBytes = if elemTyp.width > 0: elemTyp.width else: 8
      return true
  of BoolType:
    if rhs.kind == BoolExpr and not rhs.bval:
      elemBytes = 1
      return true
  of FloatType:
    if rhs.kind == FloatExpr and rhs.fval == 0.0 and
        rhs.fval.classify in {fcZero}:
      elemBytes = if elemTyp.width == 4: 4 else: 8
      return true
  else:
    discard
  false

proc analyzeBulkForLoop*(source: Module, s: Stmt): BulkLoopPlan =
  ## Matches ascending `for iv in lo ..< hi` byte-copy, match, or zero-fill loops.
  if source.isNil or s.isNil or s.kind != ForStmt or
      s.descending or s.inclusive:
    return
  if not pureScalarExpr(s.lo) or not pureScalarExpr(s.hi):
    return
  var stmts: seq[Stmt]
  if not flattenBody(source, s.body, s.bodyScope, stmts) or stmts.len == 0:
    return

  # Collect bindings written anywhere inside the loop body.
  var writtenBindings: HashSet[BindingId]
  proc collectWritten(list: seq[Stmt]): bool =
    for item in list:
      case item.kind
      of LetStmt:
        if item.binding > 0:
          writtenBindings.incl(item.binding)
      of VarStmt:
        return false
      of AssignStmt:
        let root = item.lhs.rootIdent
        if root.kind != IdentExpr or root.binding <= 0:
          return false
        writtenBindings.incl(root.binding)
      of IfStmt:
        for br in item.elifs:
          if not collectWritten(br.body):
            return false
        if not collectWritten(item.elseBody):
          return false
      of ReturnStmt:
        discard
      else:
        return false
    true
  if not collectWritten(stmts):
    return

  # Quick check for single-statement zero-fill `for iv in lo ..< hi: dst[iv] = 0`.
  if stmts.len == 1 and stmts[0].kind == AssignStmt:
    let
      asgn = stmts[0]
      lhs = asgn.lhs
    if lhs.kind == IndexExpr and lhs.kids[0].kind == IdentExpr and
        not lhs.kids[0].unwrapOpt and lhs.kids[0].typ != nil and
        not lhs.kids[0].typ.opt and
        lhs.kids[0].typ.kind in {ArrayType, SeqType, StringType} and
        lhs.kids[1].kind == IdentExpr and lhs.kids[1].sval == s.name:
      let
        dst = lhs.kids[0]
        elemTyp = if dst.typ.kind == StringType: sizedInt(0, 255, 1, "uint8")
          else: dst.typ.elem
      var bytes = 0
      if primitiveZeroRhs(elemTyp, asgn.rhs, bytes) and
          not exprMentionsBindings(s.lo, writtenBindings, s.name) and
          not exprMentionsBindings(s.hi, writtenBindings, s.name):
        return BulkLoopPlan(
          kind: BulkZeroFill,
          dst: dst,
          dstIndex: BulkIndexSpec(mode: LoopVarIndex),
          elemBytes: bytes,
          hasExitGuards: false
        )

  # General copy / match-expansion analysis.
  type LetDef = object
    op: string   # "+" or "-"
    other: Expr  # invariant expression
  var
    letDefs = initTable[BindingId, LetDef]()
    letBindings: HashSet[BindingId]
    copyIndex = -1
    incBindings = initTable[BindingId, Expr]()
    exitIfs: seq[Stmt]

  proc invariantScalar(e: Expr): bool =
    pureScalarExpr(e) and (e.kind in {IntExpr, IdentExpr}) and
      not exprMentionsBindings(e, writtenBindings, s.name)

  for idx, st in stmts:
    case st.kind
    of LetStmt:
      if copyIndex >= 0 or st.typ.isNil or st.typ.kind != IntType or
          st.typ.opt or st.init.isNil or st.init.kind != BinExpr or
          st.init.sval notin ["+", "-"]:
        return
      let
        a = st.init.kids[0]
        b = st.init.kids[1]
      if st.init.sval == "+":
        if a.kind == IdentExpr and a.sval == s.name and invariantScalar(b):
          letDefs[st.binding] = LetDef(op: "+", other: b)
        elif b.kind == IdentExpr and b.sval == s.name and invariantScalar(a):
          letDefs[st.binding] = LetDef(op: "+", other: a)
        else:
          return
      else:
        if a.kind == IdentExpr and a.sval == s.name and invariantScalar(b):
          letDefs[st.binding] = LetDef(op: "-", other: b)
        else:
          return
      letBindings.incl(st.binding)
    of IfStmt:
      if st.elseBody.len > 0 or st.elifs.len != 1:
        return
      exitIfs.add(st)
    of AssignStmt:
      if st.lhs.kind == IndexExpr:
        if copyIndex >= 0:
          return
        copyIndex = idx
      elif st.lhs.kind == IdentExpr:
        # Must be `cursor = cursor + 1` occurring AFTER the byte copy!
        if copyIndex < 0 or st.lhs.symKind != LocalSym or st.lhs.typ.isNil or
            st.lhs.typ.kind != IntType or st.lhs.typ.opt or
            st.lhs.binding in incBindings or st.lhs.binding in letBindings:
          return
        if st.rhs.kind != BinExpr or st.rhs.sval != "+" or
            st.rhs.kids[0].kind != IdentExpr or
            st.rhs.kids[0].binding != st.lhs.binding or
            st.rhs.kids[1].kind != IntExpr or st.rhs.kids[1].ival != 1:
          return
        incBindings[st.lhs.binding] = st.lhs
      else:
        return
    else:
      return

  if copyIndex < 0:
    return

  # No exit-if may appear AFTER a cursor increment (so cursor still holds its
  # current iteration value whenever an exit guard runs).
  for idx, st in stmts:
    if st.kind == IfStmt and idx > copyIndex and incBindings.len > 0:
      # Allowed only if no cursor increment appeared before `idx`.
      for prev in 0 ..< idx:
        if stmts[prev].kind == AssignStmt and stmts[prev].lhs.kind == IdentExpr:
          return

  let
    copyStmt = stmts[copyIndex]
    lhs = copyStmt.lhs
    rhs = copyStmt.rhs
  if lhs.kind != IndexExpr or rhs.kind != IndexExpr:
    return
  let
    dst = lhs.kids[0]
    src = rhs.kids[0]
  if dst.kind != IdentExpr or src.kind != IdentExpr or
      dst.unwrapOpt or src.unwrapOpt or
      dst.typ.isNil or src.typ.isNil or dst.typ.opt or src.typ.opt or
      dst.typ.kind != StringType or src.typ.kind != StringType or
      dst.binding <= 0 or src.binding <= 0:
    return

  if exprMentionsBindings(s.lo, writtenBindings, s.name) or
      exprMentionsBindings(s.hi, writtenBindings, s.name):
    return

  proc parseForwardIndex(idxExpr: Expr, spec: var BulkIndexSpec): bool =
    if idxExpr.kind == IdentExpr:
      if idxExpr.sval == s.name:
        spec = BulkIndexSpec(mode: LoopVarIndex)
        return true
      if idxExpr.binding in letDefs and letDefs[idxExpr.binding].op == "+":
        spec = BulkIndexSpec(mode: OffsetLoopVarIndex,
          baseExpr: letDefs[idxExpr.binding].other)
        return true
      if idxExpr.binding in incBindings:
        spec = BulkIndexSpec(mode: SteppedCursorIndex,
          cursorIdent: incBindings[idxExpr.binding])
        return true
    elif idxExpr.kind == BinExpr and idxExpr.sval == "+":
      if idxExpr.kids[0].kind == IdentExpr and idxExpr.kids[0].sval == s.name and
          invariantScalar(idxExpr.kids[1]):
        spec = BulkIndexSpec(mode: OffsetLoopVarIndex, baseExpr: idxExpr.kids[1])
        return true
      if idxExpr.kids[1].kind == IdentExpr and idxExpr.kids[1].sval == s.name and
          invariantScalar(idxExpr.kids[0]):
        spec = BulkIndexSpec(mode: OffsetLoopVarIndex, baseExpr: idxExpr.kids[0])
        return true
    false

  # Validate every exit-if condition and body so our fast-path range check is
  # guaranteed to imply all exit-if conditions are false across 0 ..< n.
  proc validTrackedTerm(plan: BulkLoopPlan, e: Expr,
      forDst, forSrc, forSelfSource: bool): bool =
    if e.kind != IdentExpr:
      return false
    if e.sval == s.name:
      return (forDst and plan.dstIndex.mode == LoopVarIndex) or
        (forSrc and plan.srcIndex.mode == LoopVarIndex)
    if e.binding in letDefs:
      let ld = letDefs[e.binding]
      if ld.op == "+":
        return (forDst and plan.dstIndex.mode == OffsetLoopVarIndex and
            plan.dstIndex.baseExpr == ld.other) or
          (forSrc and plan.srcIndex.mode == OffsetLoopVarIndex and
            plan.srcIndex.baseExpr == ld.other)
      elif ld.op == "-":
        return forSelfSource and plan.kind == BulkSelfForwardCopy and
          plan.distance == ld.other
    if e.binding in incBindings:
      return (forDst and plan.dstIndex.mode == SteppedCursorIndex and
          plan.dstIndex.cursorIdent.binding == e.binding) or
        (forSrc and plan.srcIndex.mode == SteppedCursorIndex and
          plan.srcIndex.cursorIdent.binding == e.binding)
    false

  proc validGuardCond(plan: BulkLoopPlan, cond: Expr): bool =
    if cond.isNil:
      return false
    if cond.kind == BoolExpr:
      return not cond.bval
    if cond.kind == BinExpr and cond.sval == "or":
      return validGuardCond(plan, cond.kids[0]) and
        validGuardCond(plan, cond.kids[1])
    if cond.kind != BinExpr:
      return false
    let
      a = cond.kids[0]
      b = cond.kids[1]
    case cond.sval
    of "<":
      # `term < 0`
      return b.kind == IntExpr and b.ival == 0 and
        validTrackedTerm(plan, a, true, true, true)
    of ">=":
      # `term >= dst.len`, `term >= src.len`, or `term >= int64.high`
      if b.kind == IntExpr and b.ival == high(int64):
        return validTrackedTerm(plan, a, true, true, true)
      if b.kind == FieldExpr and b.sval == "len" and b.kids[0].kind == IdentExpr:
        if b.kids[0].binding == dst.binding:
          return validTrackedTerm(plan, a, forDst = true, forSrc = false,
            forSelfSource = true)
        if plan.kind == BulkCrossCopy and b.kids[0].binding == src.binding:
          return validTrackedTerm(plan, a, forDst = false, forSrc = true,
            forSelfSource = false)
      return false
    else:
      return false

  proc validExitBody(body: seq[Stmt]): bool =
    var flat: seq[Stmt]
    for item in body:
      if item.kind == BlockStmt:
        for inner in item.body: flat.add(inner)
      else:
        flat.add(item)
    if flat.len == 1 and flat[0].kind == ReturnStmt:
      return true
    if flat.len == 2 and flat[0].kind == AssignStmt and
        flat[1].kind == ReturnStmt and flat[0].lhs.kind == IdentExpr and
        flat[0].lhs.binding notin incBindings and
        flat[0].lhs.binding notin letBindings:
      return true
    false

  if dst.binding != src.binding:
    var dstSpec, srcSpec: BulkIndexSpec
    if not parseForwardIndex(lhs.kids[1], dstSpec) or
        not parseForwardIndex(rhs.kids[1], srcSpec):
      return
    if dstSpec.mode == SteppedCursorIndex and
        srcSpec.mode == SteppedCursorIndex and
        dstSpec.cursorIdent.binding == srcSpec.cursorIdent.binding:
      return
    var expectedIncs = 0
    if dstSpec.mode == SteppedCursorIndex: inc expectedIncs
    if srcSpec.mode == SteppedCursorIndex: inc expectedIncs
    if incBindings.len != expectedIncs:
      return
    result = BulkLoopPlan(
      kind: BulkCrossCopy,
      dst: dst,
      src: src,
      dstIndex: dstSpec,
      srcIndex: srcSpec,
      elemBytes: 1,
      hasExitGuards: exitIfs.len > 0
    )
    for ex in exitIfs:
      if not validExitBody(ex.elifs[0].body) or
          not validGuardCond(result, ex.elifs[0].cond):
        return BulkLoopPlan()
  else:
    # Same-buffer forward match expansion: `dst[iv] = dst[iv - distance]`.
    if incBindings.len > 0 or lhs.kids[1].kind != IdentExpr or
        lhs.kids[1].sval != s.name:
      return
    var distExpr: Expr = nil
    let rIdx = rhs.kids[1]
    if rIdx.kind == IdentExpr and rIdx.binding in letDefs and
        letDefs[rIdx.binding].op == "-":
      distExpr = letDefs[rIdx.binding].other
    elif rIdx.kind == BinExpr and rIdx.sval == "-" and
        rIdx.kids[0].kind == IdentExpr and rIdx.kids[0].sval == s.name and
        invariantScalar(rIdx.kids[1]):
      distExpr = rIdx.kids[1]
    else:
      return
    result = BulkLoopPlan(
      kind: BulkSelfForwardCopy,
      dst: dst,
      src: dst,
      dstIndex: BulkIndexSpec(mode: LoopVarIndex),
      distance: distExpr,
      elemBytes: 1,
      hasExitGuards: exitIfs.len > 0
    )
    for ex in exitIfs:
      if not validExitBody(ex.elifs[0].body) or
          not validGuardCond(result, ex.elifs[0].cond):
        return BulkLoopPlan()

proc isGuardedLE32WordFunc(source: Module, name: string,
    maxPosBound: var int64): bool =
  ## Matches a pure `func(s: string, pos: int): int` loading 4 LE bytes else 0.
  var r: Routine = nil
  for item in source.routines:
    if item.name == name:
      r = item
      break
  if r.isNil or r.kind != FuncRoutine or r.externLib != "" or r.generic or
      r.hostBinding or r.unionDispatcher or r.observer or r.params.len != 2 or
      r.ret.isNil or r.ret.opt or r.ret.kind != IntType:
    return false
  let
    strParam = r.params[0]
    posParam = r.params[1]
  if strParam.isVar or posParam.isVar or
      strParam.typ.isNil or strParam.typ.opt or strParam.typ.kind != StringType or
      posParam.typ.isNil or posParam.typ.opt or posParam.typ.kind != IntType:
    return false
  var topStmts: seq[Stmt]
  if not flattenBody(source, r.body, r.bodyScope, topStmts) or
      topStmts.len != 2:
    return false
  if topStmts[0].kind != IfStmt or topStmts[0].elseBody.len > 0 or
      topStmts[0].elifs.len != 1 or topStmts[1].kind != ReturnStmt or
      topStmts[1].value.isNil or topStmts[1].value.kind != IntExpr or
      topStmts[1].value.ival != 0:
    return false

  var
    sawLower0 = false
    sawLenBound = false
    upperCap = high(int64) - 4

  proc isParam(e: Expr, b: BindingId, nm: string): bool =
    e != nil and e.kind == IdentExpr and not e.unwrapOpt and
      (e.binding == b or (e.symKind == ParamSym and e.sval == nm))

  proc isStrLenMinus(e: Expr, k: int64): bool =
    e != nil and e.kind == BinExpr and e.sval == "-" and
      e.kids[0].kind == FieldExpr and e.kids[0].sval == "len" and
      isParam(e.kids[0].kids[0], strParam.binding, strParam.name) and
      e.kids[1].kind == IntExpr and e.kids[1].ival == k

  proc checkConjuncts(cond: Expr): bool =
    if cond.isNil:
      return false
    if cond.kind == BoolExpr:
      return cond.bval
    if cond.kind == BinExpr and cond.sval == "and":
      return checkConjuncts(cond.kids[0]) and checkConjuncts(cond.kids[1])
    if cond.kind != BinExpr:
      return false
    let
      a = cond.kids[0]
      b = cond.kids[1]
    case cond.sval
    of ">=":
      if isParam(a, posParam.binding, posParam.name) and
          b.kind == IntExpr and b.ival == 0:
        sawLower0 = true
        return true
    of "<=":
      if b.kind == IntExpr and b.ival == 0 and
          isParam(b, posParam.binding, posParam.name):
        discard
      if a.kind == IntExpr and a.ival == 0 and
          isParam(b, posParam.binding, posParam.name):
        sawLower0 = true
        return true
      if isParam(a, posParam.binding, posParam.name) and
          b.kind == IntExpr and b.ival >= 0:
        upperCap = min(upperCap, b.ival)
        return true
      if isParam(a, posParam.binding, posParam.name) and isStrLenMinus(b, 4):
        sawLenBound = true
        return true
    of "<":
      if isParam(a, posParam.binding, posParam.name) and isStrLenMinus(b, 3):
        sawLenBound = true
        return true
    else:
      discard
    false

  if not checkConjuncts(topStmts[0].elifs[0].cond) or
      not sawLower0 or not sawLenBound:
    return false

  var innerStmts: seq[Stmt]
  if not flattenBody(source, topStmts[0].elifs[0].body, -1, innerStmts) or
      innerStmts.len == 0 or innerStmts[^1].kind != ReturnStmt or
      innerStmts[^1].value.isNil:
    return false

  var posOffsets = initTable[BindingId, int64]()
  for i in 0 ..< innerStmts.len - 1:
    let st = innerStmts[i]
    if st.kind != LetStmt or st.binding <= 0 or st.init.isNil or
        st.init.kind != BinExpr or st.init.sval != "+":
      return false
    let
      la = st.init.kids[0]
      lb = st.init.kids[1]
    if isParam(la, posParam.binding, posParam.name) and
        lb.kind == IntExpr and lb.ival in 0'i64 .. 3'i64:
      posOffsets[st.binding] = lb.ival
    elif isParam(lb, posParam.binding, posParam.name) and
        la.kind == IntExpr and la.ival in 0'i64 .. 3'i64:
      posOffsets[st.binding] = la.ival
    else:
      return false

  var laneMask = 0
  proc resolvePosOffset(e: Expr, off: var int64): bool =
    if isParam(e, posParam.binding, posParam.name):
      off = 0
      return true
    if e != nil and e.kind == IdentExpr and e.binding in posOffsets:
      off = posOffsets[e.binding]
      return true
    if e != nil and e.kind == BinExpr and e.sval == "+":
      if isParam(e.kids[0], posParam.binding, posParam.name) and
          e.kids[1].kind == IntExpr and e.kids[1].ival in 0'i64 .. 3'i64:
        off = e.kids[1].ival
        return true
      if isParam(e.kids[1], posParam.binding, posParam.name) and
          e.kids[0].kind == IntExpr and e.kids[0].ival in 0'i64 .. 3'i64:
        off = e.kids[0].ival
        return true
    false

  proc matchByteTerm(e: Expr, shiftBytes: int): bool =
    if e.isNil or shiftBytes < 0 or shiftBytes > 3:
      return false
    if e.kind == IndexExpr and
        isParam(e.kids[0], strParam.binding, strParam.name):
      var off: int64
      if resolvePosOffset(e.kids[1], off) and off == int64(shiftBytes):
        let bit = 1 shl shiftBytes
        if (laneMask and bit) != 0:
          return false
        laneMask = laneMask or bit
        return true
      return false
    if e.kind == BinExpr and e.sval in ["+", "bitor", "bitxor"]:
      return matchByteTerm(e.kids[0], shiftBytes) and
        matchByteTerm(e.kids[1], shiftBytes)
    if e.kind == BinExpr and e.sval == "*":
      var
        inner: Expr = nil
        mult: int64 = 0
      if e.kids[1].kind == IntExpr:
        inner = e.kids[0]
        mult = e.kids[1].ival
      elif e.kids[0].kind == IntExpr:
        inner = e.kids[1]
        mult = e.kids[0].ival
      let addBytes = case mult
        of 1: 0
        of 256: 1
        of 65536: 2
        of 16777216: 3
        else: -1
      if addBytes >= 0:
        return matchByteTerm(inner, shiftBytes + addBytes)
    if e.kind == BinExpr and e.sval == "shl" and
        e.kids[1].kind == IntExpr and e.kids[1].ival in [0'i64, 8, 16, 24]:
      return matchByteTerm(e.kids[0], shiftBytes + int(e.kids[1].ival div 8))
    false

  if not matchByteTerm(innerStmts[^1].value, 0) or laneMask != 0b1111:
    return false
  maxPosBound = upperCap
  true

proc analyzeWordScanWhileLoop*(source: Module, s: Stmt): WordScanWhilePlan =
  ## Matches stride-4 little-endian 32-bit word-comparison scan while-loops.
  if source.isNil or s.isNil or s.kind != WhileStmt or s.cond.isNil or
      s.hi != nil or
      s.cond.kind != BinExpr or s.cond.sval notin ["<=", "<"]:
    return
  let
    idxIdent = s.cond.kids[0]
    limitExpr = s.cond.kids[1]
  if idxIdent.kind != IdentExpr or idxIdent.symKind != LocalSym or
      idxIdent.unwrapOpt or idxIdent.binding <= 0 or idxIdent.typ.isNil or
      idxIdent.typ.opt or idxIdent.typ.kind != IntType or
      not pureScalarExpr(limitExpr):
    return
  var stmts: seq[Stmt]
  if not flattenBody(source, s.body, s.bodyScope, stmts) or stmts.len < 2:
    return

  var writtenBindings: HashSet[BindingId]
  writtenBindings.incl(idxIdent.binding)
  for st in stmts:
    if st.kind == LetStmt and st.binding > 0:
      writtenBindings.incl(st.binding)
    elif st.kind == AssignStmt:
      let root = st.lhs.rootIdent
      if root.kind != IdentExpr or root.binding != idxIdent.binding:
        return
    elif st.kind != IfStmt:
      return

  if exprMentionsBindings(limitExpr, writtenBindings, ""):
    return

  # Final statement must be `idx = idx + 4`.
  let stepStmt = stmts[^1]
  if stepStmt.kind != AssignStmt or stepStmt.lhs.kind != IdentExpr or
      stepStmt.lhs.binding != idxIdent.binding or
      stepStmt.rhs.kind != BinExpr or stepStmt.rhs.sval != "+" or
      stepStmt.rhs.kids[0].kind != IdentExpr or
      stepStmt.rhs.kids[0].binding != idxIdent.binding or
      stepStmt.rhs.kids[1].kind != IntExpr or stepStmt.rhs.kids[1].ival != 4:
    return

  proc invariantBase(e: Expr): bool =
    pureScalarExpr(e) and e.kind in {IntExpr, IdentExpr} and
      not exprMentionsBindings(e, writtenBindings, "")

  var
    letBases = initTable[BindingId, Expr]()
    breakPos = -1
    hasIdxCap = false
    maxAllowedIdx = high(int64)

  for i in 0 ..< stmts.len - 1:
    let st = stmts[i]
    case st.kind
    of LetStmt:
      if breakPos >= 0 or st.binding <= 0 or st.typ.isNil or
          st.typ.kind != IntType or st.typ.opt or st.init.isNil or
          st.init.kind != BinExpr or st.init.sval != "+":
        return
      let
        a = st.init.kids[0]
        b = st.init.kids[1]
      if a.kind == IdentExpr and a.binding == idxIdent.binding and
          invariantBase(b):
        letBases[st.binding] = b
      elif b.kind == IdentExpr and b.binding == idxIdent.binding and
          invariantBase(a):
        letBases[st.binding] = a
      else:
        return
    of IfStmt:
      if st.elseBody.len > 0 or st.elifs.len != 1:
        return
      var brBody: seq[Stmt]
      if not flattenBody(source, st.elifs[0].body, -1, brBody) or
          brBody.len != 1:
        return
      if breakPos < 0:
        if brBody[0].kind != BreakStmt or brBody[0].drops.len > 0:
          return
        breakPos = i
      else:
        # Optional post-compare cap guard: `if idx > K: return ...`
        if brBody[0].kind != ReturnStmt:
          return
        let c = st.elifs[0].cond
        if c.kind == BoolExpr and not c.bval:
          continue
        if c.kind != BinExpr or c.sval notin [">", ">="] or
            c.kids[0].kind != IdentExpr or
            c.kids[0].binding != idxIdent.binding or
            c.kids[1].kind != IntExpr or c.kids[1].ival < 0:
          return
        let cap = if c.sval == ">": c.kids[1].ival else: c.kids[1].ival - 1
        if cap < 0:
          return
        hasIdxCap = true
        maxAllowedIdx = min(maxAllowedIdx, cap)
    else:
      return

  if breakPos < 0:
    return

  let cmpCond = stmts[breakPos].elifs[0].cond
  if cmpCond.isNil or cmpCond.kind != BinExpr or cmpCond.sval != "!=":
    return
  let
    callA = cmpCond.kids[0]
    callB = cmpCond.kids[1]
  if callA.kind != CallExpr or callB.kind != CallExpr or
      callA.kids.len != 2 or callB.kids.len != 2:
    return
  var maxPosA, maxPosB: int64
  if not isGuardedLE32WordFunc(source, callA.sval, maxPosA) or
      not isGuardedLE32WordFunc(source, callB.sval, maxPosB):
    return
  let
    contA = callA.kids[0]
    contB = callB.kids[0]
  if contA.kind != IdentExpr or contB.kind != IdentExpr or
      contA.unwrapOpt or contB.unwrapOpt or
      contA.binding <= 0 or contB.binding <= 0 or
      contA.typ.isNil or contB.typ.isNil or
      contA.typ.opt or contB.typ.opt or
      contA.typ.kind != StringType or contB.typ.kind != StringType:
    return

  proc resolveScanBase(posExpr: Expr, baseOut: var Expr): bool =
    if posExpr.kind == IdentExpr:
      if posExpr.binding == idxIdent.binding:
        baseOut = nil
        return true
      if posExpr.binding in letBases:
        baseOut = letBases[posExpr.binding]
        return true
    elif posExpr.kind == BinExpr and posExpr.sval == "+":
      if posExpr.kids[0].kind == IdentExpr and
          posExpr.kids[0].binding == idxIdent.binding and
          invariantBase(posExpr.kids[1]):
        baseOut = posExpr.kids[1]
        return true
      if posExpr.kids[1].kind == IdentExpr and
          posExpr.kids[1].binding == idxIdent.binding and
          invariantBase(posExpr.kids[0]):
        baseOut = posExpr.kids[0]
        return true
    false

  var baseA, baseB: Expr
  if not resolveScanBase(callA.kids[1], baseA) or
      not resolveScanBase(callB.kids[1], baseB):
    return

  WordScanWhilePlan(
    valid: true,
    idxIdent: idxIdent,
    limitExpr: limitExpr,
    limitInclusive: s.cond.sval == "<=",
    containerA: contA,
    containerB: contB,
    baseA: baseA,
    baseB: baseB,
    maxPosBound: min(maxPosA, maxPosB),
    hasIdxCap: hasIdxCap,
    maxAllowedIdx: maxAllowedIdx
  )
