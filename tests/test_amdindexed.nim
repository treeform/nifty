## Exercise AMD64 base + index * scale memory operands: raw encodings, then
## folded IR loads and stores with allocated and spilled operands, and loops
## whose headers are repeated after their back edges.
## Run: nim r tests/test_amdindexed.nim
## Forced spills: nim r -d:nimkeyNoIrAllocation tests/test_amdindexed.nim
import nifty/backend/[amds, engine, context, memories]

const
  Saved = [Rbx, Rbp, Rsi, Rdi, R12, R13, R14, R15]
  Others = [Rax, Rdi, R9, R13]
  Displacements = [0, 127, 128, -129]
  Widths = [(1, false), (1, true), (2, false), (2, true), (4, false),
    (4, true), (8, false)]

var buffer = newSeq[byte](1 shl 16)
for i, item in buffer.mpairs:
  item = byte((i * 131 + 89) and 255)

proc read(address: uint64, bytes: int, signed: bool): uint64 =
  ## Reads the expected canonical register value of one access.
  for i in 0 ..< bytes:
    result = result or
      (uint64(cast[ptr byte](cast[uint](address) + uint(i))[]) shl (i * 8))
  if signed and bytes < 8 and (result shr (bytes * 8 - 1)) != 0:
    result = result or (uint64.high shl (bytes * 8))

when defined(amd64):
  type RawEntry = proc(): uint64 {.cdecl.}
  let middle = cast[uint64](addr buffer[1 shl 15])
  var
    assembler: XAssembler
    offsets: seq[int]
    targets: seq[uint64]
    kinds: seq[tuple[bytes: int, signed, store: bool, expected: uint64]]
  for base in XRegister:
    if base == Rsp: continue
    for index in XRegister:
      if index == Rsp: continue
      for scale in [1, 2, 4, 8]:
        for other in Others:
          for displacement in Displacements:
            for store in [false, true]:
              for (bytes, signed) in Widths:
                if store and signed: continue
                # A shared register must satisfy value * (1 + scale) = target.
                var target = middle + uint64(offsets.len mod 512) * 8
                var baseBits, indexBits: uint64
                if index == base:
                  let unit = uint64(1 + scale)
                  target = target - (target - cast[uint64](int64(displacement))) mod unit
                  baseBits = (target - cast[uint64](int64(displacement))) div unit
                  indexBits = baseBits
                else:
                  indexBits = uint64(offsets.len mod 7) + 1
                  baseBits = target - cast[uint64](int64(displacement)) -
                    indexBits * uint64(scale)
                var stored = 0x1122334455667788'u64 + uint64(offsets.len)
                if other == base: stored = baseBits
                elif other == index: stored = indexBits
                offsets.add(assembler.code.len)
                for register in Saved: assembler.push(register)
                if store and other != base and other != index:
                  assembler.loadImmediate(other, cast[int64](stored))
                assembler.loadImmediate(base, cast[int64](baseBits))
                if index != base:
                  assembler.loadImmediate(index, cast[int64](indexBits))
                if store:
                  assembler.storeSizedIndexed(other, base, index, scale,
                    displacement, bytes)
                else:
                  assembler.loadSizedIndexed(other, base, index, scale,
                    displacement, bytes, signed)
                  if other != Rax: assembler.move(Rax, other)
                for i in countdown(Saved.high, 0): assembler.pop(Saved[i])
                assembler.returnToCaller()
                targets.add(target)
                kinds.add((bytes, signed, store, stored))
  var rawMemory = initCodeBuffer(assembler.code)
  for i, offset in offsets:
    let
      entry = cast[RawEntry](cast[uint](rawMemory.entry()) + uint(offset))
      kind = kinds[i]
    if kind.store:
      let
        before = read(targets[i] + uint64(kind.bytes), 8, false)
        guard = read(targets[i] - 8, 8, false)
      discard entry()
      let mask = if kind.bytes == 8: uint64.high
        else: (1'u64 shl (kind.bytes * 8)) - 1
      doAssert read(targets[i], kind.bytes, false) == (kind.expected and mask),
        "indexed store case " & $i
      doAssert read(targets[i] + uint64(kind.bytes), 8, false) == before and
        read(targets[i] - 8, 8, false) == guard, "indexed store width " & $i
    else:
      doAssert entry() == read(targets[i], kind.bytes, kind.signed),
        "indexed load case " & $i
  rawMemory.release()
  echo "AMD64 indexed memory encoding checks: ", offsets.len

proc emit(f: var IrFunction, op: IrOpcode, args: openArray[ValueId],
    kind = Int64Type, offset = 0'i64, bits = 0'u64,
    conversion = BitcastConversion,
    comparison = EqualComparison): ValueId =
  result = ValueId(f.values.len)
  let count = if op == StoreOp: 0'i32 else: 1'i32
  let arguments = Span(first: int32(f.operands.len), count: int32(args.len))
  f.operands.add(args)
  if count > 0: f.values.add(IrValue(valueType: kind))
  f.instructions.add(IrInstruction(op: op, offset: offset, bits: bits,
    conversion: conversion, comparison: comparison, alignment: 1,
    location: NoLocation, arguments: arguments,
    results: Span(first: int32(result), count: count)))
  inc f.blocks[^1].instructions.count

const
  Kinds = [UInt8Type, Int8Type, UInt16Type, Int16Type, UInt32Type, Int32Type,
    Int64Type, UInt64Type, BoolType]
  Offsets = [(0'i64, 0'i64), (24'i64, 0'i64), (-8'i64, 16'i64),
    (200'i64, -72'i64)]

proc bytesOf(kind: IrType): int =
  case kind
  of UInt8Type, Int8Type, BoolType: 1
  of UInt16Type, Int16Type: 2
  of UInt32Type, Int32Type: 4
  else: 8

var module = IrModule(pointerBytes: 8)
var loads, stores: int
block:
  # Inputs: source buffer, index, destination buffer. Outputs: loaded values.
  var f = IrFunction(name: "indexed", failureMode: NoFailCall,
    signature: IrSignature(parameters:
      @[AddressType, AddressType, AddressType, AddressType]))
  for i in 0 ..< 4: f.values.add(IrValue(valueType: AddressType))
  f.blocks.add(IrBlock(parameters: Span(first: 0, count: 4),
    terminator: IrTerminator(kind: ReturnTerminator, location: NoLocation)))
  let
    source = f.emit(LoadOp, [ValueId(1)], AddressType)
    index = f.emit(LoadOp, [ValueId(1)], offset = 8)
    target = f.emit(LoadOp, [ValueId(1)], AddressType, offset = 16)
  for scale in [1, 2, 4, 8, 3]:
    for shifted in [false, true]:
      if shifted and scale == 3: continue
      for (first, second) in Offsets:
        for kind in Kinds:
          proc scaled(f: var IrFunction): ValueId =
            if shifted:
              let amount = f.emit(ConstantOp, [], bits = uint64(
                [0, 0, 1, 0, 2, 0, 0, 0, 3][scale]))
              f.emit(ShiftLeftOp, [index, amount])
            else:
              let factor = f.emit(ConstantOp, [], bits = uint64(scale))
              # Alternate operand order.
              if scale == 4: f.emit(MultiplyOp, [factor, index])
              else: f.emit(MultiplyOp, [index, factor])
          let
            address = f.emit(OffsetAddressOp, [source, f.scaled()],
              AddressType, offset = first)
            value = f.emit(LoadOp, [address], kind, offset = second)
            wide = if kind == Int64Type: value
              else: f.emit(ConvertOp, [value], Int64Type,
                conversion = (if kind == UInt64Type: BitcastConversion
                  elif kind in {Int8Type, Int16Type, Int32Type}:
                    SignExtendConversion
                  else: ZeroExtendConversion))
          discard f.emit(StoreOp, [ValueId(2), wide], offset = int64(loads * 8))
          inc loads
          if kind != BoolType:
            # The stored value is computed after its address.
            let
              place = f.emit(OffsetAddressOp, [target, f.scaled()],
                AddressType, offset = first + int64(stores * 16))
              mixed = f.emit(AddOp, [wide, index])
              narrow = if kind == Int64Type: mixed
                else: f.emit(ConvertOp, [mixed], kind,
                  conversion = (if kind == UInt64Type: BitcastConversion
                    else: TruncateConversion))
            discard f.emit(StoreOp, [place, narrow], offset = second)
            inc stores
  module.functions.add(f)
block:
  # A counted loop sums bytes through an indexed load; its header only tests.
  var f = IrFunction(name: "summed", failureMode: NoFailCall,
    signature: IrSignature(parameters:
      @[AddressType, AddressType, AddressType, AddressType]))
  for i in 0 ..< 4: f.values.add(IrValue(valueType: AddressType))
  f.blocks.add(IrBlock(parameters: Span(first: 0, count: 4)))
  let
    source = f.emit(LoadOp, [ValueId(1)], AddressType)
    limit = f.emit(LoadOp, [ValueId(1)], offset = 8)
    zero = f.emit(ConstantOp, [])
    one = f.emit(ConstantOp, [], bits = 1)
  proc edge(f: var IrFunction, target: int, args: openArray[ValueId]): Span =
    result = Span(first: int32(f.edges.len), count: 1)
    f.edges.add(IrEdge(target: BlockId(target),
      arguments: Span(first: int32(f.operands.len), count: int32(args.len))))
    f.operands.add(args)
  f.blocks[0].terminator = IrTerminator(kind: JumpTerminator,
    location: NoLocation, edges: f.edge(1, [zero, zero]))
  # Header: i, total.
  let
    counter = ValueId(f.values.len)
    total = ValueId(f.values.len + 1)
  f.values.add([IrValue(valueType: Int64Type), IrValue(valueType: Int64Type)])
  f.blocks.add(IrBlock(parameters: Span(first: int32(counter), count: 2),
    instructions: Span(first: int32(f.instructions.len))))
  let more = f.emit(CompareOp, [counter, limit], BoolType,
    comparison = LessComparison)
  f.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
    location: NoLocation,
    arguments: Span(first: int32(f.operands.len), count: 1),
    edges: Span(first: int32(f.edges.len), count: 2))
  f.operands.add(more)
  f.edges.add([IrEdge(target: BlockId(2)), IrEdge(target: BlockId(3),
    arguments: Span(first: int32(f.operands.len), count: 1))])
  f.operands.add(total)
  f.blocks.add(IrBlock(instructions: Span(first: int32(f.instructions.len))))
  let
    address = f.emit(OffsetAddressOp, [source, counter], AddressType)
    item = f.emit(LoadOp, [address], UInt8Type)
    wide = f.emit(ConvertOp, [item], Int64Type,
      conversion = ZeroExtendConversion)
    sum = f.emit(AddOp, [total, wide])
    next = f.emit(AddOp, [counter, one])
  f.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    location: NoLocation, edges: f.edge(1, [next, sum]))
  let final = ValueId(f.values.len)
  f.values.add(IrValue(valueType: Int64Type))
  f.blocks.add(IrBlock(parameters: Span(first: int32(final), count: 1),
    instructions: Span(first: int32(f.instructions.len)),
    terminator: IrTerminator(kind: ReturnTerminator, location: NoLocation)))
  discard f.emit(StoreOp, [ValueId(2), final])
  module.functions.add(f)

let image = emitNative(module, Amd64Target)
when defined(amd64):
  type Entry = proc(context, arguments, returned, reserved: pointer) {.cdecl.}
  var
    memory = initCodeBuffer(image.bytes)
    globalData: array[8, byte]
    ctx = RuntimeContext(globals: addr globalData)
    checks = 0
  let indexed = cast[Entry](cast[uint](memory.entry()) + uint(image.offsets[0]))
  for index in [0'i64, 1, 5, -3, 1000]:
    var
      written = newSeq[byte](1 shl 20)
      model = newSeq[byte](1 shl 20)
      inputs = [cast[uint64](addr buffer[1 shl 15]), cast[uint64](index),
        cast[uint64](addr written[1 shl 19])]
      output = newSeq[uint64](loads)
    indexed(addr ctx, addr inputs, addr output[0], nil)
    var load, store = 0
    for scale in [1, 2, 4, 8, 3]:
      for shifted in [false, true]:
        if shifted and scale == 3: continue
        for (first, second) in Offsets:
          for kind in Kinds:
            let
              place = inputs[0] + cast[uint64](index * scale + first + second)
              signed = kind in {Int8Type, Int16Type, Int32Type}
            var value = read(place, bytesOf(kind), signed)
            if kind == BoolType: value = value and 1
            doAssert output[load] == value, "IR indexed load " & $load
            inc load
            inc checks
            if kind != BoolType:
              let
                mixed = value + cast[uint64](index)
                position = (1 shl 19) + int(index * scale + first +
                  int64(store * 16) + second)
              for i in 0 ..< bytesOf(kind):
                model[position + i] = byte((mixed shr (i * 8)) and 255)
              inc store
    doAssert written == model, "IR indexed stores for index " & $index
    inc checks
  let summed = cast[Entry](cast[uint](memory.entry()) + uint(image.offsets[1]))
  for limit in [0'i64, 1, 2, 7, 4096, -5]:
    var
      inputs = [cast[uint64](addr buffer[0]), cast[uint64](limit)]
      output = [uint64.high]
      expected = 0'u64
    for i in 0 ..< max(0, int(limit)): expected += uint64(buffer[i])
    summed(addr ctx, addr inputs, addr output, nil)
    doAssert output[0] == expected, "rotated loop with limit " & $limit
    inc checks
  memory.release()
  echo "AMD64 IR indexed memory and rotated loop checks: ", checks
else:
  echo "AMD64 indexed fixtures cross-emitted; execution requires AMD64"
