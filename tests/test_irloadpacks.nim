import std/random
import nifty/backend/[irs, irchecks, irloadpacks, iroptimizations, context,
  irmachines, iramds, memories]
when defined(posix):
  import std/posix

proc emit(function: var IrFunction, op: IrOpcode,
    arguments: openArray[ValueId], kind = UInt64Type, bits = 0'u64,
    offset = 0'i64, volatile = false): ValueId =
  ## Appends one instruction to the single-block packing fixture.
  result = NoValue
  var item = IrInstruction(op: op, bits: bits, offset: offset,
    alignment: 1, location: NoLocation, volatile: volatile,
    conversion: ZeroExtendConversion,
    arguments: Span(first: int32(function.operands.len),
      count: int32(arguments.len)))
  function.operands.add(arguments)
  if op != StoreOp:
    result = ValueId(function.values.len)
    function.values.add(IrValue(valueType: kind))
    item.results = Span(first: int32(result), count: 1)
  function.instructions.add(item)
  inc function.blocks[0].instructions.count

proc fixture(width: int, combine = AddOp, signed = false,
    volatile = false, barrier = false, reverse = false,
    shared = false, useShift = false): IrModule =
  ## Builds byte loads combined into an exact little-endian integer.
  let kind = if signed: Int64Type else: UInt64Type
  var function = IrFunction(name: "pack", failureMode: NoFailCall,
    signature: IrSignature(parameters: @[
      AddressType, AddressType, AddressType, AddressType]))
  for i in 0 ..< 4:
    function.values.add(IrValue(valueType: AddressType))
  function.blocks.add(IrBlock(parameters: Span(count: 4)))
  var value = NoValue
  for i in 0 ..< width:
    if i == 1 and barrier:
      let changed = function.emit(ConstantOp, [], UInt8Type, bits = 99)
      discard function.emit(StoreOp, [ValueId(1), changed], offset = 1)
    let
      offset = if reverse: width - i - 1 else: i
      byte = function.emit(LoadOp, [ValueId(1)], UInt8Type,
        offset = int64(offset), volatile = volatile)
      wide = function.emit(ConvertOp, [byte], kind)
    var part = wide
    if i > 0:
      let constant = function.emit(ConstantOp, [], kind,
        bits = if useShift: uint64(i * 8) else: 1'u64 shl (i * 8))
      part = function.emit(if useShift: ShiftLeftOp else: MultiplyOp,
        [wide, constant], kind)
    value = if i == 0: part else: function.emit(combine, [value, part], kind)
    if i == 0 and shared:
      discard function.emit(StoreOp, [ValueId(2), wide], offset = 8)
  discard function.emit(StoreOp, [ValueId(2), value])
  function.blocks[0].terminator = IrTerminator(kind: ReturnTerminator,
    location: NoLocation)
  result = IrModule(pointerBytes: 8, functions: @[function])
  verifyIr(result)

proc loadCount(module: IrModule): int =
  ## Counts surviving memory reads rather than arithmetic expressions.
  for item in module.functions[0].instructions:
    if item.op == LoadOp:
      inc result

proc execute(module: IrModule, input: pointer): uint64 =
  ## Checks both native emitters and executes the platform's generated code.
  verifyIr(module)
  let
    arm = emitArm64Ir(module, MaxNativeBytes)
    amd = emitAmd64Ir(module, MaxNativeBytes)
  doAssert arm.words.len > 0 and amd.bytes.len > 0
  when defined(arm64) or defined(amd64):
    var bytes: seq[byte]
    when defined(arm64):
      for word in arm.words:
        for shift in [0, 8, 16, 24]:
          bytes.add(byte((word shr shift) and 255))
      let offset = arm.offsets[0]
    else:
      bytes = amd.bytes
      let offset = amd.offsets[0]
    var
      buffer = initCodeBuffer(bytes)
      ctx: RuntimeContext
      output: array[2, uint64]
    type Entry = proc(ctx, input, output, reserved: pointer)
      {.cdecl, raises: [].}
    let entry = cast[Entry](cast[uint](buffer.entry()) + uint(offset))
    entry(ctx.addr, input, output.addr, nil)
    result = output[0]
    buffer.release()

echo "Testing exact unaligned little-endian byte loads"
var generator = initRand(31973)
for width in [2, 4, 8]:
  for combine in [AddOp, OrOp, XorOp]:
    for signed in [false, true]:
      for useShift in [false, true]:
        var module = fixture(width, combine, signed, useShift = useShift)
        let original = module
        doAssert module.functions[0].packByteLoads(module.pointerBytes)
        verifyIr(module)
        doAssert module.loadCount() == 1
        for sample in 0 ..< 8:
          var input: array[17, byte]
          var expected = 0'u64
          for i in 0 ..< width:
            input[i + 1] = if sample == 0: 255'u8
              else: byte(generator.rand(255))
            expected = expected or (uint64(input[i + 1]) shl (i * 8))
          doAssert execute(original, input[1].addr) == expected
          doAssert execute(module, input[1].addr) == expected

echo "Testing memory effects, shared reads, and noncontiguous packs"
for settings in [
  (volatile: true, barrier: false, reverse: false, shared: false),
  (volatile: false, barrier: true, reverse: false, shared: false),
  (volatile: false, barrier: false, reverse: true, shared: false),
  (volatile: false, barrier: false, reverse: false, shared: true)
]:
  var module = fixture(2, volatile = settings.volatile,
    barrier = settings.barrier, reverse = settings.reverse,
    shared = settings.shared)
  doAssert not module.functions[0].packByteLoads(module.pointerBytes)
  doAssert module.loadCount() == 2
  var input = [10'u8, 20]
  let answer = execute(module, input.addr)
  doAssert answer ==
    (if settings.barrier: 10'u64 + 99 * 256
     elif settings.reverse: 20'u64 + 10 * 256
     else: 10'u64 + 20 * 256)

block:
  var module = fixture(2)
  doAssert not module.functions[0].packByteLoads(4)
  optimizeIr(module)
  doAssert module.loadCount() == 1

block:
  var module = fixture(2)
  var function = module.functions[0]
  let ending = function.blocks[0].terminator
  function.blocks[0].instructions.count = 2
  function.blocks[0].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(count: 1))
  function.edges.add(IrEdge(target: BlockId(1)))
  function.blocks.add(IrBlock(
    instructions: Span(first: 2,
      count: int32(function.instructions.len - 2)), terminator: ending))
  module.functions[0] = function
  verifyIr(module)
  doAssert not module.functions[0].packByteLoads(8)
  doAssert module.loadCount() == 2

block:
  var module = fixture(2)
  for item in module.functions[0].instructions.mitems:
    if item.op == LoadOp and item.offset == 1:
      item.offset = 0
  doAssert not module.functions[0].packByteLoads(8)
  doAssert module.loadCount() == 2

when defined(posix) and (defined(arm64) or defined(amd64)):
  echo "Testing exact input spans at guarded page boundaries"
  let
    pageSize = int(sysconf(SC_PAGESIZE))
    region = mmap(nil, pageSize * 3, PROT_NONE,
      MAP_PRIVATE or MAP_ANONYMOUS, -1, 0)
  doAssert region != MAP_FAILED
  let page = cast[pointer](cast[uint](region) + uint(pageSize))
  doAssert mprotect(page, pageSize, PROT_READ or PROT_WRITE) == 0
  for width in [2, 4, 8]:
    var module = fixture(width)
    doAssert module.functions[0].packByteLoads(8)
    for offset in [0, pageSize - width]:
      let input = cast[ptr UncheckedArray[byte]](
        cast[uint](page) + uint(offset))
      var expected = 0'u64
      for i in 0 ..< width:
        input[i] = byte(i + 17)
        expected = expected or (uint64(input[i]) shl (i * 8))
      doAssert execute(module, input) == expected
  doAssert munmap(region, pageSize * 3) == 0

echo "Byte-load packing semantics, native emitters and guard pages passed"
