## Private mixed arguments preserve values, callback errors and depth boundaries.
import nifty/scripting
import nifty/backend/memories

when NativeSupported:
  const Native = when Arm64Supported: Arm64Script else: Amd64Script
  const Source = """
object Pair =
  x: -100 .. 100
  y: float32

var seed: -10 .. 10
var total: int

func score(p: Pair, bias: 0 .. 4, scale: float32): -200 .. 200 =
  if p.y > scale and p.y < 0.9:
    return p.x + bias
  return p.x - bias

proc visit(p: Pair, bias: 0 .. 4): -400 .. 400 =
  let first = score(p, bias, 0.25)
  recordStep(first, float64(p.y))
  return first + score(p, bias, 0.75)

thread main() =
  for index in 0 ..< 4:
    let pair = Pair(seed + index, float32(index) / 4.0)
    total = visit(pair, index)
    recordStep(total, float64(pair.y))
"""
  type
    Event = tuple[number: int64, fraction: float64]
    Result = tuple[events: seq[Event], error: string, total: int64]
  var checks, stopped, completed = 0
  for depth in [2, 8]:
    var limits = defaultLimits()
    limits.maxCallDepth = depth
    limits.maxWork = 1
    var expected: seq[Result]
    for mode in [InterpretScript, Native]:
      var runtime: Runtime
      var events: seq[Event]
      var failAfter: int
      var host = initHost()
      host.addFunction("recordStep", [IntValue, FloatValue], VoidValue,
        proc(args: openArray[Value]): Value =
          if events.len == failAfter:
            raise newException(ValueError, "callback stopped")
          events.add((args[0].asInt(), args[1].asFloat()))
          Value(), workUnits = 3)
      let program = compile(Source, host, limits, backend = mode)
      runtime = initRuntime(program)
      var index = 0
      for seed in [-7'i64, 5]:
        for boundary in 0 .. 8:
          runtime.reset()
          runtime.setGlobal("seed", seed)
          events.setLen(0)
          failAfter = boundary
          var actual: Result
          try: discard runtime.run()
          except CatchableError as error: actual.error = error.msg
          actual.events = events
          if actual.error.len == 0:
            actual.total = runtime.getGlobal("total").asInt()
          if mode == InterpretScript:
            expected.add(actual)
          else:
            doAssert actual == expected[index], "depth " & $depth &
              " seed " & $seed & " callback boundary " & $boundary
            if actual.error.len == 0: inc completed else: inc stopped
            inc checks
          inc index
  doAssert stopped > 0 and completed > 0
  echo "Private mixed arguments preserve ", checks, " callback/depth/branch cases"
