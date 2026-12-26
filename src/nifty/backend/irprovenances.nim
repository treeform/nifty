import std/strutils, irs

type
  RootKind* = enum
    UnknownRoot, SlotRoot, GlobalRoot, RecordRoot, ReferentRoot, HeapRoot
  Provenance* = object
    ## Describes the object an address was derived from.
    kind*: RootKind
    id*: int64
    ## Slot, global, or parameter index; a parameter and field offset for a
    ## referent; the loaded pointer value for heap storage.
    offset*: int64
    exact*: bool
    ## The address is the root plus exactly this constant byte offset.

proc referenceField(module: IrModule, record: int32, offset: int64): bool =
  ## Recognizes a borrowed reference passed in a procedure's argument record.
  if record <= 0:
    return false
  let layout = module.storageTypes[record - 1]
  if layout.kind != StructStorage or not layout.name.startsWith("$args."):
    return false
  for i in layout.fields.indices:
    let field = module.fields[i]
    if int64(field.offset) == offset:
      return field.role == SourceField and field.storage > 0 and
        module.storageTypes[field.storage - 1].kind == PointerStorage
  false

proc pointee(module: IrModule, storage: int32): int32 =
  ## Reads the record behind a typed address value.
  if storage <= 0:
    return 0
  let layout = module.storageTypes[storage - 1]
  if layout.kind == PointerStorage: layout.element else: storage

proc provenances*(function: IrFunction, module: IrModule): seq[Provenance] =
  ## Traces every address to a stack slot, global, argument record, borrowed
  ## referent, or owned heap buffer. Anything else stays unknown.
  ##
  ## Borrowed references exist only in argument records. A pointer read from
  ## any other object is that object's own buffer, unless this procedure wrote
  ## a reference there itself, which taints the destination.
  ##
  ## Without exclusiveReferences a parameter may point into a global or its
  ## heap buffer, so its referent has no identity of its own.
  let count = function.values.len
  var
    roots = newSeq[Provenance](count)
    constants = newSeq[bool](count)
    bits = newSeq[uint64](count)
    records = newSeq[int32](count)
    tainted = newSeq[bool](function.slots.len)
    wild = false
  let entry = function.blocks[0].parameters
  for value in entry.indices:
    let index = value - int(entry.first)
    if index == 0 or function.values[value].valueType != AddressType or
        index >= function.signature.passing.len:
      continue
    case function.signature.passing[index]
    of ValuePassing:
      roots[value] = Provenance(kind: RecordRoot, id: index, exact: true)
      records[value] = module.pointee(function.values[value].storage)
    of MutablePassing:
      roots[value] = Provenance(kind: ReferentRoot,
        id: (int64(index) shl 32) or 0xffffffff'i64, exact: true)
    of DirectPassing:
      discard
  for item in function.instructions:
    if item.results.count != 1:
      continue
    case item.op
    of ConstantOp:
      constants[item.results.first] = true
      bits[item.results.first] = item.bits
    of SlotAddressOp:
      roots[item.results.first] = Provenance(kind: SlotRoot,
        id: item.target, exact: true)
    of GlobalAddressOp:
      roots[item.results.first] = Provenance(kind: GlobalRoot,
        id: item.target, exact: true)
    else:
      discard
  var carriers = newSeq[bool](count)
  proc reference(value: int32): bool =
    ## Detects a borrowed or local address that could be written to memory.
    case roots[value].kind
    of SlotRoot, GlobalRoot, RecordRoot, ReferentRoot: true
    of HeapRoot: false
    of UnknownRoot:
      carriers[value] or function.values[value].valueType == AddressType
  proc holdsReferences(source: Provenance): bool =
    ## Selects storage whose bytes can include a borrowed reference.
    case source.kind
    of RecordRoot, UnknownRoot: true
    of SlotRoot: tainted[source.id]
    of GlobalRoot, ReferentRoot, HeapRoot: wild
  # Taint only grows and derivations only depend on it through loads, so
  # repeating the sweep reaches a fixed point.
  var changed = true
  while changed:
    changed = false
    for item in function.instructions:
      if item.op in {StoreOp, MoveBytesOp}:
        let
          target = roots[int32(function.operands[item.arguments.first])]
          source = int32(function.operands[item.arguments.first + 1])
          unsafe = if item.op == MoveBytesOp: holdsReferences(roots[source])
            else: reference(source)
        if unsafe:
          if target.kind == SlotRoot:
            if not tainted[target.id]:
              tainted[target.id] = true
              changed = true
          elif not wild:
            wild = true
            changed = true
        continue
      if item.op == LoadOp and item.results.count == 1 and
          function.values[item.results.first].valueType in
            {Int64Type, UInt64Type}:
        # Copies move a reference through an integer of the same width.
        let source = roots[int32(function.operands[item.arguments.first])]
        if source.kind in {RecordRoot, SlotRoot} and
            holdsReferences(source) and not carriers[item.results.first]:
          carriers[item.results.first] = true
          changed = true
        continue
      if item.results.count != 1 or item.arguments.count == 0:
        continue
      let
        output = item.results.first
        input = int32(function.operands[item.arguments.first])
      var derived = roots[input]
      case item.op
      of ConvertOp:
        if item.conversion != BitcastConversion or
            function.values[input].valueType notin
              {AddressType, Int64Type, UInt64Type} or
            function.values[output].valueType notin
              {AddressType, Int64Type, UInt64Type}:
          continue
      of FieldAddressOp:
        derived.offset = derived.offset +% int64(module.fields[item.target].offset)
        derived.offset = derived.offset +% item.offset
      of OffsetAddressOp:
        let other = int32(function.operands[item.arguments.first + 1])
        if constants[other]:
          derived.offset = derived.offset +% cast[int64](bits[other])
        else:
          derived.exact = false
        derived.offset = derived.offset +% item.offset
      of LoadOp:
        if function.values[output].valueType != AddressType:
          continue
        let source = derived
        derived = Provenance(kind: HeapRoot, id: output, exact: true)
        case source.kind
        of UnknownRoot:
          derived.kind = UnknownRoot
        of RecordRoot:
          var record = 0'i32
          for value in entry.indices:
            if int64(value - int(entry.first)) == source.id:
              record = records[value]
          if not source.exact or not function.exclusiveReferences:
            derived.kind = UnknownRoot
          elif module.referenceField(record, source.offset +% item.offset):
            derived = Provenance(kind: ReferentRoot, exact: true,
              id: (source.id shl 32) or
                ((source.offset +% item.offset) and 0x7fffffff'i64))
          elif record == 0:
            derived.kind = UnknownRoot
        of SlotRoot:
          if tainted[source.id]:
            derived.kind = UnknownRoot
        of GlobalRoot, ReferentRoot, HeapRoot:
          discard
        if wild:
          derived.kind = UnknownRoot
        if derived.kind == UnknownRoot:
          derived = Provenance()
      else:
        continue
      if derived.kind == UnknownRoot:
        derived = Provenance()
      if roots[output] != derived:
        roots[output] = derived
        changed = true
  roots

proc shifted*(provenance: Provenance, offset: int64): Provenance =
  ## Applies an access displacement to an address.
  result = provenance
  result.offset = result.offset +% offset

proc stable*(provenance: Provenance): bool =
  ## Selects addresses that remain readable for the whole activation.
  provenance.exact and provenance.kind in
    {SlotRoot, GlobalRoot, RecordRoot, ReferentRoot}

proc disjoint*(write: Provenance, writeBytes: int64, read: Provenance,
    readBytes: int64): bool =
  ## Proves that a write cannot change a read from a stable address.
  ##
  ## Distinct roots are distinct objects: slots are private, a mutable borrow
  ## is exclusive, and owned buffers never contain a borrowed object.
  if write.kind == UnknownRoot or read.kind == UnknownRoot:
    return false
  if write.kind == read.kind and write.id == read.id:
    return write.exact and read.exact and
      (write.offset +% writeBytes <= read.offset or
        read.offset +% readBytes <= write.offset)
  true
