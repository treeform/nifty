## Exercises additional volatile integer registers under pressure and calls.
import nifty/backend/[engine, context, irmachines, irchecks, memories]

proc operands(function: var IrFunction, values: openArray[ValueId]): Span =
  ## Appends an ordered SSA use list.
  result = Span(first: int32(function.operands.len), count: int32(values.len))
  function.operands.add(values)

proc instruction(function: var IrFunction, op: IrOpcode,
    values: openArray[ValueId], kind = Int64Type, offset = 0'i64,
    count = 1): ValueId =
  ## Adds one typed instruction to the current test block.
  result = ValueId(function.values.len)
  for i in 0 ..< count:
    function.values.add(IrValue(valueType: kind))
  function.instructions.add(IrInstruction(op: op, alignment: 1,
    offset: offset, arguments: function.operands(values),
    results: Span(first: int32(result), count: int32(count))))
  inc function.blocks[^1].instructions.count

proc blockValues(function: var IrFunction,
    kinds: openArray[IrType]): seq[ValueId] =
  ## Starts a block with independent SSA parameters.
  let first = int32(function.values.len)
  for kind in kinds:
    result.add(ValueId(function.values.len))
    function.values.add(IrValue(valueType: kind))
  function.blocks.add(IrBlock(parameters:
    Span(first: first, count: int32(kinds.len)),
    instructions: Span(first: int32(function.instructions.len))))

proc storageFunction(name: string): IrFunction =
  ## Creates an entry using the public four-address ABI.
  result = IrFunction(name: name, failureMode: NoFailCall,
    signature: IrSignature(parameters:
      @[AddressType, AddressType, AddressType, AddressType]))
  discard result.blockValues(result.signature.parameters)

proc finish(function: var IrFunction) =
  ## Ends a storage entry without a scalar result.
  function.blocks[^1].terminator = IrTerminator(kind: ReturnTerminator)

proc edge(function: var IrFunction, target: int,
    values: openArray[ValueId]): int32 =
  ## Adds an explicit parallel assignment into a successor.
  result = int32(function.edges.len)
  function.edges.add(IrEdge(target: BlockId(target),
    arguments: function.operands(values)))

proc host(a, b, c, d, e, f, g, h, i, j, k, l: int64): int64
    {.cdecl, raises: [], noinline.} =
  ## Clobbers volatile registers after consuming register and stack arguments.
  result = a - b + c - d + e - f + g - h + i - j + k - l
  when defined(arm64):
    {.emit: """__asm__ volatile(
      "mov x1, #0x5a\nmov x2, #0x5a\nmov x3, #0x5a\n"
      "mov x4, #0x5a\nmov x5, #0x5a\nmov x6, #0x5a\n"
      "mov x7, #0x5a\nmov x8, #0x5a\nmov x9, #0x5a\n"
      "mov x10, #0x5a\nmov x11, #0x5a\nmov x12, #0x5a\n"
      "mov x13, #0x5a\nmov x14, #0x5a\nmov x15, #0x5a\n"
      "mov x16, #0x5a\nmov x17, #0x5a\n"
      : : : "x1", "x2", "x3", "x4", "x5", "x6", "x7", "x8",
        "x9", "x10", "x11", "x12", "x13", "x14", "x15", "x16",
        "x17");""".}

var module = IrModule(pointerBytes: 8)
var parameters: seq[IrType]
for i in 0 ..< 12:
  parameters.add(Int64Type)
module.hosts.add(IrHost(name: "clobber", binding: 0,
  failureMode: NoFailCall,
  signature: IrSignature(parameters: parameters, returns: @[Int64Type])))
var entry = storageFunction("entry")
entry.finish()
module.functions.add(entry)

var pressure = storageFunction("parallelPressure")
var retained: seq[ValueId]
for i in 0 ..< 12:
  retained.add(pressure.instruction(LoadOp, [ValueId(1)],
    offset = int64(i * 8)))
let
  condition = pressure.instruction(LoadOp, [ValueId(1)], BoolType,
    offset = 12 * 8)
  first = pressure.edge(1, retained)
var rotated = retained[1 .. ^1]
rotated.add(retained[0])
discard pressure.edge(1, rotated)
pressure.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
  arguments: pressure.operands([condition]),
  edges: Span(first: first, count: 2))
let joined = pressure.blockValues(parameters)
for i, value in joined:
  discard pressure.instruction(StoreOp, [ValueId(2), value],
    offset = int64(i * 8), count = 0)
pressure.finish()
module.functions.add(pressure)

for withCall in [false, true]:
  var function = storageFunction(
    if withCall: "hostPressure" else: "copyPressure"
  )
  var values: seq[ValueId]
  for i in 0 ..< 12:
    values.add(function.instruction(LoadOp, [ValueId(1)],
      offset = int64(i * 8)))
  if withCall:
    let answer = function.instruction(HostCallOp, values)
    discard function.instruction(StoreOp, [ValueId(2), answer],
      offset = 12 * 8, count = 0)
  else:
    discard function.instruction(MoveBytesOp, [ValueId(3), ValueId(1)],
      count = 0)
    function.instructions[^1].byteCount = 96
  for i, value in values:
    discard function.instruction(StoreOp, [ValueId(2), value],
      offset = int64(i * 8), count = 0)
  function.finish()
  module.functions.add(function)

var distant = pressure
distant.name = "distantSpills"
distant.slots.add(IrSlot(byteCount: 32760, alignment: 8))
module.functions.add(distant)

verifyIr(module)
let
  before = emitArm64Ir(module, MaxNativeBytes, extraIntegers = false)
  after = emitArm64Ir(module, MaxNativeBytes, extraIntegers = true)
  limited = emitArm64Ir(module, MaxNativeBytes, argumentIntegers = false)
  indirect = emitArm64Ir(module, MaxNativeBytes, integerSpills = false)
  legacy = emitArm64Ir(module, MaxNativeBytes,
    extraIntegers = true, abiFloats = false)
doAssert after.frameBytes[1] < before.frameBytes[1]
doAssert after.frameBytes[2] < before.frameBytes[2]
doAssert after.frameBytes[1] < limited.frameBytes[1]
doAssert after.frameBytes[2] < limited.frameBytes[2]
doAssert after.words.len < indirect.words.len
doAssert legacy.frameBytes == after.frameBytes
for registers in [(false, false), (true, false), (false, true), (true, true)]:
  for mode in [(false, false), (false, true), (true, false), (true, true)]:
    let image = emitArm64Ir(module, MaxNativeBytes,
      extraIntegers = registers[0], argumentIntegers = registers[1],
      leafFrames = mode[0], abiFloats = mode[1])
    when defined(arm64):
      var bytes: seq[byte]
      for word in image.words:
        for shift in [0, 8, 16, 24]:
          bytes.add(byte((word shr shift) and 255))
      var buffer = initCodeBuffer(bytes)
      var hosts = [cast[pointer](host)]
      var ctx = RuntimeContext(hosts: hosts.addr)
      type Entry = proc(ctx, input, output, copied: pointer)
        {.cdecl, raises: [].}
      for seed in 0 ..< 100:
        var input, output, copied: array[13, int64]
        for i in 0 ..< 12:
          input[i] = int64((seed * 149 + i * 47) mod 8192) - 4096
        for flag in [0, 1]:
          input[12] = flag
          for index in [1, 4]:
            let call = cast[Entry](cast[uint](buffer.entry()) +
              uint(image.offsets[index]))
            call(ctx.addr, input.addr, output.addr, copied.addr)
            for i in 0 ..< 12:
              doAssert output[i] == input[(i + ord(flag == 0)) mod 12]
        for index in [2, 3]:
          let call = cast[Entry](cast[uint](buffer.entry()) +
            uint(image.offsets[index]))
          call(ctx.addr, input.addr, output.addr, copied.addr)
          for i in 0 ..< 12:
            doAssert output[i] == input[i]
            if index == 2:
              doAssert copied[i] == input[i]
          if index == 3:
            var expected = 0'i64
            for i in 0 ..< 12:
              expected += input[i] * (if i mod 2 == 0: 1 else: -1)
            doAssert output[12] == expected
      buffer.release()
echo "ARM extra integer registers preserve branches, memory and calls"
