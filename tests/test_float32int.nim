## Float32 saturation must not widen the IR or change exceptional values.
import std/[math, random]
import nifty
import nifty/[lowering, nativefiles]
import nifty/backend/[engine, memories, context, irinterpreters]

let source = checkedModule("""
proc convert(x: float32): int =
  return x.toInt
thread main() =
  discard convert(0.0)
""", "float32-int")
let raw = lowerNative(source)
var index = -1
for i, f in raw.module.functions:
  if f.name == "convert": index = i
doAssert index >= 0
for value in raw.module.functions[index].values:
  doAssert value.valueType != Float64Type

var inputs = @[0'u32, 0x80000000'u32, 1'u32, 0x80000001'u32,
  0x3fc00000'u32, 0xbfc00000'u32, 0x5effffff'u32, 0x5f000000'u32,
  0x5f000001'u32, 0xdeffffff'u32, 0xdf000000'u32, 0xdf000001'u32,
  0x7f800000'u32, 0xff800000'u32, 0x7fc01234'u32, 0xffc01234'u32,
  0x7f801234'u32, 0xff801234'u32]
var rng = initRand(486219)
for i in 0 ..< 2000: inputs.add(uint32(rng.next() and 0xffffffff'u64))
proc expected(bits: uint32): int64 =
  let value = float64(cast[float32](bits))
  if value != value: 0'i64
  elif value >= 9223372036854775808.0: high(int64)
  elif value <= -9223372036854775808.0: low(int64)
  else: int64(trunc(value))

for optimize in [false, true]:
  # Keep the checked function's storage ABI so both execution engines can
  # compare the same runtime inputs; private helpers may still be optimized.
  var plan = raw
  plan.module.functions[index].directOnly = false
  if optimize: plan = optimizeNative(plan)
  var interpreted = prepareInterpreter(plan.module)
  var ctx: RuntimeContext
  for bits in inputs:
    var output: int64
    discard interpreted.addr.interpret(index,
      [cast[uint64](ctx.addr), cast[uint64](unsafeAddr bits),
        cast[uint64](output.addr), 0'u64], nil)
    doAssert output == expected(bits)
  for target in NativeTarget:
    let image = emitNative(plan.module, target)
    when defined(amd64) or defined(arm64):
      const local = when defined(amd64): Amd64Target else: Arm64Target
      if target != local: continue
      var code = initCodeBuffer(image.bytes)
      defer: code.release()
      type Entry = proc(context, arguments, output, arena: pointer) {.cdecl, raises: [].}
      let entry = cast[Entry](cast[uint](code.entry()) + uint(image.offsets[index]))
      for bits in inputs:
        var output: int64
        entry(ctx.addr, unsafeAddr bits, output.addr, nil)
        doAssert output == expected(bits), "float32 payload=" & $bits
echo "Float32 toInt boundaries, NaNs and 2000 random payloads passed"
