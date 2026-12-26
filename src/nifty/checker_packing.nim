## Expands pack and unpack into ordinary checked Nifty routines, one per type.
## The expansion holds no trusted code: the checker proves every generated
## store against its declared range, exactly as it does for written source.

type PackSource = object
  text: string
  types: Table[string, Typ]
  serial: int

proc packTargets(c: Ctx, e: Expr): seq[Expr] =
  ## The arguments that a builtin pack or unpack call writes.
  if e.kind notin {CallExpr, MethodExpr} or e.sval notin PackRoutines or
      e.sval in c.allRoutines or e.kids.len == 0:
    return
  if e.sval == "pack": e.kids[0 .. 0] else: e.kids[1 .. ^1]

proc checkFloatBits(c: var Ctx, e: Expr): Typ =
  ## Types the bit casts between floats and integers of the same width.
  if not c.expandingPack or e.kids.len != 1:
    err(e.line, "unknown func or proc: '" & e.sval & "'")
  discard c.expectVal(e.kids[0])
  e.typ = case e.sval
    of "__float32Bits": intType(0, 0xFFFF_FFFF)
    of "__float64Bits": intType()
    of "__bitsFloat32": floatType(4, "float32")
    else: floatType(8, "float64")
  if e.typ.kind == IntType: e.setFact typeFact(e.typ)
  e.typ

proc line(p: var PackSource, depth: int, text: string) =
  p.text.add spaces(depth * 2) & text & "\n"

proc local(p: var PackSource, name: string): string =
  inc p.serial
  "__" & name & $p.serial

proc spell(p: var PackSource, t: Typ): string =
  ## Names a type in generated source. Nominal types keep their own name.
  let base = deOpt(t)
  result = base.name
  if base.kind notin {ObjectType, UnionType}:
    result = "__Type" & $p.types.len
  p.types[result] = base
  if t.opt: result.add "?"

proc ordinal(p: var PackSource, t: Typ, value: string): string =
  ## Converts a proven ordinal to the enum it stands for.
  if t.isEnum: p.spell(t) & "(" & value & ")" else: value

proc shifted(value: string, by: int64, back = false): string =
  ## Moves between a value and its distance from the low bound.
  if by == 0: value
  elif by == IntLow:
    if back: value & " - 9223372036854775807 - 1"
    else: value & " + 9223372036854775807 + 1"
  elif (by < 0) == back: value & " - " & $abs(by)
  else: value & " + " & $abs(by)

proc addPackRoutine(c: var Ctx, p: PackSource, name, key: string, line: int) =
  ## Parses and proves one expanded routine, with the caller's state parked.
  if c.instCache.len >= MaxInstances:
    err(line, "too many generic instances (limit " & $MaxInstances & ")")
  var toks = tokenize(p.text)
  for tok in toks.mitems: tok.line = line
  var
    insts: Table[string, Typ]
    newTypes: seq[TypeDef]
  let routine = parseInstance(toks, initTable[string, int64](), p.types,
    genInsts = insts, newTypes = newTypes)
  c.allRoutines.incl name
  c.routineTab[name] = routine
  c.routineAccess[name] = initHashSet[string]()
  c.routineWrites[name] = initHashSet[string]()
  let saved = (c.cur, c.scopes, c.withDepth, c.loopWiths, c.facts, c.mutBan,
    c.heldLocks, c.varDecls, c.modified)
  let owners = (c.allowBigRet, c.inReturnTransfer, c.movedOwners,
    c.iteratingOwners, c.noInitOwnedVars, c.expandingPack)
  c.mutBan = 0
  c.expandingPack = true
  try:
    c.checkRoutine(routine)
  finally:
    (c.cur, c.scopes, c.withDepth, c.loopWiths, c.facts, c.mutBan,
      c.heldLocks, c.varDecls, c.modified) = saved
    (c.allowBigRet, c.inReturnTransfer, c.movedOwners,
      c.iteratingOwners, c.noInitOwnedVars, c.expandingPack) = owners
  routine.instanceKey = key
  c.instCache[key] = name
  c.packRoutines.add routine
  # Messages about a call name its parts as written.
  for part in ["buffer", "data", "position", "value"]:
    symbolNames["__" & part] = part

template expand(c: var Ctx, key, prefix: string, line: int, body: untyped): string =
  ## Reuses one routine per key. `body` fills `p` with the source of `name`.
  let id = "@" & key
  if id in c.instCache: c.instCache[id]
  else:
    var
      name {.inject.} = prefix
      p {.inject.}: PackSource
    while name in c.usedNames or name in c.allRoutines: name.add "_"
    body
    c.addPackRoutine(p, name, id, line)
    name

## Writing

proc packStart(p: var PackSource, name: string, buffer: Typ, value: string) =
  p.line 0, "proc " & name & "(__buffer: var " & p.spell(buffer) &
    ", __value: " & value & "): bool ="

proc packWord(c: var Ctx, buffer: Typ, width, line: int): string =
  ## Appends one little-endian integer, or nothing when it does not fit.
  c.expand("word " & $width & bindingKey(buffer), "__packWord" & $width, line):
    let limit = if width == 8: IntHigh else: (1'i64 shl (8 * width)) - 1
    p.packStart(name, buffer, if width == 8: "int" else: "0 .. " & $limit)
    if not buffer.dynamic and buffer.len < width:
      p.line 1, "__buffer.setLen(__buffer.len)"
      p.line 1, "return false"
    else:
      if not buffer.dynamic:
        p.line 1, "if __buffer.len > " & $(buffer.len - width) & ":"
        p.line 2, "return false"
      if width == 8:
        # Bit operators need a nonnegative word, so the sign bit moves apart.
        p.line 1, "let __bits = if __value < 0: __value + " &
          "9223372036854775807 + 1 else: __value"
        p.line 1, "let __sign = if __value < 0: 128 else: 0"
      for i in 0 ..< width:
        let word = if width == 8: "__bits" else: "__value"
        let byte =
          if i == 7: "(" & word & " shr 56) + __sign"
          elif width == 1: word
          elif i == 0: word & " bitand 255"
          else: "(" & word & " shr " & $(8 * i) & ") bitand 255"
        if buffer.dynamic:
          p.line 1, "if not __buffer.addByte(" & byte & "):"
          p.line 2, "return false"
        else:
          p.line 1, "__buffer.addByte(" & byte & ")"
      p.line 1, "return true"

proc packText(c: var Ctx, buffer: Typ, line: int): string =
  ## Appends raw bytes after their length.
  c.expand("text " & bindingKey(buffer), "__packText", line):
    p.packStart(name, buffer, "string")
    if buffer.dynamic:
      p.line 1, "return __buffer.add(__value)"
    else:
      p.line 1, "if __value.len > " & $buffer.len & " - __buffer.len:"
      p.line 2, "return false"
      p.line 1, "for __byte in __value:"
      p.line 2, "if __buffer.len < " & $buffer.len & ":"
      p.line 3, "__buffer.addByte(__byte)"
      p.line 1, "return true"

proc packFloat(c: var Ctx, width, line: int): string =
  ## Every NaN packs to the same bits, since machines disagree about them.
  c.expand("float " & $width, "__packFloat" & $(width * 8), line):
    let kind = "float" & $(width * 8)
    p.line 0, "func " & name & "(__value: " & kind & "): " &
      (if width == 4: "0 .. 4294967295" else: "int") & " ="
    p.line 1, "if __value != __value:"
    p.line 2, "return " & (if width == 4: "2143289344" else: "9221120237041090560")
    p.line 1, "return __" & kind & "Bits(__value)"

proc packValue(c: var Ctx, buffer, t: Typ, line: int): string

proc writeWord(c: var Ctx, p: var PackSource, buffer: Typ, width, line,
    depth: int, value: string) =
  p.line depth, "if not " & c.packWord(buffer, width, line) &
    "(__buffer, " & value & "):"
  p.line depth + 1, "return false"

proc writeValue(c: var Ctx, p: var PackSource, buffer, t: Typ, line,
    depth: int, value: string) =
  ## Emits the statements that append one value.
  if packEmpty(t): return
  if not t.opt:
    case t.kind
    of IntType:
      let width = packWidth(t)
      c.writeWord(p, buffer, width, line, depth,
        if width == 8: value
        elif t.isEnum: "int(" & value & ")"
        else: value.shifted(t.rlo))
      return
    of BoolType:
      c.writeWord(p, buffer, 1, line, depth, "if " & value & ": 1 else: 0")
      return
    of FloatType:
      c.writeWord(p, buffer, t.width, line, depth,
        c.packFloat(t.width, line) & "(" & value & ")")
      return
    of StringType, SeqType:
      if t.dynamic:
        p.line depth, "if " & value & ".len > " & $PackLengthLimit & ":"
        p.line depth + 1, "return false"
      c.writeWord(p, buffer, packCountWidth(t), line, depth, value & ".len")
    else: discard
  let writer = if not t.opt and t.kind == StringType: c.packText(buffer, line)
    else: c.packValue(buffer, t, line)
  p.line depth, "if not " & writer & "(__buffer, " & value & "):"
  p.line depth + 1, "return false"

proc packValue(c: var Ctx, buffer, t: Typ, line: int): string =
  ## Appends one composite value. A failure may leave a partial tail.
  # Bounded and growable sequences share one borrowed view.
  let view = if t.kind == SeqType and not t.opt:
      Typ(kind: SeqType, dynamic: true, elem: t.elem)
    else: t
  c.expand("write " & bindingKey(buffer) & "|" & bindingKey(view),
      "__pack__" & mangleTyp(view), line):
    p.packStart(name, buffer, p.spell(view))
    if t.opt:
      let base = deOpt(t)
      p.line 1, "if __value.ok:"
      c.writeWord(p, buffer, 1, line, 2, "1")
      c.writeValue(p, buffer, base, line, 2, "__value")
      p.line 2, "return true"
      p.line 1, "return " & c.packWord(buffer, 1, line) & "(__buffer, 0)"
    else:
      case t.kind
      of ArrayType, SeqType:
        p.line 1, "for __i in 0 ..< " &
          (if t.kind == ArrayType: $t.len else: "__value.len") & ":"
        c.writeValue(p, buffer, t.elem, line, 2, "__value[" &
          (if t.index.isEnum: p.ordinal(t.index, "__i") else: "__i") & "]")
      of QueueType:
        c.writeWord(p, buffer, packCountWidth(t), line, 1, "__value.len")
        p.line 1, "for __item in __value:"
        c.writeValue(p, buffer, t.elem, line, 2, "__item")
      of SparseMapType:
        c.writeWord(p, buffer, packCountWidth(t), line, 1, "__value.len")
        p.line 1, "for __key, __item in __value:"
        c.writeValue(p, buffer, t.elem, line, 2, "__key")
        c.writeValue(p, buffer, t.val, line, 2, "__item")
      of SetType, DenseMapType:
        p.line 1, "for __group in 0 ..< " & $((t.setSize + 7) div 8) & ":"
        p.line 2, "var __bits: 0 .. 255 = 0"
        p.line 2, "for __bit in 0 ..< 8:"
        if t.elem.isEnum:
          p.line 3, "let __n = __group * 8 + __bit"
          p.line 3, "if __n <= " & $t.elem.rhi & ":"
          p.line 4, "if __value.contains(" & p.ordinal(t.elem, "__n") & "):"
          p.line 5, "__bits = __bits bitor (1 shl __bit)"
        else:
          p.line 3, "if __value.contains(" &
            shifted("__group * 8 + __bit", t.elem.rlo, back = true) & "):"
          p.line 4, "__bits = __bits bitor (1 shl __bit)"
        c.writeWord(p, buffer, 1, line, 2, "__bits")
        if t.kind == DenseMapType:
          p.line 2, "for __bit in 0 ..< 8:"
          if t.elem.isEnum:
            p.line 3, "let __n = __group * 8 + __bit"
            p.line 3, "if __n <= " & $t.elem.rhi & ":"
            p.line 4, "let __key = " & p.ordinal(t.elem, "__n")
            p.line 4, "if __value.contains(__key):"
            c.writeValue(p, buffer, t.val, line, 5, "__value[__key]")
          else:
            p.line 3, "let __key = " &
              shifted("__group * 8 + __bit", t.elem.rlo, back = true)
            p.line 3, "if __value.contains(__key):"
            c.writeValue(p, buffer, t.val, line, 4, "__value[__key]")
      of ObjectType:
        var i = 0
        while i < t.fields.len:
          let flags = t.packFlags(i)
          if flags == 0:
            c.writeValue(p, buffer, t.fields[i].typ, line, 1,
              "__value." & t.fields[i].name)
          else:
            var bits: seq[string]
            for bit in 0 ..< flags:
              bits.add "(if __value." & t.fields[i + bit].name & ": " &
                $(1 shl bit) & " else: 0)"
            c.writeWord(p, buffer, 1, line, 1, bits.join(" bitor "))
          i += max(1, flags)
      else:
        for i, member in t.members:
          let indent = if i < t.members.high: 2 else: 1
          if indent == 2: p.line 1, "if type(__value) == " & p.spell(member) & ":"
          c.writeWord(p, buffer, packWidth(0, t.members.len - 1), line,
            indent, $i)
          c.writeValue(p, buffer, member, line, indent, "__value")
          if indent == 2: p.line 2, "return true"
      p.line 1, "return true"

proc packWhole(c: var Ctx, buffer, t: Typ, line: int): string =
  ## Appends any value, wrapping the types that writeValue emits in place.
  if t.opt or t.kind notin {IntType, BoolType, FloatType, StringType, SeqType}:
    return c.packValue(buffer, t, line)
  c.expand("whole " & bindingKey(buffer) & "|" & bindingKey(t),
      "__packWhole__" & mangleTyp(t), line):
    p.packStart(name, buffer, p.spell(t))
    c.writeValue(p, buffer, t, line, 1, "__value")
    p.line 1, "return true"

## Reading

proc unpackStart(p: var PackSource, name: string, extra: string, ret: string) =
  p.line 0, "proc " & name & "(__data: string, __at: var int" & extra &
    "): " & ret & " ="

proc unpackWord(c: var Ctx, width, line: int): string =
  ## Reads one little-endian integer, or -1 when the input ends early.
  ## Eight bytes need every integer, so they return an optional instead.
  c.expand("word " & $width, "__unpackWord" & $width, line):
    p.unpackStart(name, "", if width == 8: "int?"
      else: "-1 .. " & $((1'i64 shl (8 * width)) - 1))
    p.line 1, "let __start = __at"
    p.line 1, "if __start < 0 or __start > __data.len - " & $width & ":"
    p.line 2, "return " & (if width == 8: "none" else: "-1")
    p.line 1, "__at = __start + " & $width
    var parts: seq[string]
    for i in 0 ..< min(width, 7):
      parts.add "__data[__start" & (if i > 0: " + " & $i else: "") & "]" &
        (if i > 0: " * " & $(1'i64 shl (8 * i)) else: "")
    if width < 8:
      p.line 1, "return " & parts.join(" + ")
    else:
      p.line 1, "let __low = " & parts.join(" + ")
      p.line 1, "let __high = __data[__start + 7]"
      p.line 1, "if __high >= 128:"
      p.line 2, "return __low + (__high - 256) * 72057594037927936"
      p.line 1, "return __low + __high * 72057594037927936"

proc unpackLeft(c: var Ctx, line: int): string =
  ## Bytes that remain after the position.
  c.expand("left", "__unpackLeft", line):
    p.line 0, "func " & name & "(__data: string, __at: int): 0 .. " &
      $IntHigh & " ="
    p.line 1, "if __at < 0 or __at > __data.len:"
    p.line 2, "return 0"
    p.line 1, "let __left = __data.len - __at"
    p.line 1, "if __left < 0:"
    p.line 2, "return 0"
    p.line 1, "return __left"

proc unpackValue(c: var Ctx, t: Typ, line: int): string

proc readWord(c: var Ctx, p: var PackSource, width: int, largest: int64, line,
    depth: int): string =
  ## Emits a read that rejects anything outside 0 .. largest.
  result = p.local("word")
  p.line depth, "let " & result & " = " & c.unpackWord(width, line) &
    "(__data, __at)"
  p.line depth, "if " & result & " < 0" & (if largest <
    (1'i64 shl (8 * width)) - 1: " or " & result & " > " & $largest else: "") & ":"
  p.line depth + 1, "return false"

proc readValue(c: var Ctx, p: var PackSource, t: Typ, line, depth: int,
    target: string) =
  ## Emits the statements that read one value into a fresh target.
  if packEmpty(t): return
  if not t.opt:
    case t.kind
    of IntType:
      let width = packWidth(t)
      if width < 8:
        let word = c.readWord(p, width,
          cast[int64](cast[uint64](t.rhi) - cast[uint64](t.rlo)), line, depth)
        p.line depth, target & " = " &
          p.ordinal(t, word.shifted(t.rlo, back = true))
      else:
        let word = p.local("word")
        p.line depth, "let " & word & " = " & c.unpackWord(8, line) &
          "(__data, __at)"
        p.line depth, "if not " & word & ".ok:"
        p.line depth + 1, "return false"
        if t.rlo > IntLow:
          p.line depth, "if " & word & " < " & $t.rlo & ":"
          p.line depth + 1, "return false"
        if t.rhi < IntHigh:
          p.line depth, "if " & word & " > " & $t.rhi & ":"
          p.line depth + 1, "return false"
        p.line depth, target & " = " & word
      return
    of BoolType:
      p.line depth, target & " = " & c.readWord(p, 1, 1, line, depth) & " == 1"
      return
    of FloatType:
      if t.width == 4:
        let word = c.readWord(p, 4, PackLengthLimit, line, depth)
        p.line depth, target & " = __bitsFloat32(" & word & ")"
      else:
        let word = p.local("word")
        p.line depth, "let " & word & " = " & c.unpackWord(8, line) &
          "(__data, __at)"
        p.line depth, "if not " & word & ".ok:"
        p.line depth + 1, "return false"
        p.line depth, target & " = __bitsFloat64(" & word & ")"
      return
    of StringType:
      let count = c.readWord(p, packCountWidth(t),
        (if t.dynamic: PackLengthLimit else: t.len), line, depth)
      let first = p.local("first")
      p.line depth, "if " & count & " > " & c.unpackLeft(line) &
        "(__data, __at) or __at > " & $(IntHigh - PackLengthLimit) & ":"
      p.line depth + 1, "return false"
      p.line depth, "let " & first & " = __at"
      p.line depth, "__at += " & count
      let copy = target & ".copyRange(__data, " & first & ", __at)"
      if t.dynamic:
        p.line depth, "if not " & copy & ":"
        p.line depth + 1, "return false"
      else:
        p.line depth, copy
      return
    else: discard
  p.line depth, "if not " & c.unpackValue(t, line) & "(__data, __at, " &
    target & "):"
  p.line depth + 1, "return false"

proc unpackWhole(c: var Ctx, t: Typ, line: int): string =
  ## Reads any owning value, wrapping the text that readValue emits in place.
  if t.kind != StringType: return c.unpackValue(t, line)
  c.expand("read " & bindingKey(t), "__unpackText", line):
    p.unpackStart(name, ", __value: var " & p.spell(t), "bool")
    c.readValue(p, t, line, 1, "__value")
    p.line 1, "return true"

proc unpackOwner(c: var Ctx, t: Typ, line: int): string =
  ## Returns an owning value, since only a returned owner can move.
  c.expand("take " & bindingKey(t), "__unpackOwner", line):
    p.unpackStart(name, ", __good: var bool", p.spell(t))
    p.line 1, "var __item: " & p.spell(t)
    p.line 1, "__good = " & c.unpackWhole(t, line) & "(__data, __at, __item)"
    p.line 1, "return __item"

proc readInto(c: var Ctx, p: var PackSource, t: Typ, line, depth: int) =
  ## Emits a read of an optional's value or a union's member.
  if packEmpty(t):
    p.line depth, "__value = " & p.spell(t) & "()"
  elif hasOwned(t):
    p.line depth, "var __good = false"
    p.line depth, "__value = " & c.unpackOwner(t, line) &
      "(__data, __at, __good)"
    p.line depth, "return __good"
    return
  else:
    p.line depth, "var __item: " & p.spell(t)
    c.readValue(p, t, line, depth, "__item")
    p.line depth, "__value = __item"
  p.line depth, "return true"

proc unpackValue(c: var Ctx, t: Typ, line: int): string =
  ## Reads one value into storage that still holds its default.
  c.expand("read " & bindingKey(t), "__unpack__" & mangleTyp(t), line):
    p.unpackStart(name, ", __value: var " & p.spell(t), "bool")
    if t.opt:
      let tag = c.readWord(p, 1, 1, line, 1)
      p.line 1, "if " & tag & " == 0:"
      p.line 2, "__value = none"
      p.line 2, "return true"
      c.readInto(p, deOpt(t), line, 1)
    else:
      case t.kind
      of ArrayType:
        p.line 1, "for __i in 0 ..< " & $t.len & ":"
        c.readValue(p, t.elem, line, 2, "__value[" &
          (if t.index.isEnum: p.ordinal(t.index, "__i") else: "__i") & "]")
      of SeqType, QueueType:
        let count = c.readWord(p, packCountWidth(t),
          (if t.dynamic: PackLengthLimit else: t.len), line, 1)
        if t.dynamic:
          # A length must be backed by input before it may allocate.
          p.line 1, "if " & count & " > " & c.unpackLeft(line) &
            "(__data, __at) / " & $packedBytes(t.elem, largest = false, line) & ":"
          p.line 2, "return false"
          p.line 1, "if not __value.resize(" & count & "):"
          p.line 2, "return false"
          p.line 1, "for __i in 0 ..< __value.len:"
          c.readValue(p, t.elem, line, 2, "__value[__i]")
        else:
          p.line 1, "for __i in 0 ..< " & count & ":"
          p.line 2, "var __item: " & p.spell(t.elem)
          c.readValue(p, t.elem, line, 2, "__item")
          p.line 2, "if not __value.push(__item):"
          p.line 3, "return false"
      of SparseMapType:
        let count = c.readWord(p, packCountWidth(t), t.len, line, 1)
        p.line 1, "var __last: " & p.spell(t.elem)
        p.line 1, "for __i in 0 ..< " & count & ":"
        p.line 2, "var __key: " & p.spell(t.elem)
        c.readValue(p, t.elem, line, 2, "__key")
        p.line 2, "if __i > 0 and __key <= __last:"
        p.line 3, "return false"
        p.line 2, "__last = __key"
        p.line 2, "var __item: " & p.spell(t.val)
        c.readValue(p, t.val, line, 2, "__item")
        p.line 2, "if not __value.put(__key, __item):"
        p.line 3, "return false"
      of SetType, DenseMapType:
        p.line 1, "for __group in 0 ..< " & $((t.setSize + 7) div 8) & ":"
        let bits = c.readWord(p, 1, 255, line, 2)
        p.line 2, "for __bit in 0 ..< 8:"
        p.line 3, "if (" & bits & " shr __bit) bitand 1 == 1:"
        p.line 4, "let __n = " &
          shifted("__group * 8 + __bit", t.elem.rlo, back = true)
        p.line 4, "if __n > " & $t.elem.rhi & ":"
        p.line 5, "return false"
        p.line 4, "let __key = " & p.ordinal(t.elem, "__n")
        if t.kind == SetType:
          p.line 4, "__value.incl(__key)"
        else:
          p.line 4, "var __item: " & p.spell(t.val)
          c.readValue(p, t.val, line, 4, "__item")
          p.line 4, "__value.put(__key, __item)"
      of ObjectType:
        var i = 0
        while i < t.fields.len:
          let flags = t.packFlags(i)
          if flags == 0:
            c.readValue(p, t.fields[i].typ, line, 1,
              "__value." & t.fields[i].name)
          else:
            let word = c.readWord(p, 1, (1'i64 shl flags) - 1, line, 1)
            for bit in 0 ..< flags:
              p.line 1, "__value." & t.fields[i + bit].name & " = " & word &
                " bitand " & $(1 shl bit) & " != 0"
          i += max(1, flags)
      else:
        let tag = c.readWord(p, packWidth(0, t.members.len - 1),
          t.members.high, line, 1)
        for i, member in t.members:
          if i < t.members.high: p.line 1, "if " & tag & " == " & $i & ":"
          c.readInto(p, member, line, if i < t.members.high: 2 else: 1)
      if t.kind != UnionType: p.line 1, "return true"

## Calls

proc expandPacking(c: var Ctx, e: Expr) =
  ## Turns one builtin call into a call of its expanded routine.
  let
    packs = e.sval == "pack"
    line = e.line
  if e.kids.len != (if packs: 2 else: 3):
    err(line, if packs: "pack(buffer, value) takes exactly two arguments"
      else: "unpack(data, position, value) takes exactly three arguments")
  for arg in e.kids:
    if arg.kind == NoneExpr:
      err(arg.line, e.sval & " cannot infer a type from none")
    discard c.expectVal(arg)
    arg.checkedReceiver = true
  let source = e.kids[0].typ
  if source.opt or source.kind != StringType and
      (packs or source.kind != StringLitType):
    err(e.kids[0].line, (if packs: "pack appends to a string, got "
      else: "unpack reads from a string, got ") & $source)
  # Flow facts must not change the format: a proven optional or union still
  # packs as declared, so both sides agree.
  var value = e.kids[^1]
  if value.kind == UnionProjectExpr:
    value = value.kids[0]
    value.checkedReceiver = true
    e.kids[^1] = value
  if value.unwrapOpt:
    value.unwrapOpt = false
    value.typ = optOf(value.typ)
  let t = value.typ
  # A computed number or literal has no declared range to agree on.
  if packs and (t.kind == StringLitType or t.kind in {IntType, FloatType,
      ArrayType} and (value.kind notin {IdentExpr, FieldExpr, IndexExpr,
      CallExpr} or value.kind == IdentExpr and value.symKind == ConstSym)):
    err(value.line, "pack needs a value of a declared type; store it in a " &
      "typed variable first")
  let problem = packProblem(t)
  if problem.len > 0 or packEmpty(t):
    err(line, "cannot " & e.sval & " " & $t & ": " &
      (if problem.len > 0: problem else: "it holds no data"))
  if packs:
    e.sval = c.expand("pack " & bindingKey(source) & "|" & bindingKey(t),
        "pack__" & mangleTyp(t), line):
      p.packStart(name, source, p.spell(t))
      p.line 1, "let __start = __buffer.len"
      p.line 1, "if " & c.packWhole(source, t, line) & "(__buffer, __value):"
      p.line 2, "return true"
      p.line 1, (if source.dynamic: "discard " else: "") &
        "__buffer.setLen(__start)"
      p.line 1, "return false"
  else:
    let position = e.kids[1].typ
    if position.opt or position.kind != IntType:
      err(e.kids[1].line, "unpack needs an int position, got " & $position)
    e.sval = c.expand("unpack " & bindingKey(position) & "|" & bindingKey(t),
        "unpack__" & mangleTyp(t), line):
      p.line 0, "proc " & name & "(__data: string, __position: var " &
        p.spell(position) & ", __value: var " & p.spell(t) & "): bool ="
      # Everything lands in a local first, so a failure changes nothing.
      p.line 1, "var __at: int = __position"
      p.line 1, "var __next: " & p.spell(t)
      c.readValue(p, t, line, 1, "__next")
      if not position.isFullRange:
        p.line 1, "if __at < " & (if position.rlo == IntLow: "0"
          else: $position.rlo) & " or __at > " & $position.rhi & ":"
        p.line 2, "return false"
      p.line 1, "__position = __at"
      p.line 1, if hasOwned(t): "swap(__value, __next)" else: "__value = __next"
      p.line 1, "return true"
  symbolNames[e.sval] = if packs: "pack" else: "unpack"
