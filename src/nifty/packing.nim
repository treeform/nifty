## The byte format of pack and unpack, described by types alone.
## The checker expands both calls into ordinary Nifty source that follows
## these rules, so every backend shares one format and one set of proofs.
import std/[sets, tables]
import common, types

const
  PackRoutines* = ["pack", "unpack"]
  PackNames* = ["pack", "unpack", "packedSize", "typeHash"]
    ## Builtins that a visible routine of the same name replaces.
  FloatBits* = ["__float32Bits", "__float64Bits", "__bitsFloat32",
    "__bitsFloat64"]
    ## Bit casts without a source spelling, for expanded routines only.
  PackLengthBytes* = 4
    ## Length prefix of growable strings and sequences.
  PackLengthLimit* = 0xFFFF_FFFF'i64

proc packWidth*(lo, hi: int64): int =
  ## The fewest whole bytes that hold every offset from the low bound.
  ## Eight bytes hold the plain two's complement value instead.
  var span = cast[uint64](hi) - cast[uint64](lo)
  result = 1
  while span > 255:
    span = span shr 8
    inc result

proc packWidth*(t: Typ): int =
  ## Bytes of one integer of a declared range.
  packWidth(t.rlo, t.rhi)

proc packCountWidth*(t: Typ): int =
  ## Bytes of the length in front of a container's elements.
  if t.dynamic: PackLengthBytes else: packWidth(0, t.len)

proc packEmpty*(t: Typ): bool =
  ## Objects without data occupy no bytes at all.
  if t.opt or t.kind != ObjectType: return false
  for field in t.fields:
    if not packEmpty(field.typ): return false
  true

proc packFlags*(t: Typ, first: int): int =
  ## Counts the plain bool fields that share the byte starting at `first`.
  while result < 8 and first + result < t.fields.len and
      t.fields[first + result].typ.kind == BoolType and
      not t.fields[first + result].typ.opt:
    inc result

proc packProblem*(root: Typ): string =
  ## Explains why a type cannot be packed, or returns nothing.
  var active, done: HashSet[string]
  proc visit(t: Typ): string =
    case t.kind
    of IntType, BoolType, FloatType, StringType, SetType:
      return ""
    of ArrayType, SeqType, QueueType, DenseMapType, SparseMapType:
      for inner in [t.elem, t.val]:
        if inner == nil: continue
        if packEmpty(inner):
          return $t & " has elements without data"
        result = visit(inner)
        if result.len > 0: return
      if t.kind == SeqType and not t.dynamic and hasOwned(t.elem):
        return $t & " cannot hold owned elements"
    of ObjectType, UnionType:
      if t.name in done: return ""
      if t.name in active: return "'" & t.name & "' contains itself"
      active.incl t.name
      for field in t.fields:
        result = visit(field.typ)
        if result.len > 0: return
      for member in t.members:
        result = visit(member)
        if result.len > 0: return
      active.excl t.name
      done.incl t.name
    else:
      return $t & " is not plain data"
  visit(root)

proc packedBytes*(root: Typ, largest: bool, line: int): int64 =
  ## The largest or smallest number of bytes any value of a type takes.
  var known: Table[string, int64]
  proc visit(t: Typ): int64 =
    if t.opt:
      return if largest: sizeAdd(1, visit(deOpt(t)), line) else: 1
    case t.kind
    of IntType: result = packWidth(t)
    of BoolType: result = 1
    of FloatType: result = t.width
    of SetType: result = (t.setSize + 7) div 8
    of ArrayType: result = sizeMul(t.len, visit(t.elem), line)
    of StringType, SeqType, QueueType, SparseMapType:
      result = packCountWidth(t)
      if largest:
        if t.dynamic:
          err(line, "a growable " & $t & " has no largest packed size")
        var item = if t.kind == StringType: 1'i64 else: visit(t.elem)
        if t.kind == SparseMapType: item = sizeAdd(item, visit(t.val), line)
        result = sizeAdd(result, sizeMul(t.len, item, line), line)
    of DenseMapType:
      result = (t.setSize + 7) div 8
      if largest:
        result = sizeAdd(result, sizeMul(t.setSize, visit(t.val), line), line)
    of ObjectType:
      if t.name in known: return known[t.name]
      var i = 0
      while i < t.fields.len:
        let flags = t.packFlags(i)
        result = sizeAdd(result, (if flags > 0: 1'i64
          else: visit(t.fields[i].typ)), line)
        i += max(1, flags)
      known[t.name] = result
    of UnionType:
      if t.name in known: return known[t.name]
      result = visit(t.members[0])
      for member in t.members:
        result = if largest: max(result, visit(member))
          else: min(result, visit(member))
      result = sizeAdd(result, packWidth(0, t.members.len - 1), line)
      known[t.name] = result
    else: discard
  visit(root)

proc packedHash*(root: Typ): int64 =
  ## A 32-bit fingerprint of the format: shapes, ranges, capacities, and the
  ## names of fields and union members. Type names themselves do not count.
  var known: Table[string, uint32]
  proc mix(hash: var uint32, text: string) =
    for c in text:
      hash = (hash xor uint32(ord(c))) * 16777619'u32
    hash = (hash xor 0xFF'u32) * 16777619'u32
  proc visit(t: Typ): uint32 =
    result = 2166136261'u32
    if t.opt:
      result.mix "optional " & $visit(deOpt(t))
      return
    case t.kind
    of IntType:
      result.mix "int " & $t.rlo & " " & $t.rhi
      if t.isEnum:
        # Reordered members keep the range but change every meaning.
        for member in t.enums.names: result.mix member
    of BoolType: result.mix "bool"
    of FloatType: result.mix "float " & $t.width
    of ObjectType, UnionType:
      if t.name in known: return known[t.name]
      result.mix(if t.kind == ObjectType: "object" else: "union")
      for field in t.fields: result.mix field.name & " " & $visit(field.typ)
      for member in t.members: result.mix member.name & " " & $visit(member)
      known[t.name] = result
    else:
      let kind = case t.kind
        of StringType: "string"
        of SeqType: "seq"
        of ArrayType: "array"
        of SetType: "set"
        of QueueType: "queue"
        of DenseMapType: "dense"
        else: "sparse"
      result.mix kind & " " & (if t.dynamic: "growable" else: $t.len)
      for inner in [t.elem, t.val]:
        if inner != nil: result.mix $visit(inner)
  int64(visit(root))
