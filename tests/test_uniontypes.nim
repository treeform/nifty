## Verifies tagged layouts and type identity independently of code emission.
import ../src/nifty/[common, types]

let
  small = Typ(kind: ObjectType, name: "Small",
    fields: @[Field(name: "flag", typ: Typ(kind: BoolType))])
  number = Typ(kind: ObjectType, name: "Number",
    fields: @[Field(name: "value", typ: intType())])
  value = Typ(kind: UnionType, name: "Value", members: @[small, number])

doAssert typeSize(value) == 16
doAssert typeAlign(value) == 8
doAssert unionPayloadOffset(value) == 8
doAssert unionMember(value, number)
doAssert not unionMember(value, Typ(kind: ObjectType, name: "Other"))
doAssert needsDefaultInit(value)
doAssert needsDefaultInit(Typ(kind: ArrayType, len: 3, elem: value))
doAssert not needsDefaultInit(Typ(kind: SeqType, len: 3, elem: value))
doAssert not needsDefaultInit(optOf(value))

let
  children = Typ(kind: SeqType, dynamic: true, elem: value)
  array = Typ(kind: ObjectType, name: "Array",
    fields: @[Field(name: "items", typ: children)])
value.members.add(array)
doAssert typeSize(value) == 32
doAssert typeSize(array) == 24
doAssert hasOwned(value)
doAssert hasOwned(array)

# Leaves need no graph traversal, but owners reached through a shared or
# recursive type must still be found. Types can change while being resolved.
doAssert not hasOwned(nil)
for kind in [IntType, BoolType, FloatType, StringLitType, OpaqueType,
    ObjectType, TypeVarType]:
  let leaf = Typ(kind: kind)
  doAssert not hasOwned(leaf)
  doAssert not hasOwned(optOf(leaf))
for kind in [SeqType, StringType, CStringType]:
  doAssert hasOwned(Typ(kind: kind, dynamic: true))
let shared = Typ(kind: ObjectType, name: "Shared")
let cycle = Typ(kind: ObjectType, name: "Cycle")
cycle.fields = @[Field(name: "self", typ: cycle),
  Field(name: "left", typ: shared), Field(name: "right", typ: shared)]
doAssert not hasOwned(cycle)
shared.fields.add(Field(name: "owned", typ: children))
doAssert hasOwned(cycle)
doAssert hasOwned(Typ(kind: ArrayType, len: 4, elem: cycle))
doAssert hasOwned(Typ(kind: DenseMapType, elem: intType(), val: cycle))
shared.fields.setLen(0)
doAssert not hasOwned(cycle)
doAssert not hasOwned(Typ(kind: ArrayType, len: 4, elem: cycle))

let module = Module(types: @[
  TypeDef(name: "Value", typ: value),
  TypeDef(name: "Alias", typ: number)])
module.assignTypeIds()
doAssert value.typeId > 0 and number.typeId > 0 and array.typeId > 0
doAssert value.typeId != number.typeId
doAssert number.typeId != array.typeId
doAssert module.ensureTypeId(Typ(kind: ObjectType, name: "Number")) ==
  number.typeId
doAssert module.ensureTypeId(children) == module.ensureTypeId(
  Typ(kind: SeqType, dynamic: true,
    elem: Typ(kind: UnionType, name: "Value")))
doAssert module.ensureTypeId(intType()) ==
  module.ensureTypeId(intType())
doAssert module.ensureTypeId(optOf(number)) != number.typeId

# Range identity includes both bounds, the effective width, and optionality.
# Enum identity stays nominal even when the underlying ranges match.
block scalarIdentities:
  let variants = @[
    intType(0, 255), intType(0, 255), sizedInt(0, 255, 8, "alias"),
    sizedInt(0, 255, 1, "uint8"), intType(-1, 255), intType(0, 256),
    optOf(intType(0, 255)), optOf(sizedInt(0, 255, 8, "alias")),
    enumType("First", EnumDef(names: @["a", "b"])),
    enumType("Second", EnumDef(names: @["a", "b"]))]
  let expected = [2'i64, 2, 2, 3, 4, 5, 6, 6, 7, 8]
  let scoped = Module()
  discard scoped.ensureTypeId(Typ(kind: BoolType))
  for i, typ in variants:
    scoped.types.add TypeDef(name: "Variant" & $i, typ: typ)
  scoped.assignTypeIds()
  for i, typ in variants:
    doAssert typ.typeId == expected[i]
  # Reusing type nodes in another module must use that module's numbering.
  let other = Module(types: scoped.types)
  other.assignTypeIds()
  for i, typ in variants:
    doAssert typ.typeId == expected[i] - 1
  scoped.assignTypeIds()
  for i, typ in variants:
    doAssert typ.typeId == expected[i]
  # Resolution can change a node between passes; its old ID is not a cache.
  variants[3].width = 2
  scoped.assignTypeIds()
  doAssert variants[3].typeId == 9
  doAssert variants[0].typeId == 2

let recursive = Typ(kind: ObjectType, name: "Recursive")
recursive.fields.add(Field(name: "self", typ: recursive))
var rejected = false
try:
  discard typeSize(recursive)
except NiftyError:
  rejected = true
doAssert rejected, "Inline recursive objects need a finite-layout diagnostic"

echo "Union layouts and identities passed"
