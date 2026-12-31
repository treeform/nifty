## Recursive-descent parser: tokens -> Module AST.
## Named type shapes support forward references; routines retain source order.

import std/[strutils, tables, sequtils, sets]
import floatenv
import common, diagnostics, lexer, types, assignmentupdates, packing, constants, mathbuiltins

const
  MaxNesting* = 128
    ## Deepest block, type, or expression nesting the parser accepts.
    ## Later passes recurse over the tree, so this bounds host stack use.
  MaxTypeNodes* = 65536
    ## Largest type the parser accepts, counted with shared parts unfolded.

type
  Parser = object
    toks: seq[Token]
    pos: int
    consts: Table[string, int64] # needed at parse time for array lengths
    literals: Table[string, Expr] # float, bool, and string consts
    tables: HashSet[string]      # consts stored as read-only tables
    localConsts: seq[string]     # consts of the open blocks, in order
    types: Table[string, Typ]    # declared object types
    optionals: seq[tuple[source, target: Typ]]
    pendingSizes: seq[tuple[typ: Typ, line: int]]
    predeclared: bool
    aliases: Table[string, Typ]
    allowTypeVar: bool           # $names legal (generic parameter lists only)
    placeholders: bool           # Skip types in a generic body with unbound names.
    instance: bool               # Parsing one instance: routine arguments are bound.
    symbolicExpr: bool           # Scan clause boundaries in deferred generic bodies.
    depth: int                   # Current recursive parse nesting.
    scope: SymbolScope           # Names shared with generic routines.
    exprs: int                   # Current parseExpr nesting.
    synthN: int                  # Counter for synthetic local names.
    genericObjects: Table[string, GenericObjDef]
    genericInsts: Table[string, Typ]
    instTypeDefs: seq[TypeDef]
    unfinished: HashSet[string]  # Reserved type names not parsed yet.
    errors: ErrorList            # Nil when the first error ends the parse.
    failed: HashSet[string]      # Names whose declaration was reported.
    doubts: int                  # Constants and types replaced by a stand-in.

const rangeBuiltins* = ["min", "max", "clamp", "abs", "wrap"]
  ## The loader spells a call "@name" when no declaration of it is visible,
  ## so a resolved builtin can never collide with a routine.

const hardwareInts* = ["int8", "uint8", "char", "int16", "uint16", "int32",
  "uint32", "int64", "uint64"]

proc note(p: var Parser, line: int, message: string) =
  ## Reports a problem that has a stand-in, so that parsing can go on.
  if p.errors == nil: err(line, message)
  p.errors.note(line, message)
  inc p.doubts

proc peek(p: Parser): lent Token =
  ## Token access borrows the immutable stream instead of copying its payload.
  p.toks[p.pos]

proc next(p: var Parser): lent Token =
  inc p.pos
  p.toks[p.pos - 1]

proc atOp(p: Parser, s: string): bool =
  p.peek.kind == OpToken and p.peek.text == s

proc atIdent(p: Parser, s: string): bool =
  p.peek.kind == IdentToken and p.peek.text == s

proc enter(p: var Parser) =
  ## Enters one nesting level, rejecting source nested too deeply.
  inc p.depth
  if p.depth > MaxNesting:
    err(p.peek.line, "nesting is too deep (limit " & $MaxNesting & ")")

proc leave(p: var Parser) =
  ## Leaves one nesting level.
  dec p.depth

proc exprHeight(root: Expr): int =
  ## Returns the height of an expression tree without recursing.
  var stack = @[(e: root, h: 1)]
  while stack.len > 0:
    let item = stack.pop()
    if item.e.isNil:
      continue
    result = max(result, item.h)
    for kid in item.e.kids:
      stack.add (e: kid, h: item.h + 1)

proc expectOp(p: var Parser, s: string) =
  if not p.atOp(s):
    err(p.peek.line, "expected '" & s & "'")
  discard p.next

proc expectIdent(p: var Parser): string =
  if p.peek.kind != IdentToken:
    err(p.peek.line, "identifier expected")
  p.next.text

proc expectKeyword(p: var Parser, s: string) =
  if not p.atIdent(s):
    err(p.peek.line, "expected '" & s & "'")
  discard p.next

proc expectNewline(p: var Parser) =
  if p.peek.kind notin {NewlineToken, EofToken}:
    err(p.peek.line, "end of line expected")
  if p.peek.kind == NewlineToken:
    discard p.next

proc parseIntLit(t: Token): int64 =
  try:
    parseBiggestInt(t.text)
  except ValueError:
    err(t.line, "integer literal is too large for int64")

proc hasBroken*(t: Typ): bool =
  ## A reported type somewhere in this shape. Objects answer for themselves.
  t != nil and (t.broken or t.elem.hasBroken or t.val.hasBroken or
    t.index.hasBroken)

proc hasTypeVar*(t: Typ): bool =
  if t.isNil:
    return false
  if t.kind == TypeVarType or t.lenVar != "" or t.genericRange:
    return true
  for arg in t.genericArgs:
    if arg.isSize:
      if arg.sizeVar != "":
        return true
    elif hasTypeVar(arg.typ):
      return true
  hasTypeVar(t.elem) or hasTypeVar(t.val)

proc hasSymbolicVar(e: Expr): bool =
  if e.isNil:
    return false
  if e.kind == IdentExpr and e.sval.startsWith("$"):
    return true
  for k in e.kids:
    if hasSymbolicVar(k):
      return true
  false

proc mangleGenArg(arg: GenericArg): string =
  if arg.isSize:
    if arg.sizeVal < 0: "m" & $(-arg.sizeVal) else: $arg.sizeVal
  else:
    let t = arg.typ
    var s =
      case t.kind
      of IntType:
        if t.dname != "": t.dname
        elif t.isFullRange: "int"
        else:
          let lo = if t.rlo < 0: "m" & $(-t.rlo) else: $t.rlo
          let hi = if t.rhi < 0: "m" & $(-t.rhi) else: $t.rhi
          "r" & lo & "_" & hi
      of FloatType: t.dname
      of BoolType: "bool"
      of CStringType: "cstr"
      of StringType:
        if t.dynamic: "str" else: "str" & $t.len
      of SeqType:
        (if t.dynamic: "seq_" else: "seq" & $t.len & "_") &
          mangleGenArg(GenericArg(isSize: false, typ: t.elem))
      of ArrayType:
        "arr" & (if t.index != nil: t.index.name else: $t.len) & "_" &
          mangleGenArg(GenericArg(isSize: false, typ: t.elem))
      of ObjectType, UnionType, OpaqueType: t.name
      else: "t"
    if t.opt: s.add "_opt"
    s

proc genTypToToks(t: Typ, line: int): seq[Token] =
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
  of FloatType: result = @[idt(t.dname)]
  of BoolType: result = @[idt("bool")]
  of CStringType: result = @[idt("cstring")]
  of StringType:
    result = @[idt("string")]
    if not t.dynamic:
      result.add @[op("["), Token(kind: IntToken, text: $t.len, line: line), op("]")]
  of SeqType:
    result = @[idt("seq"), op("[")]
    if not t.dynamic:
      result.add @[Token(kind: IntToken, text: $t.len, line: line), op(",")]
    result.add genTypToToks(t.elem, line) & @[op("]")]
  of ObjectType, UnionType, OpaqueType:
    result = @[idt(t.name)]
  of ArrayType:
    result = @[idt("array"), op("["),
      (if t.index != nil: idt(t.index.name)
       else: Token(kind: IntToken, text: $t.len, line: line)), op(",")] &
      genTypToToks(t.elem, line) & @[op("]")]
  else:
    err(line, "cannot substitute " & $t & " into generic object")
  if t.opt:
    result.add op("?")

proc argHasRangeOp(p: Parser): bool =
  ## True if the generic arg starting at p.pos contains '..' or '..<' before ',' or ']'.
  var depth = 0
  var idx = p.pos
  while idx < p.toks.len:
    let tok = p.toks[idx]
    if tok.kind == OpToken:
      if tok.text in ["(", "["]: inc depth
      elif tok.text in [")", "]"]:
        if depth == 0: return false
        dec depth
      elif depth == 0 and tok.text == ",": return false
      elif depth == 0 and tok.text in ["..", "..<"]: return true
    elif tok.kind == EofToken:
      return false
    inc idx
  false

proc argIsSizeExpr(p: Parser, paramIsSize: bool): bool =
  if p.argHasRangeOp():
    return false
  let t = p.peek
  if p.atOp("$"):
    return paramIsSize
  if t.kind == IntToken or (t.kind == OpToken and t.text == "-"):
    return true
  if t.kind == IdentToken and t.text in p.consts:
    return true
  false

proc parseType(p: var Parser): Typ

proc sameArguments(a, b: seq[GenericArg]): bool =
  for i, arg in a:
    if arg.isSize != b[i].isSize or arg.sizeVal != b[i].sizeVal or
        (not arg.isSize and typeIdentity(arg.typ) != typeIdentity(b[i].typ)):
      return false
  true

proc instantiateGenericObject(p: var Parser, def: GenericObjDef,
    args: seq[GenericArg], line: int): Typ =
  var args = args
  var parts: seq[string]
  for a in args.mitems:
    # Pool[4, Score] and Pool[4, 0 .. 9] are one type if Score = 0 .. 9.
    for hop in 0 ..< p.aliases.len:
      if a.isSize or a.typ.opt or a.typ.name notin p.aliases: break
      a.typ = p.aliases[a.typ.name]
    parts.add mangleGenArg(a)
  var mangled = def.name & "__" & parts.join("_")
  while true:
    let known = p.genericInsts.getOrDefault(mangled, p.types.getOrDefault(mangled))
    if known.isNil: break
    if known.genericName == def.name and sameArguments(known.genericArgs, args):
      return known
    mangled.add "_"
  if p.instance:
    # An alias declared after its first use kept its own spelling.
    for known in p.genericInsts.values:
      if known.genericName == def.name and sameArguments(known.genericArgs, args):
        return known
  var paramMap: Table[string, GenericArg]
  for i, nm in def.params:
    paramMap[nm] = args[i]
  var subToks: seq[Token]
  var i = 0
  while i < def.toks.len:
    let tk = def.toks[i]
    if tk.kind == OpToken and tk.text == "$" and i + 1 < def.toks.len and
        def.toks[i + 1].kind == IdentToken and def.toks[i + 1].text in paramMap:
      let arg = paramMap[def.toks[i + 1].text]
      if arg.isSize:
        if arg.sizeVal < 0:
          subToks.add Token(kind: OpToken, text: "-", line: tk.line)
          subToks.add Token(kind: IntToken, text: $(-arg.sizeVal), line: tk.line)
        else:
          subToks.add Token(kind: IntToken, text: $arg.sizeVal, line: tk.line)
      else:
        subToks.add genTypToToks(arg.typ, tk.line)
      i += 2
    else:
      subToks.add tk
      inc i
  subToks.add Token(kind: EofToken, line: line)
  var sub = Parser(
    toks: subToks,
    consts: p.consts,
    types: p.types,
    genericObjects: p.genericObjects,
    genericInsts: p.genericInsts,
    predeclared: p.predeclared
  )
  let typ = Typ(kind: ObjectType, name: mangled, genericName: def.name,
    genericArgs: args, broken: true) # Until its fields are complete.
  p.genericInsts[mangled] = typ
  p.types[mangled] = typ
  sub.types[mangled] = typ
  sub.genericInsts[mangled] = typ
  if sub.peek.kind == IndentToken:
    discard sub.next
  while sub.peek.kind notin {DedentToken, EofToken}:
    if sub.peek.kind == NewlineToken:
      discard sub.next
      continue
    let fieldLine = sub.peek.line
    var names = @[sub.expectIdent()]
    while sub.atOp(","):
      discard sub.next
      names.add sub.expectIdent()
    sub.expectOp(":")
    let ft = sub.parseType()
    if ft.kind in {LockType, ChannelType}:
      err(fieldLine, $ft & " cannot be a field; it must be a global")
    for n in names:
      for f in typ.fields:
        if f.name == n:
          err(fieldLine, "duplicate field: '" & n & "'")
      typ.fields.add Field(name: n, typ: ft)
    sub.expectNewline()
  for k, v in sub.genericInsts:
    p.genericInsts[k] = v
    p.types[k] = v
  # Types declared later are still empty here; finish these with the module.
  p.optionals.add sub.optionals
  p.pendingSizes.add sub.pendingSizes
  for td in sub.instTypeDefs:
    p.instTypeDefs.add td
  p.instTypeDefs.add TypeDef(name: mangled, typ: typ, line: line)
  typ.broken = false
  typ

proc seqHasCapacity(p: Parser): bool =
  ## Distinguish seq[N, T] from seq[T] inside its opening bracket.
  var depth = 0
  for i in p.pos ..< p.toks.len:
    let token = p.toks[i]
    if token.kind == EofToken:
      break
    if token.kind != OpToken:
      continue
    case token.text
    of "[":
      inc depth
    of "]":
      if depth == 0:
        return false
      dec depth
    of ",":
      if depth == 0:
        return true
    else:
      discard
  false

proc parseExpr(p: var Parser): Expr
proc parseBody(p: var Parser): seq[Stmt]
proc evalConst(p: Parser, e: Expr): int64

proc evalSize(p: var Parser, e: Expr): int64 =
  ## A constant inside a type. The type is a stand-in when it has no value.
  try: p.evalConst(e)
  except CompileStopped: raise
  except NiftyError as error:
    if p.errors == nil: raise
    p.errors.add error
    inc p.doubts
    1

include parser_cases

proc parenWrapsRangeType(p: Parser): bool =
  ## True when '(' at p.pos directly wraps a range type `(lo .. hi)` rather
  ## than a parenthesized const expression `(1 + 2) .. 10`.
  var depth = 0
  var idx = p.pos
  while idx < p.toks.len:
    let tok = p.toks[idx]
    if tok.kind == OpToken:
      if tok.text in ["(", "["]:
        inc depth
      elif tok.text in [")", "]"]:
        dec depth
        if depth == 0:
          return false
      elif depth == 1 and tok.text in ["..", "..<"]:
        return true
    elif tok.kind == EofToken:
      return false
    inc idx
  false

proc standInType(): Typ =
  Typ(kind: IntType, rlo: low(int64), rhi: high(int64), broken: true)

proc unknownType(p: var Parser, name: Token): Typ =
  ## Reports the name once and reads past what belongs to it.
  var hint = ""
  if name.text notin p.failed:
    var names: seq[string]
    for known in p.types.keys: names.add known
    for known in p.genericObjects.keys: names.add known
    hint = suggestion(name.text, names)
  if name.text in p.failed: inc p.doubts
  else: p.note(name.line, "unknown type: '" & name.text & "'" & hint)
  if p.errors == nil: knownProblem()
  inc p.pos
  if p.atOp("["):
    var depth = 0
    while p.peek.kind != EofToken:
      if p.atOp("["): inc depth
      elif p.atOp("]"): dec depth
      inc p.pos
      if depth == 0: break
  elif p.atOp("..") or p.atOp("..<"):
    inc p.pos
    discard p.parseExpr()
  if p.peek.kind == IdentToken and p.peek.text notin ["or", "max", "boundedBy"] or
      p.peek.kind == OpToken and p.peek.text notin [")", "]", ",", "=", ":", "?", ";"]:
    knownProblem() # This was never meant as a type.
  standInType()

proc parseTypeCore(p: var Parser): Typ =
  if p.atOp("(") and p.parenWrapsRangeType():
    discard p.next
    result = p.parseTypeCore()
    p.expectOp(")")
    return result
  if p.atOp("$") and not (p.pos + 2 < p.toks.len and
      p.toks[p.pos + 2].kind == OpToken and
      p.toks[p.pos + 2].text in ["..", "..<"]):
    if not p.allowTypeVar:
      err(p.peek.line, "'$' type variables are only allowed in generic " &
        "parameter lists")
    discard p.next
    return Typ(kind: TypeVarType, gname: p.expectIdent())
  let t = p.peek
  if t.kind == IdentToken and t.text in p.genericObjects:
    let def = p.genericObjects[t.text]
    discard p.next
    p.expectOp("[")
    var args: seq[GenericArg]
    var hasPat = false
    for idx in 0 ..< def.params.len:
      if idx > 0:
        p.expectOp(",")
      if p.argIsSizeExpr(def.paramIsSize[idx]):
        if p.atOp("$"):
          if not p.allowTypeVar:
            err(p.peek.line, "'$' size variables are only allowed in generic parameter lists")
          discard p.next
          let sv = p.expectIdent()
          args.add GenericArg(isSize: true, sizeVar: sv)
          hasPat = true
        else:
          let v = p.evalSize(p.parseExpr())
          args.add GenericArg(isSize: true, sizeVal: v)
      else:
        let at = p.parseType()
        if hasTypeVar(at):
          hasPat = true
        args.add GenericArg(isSize: false, typ: at)
    p.expectOp("]")
    if hasPat:
      return Typ(kind: ObjectType, name: def.name, genericName: def.name,
        genericArgs: args)
    return p.instantiateGenericObject(def, args, t.line)
  if t.kind == IdentToken and
      (t.text in ["int", "bool", "Lock", "array", "seq", "string", "cstring", "set",
        "queue", "channel", "table", "int8", "uint8", "char", "int16", "uint16",
        "int32", "uint32", "int64", "uint64", "float32", "float64"] or
       t.text in p.types):
    discard p.next
    case t.text
    of "int":
      intType()
    of "int8":
      sizedInt(-128, 127, 1, "int8")
    of "uint8":
      sizedInt(0, 255, 1, "uint8")
    of "char":
      # One byte, always: a UTF-8 code unit. A Unicode code point may be
      # several chars; strings are always UTF-8 bytes.
      sizedInt(0, 255, 1, "char")
    of "int16":
      sizedInt(-32768, 32767, 2, "int16")
    of "uint16":
      sizedInt(0, 65535, 2, "uint16")
    of "int32":
      sizedInt(-2147483648, 2147483647, 4, "int32")
    of "uint32":
      sizedInt(0, 4294967295, 4, "uint32")
    of "int64":
      sizedInt(low(int64), high(int64), 8, "int64")
    of "uint64":
      # Stored as 8 unsigned bytes for binary compatibility; nifty
      # values stay in 0 .. int64.high (the interval engine's world).
      sizedInt(0, high(int64), 8, "uint64")
    of "float32":
      floatType(4, "float32")
    of "float64":
      floatType(8, "float64")
    of "bool":
      Typ(kind: BoolType)
    of "Lock":
      Typ(kind: LockType)
    of "array", "seq", "queue", "channel":
      p.expectOp("[")
      var n: int64 = 0
      var lv = ""
      var index: Typ
      let dynamic = t.text == "seq" and not p.seqHasCapacity()
      if dynamic:
        discard
      elif p.atOp("$"):
        if not p.allowTypeVar:
          err(p.peek.line, "'$' size variables are only allowed in generic " &
            "parameter lists")
        discard p.next
        lv = p.expectIdent()
      elif t.text == "array" and p.atEnumType():
        index = p.types[p.next.text]
        n = index.rhi + 1
      else:
        let line = p.peek.line
        n = p.evalSize(p.parseExpr())
        if n <= 0:
          err(line, t.text & " capacity must be positive")
      if not dynamic:
        p.expectOp(",")
      let e = p.parseType()
      if not p.predeclared and e.kind == LockType:
        err(t.line, "Lock cannot be a " & t.text & " element")
      if not p.predeclared and
          t.text in ["seq", "queue", "channel"] and e.kind == ArrayType:
        err(t.line, "a " & t.text & " element cannot be a plain array; " &
          "wrap it in an object")
      if not p.predeclared and e.kind == ChannelType:
        err(t.line, "a channel can only be a global, not a " & t.text &
          " element")
      p.expectOp("]")
      Typ(kind: (case t.text
        of "seq": SeqType
        of "queue": QueueType
        of "channel": ChannelType
        else: ArrayType), len: n, lenVar: lv, elem: e, dynamic: dynamic,
        index: index)
    of "table":
      # table[lo .. hi, V] (dense) or table[N, K, V] (sorted sparse)
      p.expectOp("[")
      if p.atEnumType():
        # An enum is a small range too: table[Side, V] is dense.
        let key = p.types[p.next.text]
        p.expectOp(",")
        let v = p.parseType()
        if not p.predeclared and v.kind in {LockType, ChannelType, ArrayType}:
          err(t.line, "a map value cannot be a " & $v &
            "; wrap arrays in an object")
        p.expectOp("]")
        return Typ(kind: DenseMapType, elem: key, val: v)
      let n = p.evalSize(p.parseExpr())
      if p.atOp("..") or p.atOp("..<"):
        let inclusive = p.peek.text == ".."
        discard p.next
        var hi = p.evalSize(p.parseExpr())
        if not inclusive:
          if hi == low(int64):
            err(t.line, "empty key range for table")
          dec hi
        if hi < n:
          err(t.line, "empty key range for table")
        if n < -1_000_000_000 or hi > 1_000_000_000 or
            hi - n + 1 > 16_777_216:
          err(t.line, "table key range is too large (max 16777216 keys)")
        p.expectOp(",")
        let v = p.parseType()
        if not p.predeclared and v.kind in {LockType, ChannelType, ArrayType}:
          err(t.line, "a table value cannot be a " & $v &
            "; wrap arrays in an object")
        p.expectOp("]")
        Typ(kind: DenseMapType, elem: intType(n, hi), val: v)
      else:
        if n <= 0:
          err(t.line, "table capacity must be positive")
        p.expectOp(",")
        let k = p.parseType()
        if not p.predeclared and
            (k.kind notin {IntType, StringType} or k.opt or k.dynamic):
          err(t.line, "table keys must be ints (or ranges) or string[N], got " & $k)
        p.expectOp(",")
        let v = p.parseType()
        if not p.predeclared and v.kind in {LockType, ChannelType, ArrayType}:
          err(t.line, "a table value cannot be a " & $v &
            "; wrap arrays in an object")
        p.expectOp("]")
        Typ(kind: SparseMapType, len: n, elem: k, val: v)
    of "set":
      p.expectOp("[")
      let e = p.parseType()
      if not p.predeclared and
          (e.kind != IntType or e.isFullRange or e.opt):
        err(t.line, "set needs a range element type, e.g. set[0 .. 63]")
      if not p.predeclared and
          (e.rlo < -1_000_000_000 or e.rhi > 1_000_000_000 or
          e.rhi - e.rlo + 1 > 16_777_216):
        err(t.line, "set range is too large (max 16777216 values)")
      p.expectOp("]")
      Typ(kind: SetType, elem: e)
    of "cstring":
      Typ(kind: CStringType, dynamic: true)
    of "string":
      if not p.atOp("["):
        return Typ(kind: StringType, dynamic: true)
      p.expectOp("[")
      var n: int64 = 0
      var lv = ""
      if p.atOp("$"):
        if not p.allowTypeVar:
          err(p.peek.line, "'$' size variables are only allowed in generic " &
            "parameter lists")
        discard p.next
        lv = p.expectIdent()
      else:
        let line = p.peek.line
        n = p.evalSize(p.parseExpr())
        if n <= 0:
          err(line, "string capacity must be positive")
      p.expectOp("]")
      Typ(kind: StringType, len: n, lenVar: lv)
    else:
      p.types[t.text]
  else:
    # Range type: constExpr .. constExpr  (or ..< for an exclusive bound).
    if t.kind == IdentToken and t.text notin p.consts:
      return p.unknownType(t)
    let savedSym = p.symbolicExpr
    if p.allowTypeVar:
      p.symbolicExpr = true
    let loExpr = p.parseExpr()
    var inclusive = true
    if p.atOp("..<"):
      inclusive = false
    elif not p.atOp(".."):
      p.symbolicExpr = savedSym
      err(t.line, "type expected")
    discard p.next
    let hiExpr = p.parseExpr()
    p.symbolicExpr = savedSym
    if hasSymbolicVar(loExpr) or hasSymbolicVar(hiExpr):
      return Typ(kind: IntType, rlo: low(int64), rhi: high(int64),
        genericRange: true)
    let doubts = p.doubts
    let lo = p.evalSize(loExpr)
    var hi = p.evalSize(hiExpr)
    if p.doubts > doubts: return intType()
    if not inclusive:
      if hi == low(int64):
        err(t.line, "empty range type")
      dec hi
    if hi < lo:
      err(t.line, "empty range type: " & $lo & " .. " & $hi)
    intType(lo, hi)

proc skipType(p: var Parser): Typ =
  ## A local type ends at its initializer or at the end of the statement.
  var depth = 0
  while p.peek.kind notin {NewlineToken, EofToken, DedentToken} and
      not (depth == 0 and (p.atOp("=") or p.atOp(";"))):
    let t = p.next
    if t.kind == OpToken:
      if t.text in ["(", "["]: inc depth
      elif t.text in [")", "]"]: dec depth
  intType()

proc parseType(p: var Parser): Typ =
  if p.placeholders: return p.skipType()
  let
    line = p.peek.line
    doubts = p.doubts
  p.enter()
  result = p.parseTypeCore()
  p.leave()
  if p.doubts > doubts: result.broken = true
  if p.atOp("?"):
    discard p.next
    if result.kind notin {IntType, FloatType, BoolType, ObjectType, UnionType,
        StringType, SeqType, SetType, ArrayType, OpaqueType}:
      err(line, $result & " cannot be optional")
    let source = result
    result = optOf(result)
    if p.predeclared:
      p.optionals.add (source, result)
  if p.predeclared:
    p.pendingSizes.add (result, line)
  else:
    discard typeSize(result, line)

proc atTypeArgument(p: var Parser): bool =
  ## True at "(" followed by a type, which no ordinary call can take.
  if not p.atOp("("): return false
  inc p.pos
  let t = p.peek
  result = t.kind == IdentToken and (t.text in p.types or
    t.text in p.genericObjects or t.text in ["int", "bool", "array", "seq",
    "string", "set", "queue", "table", "int8", "uint8", "char", "int16",
    "uint16", "int32", "uint32", "int64", "uint64", "float32", "float64"]) or
    p.argHasRangeOp()
  dec p.pos

proc finishedType(p: Parser, root: Typ, line: int): Typ =
  ## Sees through aliases that finishTypes has not resolved yet.
  var known: Table[string, Typ]
  proc visit(t: Typ): Typ =
    if t == nil: return nil
    let named = t.name.len > 0
    if t.hasBroken: knownProblem()
    if named and t.name in p.unfinished:
      err(line, "'" & t.name & "' must be declared above this constant")
    if named and t.name in known:
      result = known[t.name]
    elif named and t.name in p.aliases:
      # Marks the alias busy, so a cycle ends at its unresolved name.
      known[t.name] = p.types[t.name]
      result = visit(p.aliases[t.name])
      known[t.name] = result
    else:
      let source = if named: p.types.getOrDefault(t.name, t) else: t
      new(result)
      result[] = source[]
      result.opt = false
      if named: known[t.name] = result
      result.elem = visit(source.elem)
      result.val = visit(source.val)
      for field in result.fields.mitems: field.typ = visit(field.typ)
      for member in result.members.mitems: member = visit(member)
    if t.opt and not result.opt: result = optOf(result)
  visit(root)

proc parseTypeConstant(p: var Parser, name: Token): Expr =
  ## packedSize(T) and typeHash(T) are plain integer literals.
  p.expectOp("(")
  let t = p.finishedType(p.parseType(), name.line)
  p.expectOp(")")
  let problem = packProblem(t)
  if problem.len > 0:
    err(name.line, "cannot pack " & $t & ": " & problem)
  Expr(kind: IntExpr, line: name.line, ival:
    if name.text == "typeHash": packedHash(t)
    else: packedBytes(t, largest = true, name.line))

proc hardwareInt*(name: string): Typ =
  ## The type behind one of the `hardwareInts` names.
  var p = Parser(toks: @[Token(kind: IdentToken, text: name),
    Token(kind: EofToken)])
  p.parseTypeCore()

proc addArgument(p: var Parser, call: Expr) =
  ## Parses one argument. `clamp(x, lo .. hi)` means `clamp(x, lo, hi)`.
  call.kids.add p.parseExpr()
  if call.sval == "@clamp" and call.kids.len == 2 and
      (p.atOp("..") or p.atOp("..<")):
    let op = p.next
    let hi = p.parseExpr()
    call.kids.add(if op.text == "..": hi
      else: Expr(kind: BinExpr, line: op.line, sval: "-",
        kids: @[hi, Expr(kind: IntExpr, line: op.line, ival: 1)]))

proc parseAtom(p: var Parser): Expr =
  let t = p.peek
  if p.symbolicExpr and p.atOp("$"):
    discard p.next
    return Expr(kind: IdentExpr, line: t.line, sval: "$" & p.expectIdent())
  case t.kind
  of IntToken:
    discard p.next
    result = Expr(kind: IntExpr, line: t.line, ival: parseIntLit(t))
  of FloatToken:
    discard p.next
    if t.text.endsWith("f") or t.text.endsWith("F"):
      result = Expr(kind: FloatExpr, line: t.line,
        fval: parseFloat(t.text[0 ..< ^1]),
        typ: floatType(4, "float32"))
    else:
      result = Expr(kind: FloatExpr, line: t.line,
        fval: parseFloat(t.text))
  of StrToken:
    discard p.next
    result = Expr(kind: StrExpr, line: t.line, sval: t.text)
  of IdentToken:
    discard p.next
    if t.text == "if":
      let cond = p.parseExpr()
      p.expectOp(":")
      let thenE = p.parseExpr()
      var branches = @[(cond: cond, val: thenE, line: t.line)]
      while p.atIdent("elif"):
        let el = p.next
        let c = p.parseExpr()
        p.expectOp(":")
        let v = p.parseExpr()
        branches.add (cond: c, val: v, line: el.line)
      p.expectKeyword("else")
      p.expectOp(":")
      result = p.parseExpr()
      for i in countdown(branches.high, 0):
        result = Expr(kind: IfExpr, line: branches[i].line,
          kids: @[branches[i].cond, branches[i].val, result])
    elif t.text == "case":
      result = p.parseCaseExpr(t.line)
    elif t.text == "true":
      result = Expr(kind: BoolExpr, line: t.line, bval: true)
    elif t.text == "false":
      result = Expr(kind: BoolExpr, line: t.line, bval: false)
    elif t.text == "none":
      result = Expr(kind: NoneExpr, line: t.line)
    elif p.placeholders and t.text in p.genericObjects and p.atOp("["):
      var depth = 0
      while p.peek.kind != EofToken:
        let t = p.next
        if t.kind == OpToken and t.text == "[": inc depth
        elif t.kind == OpToken and t.text == "]":
          dec depth
          if depth == 0: break
      result = Expr(kind: IdentExpr, line: t.line, sval: t.text)
    elif t.text in p.genericObjects and p.atOp("["):
      dec p.pos
      let instTyp = p.parseTypeCore()
      result = Expr(kind: IdentExpr, line: t.line, sval: instTyp.name)
    elif t.text in ["packedSize", "typeHash"] and p.atTypeArgument():
      result = p.parseTypeConstant(t)
    else:
      # A substituted $T names an enum by a private alias; use its own name.
      let named = p.types.getOrDefault(t.text)
      result = Expr(kind: IdentExpr, line: t.line,
        sval: (if named.isEnum: named.name else: t.text))
  else:
    if p.atOp("("):
      discard p.next
      result = p.parseExpr()
      p.expectOp(")")
    elif p.atOp("["):
      discard p.next
      if p.atOp("]"):
        err(t.line, "array literal cannot be empty")
      var elems = @[p.parseExpr()]
      while p.atOp(","):
        discard p.next
        if p.atOp("]"):
          break
        elems.add p.parseExpr()
      p.expectOp("]")
      result = Expr(kind: ArrayExpr, line: t.line, kids: elems)
    else:
      err(t.line, "expression expected")

proc parseArguments(p: var Parser, call: Expr) =
  ## Parses call arguments after "(". Names stay empty until one is written.
  template names: untyped = call.argNames
  while not p.atOp(")"):
    let named = p.peek.kind == IdentToken and p.pos + 1 < p.toks.len and
      p.toks[p.pos + 1].kind == OpToken and p.toks[p.pos + 1].text == ":"
    if named or names.len > 0:
      while names.len < call.kids.len: names.add ""
      names.add ""
    if named:
      names[^1] = p.next.text
      p.expectOp(":")
    p.addArgument(call)
    if not p.atOp(","):
      break
    discard p.next
  p.expectOp(")")

proc parsePostfix(p: var Parser): Expr =
  result = p.parseAtom()
  while true:
    if p.atOp("["):
      discard p.next
      let idx = p.parseExpr()
      p.expectOp("]")
      result = Expr(kind: IndexExpr, line: result.line, kids: @[result, idx])
    elif p.atOp("."):
      discard p.next
      let hooks = p.peek.dotHooks
      let line = p.peek.line
      let fname = p.expectIdent()
      if p.atOp("("):
        # The checker resolves builtin methods and uniform calls.
        discard p.next
        var m = Expr(kind: MethodExpr, line: line, sval: fname, dotHooks: hooks,
          kids: @[result])
        p.parseArguments(m)
        result = m
      else:
        result = Expr(kind: FieldExpr, line: line, sval: fname, dotHooks: hooks,
          kids: @[result])
    elif p.atOp("("):
      if result.kind != IdentExpr:
        err(result.line, "only a named func or proc can be called")
      discard p.next
      let call = Expr(kind: CallExpr, line: result.line, sval: result.sval)
      p.parseArguments(call)
      result = call
    else:
      break

proc parseUnary(p: var Parser): Expr =
  if p.atOp("-"):
    let token = p.next
    p.enter()
    result = Expr(kind: NegExpr, line: token.line, dotHooks: token.dotHooks,
      kids: @[p.parseUnary()])
    p.leave()
  elif p.atIdent("bitnot"):
    # Two's complement: flipping every bit of x gives -1 - x.
    let line = p.next.line
    p.enter()
    result = Expr(kind: BinExpr, line: line, sval: "-", kids: @[
      Expr(kind: NegExpr, line: line, kids: @[
        Expr(kind: IntExpr, line: line, ival: 1)]),
      p.parseUnary()])
    p.leave()
  else:
    result = p.parsePostfix()

proc parseMul(p: var Parser): Expr =
  result = p.parseUnary()
  while (p.peek.kind == OpToken and p.peek.text in ["*", "/", "%"]) or
      (p.peek.kind == IdentToken and p.peek.text in ["shl", "shr"]):
    let op = p.next
    result = Expr(kind: BinExpr, line: op.line, sval: op.text,
      dotHooks: op.dotHooks, kids: @[result, p.parseUnary()])

proc parseAdd(p: var Parser): Expr =
  result = p.parseMul()
  while p.peek.kind == OpToken and p.peek.text in ["+", "-"]:
    let op = p.next
    result = Expr(kind: BinExpr, line: op.line, sval: op.text,
      dotHooks: op.dotHooks, kids: @[result, p.parseMul()])

proc parseBitAnd(p: var Parser): Expr =
  result = p.parseAdd()
  while p.atIdent("bitand"):
    let line = p.next.line
    result = Expr(kind: BinExpr, line: line, sval: "bitand",
      kids: @[result, p.parseAdd()])

proc parseBitXor(p: var Parser): Expr =
  result = p.parseBitAnd()
  while p.atIdent("bitxor"):
    let line = p.next.line
    result = Expr(kind: BinExpr, line: line, sval: "bitxor",
      kids: @[result, p.parseBitAnd()])

proc parseBitOr(p: var Parser): Expr =
  result = p.parseBitXor()
  while p.atIdent("bitor"):
    let line = p.next.line
    result = Expr(kind: BinExpr, line: line, sval: "bitor",
      kids: @[result, p.parseBitXor()])

proc parseMembership(p: var Parser, item: Expr): Expr =
  ## `x in container`, `x in RangeType`, or the range test `x in lo .. hi`.
  let line = p.next.line
  let rhs = p.parseBitOr()
  if p.atOp("..") or p.atOp("..<"):
    let test = if p.next.text == "..": "@in" else: "@in<"
    Expr(kind: CallExpr, line: line, sval: test,
      kids: @[item, rhs, p.parseBitOr()])
  else:
    Expr(kind: MethodExpr, line: line, sval: "contains", kids: @[rhs, item])

proc parseCmp(p: var Parser): Expr =
  result = p.parseBitOr()
  if p.peek.kind == OpToken and p.peek.text in ["==", "!=", "<", "<=", ">", ">="]:
    let op = p.next
    result = Expr(kind: BinExpr, line: op.line, sval: op.text,
      kids: @[result, p.parseBitOr()])
  elif p.atIdent("in"):
    result = p.parseMembership(result)
  elif p.atIdent("notin"):
    let test = p.parseMembership(result)
    result = Expr(kind: NotExpr, line: test.line, kids: @[test])

proc parseNot(p: var Parser): Expr =
  if p.atIdent("not"):
    let line = p.next.line
    p.enter()
    result = Expr(kind: NotExpr, line: line, kids: @[p.parseNot()])
    p.leave()
  else:
    result = p.parseCmp()

proc parseAnd(p: var Parser): Expr =
  result = p.parseNot()
  while p.atIdent("and"):
    let line = p.next.line
    result = Expr(kind: BinExpr, line: line, sval: "and",
      kids: @[result, p.parseNot()])

proc parseExpr(p: var Parser): Expr =
  let line = p.peek.line
  p.enter()
  inc p.exprs
  result = p.parseAnd()
  while p.atIdent("or"):
    let line = p.next.line
    result = Expr(kind: BinExpr, line: line, sval: "or",
      kids: @[result, p.parseAnd()])
  dec p.exprs
  p.leave()
  # Operator chains build deep trees without parser recursion.
  if p.exprs == 0 and exprHeight(result) > MaxNesting:
    err(line, "expression is too deep (limit " & $MaxNesting & ")")

include parser_constants

proc parseStmt(p: var Parser): Stmt

proc parseSimpleStmt(p: var Parser): Stmt =
  ## One statement that fits on a line. Does not consume the newline.
  var t = p.peek
  case t.text
  of "const":
    discard p.next
    t.line = p.peek.line # The name, not the keyword.
    let name = p.expectIdent()
    let (typ, value, table) = p.parseConst()
    if p.isConst(name):
      err(t.line, "'" & name & "' is already declared (shadowing is not allowed)")
    p.localConsts.add name
    if table: p.tables.incl name
    elif value.isPlainInt: p.consts[name] = value.ival
    else: p.literals[name] = value
    if not table and value.isPlainInt:
      Stmt(kind: LetStmt, line: t.line, name: name, localConst: true,
        typ: (if typ.isNil: intType(value.ival, value.ival) else: typ),
        init: Expr(kind: IntExpr, line: t.line, ival: value.ival))
    else:
      Stmt(kind: LetStmt, line: t.line, name: name, typ: typ, init: value,
        constant: true, localConst: true)
  of "var", "let":
    discard p.next
    t.line = p.peek.line # The name, not the keyword.
    let name = p.expectIdent()
    var typ: Typ = nil
    var init: Expr = nil
    if p.atOp(":"):
      discard p.next
      typ = p.parseType()
    var borrow: Borrow
    if p.atOp("="):
      discard p.next
      if p.atIdent("var") or p.atIdent("let"):
        # var x = var xs[i]: x names the element instead of copying it.
        let mark = p.next.text
        if mark != t.text:
          err(t.line, "write '" & mark & " " & name & " = " & mark &
            " ...': both sides of a borrow use the same word")
        if typ != nil:
          err(t.line, "a borrowed name takes its type from the element")
        borrow = Borrow(name: name, line: t.line, mutable: mark == "var")
      init = p.parseExpr()
    Stmt(kind: (if t.text == "let": LetStmt else: VarStmt), line: t.line,
      name: name, typ: typ, init: init, borrow: borrow)
  of "return":
    discard p.next
    var val: Expr = nil
    if p.peek.kind notin {NewlineToken, EofToken, DedentToken} and not p.atOp(";"):
      val = p.parseExpr()
    Stmt(kind: ReturnStmt, line: t.line, value: val)
  of "break":
    discard p.next
    Stmt(kind: BreakStmt, line: t.line)
  of "continue":
    discard p.next
    Stmt(kind: ContinueStmt, line: t.line)
  of "echo":
    discard p.next
    var args = @[p.parseExpr()]
    while p.atOp(","):
      discard p.next
      args.add p.parseExpr()
    Stmt(kind: EchoStmt, line: t.line, args: args)
  of "discard":
    discard p.next
    Stmt(kind: DiscardStmt, line: t.line, value: p.parseExpr())
  else:
    # Command syntax: when a call is the whole statement, the parens
    # are optional - "bump counter" is bump(counter). The token after
    # the name must begin an argument (a name or a literal), so
    # operators still mean themselves: "a - 1" stays arithmetic.
    if t.kind == IdentToken and p.pos + 1 < p.toks.len and
        p.toks[p.pos + 1].kind in {IdentToken, IntToken, FloatToken,
          StrToken}:
      discard p.next
      var call = Expr(kind: CallExpr, line: t.line, sval: t.text)
      call.kids.add p.parseExpr()
      while p.atOp(","):
        discard p.next
        call.kids.add p.parseExpr()
      return Stmt(kind: CallStmt, line: t.line, value: call)
    let e = p.parseExpr()
    if p.peek.kind == OpToken and p.peek.text in ["=", "+=", "-=", "*=", "/=", "%="]:
      let update = p.next
      let assignment = update.text
      if e.kind notin {IdentExpr, IndexExpr, FieldExpr}:
        err(e.line, "cannot assign to this expression")
      let rhs = p.parseExpr()
      if assignment != "=":
        return updateStmt(e, rhs, assignment[0..0], update.line, update.dotHooks)
      # The ownership and loop passes need possible calls before type checking.
      var target = e
      while target.kind == FieldExpr:
        target.propertyUse = if target == e: WriteProperty else: UpdateProperty
        target = target.kids[0]
      rhs.expandedUpdate = isExpandedUpdate(e, rhs)
      Stmt(kind: AssignStmt, line: update.line, lhs: e, rhs: rhs)
    else:
      if e.kind notin {CallExpr, MethodExpr}:
        err(e.line, "expression has no effect")
      Stmt(kind: CallStmt, line: e.line, value: e)

proc parseSimpleStmts(p: var Parser): seq[Stmt] =
  result.add p.parseSimpleStmt()
  while p.atOp(";"):
    discard p.next
    if p.peek.kind in {NewlineToken, EofToken, DedentToken}:
      break
    result.add p.parseSimpleStmt()

proc parseStmtInto(p: var Parser, dst: var seq[Stmt])

proc parseBlock(p: var Parser): seq[Stmt] =
  let outer = p.localConsts.len
  defer: p.leaveConsts(outer)
  p.expectNewline()
  if p.peek.kind != IndentToken:
    err(p.peek.line, "indented block expected")
  discard p.next
  while p.peek.kind notin {DedentToken, EofToken}:
    p.parseStmtInto(result)
  if p.peek.kind == DedentToken:
    discard p.next

proc parseBody(p: var Parser): seq[Stmt] =
  ## Either an indented block, or one or more ';'-separated simple statements.
  if p.peek.kind == NewlineToken:
    p.parseBlock()
  else:
    let outer = p.localConsts.len
    defer: p.leaveConsts(outer)
    let stmts = p.parseSimpleStmts()
    p.expectNewline()
    stmts

proc skipStmt(p: var Parser, start: int): Stmt =
  ## Resumes behind a statement that does not parse, with the block below it.
  result = Stmt(kind: BlockStmt, line: p.toks[start].line)
  if p.toks[start].kind == IdentToken and p.toks[start + 1].kind == IdentToken and
      p.toks[start].text in ["let", "var", "const"]:
    result.name = p.toks[start + 1].text
    if p.toks[start].text == "const": p.failed.incl result.name
  var depth = 0
  p.pos = start
  while p.peek.kind != EofToken:
    if depth == 0 and p.pos > start:
      if p.peek.kind == DedentToken: break
      if p.toks[p.pos - 1].kind in {NewlineToken, DedentToken} and
          p.peek.kind != IndentToken and
          not (p.atIdent("elif") or p.atIdent("else")): break
    let token = p.next
    case token.kind
    of IndentToken: inc depth
    of DedentToken: dec depth
    of IdentToken: result.skipped.add token.text
    else: discard
  if result.skipped.len == 0: result.skipped.add "" # Marks the statement.

proc parseKnownStmt(p: var Parser, dst: var seq[Stmt])

proc parseStmtInto(p: var Parser, dst: var seq[Stmt]) =
  ## Reports one syntax error for each statement and goes on behind it.
  if p.errors == nil:
    p.parseKnownStmt(dst)
    return
  let
    start = p.pos
    depth = p.depth
    exprs = p.exprs
    count = dst.len
  try: p.parseKnownStmt(dst)
  except CompileStopped: raise
  except NiftyError as error:
    if depth >= MaxNesting - 1: raise
    p.errors.add error
    p.depth = depth
    p.exprs = exprs
    dst.setLen(count)
    dst.add p.skipStmt(start)

proc parseKnownStmt(p: var Parser, dst: var seq[Stmt]) =
  let t = p.peek
  if t.kind != IdentToken:
    err(t.line, "statement expected")
  if t.text notin ["if", "case", "while", "for", "loop", "block", "with"]:
    p.enter()
    defer: p.leave()
    for s in p.parseSimpleStmts():
      dst.add s
    p.expectNewline()
    return
  dst.add p.parseStmt()

proc isConstExpr(p: Parser, e: Expr): bool =
  ## Every name is a constant, so evalConst can judge the rest.
  case e.kind
  of IntExpr: true
  of IdentExpr: e.sval in p.consts
  of NegExpr: p.isConstExpr(e.kids[0])
  of BinExpr: p.isConstExpr(e.kids[0]) and p.isConstExpr(e.kids[1])
  else: false

proc parseStmt(p: var Parser): Stmt =
  watchCompile()
  let t = p.peek
  if t.kind != IdentToken:
    err(t.line, "statement expected")
  p.enter()
  defer: p.leave()
  case t.text
  of "if":
    discard p.next
    result = Stmt(kind: IfStmt, line: t.line)
    let cond = p.parseExpr()
    p.expectOp(":")
    result.elifs.add Elif(cond: cond, body: p.parseBody())
    while p.atIdent("elif"):
      discard p.next
      let c = p.parseExpr()
      p.expectOp(":")
      result.elifs.add Elif(cond: c, body: p.parseBody())
    if p.atIdent("else"):
      discard p.next
      p.expectOp(":")
      result.elseBody = p.parseBody()
  of "case":
    discard p.next
    result = p.parseCaseStmt(t.line)
  of "while":
    discard p.next
    result = Stmt(kind: WhileStmt, line: t.line, cond: p.parseExpr())
    if p.atIdent("max"):
      discard p.next
      let bound = p.parseExpr()
      if p.isConstExpr(bound):
        let n = p.evalConst(bound)
        if n < 1:
          err(t.line, "max bound must be at least 1")
        result.maxTrips = n
      else:
        result.hi = bound # A run-time cap: hi is otherwise unused here.
    p.expectOp(":")
    result.body = p.parseBody()
    if p.atIdent("else"):
      if result.maxTrips == 0 and result.hi == nil:
        err(p.peek.line, "a while loop needs 'max' before it can have an " &
          "'else:', which runs when the cap stops the loop")
      discard p.next
      p.expectOp(":")
      result.elseBody = p.parseBody()
  of "for":
    discard p.next
    var borrow: Borrow
    if p.atIdent("var"):
      discard p.next
      borrow = Borrow(line: t.line, mutable: true, loop: true)
    var vname = p.expectIdent()
    if vname == "_":
      vname = "__discard_" & $p.synthN
      inc p.synthN
    var vname2 = ""
    if p.atOp(","):
      discard p.next
      if borrow != nil:
        err(t.line, "an index cannot change; write 'for " & vname & ", var x in ...'")
      if p.atIdent("var"):
        discard p.next
        borrow = Borrow(line: t.line, mutable: true, loop: true)
      vname2 = p.expectIdent()
      if vname2 == "_":
        vname2 = "__discard_" & $p.synthN
        inc p.synthN
    p.expectKeyword("in")
    let first = p.parseExpr()
    var desugarArr: Expr = nil
    if p.atOp("..<") or p.atOp(".."):
      result = Stmt(kind: ForStmt, line: t.line, name: vname, lo: first)
      result.inclusive = p.peek.text == ".."
      discard p.next
      result.hi = p.parseExpr()
    elif p.atIdent("downto"):
      discard p.next
      let loExpr = p.parseExpr()
      result = Stmt(kind: ForStmt, line: t.line, name: vname, lo: loExpr,
        hi: first, inclusive: true, descending: true)
    elif p.atOp(":"):
      if first.kind == CallExpr and first.sval == "countdown" and first.kids.len == 2:
        result = Stmt(kind: ForStmt, line: t.line, name: vname,
          lo: first.kids[1], hi: first.kids[0], inclusive: true, descending: true)
      elif first.kind == ArrayExpr:
        desugarArr = first
        let tmpName = "__arrlit_" & $p.synthN
        inc p.synthN
        result = Stmt(kind: ForEachStmt, line: t.line, name: vname,
          name2: vname2, value: Expr(kind: IdentExpr, line: first.line, sval: tmpName))
      else:
        # for x in s: - iterate a container (for k, v in m: over maps)
        result = Stmt(kind: ForEachStmt, line: t.line, name: vname,
          name2: vname2, value: first)
    else:
      err(p.peek.line, "expected '..', '..<', 'downto' (a range) or ':' (iterate a " &
        "seq/string) in for loop")
    if borrow != nil:
      if result.kind != ForEachStmt or desugarArr != nil:
        err(t.line, "for var changes elements in place; iterate a variable")
      borrow.name = if vname2 != "": vname2 else: vname
      result.borrow = borrow
    p.expectOp(":")
    result.body = p.parseBody()
    if desugarArr != nil:
      let tmpName = result.value.sval
      let letS = Stmt(kind: LetStmt, line: desugarArr.line, name: tmpName,
        init: desugarArr)
      result = Stmt(kind: BlockStmt, line: t.line, body: @[letS, result])
  of "loop":
    discard p.next
    result = Stmt(kind: LoopStmt, line: t.line)
    p.expectOp(":")
    result.body = p.parseBody()
  of "block":
    discard p.next
    result = Stmt(kind: BlockStmt, line: t.line)
    p.expectOp(":")
    result.body = p.parseBody()
  of "with":
    discard p.next
    let target = p.expectIdent()
    result = Stmt(kind: WithStmt, line: t.line, name: target,
      lhs: Expr(kind: IdentExpr, line: t.line, sval: target), hooks: t.resourceHooks)
    p.expectOp(":")
    result.body = p.parseBody()
  else:
    result = p.parseSimpleStmt()
    p.expectNewline()

proc evalConst(p: Parser, e: Expr): int64 =
  if p.placeholders: return 1
  case e.kind
  of IntExpr:
    e.ival
  of IdentExpr:
    if e.sval in p.consts:
      p.consts[e.sval]
    elif p.isConst(e.sval):
      err(e.line, "'" & e.sval & "' is not an int const")
    elif e.sval in p.failed: knownProblem()
    else:
      var names: seq[string]
      for known in p.consts.keys: names.add known
      err(e.line, "unknown const: '" & e.sval & "'" & suggestion(e.sval, names))
  of FieldExpr:
    # RangeType.lo and RangeType.hi, following aliases not yet resolved.
    let base = e.kids[0]
    var t: Typ
    if base.kind == IdentExpr and e.sval in ["lo", "hi"]:
      t = if base.sval in hardwareInts: hardwareInt(base.sval)
        else: p.aliases.getOrDefault(base.sval, p.types.getOrDefault(base.sval))
      for _ in 0 ..< p.aliases.len:
        if t != nil and t.kind == ObjectType and t.name in p.aliases:
          t = p.aliases[t.name]
    if t == nil or t.kind != IntType or t.opt:
      err(e.line, "constant expression expected")
    if e.sval == "lo": t.rlo else: t.rhi
  of NegExpr:
    let v = p.evalConst(e.kids[0])
    if v == low(int64):
      err(e.line, "constant expression overflows int64")
    -v
  of BinExpr:
    let a = p.evalConst(e.kids[0])
    let b = p.evalConst(e.kids[1])
    case e.sval
    of "+":
      if (b > 0 and a > high(int64) - b) or (b < 0 and a < low(int64) - b):
        err(e.line, "constant expression overflows int64")
      a + b
    of "-":
      if (b < 0 and a > high(int64) + b) or (b > 0 and a < low(int64) + b):
        err(e.line, "constant expression overflows int64")
      a - b
    of "*":
      let overflow =
        if a > 0:
          (b > 0 and a > high(int64) div b) or
            (b < 0 and b < low(int64) div a)
        elif a < 0:
          (b > 0 and a < low(int64) div b) or
            (b < 0 and a < high(int64) div b)
        else:
          false
      if overflow:
        err(e.line, "constant expression overflows int64")
      a * b
    of "/":
      if b == 0: err(e.line, "division by zero in const")
      if a == low(int64) and b == -1:
        err(e.line, "constant expression overflows int64")
      a div b
    of "bitand":
      if a < 0 and b < 0: err(e.line, "'bitand' requires non-negative operands")
      a and b
    of "bitor":
      if a < 0 or b < 0: err(e.line, "'bitor' requires non-negative operands")
      a or b
    of "bitxor":
      if a < 0 or b < 0: err(e.line, "'bitxor' requires non-negative operands")
      a xor b
    of "shl":
      if a < 0 or b < 0 or b > 62 or (a > (high(int64) shr b)):
        err(e.line, "constant 'shl' overflows int64")
      a shl b
    of "shr":
      if a < 0 or b < 0 or b > 63:
        err(e.line, "constant 'shr' shift out of range (0 .. 63)")
      a shr b
    of "%":
      if b == 0: err(e.line, "modulo by zero in const")
      if a == low(int64) and b == -1:
        0
      else:
        a mod b
    else:
      err(e.line, "operator not allowed in const expression: " & e.sval)
  else:
    err(e.line, "constant expression expected")

include parser_parameters

proc parseDeclaration(p: var Parser, result: Module) =
    ## Adds one top-level declaration to the module.
    var t = p.peek
    if t.kind != IdentToken:
      err(t.line, "declaration expected")
    if p.pos + 1 < p.toks.len and p.toks[p.pos + 1].kind == IdentToken and
        t.text in ["const", "var", "type", "object", "func", "proc", "thread"]:
      t.line = p.toks[p.pos + 1].line # The name, not the keyword.
    case t.text
    of "const":
      discard p.next
      let name = p.expectIdent()
      let (typ, value, table) = p.parseConst()
      if p.isConst(name):
        err(t.line, "duplicate const: '" & name & "'")
      if table:
        p.tables.incl name
        result.globals.add GlobalDef(name: name, typ: typ, init: value,
          constant: true, line: t.line)
      elif value.isPlainInt:
        p.consts[name] = value.ival
        result.consts.add ConstDef(name: name, value: value.ival, typ: typ,
          line: t.line)
      else:
        p.literals[name] = value
        result.consts.add ConstDef(name: name, literal: value, typ: typ,
          line: t.line)
      if p.scope != nil:
        if table: p.scope.tables.incl name
        elif value.isPlainInt: p.scope.consts[name] = value.ival
        else: p.scope.literals[name] = value
        p.scope.order[name] = p.scope.order.len
      p.expectNewline()
    of "var":
      discard p.next
      let name = p.expectIdent()
      p.expectOp(":")
      let typ = p.parseType()
      var init: Expr
      if p.atOp("="):
        discard p.next
        init = p.foldConst(p.parseExpr())
      result.globals.add GlobalDef(name: name, typ: typ, init: init, line: t.line)
      p.expectNewline()
    of "object":
      # Named shapes are reserved before parsing their field graphs.
      discard p.next
      let name = p.expectIdent()
      if p.atOp("["):
        if name in p.genericObjects or name in p.types or name in p.consts or
            name in ["int", "bool", "Lock", "array"]:
          err(t.line, "duplicate or reserved type name: '" & name & "'")
        discard p.next
        var params: seq[string]
        while true:
          p.expectOp("$")
          let pn = p.expectIdent()
          if pn in params:
            err(t.line, "duplicate generic parameter: '$" & pn & "'")
          params.add pn
          if p.atOp(","):
            discard p.next
          else:
            break
        p.expectOp("]")
        p.expectOp("=")
        p.expectNewline()
        var fieldToks: seq[Token]
        if p.peek.kind == IndentToken:
          var depth = 0
          while p.peek.kind != EofToken:
            let tk = p.next
            fieldToks.add tk
            if tk.kind == IndentToken: inc depth
            elif tk.kind == DedentToken:
              dec depth
              if depth == 0: break
        let def = GenericObjDef(name: name, params: params,
          paramIsSize: p.sizeParameters(params, fieldToks), toks: fieldToks, line: t.line,
          constCount: p.consts.len)
        p.genericObjects[name] = def
        if p.scope != nil:
          p.scope.genericObjects[name] = def
        return
      if (name in p.types and not p.predeclared) or name in p.consts or
          name in ["int", "bool", "Lock", "array"]:
        err(t.line, "duplicate or reserved type name: '" & name & "'")
      p.expectOp("=")
      p.expectNewline()
      let hasFields = p.peek.kind == IndentToken
      if hasFields:
        discard p.next
      let typ =
        if name in p.types: p.types[name]
        else: Typ(kind: ObjectType, name: name)
      if hasFields and p.atIdent("discard"):
        discard p.next
        p.expectNewline()
      while hasFields and p.peek.kind notin {DedentToken, EofToken}:
        let line = p.peek.line
        var names = @[p.expectIdent()]
        while p.atOp(","):
          discard p.next
          names.add p.expectIdent()
        p.expectOp(":")
        let ft = p.parseType()
        if ft.kind in {LockType, ChannelType}:
          err(line, $ft & " cannot be a field; it must be a global")
        for n in names:
          for f in typ.fields:
            if f.name == n:
              err(line, "duplicate field: '" & n & "'")
          typ.fields.add Field(name: n, typ: ft)
        p.expectNewline()
      if hasFields and p.peek.kind == DedentToken:
        discard p.next
      p.types[name] = typ
      p.unfinished.excl name
      result.types.add TypeDef(name: name, typ: typ, line: t.line)
    of "enum":
      if p.toks[p.pos + 1].text in p.failed: knownProblem()
      result.types.add p.parseEnum()
    of "type":
      discard p.next
      let name = p.expectIdent()
      if name in p.consts:
        err(t.line, "duplicate or reserved type name: '" & name & "'")
      p.expectOp("=")
      let typ = p.types[name]
      if p.atIdent("opaque"):
        discard p.next
        typ.kind = OpaqueType
        p.unfinished.excl name
        result.types.add TypeDef(name: name, typ: typ, line: t.line)
        p.expectNewline()
        return
      let first = p.parseType()
      if p.atIdent("or"):
        typ.kind = UnionType
        typ.members = @[first]
        while p.atIdent("or"):
          discard p.next
          typ.members.add p.parseType()
      else:
        p.aliases[name] = first
      p.unfinished.excl name
      result.types.add TypeDef(name: name, typ: typ, line: t.line)
      p.expectNewline()
    of "extern":
      # extern "lib": - binary bindings. We declare the shapes ourselves
      # in plain sized types and link against the symbols; no headers.
      discard p.next
      if p.peek.kind != StrToken:
        err(t.line, "extern needs a library name string: extern \"libc\":")
      let lib = p.next.text
      if lib notin result.externLibs:
        result.externLibs.add lib
      p.expectOp(":")
      p.expectNewline()
      if p.peek.kind != IndentToken:
        err(p.peek.line, "an indented block of proc declarations expected")
      discard p.next
      while p.peek.kind != DedentToken:
        if p.peek.kind == NewlineToken:
          discard p.next
          continue
        p.expectKeyword("proc")
        var r = Routine(kind: ProcRoutine, line: p.peek.line,
          name: p.expectIdent(), externLib: lib)
        if p.peek.kind == StrToken:
          r.cname = p.next.text # proc bindSock "bind" (...)
        p.expectOp("(")
        while p.peek.kind in {NewlineToken, IndentToken, DedentToken}:
          discard p.next
        if not p.atOp(")"):
          while true:
            var places = @[p.peek.line]
            var names = @[p.expectIdent()]
            while p.atOp(","):
              discard p.next
              while p.peek.kind in {NewlineToken, IndentToken, DedentToken}:
                discard p.next
              places.add p.peek.line
              names.add p.expectIdent()
            p.expectOp(":")
            var isVar = false
            if p.atIdent("var"):
              discard p.next
              isVar = true
            let ty = p.parseType()
            var boundedBy = ""
            if p.atIdent("boundedBy"):
              discard p.next
              if p.peek.kind == IntToken:
                boundedBy = $parseIntLit(p.next)
              else:
                boundedBy = p.expectIdent()
            for i, n in names:
              r.params.add Param(name: n, typ: ty, isVar: isVar,
                boundedBy: boundedBy, line: places[i])
            while p.peek.kind in {NewlineToken, IndentToken, DedentToken}:
              discard p.next
            if p.atOp(","):
              discard p.next
              while p.peek.kind in {NewlineToken, IndentToken, DedentToken}:
                discard p.next
              if p.atOp(")"):
                break
            else:
              break
        p.expectOp(")")
        if p.atOp(":"):
          discard p.next
          r.ret = p.parseType()
        p.expectNewline()
        result.routines.add r
      discard p.next
    of "func", "proc", "thread":
      let startPos = p.pos
      discard p.next
      let kind = case t.text
        of "func": FuncRoutine
        of "proc": ProcRoutine
        else: ThreadRoutine
      # thread 4 worker() = ... declares four identical threads; the
      # count is an int literal or a const, like any capacity.
      var count = 1
      if kind == ThreadRoutine:
        let ct = p.peek
        if ct.kind == IntToken:
          discard p.next
          count = int(parseIntLit(ct))
        elif ct.kind == IdentToken and p.pos + 1 < p.toks.len and
            p.toks[p.pos + 1].kind == IdentToken:
          if ct.text notin p.consts:
            if ct.text in p.failed: knownProblem()
            err(ct.line, "unknown const '" & ct.text & "' as thread count")
          discard p.next
          count = int(p.consts[ct.text])
        if count < 1:
          err(ct.line, "a thread count must be at least 1")
      var r = Routine(kind: kind, count: count, line: p.peek.line,
        name: p.expectIdent())
      p.expectOp("(")
      p.allowTypeVar = true
      while p.peek.kind in {NewlineToken, IndentToken, DedentToken}:
        discard p.next
      if not p.atOp(")"):
        while true:
          var places = @[p.peek.line]
          var names = @[p.expectIdent()]
          while p.atOp(","):
            discard p.next
            while p.peek.kind in {NewlineToken, IndentToken, DedentToken}:
              discard p.next
            places.add p.peek.line
            names.add p.expectIdent()
          p.expectOp(":")
          var isVar = false
          if p.atIdent("var"):
            discard p.next
            isVar = true
          p.addParameters(r, names, isVar, places)
          while p.peek.kind in {NewlineToken, IndentToken, DedentToken}:
            discard p.next
          if p.atOp(","):
            discard p.next
            while p.peek.kind in {NewlineToken, IndentToken, DedentToken}:
              discard p.next
            if p.atOp(")"):
              break
          else:
            break
      p.expectOp(")")
      p.allowTypeVar = false
      var isGen = false
      for pm in r.params:
        if hasTypeVar(pm.typ) and not (p.instance and pm.signature != nil):
          isGen = true
      if isGen:
        # A generic: keep the whole declaration as tokens; each
        # instantiation substitutes the $names and reparses.
        if kind == ThreadRoutine:
          err(t.line, "threads cannot be generic")
        r.generic = true
        while not p.atOp("=") and p.peek.kind != EofToken:
          discard p.next
        p.expectOp("=")
        r.bodyStart = p.pos - startPos
        if p.peek.kind == NewlineToken:
          discard p.next
        if p.peek.kind != IndentToken:
          err(p.peek.line, "an indented body expected")
        discard p.next
        var depth = 1
        while depth > 0:
          case p.peek.kind
          of IndentToken: inc depth
          of DedentToken: dec depth
          of EofToken:
            err(p.peek.line, "unexpected end of file inside '" & r.name & "'")
          else: discard
          discard p.next
        r.toks = p.toks[startPos ..< p.pos]
        # One shared scope keeps many generics from copying every name.
        if p.scope != nil:
          r.scope = p.scope
          r.constCount = p.scope.order.len
      else:
        if p.atOp(":"):
          discard p.next
          r.ret = p.parseType()
        p.expectOp("=")
        r.body = p.parseBody()
      result.routines.add r
    else:
      err(t.line, "unknown declaration: '" & t.text &
        "' (expected const, var, type, enum, object, func, proc, thread, or extern; " &
        "import must be at the top of the file)")

proc nextDeclaration(p: Parser, start: int): int =
  ## Finds the declaration behind the one that begins at `start`.
  var depth = 0
  for i in start ..< p.toks.high:
    case p.toks[i].kind
    of IndentToken: inc depth
    of DedentToken: dec depth
    of IdentToken:
      if depth == 0 and i > start and
          p.toks[i - 1].kind in {NewlineToken, DedentToken} and
          p.toks[i].text in ["const", "var", "type", "object", "enum", "func",
            "proc", "thread", "extern"]:
        return i
    else: discard
  p.toks.high

proc markFailed(p: var Parser, start, finish: int) =
  ## Remembers what a broken declaration would have named, so that its uses
  ## are not reported as well.
  let word = p.toks[start].text
  if word in ["enum", "extern"]:
    # Members and foreign routines are names of the module too.
    for i in start + 1 ..< finish:
      if p.toks[i].kind == IdentToken: p.failed.incl p.toks[i].text
  else:
    var at = start + 1
    if word == "thread" and p.toks[at].kind in {IntToken, IdentToken} and
        p.toks[at + 1].kind == IdentToken: inc at
    if at < finish and p.toks[at].kind == IdentToken: p.failed.incl p.toks[at].text
  if start + 1 < finish and word in ["object", "type", "enum"]:
    let name = p.toks[start + 1].text
    p.unfinished.excl name
    if name in p.types: p.types[name].broken = true

proc parseModule(p: var Parser): Module =
  ## Continues behind a declaration that does not parse.
  result = Module()
  while p.peek.kind != EofToken:
    if p.peek.kind == NewlineToken:
      discard p.next
      continue
    let start = p.pos
    let doubts = p.doubts
    try:
      p.parseDeclaration(result)
      # A constant without a value has a name, but nothing may rest on it.
      if p.doubts > doubts and p.toks[start].text in ["const", "extern"]:
        p.markFailed(start, p.pos)
    except CompileStopped: raise
    except NiftyError as error:
      if p.errors == nil: raise
      p.errors.add error
      p.depth = 0
      p.exprs = 0
      p.allowTypeVar = false
      p.symbolicExpr = false
      p.localConsts.setLen(0)
      p.pos = p.nextDeclaration(start)
      p.markFailed(start, p.pos)

proc predeclare(p: var Parser) =
  ## Reserve named shapes without making later routines visible.
  var depth = 0
  for i, token in p.toks:
    case token.kind
    of IndentToken: inc depth
    of DedentToken: dec depth
    else: discard
    if depth != 0 or token.kind != IdentToken or
        token.text notin ["object", "type", "enum"]:
      continue
    if i > 0 and p.toks[i - 1].kind notin {NewlineToken, DedentToken}:
      continue
    if i + 1 >= p.toks.len or p.toks[i + 1].kind != IdentToken:
      continue
    if token.text == "object" and i + 2 < p.toks.len and
        p.toks[i + 2].kind == OpToken and p.toks[i + 2].text == "[":
      continue
    let name = p.toks[i + 1].text
    if name in p.types or name in ["int", "bool", "Lock", "array", "seq",
        "string", "set", "queue", "channel", "table", "int8", "uint8",
        "char", "int16", "uint16", "int32", "uint32", "int64",
        "uint64", "float32", "float64", "opaque", "cstring"]:
      err(token.line, "duplicate or reserved type name: '" & name & "'")
    # Members size arrays and tables, so an enum is complete from the start.
    if token.text == "enum":
      try: p.types[name] = p.enumAt(i)
      except CompileStopped: raise
      except NiftyError as error:
        if p.errors == nil: raise
        p.errors.add error
        p.types[name] = standInType()
        p.failed.incl name
    else:
      p.types[name] = Typ(kind: ObjectType, name: name)
      p.unfinished.incl name
  p.predeclared = true

proc aliasDependencies(aliases: Table[string, Typ], t: Typ,
    names: var seq[string]) =
  ## Collects the aliases a structural alias needs resolved first.
  if t.isNil:
    return
  if t.name in aliases:
    names.add t.name
    return
  if t.kind notin {ObjectType, UnionType}:
    aliasDependencies(aliases, t.elem, names)
    aliasDependencies(aliases, t.val, names)

proc refreshOptional(optional: tuple[source, target: Typ]) =
  ## Copies a finished source into its optional view.
  if optional.source.kind in {IntType, ObjectType, UnionType, StringType,
      SeqType, OpaqueType}:
    optional.target[] = optional.source[]
    optional.target.opt = true

proc resolveAliases(p: var Parser, m: Module) =
  ## Resolves structural aliases without recursion or table copies.
  ## Rejects recursive alias graphs.
  var
    states: Table[string, int]
    bySource: Table[pointer, seq[int]]
  for i, optional in p.optionals:
    refreshOptional(optional)
    bySource.mgetOrPut(cast[pointer](optional.source), @[]).add i
  for root in p.aliases.keys.toSeq:
    if states.getOrDefault(root) != 0:
      continue
    var
      first: seq[string]
      stack: seq[tuple[name: string, deps: seq[string], next: int]]
    aliasDependencies(p.aliases, p.aliases[root], first)
    states[root] = 1
    stack.add (root, first, 0)
    while stack.len > 0:
      let top = stack.high
      if stack[top].next < stack[top].deps.len:
        let name = stack[top].deps[stack[top].next]
        inc stack[top].next
        case states.getOrDefault(name)
        of 0:
          var deps: seq[string]
          aliasDependencies(p.aliases, p.aliases[name], deps)
          states[name] = 1
          stack.add (name, deps, 0)
        of 1:
          var line = 0
          for definition in m.types:
            if definition.name == name: line = definition.line
          err(line, "recursive type alias: '" & name & "'")
        else:
          discard
      else:
        let name = stack[top].name
        p.types[name][] = p.aliases[name][]
        # Optional views of this alias now see its final shape.
        for i in bySource.getOrDefault(cast[pointer](p.types[name])):
          refreshOptional(p.optionals[i])
        states[name] = 2
        stack.setLen(top)

proc checkTypeShape(root: Typ, line: int,
    shapes: var Table[pointer, tuple[height, nodes: int]]) =
  ## Bounds type height and unfolded size before recursive passes run.
  ## Uses an explicit stack, and growable cycles count once.
  if root.isNil or cast[pointer](root) in shapes:
    return
  var
    active: HashSet[pointer]
    stack: seq[tuple[t: Typ, kids: seq[Typ], next: int]]
  proc kidsOf(t: Typ): seq[Typ] =
    ## Lists the types nested directly inside one type.
    for kid in [t.elem, t.val]:
      if not kid.isNil:
        result.add kid
    for field in t.fields:
      if not field.typ.isNil:
        result.add field.typ
    for member in t.members:
      if not member.isNil:
        result.add member
  active.incl cast[pointer](root)
  stack.add (root, kidsOf(root), 0)
  while stack.len > 0:
    if stack.len > MaxNesting:
      err(line, "type nesting is too deep (limit " & $MaxNesting & ")")
    let top = stack.high
    if stack[top].next < stack[top].kids.len:
      let kid = stack[top].kids[stack[top].next]
      inc stack[top].next
      let key = cast[pointer](kid)
      if key notin shapes and key notin active:
        active.incl key
        stack.add (kid, kidsOf(kid), 0)
    else:
      var height, nodes: int
      for kid in stack[top].kids:
        let key = cast[pointer](kid)
        if key in shapes:
          height = max(height, shapes[key].height)
          nodes = min(nodes + shapes[key].nodes, MaxTypeNodes + 1)
        else:
          nodes = min(nodes + 1, MaxTypeNodes + 1)
      inc height
      inc nodes
      if height > MaxNesting:
        err(line, "type nesting is too deep (limit " & $MaxNesting & ")")
      if nodes > MaxTypeNodes:
        err(line, "type is too large (limit " & $MaxTypeNodes & " nodes)")
      let key = cast[pointer](stack[top].t)
      shapes[key] = (height, nodes)
      active.excl key
      stack.setLen(top)

proc finishTypes(p: var Parser, m: Module) =
  ## Resolve aliases before checking nominal members and finite layouts.
  p.resolveAliases(m)
  for optional in p.optionals:
    if optional.source.kind notin {IntType, FloatType, BoolType, ObjectType,
        UnionType, StringType, SeqType, SetType, ArrayType, OpaqueType}:
      err(0, $optional.source & " cannot be optional")
    optional.target[] = optional.source[]
    optional.target.opt = true
  # Later passes walk types recursively, often without memoization.
  var shapes: Table[pointer, tuple[height, nodes: int]]
  for definition in m.types:
    checkTypeShape(definition.typ, definition.line, shapes)
  for pending in p.pendingSizes:
    checkTypeShape(pending.typ, pending.line, shapes)
  # Every type is finite now, so the remaining rules are independent.
  let errors = if p.errors == nil: newErrorList() else: p.errors
  proc checkDefinition(definition: TypeDef) =
    let typ = definition.typ
    if typ.kind == UnionType:
      var names: seq[string]
      for member in typ.members:
        if member.kind != ObjectType or member.opt:
          err(definition.line, "union members must be nominal objects")
        if member.name in names:
          err(definition.line, "duplicate union member: '" & member.name & "'")
        names.add member.name
    if typ.kind == ObjectType:
      for field in typ.fields:
        if field.typ.kind in {LockType, ChannelType}:
          err(definition.line, $field.typ &
            " cannot be a field; it must be a global")
  proc checkPending(pending: tuple[typ: Typ, line: int]) =
    let typ = pending.typ
    case typ.kind
    of ArrayType, SeqType, QueueType, ChannelType:
      let container = case typ.kind
        of ArrayType: "array"
        of SeqType: "seq"
        of QueueType: "queue"
        else: "channel"
      if typ.elem.kind == LockType:
        err(pending.line, "Lock cannot be a " & container & " element")
      if typ.kind != ArrayType and typ.elem.kind == ArrayType:
        err(pending.line, "a " & container &
          " element cannot be a plain array; wrap it in an object")
      if typ.elem.kind == ChannelType:
        err(pending.line, "a channel can only be a global, not a " &
          container & " element")
    of DenseMapType, SparseMapType:
      if typ.val.kind in {LockType, ChannelType, ArrayType}:
        err(pending.line, "a table value cannot be a " & $typ.val &
          "; wrap arrays in an object")
      if typ.kind == SparseMapType and
          (typ.elem.kind notin {IntType, StringType} or
          typ.elem.opt or typ.elem.dynamic):
        err(pending.line, "table keys must be ints (or ranges) or string[N], got " &
          $typ.elem)
    of SetType:
      let elem = typ.elem
      if elem.kind != IntType or elem.isFullRange or elem.opt:
        err(pending.line, "set needs a range element type, e.g. set[0 .. 63]")
      if elem.rlo < -1_000_000_000 or elem.rhi > 1_000_000_000 or
          elem.rhi - elem.rlo + 1 > 16_777_216:
        err(pending.line, "set range is too large (max 16777216 values)")
    else:
      discard
  for definition in m.types:
    if definition.typ.hasBroken: continue
    let before = errors.blocked
    errors.attempt: checkDefinition(definition)
    if errors.blocked > before: definition.typ.broken = true
  for pending in p.pendingSizes:
    let before = errors.blocked
    if not pending.typ.hasBroken:
      errors.attempt: checkPending(pending)
    if errors.blocked > before or pending.typ.hasBroken:
      # Its size has no meaning, and neither has any size computed from it.
      if pending.typ.kind notin {ObjectType, UnionType}: pending.typ[] = standInType()[]
      pending.typ.broken = true
  for definition in m.types:
    discard typeSize(definition.typ, definition.line)
  for pending in p.pendingSizes:
    errors.attempt: discard typeSize(pending.typ, pending.line)
  for global in m.globals:
    errors.attempt: discard typeSize(global.typ, global.line)
  if p.errors == nil: errors.finish()

proc finishErrors(p: var Parser, m: Module, keepGoing: bool) =
  ## Raises what was found, or leaves it in the module for the checker.
  if keepGoing:
    m.errors = p.errors
    m.broken = p.failed
  else: p.errors.finish()

proc parse*(toks: seq[Token], keepGoing = false): Module =
  ## Parses a token stream into a Module AST. With `keepGoing`, a module that
  ## contains errors is returned too; only check() may use it, and it raises.
  scopeFloats()
  var p = Parser(toks: toks, scope: SymbolScope(), errors: newErrorList())
  if toks.len > 0 and toks[^1].problems != nil:
    p.errors = toks[^1].problems
    p.failed.incl UnknownName
  for token in toks:
    if token.sourceName.len > 0: symbolNames[token.text] = token.sourceName
  try: p.predeclare()
  except CompileStopped: raise
  except NiftyError as error:
    # The names of the types decide how everything else reads.
    p.errors.add error
    p.errors.finish()
  result = p.parseModule()
  for td in p.instTypeDefs:
    result.types.add td
  # Type names are fixed by predeclare, so generics share the final table.
  p.scope.types = p.types
  p.scope.genericObjects = p.genericObjects
  p.scope.genericInsts = p.genericInsts
  try: p.finishTypes(result)
  except CompileStopped: raise
  except NiftyError as error:
    # Types without a finite size leave nothing to check against.
    p.errors.add error
    p.errors.finish()
  p.finishErrors(result, keepGoing)
  result.files.add(srcFiles)
  if toks.len > 0:
    result.moduleLookups = toks[^1].moduleLookups
  for token in toks:
    if token.sourceName.len > 0:
      result.sourceNames[token.text] = token.sourceName
      symbolNames[token.text] = token.sourceName
  result.labelParameters()
  for routine in result.routines:
    routine.groupName = routine.name
    routine.sourceName = result.sourceNames.getOrDefault(routine.name, routine.name)

proc parseWithBase*(toks: seq[Token], base: Module, excludeName = ""): Module =
  ## Parse a snippet token stream using constants and named types already declared in `base`.
  scopeFloats()
  var p = Parser(toks: toks, scope: SymbolScope(), errors: newErrorList())
  if base != nil:
    for c in base.consts:
      if c.name != excludeName:
        if c.literal.isNil: p.consts[c.name] = c.value
        else: p.literals[c.name] = c.literal
    for g in base.globals:
      if g.constant and g.owner.len == 0: p.tables.incl g.name
    for t in base.types:
      if t.name != excludeName:
        p.types[t.name] = t.typ
  p.predeclare()
  result = p.parseModule()
  for td in p.instTypeDefs:
    result.types.add td
  p.scope.types = p.types
  p.scope.genericObjects = p.genericObjects
  p.scope.genericInsts = p.genericInsts
  p.finishTypes(result)
  p.finishErrors(result, keepGoing = false)
  result.files.add(srcFiles)
  if toks.len > 0:
    result.moduleLookups = toks[^1].moduleLookups
  for token in toks:
    if token.sourceName.len > 0:
      result.sourceNames[token.text] = token.sourceName
      symbolNames[token.text] = token.sourceName
  result.labelParameters()
  for routine in result.routines:
    routine.groupName = routine.name
    routine.sourceName = result.sourceNames.getOrDefault(routine.name, routine.name)

proc expressionEnd*(toks: seq[Token], start: int): int =
  ## Locate contextual clause keywords without interpreting expression names.
  var p = Parser(toks: toks, pos: start, symbolicExpr: true)
  discard p.parseExpr()
  p.pos

proc parseInstance*(toks: seq[Token], consts: Table[string, int64],
    otypes: Table[string, Typ],
    genObjs: Table[string, GenericObjDef] = initTable[string, GenericObjDef](),
    genInsts: var Table[string, Typ],
    newTypes: var seq[TypeDef],
    literals = initTable[string, Expr](),
    tables = initHashSet[string]()): Routine =
  ## Parse one substituted generic instantiation, with the consts and
  ## object types that were visible where the generic was declared.
  scopeFloats()
  var p = Parser(toks: toks, consts: consts, literals: literals,
    tables: tables, types: otypes,
    genericObjects: genObjs, genericInsts: genInsts, instance: true)
  let m = p.parseModule()
  for k, v in p.genericInsts:
    genInsts[k] = v
  for td in p.instTypeDefs:
    newTypes.add td
  m.routines[0]
