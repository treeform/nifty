## Masked normalization preserves full-width input reads and callback failures.
import nifty/scripting
import nifty/backend/memories

when NativeSupported:
  const Native = when Arm64Supported: Arm64Script else: Amd64Script
  const Source = """
type Hash = 0 .. 4294967295
var number: int
var h: Hash
var answer: Hash

proc word(n: int): Hash =
  record(n)
  if n >= 0 and n <= 4294967295: return n
  if n < 0 and n >= -4294967295: return n + 4294967296
  let r = n % 4294967296
  if r < 0: return r + 4294967296
  return r

thread main() =
  answer = (h * 33 + word(number)) % 4294967296
  record(answer)
"""
  type Observation = tuple[events: seq[int64], error: string, answer: int64]
  var inputs = @[int64.low, int64.low + 1, -4294967297'i64,
    -4294967296, -4294967295, -1, 0, 1, 4294967295, 4294967296,
    4294967297, int64.high - 1, int64.high]
  var random = 0x7b3e51a2'u64
  for i in 0 ..< 128:
    random = random * 6364136223846793005'u64 + 1442695040888963407'u64
    inputs.add(cast[int64](random))
  var checks, completed, failed: int
  for depth in [1, 2, 8]:
    var limits = defaultLimits()
    limits.maxCallDepth = depth
    limits.maxWork = 1
    var reference: seq[Observation]
    for backend in [InterpretScript, Native]:
      var events: seq[int64]
      var failAt: int
      var host = initHost()
      host.addFunction("record", [IntValue], VoidValue,
        proc(args: openArray[Value]): Value =
          if events.len == failAt:
            raise newException(ValueError, "record failed")
          events.add(args[0].asInt())
          Value())
      let runtime = initRuntime(compile(Source, host, limits, backend = backend))
      var index = 0
      for n in inputs:
        for h in [0'i64, 4294967295]:
          for boundary in [0, 1, 2, 99]:
            runtime.reset()
            runtime.setGlobal("number", n)
            runtime.setGlobal("h", h)
            events.setLen(0)
            failAt = boundary
            var actual: Observation
            try:
              doAssert runtime.run().work == 0
            except CatchableError as error:
              actual.error = error.msg
            actual.events = events
            if actual.error.len == 0:
              actual.answer = runtime.getGlobal("answer").asInt()
              doAssert actual.answer == int64((uint64(h) * 33 +
                (cast[uint64](n) and 0xffffffff'u64)) and 0xffffffff'u64)
            if backend == InterpretScript:
              reference.add(actual)
            else:
              doAssert actual == reference[index]
              if actual.error.len == 0: inc completed else: inc failed
              inc checks
            inc index
  doAssert completed > 0 and failed > 0
  echo "Sandbox masked normalization cases: ", checks
