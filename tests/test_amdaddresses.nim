## Exercise AMD64 address encodings and allocated/spilled IR address values.
import nifty/backend/[amds, engine, context, memories]

const
  Saved = [Rbx, Rbp, Rsi, Rdi, R12, R13, R14, R15]
  Displacements = [int32.low.int, -129, -128, -1, 0, 1, 127, 128,
    int32.high.int]

var assembler: XAssembler
var offsets: seq[int]
var expected: seq[uint64]
for base in XRegister:
  for indexed in [false, true]:
    for index in XRegister:
      if index == Rsp or (not indexed and index != Rax): continue
      for destination in XRegister:
        if destination == Rsp: continue
        for displacement in Displacements:
          offsets.add(assembler.code.len)
          for register in Saved: assembler.push(register)
          let baseBits = if base == Rsp: 0'u64
            else: 0xfedcba9876543210'u64 + uint64(base.ord)
          let indexBits = if index == base: baseBits
            else: 0x0123456789abcdef'u64 + uint64(index.ord)
          if base != Rsp: assembler.loadImmediate(base, cast[int64](baseBits))
          if indexed:
            if index != base:
              assembler.loadImmediate(index, cast[int64](indexBits))
            assembler.indexedAddress(destination, base, index, displacement)
          else:
            assembler.address(destination, base, displacement)
          if destination != Rax: assembler.move(Rax, destination)
          # Cancel the runtime stack base without dereferencing fake addresses.
          if base == Rsp: assembler.subtract(Rax, Rsp)
          for i in countdown(Saved.high, 0): assembler.pop(Saved[i])
          assembler.returnToCaller()
          expected.add(baseBits + (if indexed: indexBits else: 0'u64) +
            cast[uint64](int64(displacement)))

when defined(amd64):
  type RawEntry = proc(): uint64 {.cdecl.}
  var rawMemory = initCodeBuffer(assembler.code)
  for i, offset in offsets:
    let entry = cast[RawEntry](cast[uint](rawMemory.entry()) + uint(offset))
    doAssert entry() == expected[i], "address encoding case " & $i
  rawMemory.release()
  echo "AMD64 address encoding checks: ", offsets.len

proc emit(f: var IrFunction, op: IrOpcode, args: openArray[ValueId],
    kind = AddressType, offset = 0'i64, target = 0'i32,
    storage = 0'i32): ValueId =
  result = ValueId(f.values.len)
  let count = if op == StoreOp: 0'i32 else: 1'i32
  let arguments = Span(first: int32(f.operands.len), count: int32(args.len))
  f.operands.add(args)
  if count > 0: f.values.add(IrValue(valueType: kind, storage: storage))
  f.instructions.add(IrInstruction(op: op, offset: offset, target: target,
    alignment: 1, arguments: arguments,
    results: Span(first: int32(result), count: count)))
  inc f.blocks[^1].instructions.count

const WideDisplacements = [int64.low, int64(int32.low) - 9,
  int64(int32.low) - 1, int64(int32.low), -129'i64, -128, -1, 0, 1,
  127, 128, int64(int32.high) - 8, int64(int32.high),
  int64(int32.high) + 1, int64.high - 7, int64.high]
var module = IrModule(pointerBytes: 8)
module.storageTypes = @[
  IrStorage(kind: ScalarStorage, scalar: UInt64Type, byteCount: 8, alignment: 8),
  IrStorage(name: "pair", kind: StructStorage, byteCount: 16, alignment: 8,
    fields: Span(first: 0, count: 2))]
module.fields = @[IrField(name: "first", storage: 1, offset: 0),
  IrField(name: "second", storage: 1, offset: 8)]
for displacement in WideDisplacements:
  # Only form the address: deliberately do not dereference these large offsets.
  module.globals.add(IrGlobal(alignment: 1, offset: displacement))
for pressure in [false, true]:
  var f = IrFunction(name: "addresses", failureMode: NoFailCall,
    signature: IrSignature(parameters:
      @[AddressType, AddressType, AddressType, AddressType]))
  for i in 0 ..< 4: f.values.add(IrValue(valueType: AddressType))
  f.blocks.add(IrBlock(parameters: Span(first: 0, count: 4),
    terminator: IrTerminator(kind: ReturnTerminator)))
  let base = f.emit(LoadOp, [ValueId(1)], storage = 2)
  let index = f.emit(LoadOp, [ValueId(1)], Int64Type, offset = 8)
  var outputs: seq[ValueId]
  proc save(value: ValueId) =
    let offset = int64(outputs.len * 8)
    outputs.add(value)
    if not pressure: discard f.emit(StoreOp, [ValueId(2), value], offset = offset)
  for i, displacement in WideDisplacements:
    save(f.emit(OffsetAddressOp, [base, index], offset = displacement))
    save(f.emit(FieldAddressOp, [base], offset = displacement,
      target = 1, storage = 1))
    save(f.emit(GlobalAddressOp, [], target = int32(i)))
  for i in 0 ..< 2:
    f.slots.add(IrSlot(byteCount: if i == 0: 256 else: 8, alignment: 8))
    let slot = f.emit(SlotAddressOp, [], target = int32(i))
    discard f.emit(StoreOp, [slot, index])
    save(f.emit(LoadOp, [slot], Int64Type))
  save(base)
  save(index)
  if pressure:
    for i, value in outputs:
      discard f.emit(StoreOp, [ValueId(2), value], offset = int64(i * 8))
  module.functions.add(f)

let image = emitNative(module, Amd64Target)
when defined(amd64):
  type Entry = proc(context, arguments, returned, reserved: pointer) {.cdecl.}
  var memory = initCodeBuffer(image.bytes)
  var globalData: array[8, byte]
  var ctx = RuntimeContext(globals: addr globalData)
  var checks = 0
  for functionOffset in image.offsets:
    let entry = cast[Entry](cast[uint](memory.entry()) + uint(functionOffset))
    for base in [0'u64, 1, 0xfffffffffffffff0'u64, 0x123456789abcdef0'u64]:
      for index in [0'u64, 1, uint64.high, 0x8000000000000000'u64,
          0x876543210abcdef0'u64]:
        var inputs = [base, index]
        var output: array[WideDisplacements.len * 3 + 4, uint64]
        entry(addr ctx, addr inputs, addr output, nil)
        var expected: seq[uint64]
        for displacement in WideDisplacements:
          let bits = cast[uint64](displacement)
          expected.add([base + index + bits, base + 8 + bits,
            uint64(cast[uint](addr globalData)) + bits])
        expected.add([index, index, base, index])
        for i, value in expected:
          doAssert output[i] == value,
            "IR address output " & $i & ": " & $output[i] & " != " & $value
          inc checks
  memory.release()
  echo "AMD64 IR address checks: ", checks
else:
  echo "AMD64 address fixtures cross-emitted; execution requires AMD64"
