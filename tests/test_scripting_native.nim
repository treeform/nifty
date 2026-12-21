## Differential tests for the bounded, in-process scripting backends.
import std/unittest
import ../src/nifty/scripting
import ../src/nifty/backend/memories

when NativeSupported:
  const
    HostScript = when Arm64Supported: Arm64Script else: Amd64Script
    OtherScript = when Arm64Supported: Amd64Script else: Arm64Script

  type
    Effect = tuple[tag, work: int64]
    CallbackFailure = object of CatchableError

  suite "Native Nim scripting context":
    test "auto selects the local CPU and preserves scalar callback work":
      const Source = """
var total: int

proc step(tag: int) =
  if permits(tag, active):
    total = applyStep(tag)

thread main() =
  step(3)
  for tag in 0 ..< 6:
    step(tag)
"""
      proc exercise(mode: ScriptBackend): tuple[effects: seq[Effect], work, total: int64] =
        var runtime: Runtime
        var effects: seq[Effect]
        var host = initHost()
        host.addData("active", true)
        host.addFunction("permits", [IntValue, BoolValue], BoolValue,
          proc(args: openArray[Value]): Value =
            value(args[1].asBool() and args[0].asInt() mod 2 == 1), workUnits = 7)
        host.addInt32Function("applyStep", 1, proc(args: openArray[int32]): int32 =
          effects.add((args[0].int64, runtime.workUsed()))
          runtime.chargeWork(6)
          args[0] * 2, workUnits = 9)
        let program = compile(Source, host, backend = mode)
        runtime = initRuntime(program)
        let expectMode = if mode == AutoScript: HostScript else: mode
        check program.backend() == expectMode
        check runtime.backend() == expectMode
        let stats = runtime.run()
        check runtime.workUsed() == stats.work
        result = (effects, stats.work, runtime.getGlobal("total").asInt())
      let baseline = exercise(InterpretScript)
      check baseline.effects.len == 4
      check baseline.total == 10
      check exercise(AutoScript) == baseline
      check exercise(HostScript) == baseline
      expect ScriptError: discard compile("thread main() =\n  discard 0\n", backend = OtherScript)

    test "an exhausted inner routine preserves earlier effects and skips all following ones":
      const Source = """
proc spendTurn() =
  for index in 0 ..< 1000000:
    discard index
  store(2)

thread main() =
  store(1)
  if expensive:
    spendTurn()
  store(3)
"""
      proc exercise(mode: ScriptBackend): tuple[effects: seq[Effect], failedWork, recoveredWork: int64] =
        var runtime: Runtime
        var effects: seq[Effect]
        var host = initHost()
        host.addData("expensive", true)
        host.addFunction("store", [IntValue], VoidValue, proc(args: openArray[Value]): Value =
          effects.add((args[0].asInt(), runtime.workUsed()))
          Value(), workUnits = 8)
        var limits = defaultLimits()
        limits.maxWork = 100
        let program = compile(Source, host, limits, backend = mode)
        runtime = initRuntime(program)
        check runtime.backend() == (if mode == AutoScript: HostScript else: mode)
        expect ExecutionLimitError: discard runtime.run()
        check effects.len == 1
        check effects[0].tag == 1
        let failedWork = runtime.workUsed()
        check failedWork == limits.maxWork
        expect ScriptError: runtime.restart()
        runtime.reset()
        check runtime.workUsed() == 0
        runtime.setData(program.inputId("expensive"), false)
        let recovered = runtime.run()
        check effects.len == 3
        check effects[1].tag == 1
        check effects[2].tag == 3
        (effects, failedWork, recovered.work)
      check exercise(AutoScript) == exercise(InterpretScript)

    test "an unaffordable byte charge leaves its remaining work unspent":
      const Source = """
proc clearScratch() =
  var scratch: array[128, int]
  scratch[7] = notify(2)
  discard notify(scratch[7])

thread main() =
  discard notify(1)
  clearScratch()
  discard notify(3)
"""
      proc exercise(mode: ScriptBackend): int64 =
        var effects: seq[int64]
        var host = initHost()
        host.addFunction("notify", 1, proc(args: openArray[int64]): int64 =
          effects.add(args[0])
          args[0])
        var limits = defaultLimits()
        limits.maxWork = 100
        let runtime = initRuntime(compile(Source, host, limits, backend = mode))
        check runtime.backend() == (if mode == AutoScript: HostScript else: mode)
        expect ExecutionLimitError: discard runtime.run()
        check effects == @[1'i64]
        check runtime.workUsed() > 0
        check runtime.workUsed() < limits.maxWork
        runtime.workUsed()
      check exercise(AutoScript) == exercise(InterpretScript)

    test "a nested callback exception unwinds without further guest effects":
      const Source = """
proc inner() =
  signal(2)
  signal(3)

proc outer() =
  inner()
  signal(4)

thread main() =
  signal(1)
  outer()
  signal(5)
"""
      proc exercise(mode: ScriptBackend): tuple[effects: seq[Effect], failedWork, recoveredWork: int64] =
        var runtime: Runtime
        var effects: seq[Effect]
        var host = initHost()
        var throw = true
        host.addFunction("signal", [IntValue], VoidValue, proc(args: openArray[Value]): Value =
          let tag = args[0].asInt()
          effects.add((tag, runtime.workUsed()))
          runtime.chargeWork(11)
          if throw and tag == 2:
            raise newException(CallbackFailure, "nested callback")
          Value(), workUnits = 17)
        runtime = initRuntime(compile(Source, host, backend = mode))
        check runtime.backend() == (if mode == AutoScript: HostScript else: mode)
        try:
          discard runtime.run()
          fail()
        except CallbackFailure as error:
          check error.msg == "nested callback"
        check effects.len == 2
        check effects[0].tag == 1
        check effects[1].tag == 2
        let failedWork = runtime.workUsed()
        check failedWork == effects[1].work + 11
        expect ScriptError: discard runtime.run()
        runtime.reset()
        throw = false
        let recovered = runtime.run()
        check effects.len == 7
        for i in 0 ..< 5: check effects[i + 2].tag == i + 1
        (effects, failedWork, recovered.work)
      check exercise(AutoScript) == exercise(InterpretScript)

    test "scalar floats cross native callbacks with interpreter-equivalent work":
      const source = """
object Tint =
  x: float64
  y: float64
  z: float64

var total: float64
proc paint(v: Tint) =
  total = submit(7, v.x, v.y, v.z, true)

thread main() =
  let x = float32(weight)
  paint(Tint(float64(x * x), weight / 4.0, float64(ticks) / 1000.0))
"""
      proc exercise(mode: ScriptBackend): tuple[values: seq[float64], work: int64] =
        var host = initHost()
        host.addData("weight", 1.25)
        host.addData("ticks", 750)
        var seen: seq[float64]
        host.addFunction("submit", [IntValue, FloatValue, FloatValue, FloatValue, BoolValue],
          FloatValue, proc(args: openArray[Value]): Value =
            doAssert args[0].asInt == 7 and args[4].asBool
            for i in 1..3: seen.add args[i].asFloat
            value(seen[0] + seen[1] + seen[2]), workUnits = 9)
        let runtime = initRuntime(compile(source, host, backend = mode))
        if mode != InterpretScript: check runtime.backend == HostScript
        let stats = runtime.run()
        seen.add runtime.getGlobal("total").asFloat
        (seen, stats.work)
      let expected = exercise(InterpretScript)
      check expected.values == @[1.5625, 0.3125, 0.75, 2.625]
      check exercise(HostScript) == expected
      check exercise(AutoScript) == expected

    test "auto uses the interpreter for unsupported capabilities and tight limits":
      for source in ["thread main() =\n  echo \"hello\"\n",
          "thread main() =\n  var text: string\n  discard text.reserve(64)\n"]:
        check compile(source, backend = AutoScript).backend() == InterpretScript
        expect ScriptError: discard compile(source, backend = HostScript)
      var limits = defaultLimits()
      limits.maxCallDepth = 1
      const Nested = "proc helper() =\n  discard 0\nthread main() =\n  helper()\n"
      let deep = initRuntime(compile(Nested, limits = limits, backend = AutoScript))
      check deep.backend() == InterpretScript
      expect ExecutionLimitError: discard deep.run()
      limits = defaultLimits()
      limits.maxAllocations = 1
      limits.maxMemoryBytes = 1152
      let shallow = initRuntime(compile("thread main() =\n  discard 0\n",
        limits = limits, backend = AutoScript))
      check shallow.backend() == InterpretScript
      expect ExecutionLimitError: discard shallow.run()
else:
  test "auto uses the interpreter without a local native backend":
    const Source = "thread main() =\n  discard 0\n"
    let program = compile(Source, backend = AutoScript)
    check program.backend() == InterpretScript
    discard initRuntime(program).run()
    expect ScriptError: discard compile(Source, backend = Arm64Script)
    expect ScriptError: discard compile(Source, backend = Amd64Script)
