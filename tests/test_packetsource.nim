## Frontend bridge: normalize a real Nifty scalar helper, then packetize it.
import nifty
import nifty/lowering
import nifty/backend/[irs, irpackets, irinlines, iroptimizations, irinterpreters]
import nifty/backend/[engine, memories, context]

let source = checkedModule("""
func step(x: float32): float32 =
  return x * 0.875 + 0.125
func compute(x: float32): float32 =
  if x < 0.0:
    return step(-x)
  elif x > 2.0:
    return step(x + 1.0)
  return step(step(x))
thread main() =
  discard compute(2.0)
""", "packet-source")
var plan = lowerNative(source)
for i in 0 ..< 3:
  discard plan.module.inlineIr()
  plan.module.optimizeIr()
var scalar = -1
for i, f in plan.module.functions:
  if f.name == "compute": scalar = i
doAssert scalar >= 0
doAssert plan.module.functions[scalar].blocks.len > 1
let packet = plan.module.packetizeFloatFunctions(scalar)
doAssert packet.accepted, packet.reason & "\n" & plan.module.dumpFunction(scalar)
var interpreter = prepareInterpreter(plan.module)
for a in [-8.0'f32, -0.0, 0.0, 1.5, 127.75]:
  for b in [-5.5'f32, 0.0, 4.25, 200.0]:
    let
      low = uint64(cast[uint32](a))
      high = uint64(cast[uint32](b))
      expectedA = interpreter.addr.interpret(scalar, [0'u64, low], nil)[0]
      expectedB = interpreter.addr.interpret(scalar, [0'u64, high], nil)[0]
      actual = interpreter.addr.interpret(packet.entry,
        [0'u64, low or (high shl 32)], nil)[0]
    doAssert actual == (expectedA or (expectedB shl 32))
let scalarMap = plan.module.functions.len
plan.module.functions.add(floatMap(scalar))
let vectorMap = plan.module.functions.len
plan.module.functions.add(floatMap(scalar, packet.entry, MaskedPacketTail))
for target in NativeTarget:
  let image = emitNative(plan.module, target)
  when defined(amd64) or defined(arm64):
    const local = when defined(amd64): Amd64Target else: Arm64Target
    if target != local: continue
    var code = initCodeBuffer(image.bytes)
    defer: code.release()
    type Entry = proc(context, input, output, count: pointer) {.cdecl, raises: [].}
    var
      ctx: RuntimeContext
      input: array[17, float32]
      expected, actual: array[17, uint32]
    for i in 0 ..< input.len: input[i] = float32(i - 8) / 4
    for count in 0'u64 .. 17:
      for index in [scalarMap, vectorMap]:
        let entry = cast[Entry](cast[uint](code.entry()) + uint(image.offsets[index]))
        entry(ctx.addr, input.addr,
          if index == scalarMap: expected.addr else: actual.addr,
          unsafeAddr count)
      doAssert expected == actual
echo "Nifty source helper normalization and packetization passed"
