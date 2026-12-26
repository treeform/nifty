## Differential tests for the bounded, in-process scripting backends.
import std/[strutils, unittest]
import ../src/nifty/[scripting, hotreload]
import ../src/nifty/backend/[irs, memories]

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

    test "every container runs in native scripts with interpreter work":
      const Source = """
object Unit =
  id: int
  hp: 0 .. 100
  x: float32
  z: float32

var units: seq[16, Unit]
var orders: queue[4, 0 .. 99]
var seen: set[0 .. 63]
var stock: table[0 .. 7, 0 .. 1000]
var names: table[4, string[8], 0 .. 9]
var label: string[40]
var trail: seq[int]
var words: seq[string]
var story: string
var frame: 0 .. 1000

proc spawn(id: 0 .. 1000) =
  discard units.push(Unit(id: id, hp: 100, x: 1.5, z: 2.5))
  discard trail.push(id)

proc think() =
  if not orders.push(frame % 100) and orders.len > 0:
    note(orders.pop())
  seen.incl(frame % 64)
  stock.put(frame % 8, frame)
  discard names.put("al", frame % 10)
  names.remove("bo")
  label.clear()
  label.add("tick ")
  label.addNum(frame)
  discard story.copyFrom(label)
  discard words.push(story)
  if units.len > 2:
    let fallen = units.pop()
    note(fallen.id)

thread main() =
  if frame < 1000:
    frame += 1
  spawn(frame)
  think()
  var total = 0
  for unit in units:
    if total < 1000000 and unit.x < 2.0:
      total += unit.hp
  for key in seen:
    note(key)
  for key, amount in stock:
    note(key * 1000 + amount)
  let fits = words.len == frame and trail.len == frame
  echo label, " ", total, " ", orders.len, " ", stock.get(1, 7), " ", fits
  report(story, names.get("al", 0))
"""
      proc exercise(mode: ScriptBackend): tuple[log: seq[string], work: int64] =
        var log: seq[string]
        var host = initHost()
        host.addFunction("note", [IntValue], VoidValue,
          proc(args: openArray[Value]): Value =
            log.add $args[0].asInt()
            Value())
        host.addFunction("report", [StringValue, IntValue], VoidValue,
          proc(args: openArray[Value]): Value =
            log.add args[0].asString() & "/" & $args[1].asInt()
            Value())
        let runtime = initRuntime(compile(Source, host, backend = mode))
        check runtime.backend() == (if mode == AutoScript: HostScript else: mode)
        for pass in 0 ..< 2:
          for tick in 0 ..< 12:
            result.work += runtime.run(proc(text: string) = log.add text).work
            check runtime.getGlobal("label").asString() == "tick " & $(tick + 1)
            runtime.restart()
          # Containers start empty again and owned storage is released.
          runtime.reset()
        result.log = log
      let baseline = exercise(InterpretScript)
      check baseline.log.len > 200
      check exercise(HostScript) == baseline
      check exercise(AutoScript) == baseline

    test "text inputs, results and echo work in native scripts":
      const Source = """
var answer: string
thread main() =
  let text = decorate(greeting)
  discard answer.copyFrom(text)
  echo answer, " ", 1.25, " ", true, " ", -3
"""
      for mode in [InterpretScript, HostScript, AutoScript]:
        var host = initHost()
        host.addData("greeting", "hello")
        host.addFunction("decorate", [StringValue], StringValue,
          proc(args: openArray[Value]): Value =
            value("<" & args[0].asString() & ">"))
        let runtime = initRuntime(compile(Source, host, backend = mode))
        check runtime.backend() == (if mode == AutoScript: HostScript else: mode)
        for greeting in ["hello", "", "a longer greeting"]:
          runtime.setData("greeting", greeting)
          var output = ""
          discard runtime.run(proc(text: string) = output.add text)
          check output == "<" & greeting & "> 1.25 true -3\n"
          check runtime.getGlobal("answer").asString() == "<" & greeting & ">"
          runtime.restart()
        runtime.reset()
        check runtime.getGlobal("greeting").asString() == "a longer greeting"

    test "container work follows the storage an operation touches":
      proc work(capacity: int, mode: ScriptBackend): int64 =
        let source = """
object Unit =
  hp: 0 .. 100
  path: array[32, int]

var units: seq[""" & $capacity & """, Unit]
var orders: queue[""" & $capacity & """, Unit]

proc cycle(unit: var Unit) =
  unit.hp = 9
  discard units.push(unit)
  discard orders.push(unit)
  if units.len > 0:
    discard units.pop()
  if orders.len > 0:
    let first = orders.pop()
    note(first.hp)

thread main() =
  var unit: Unit
  for i in 0 ..< 10:
    cycle(unit)
"""
        var host = initHost()
        host.addFunction("note", 1, proc(args: openArray[int64]): int64 = 0)
        # The callback result is unused by this script.
        let program = compile(source.replace("note(first.hp)",
          "discard note(first.hp)"), host, backend = mode)
        initRuntime(program).run().work
      for mode in [InterpretScript, HostScript]:
        # A roomy container costs no more to use than a small one.
        check work(1024, mode) == work(4, mode)
        check work(4, mode) == work(4, InterpretScript)

    test "a container that exceeds a limit stops native code cleanly":
      const Source = """
var items: seq[int]
var rounds: 0 .. 1000000
proc fill() =
  for i in 0 ..< 1000000:
    if items.push(i) and rounds < 1000000:
      rounds += 1
  after()
thread main() =
  if greedy:
    fill()
  else:
    discard items.push(4)
  after()
"""
      for limited in ["work", "memory"]:
        for mode in [InterpretScript, HostScript]:
          var limits = defaultLimits()
          if limited == "work": limits.maxWork = 20_000
          else:
            limits.maxMemoryBytes = 512 * 1024
            limits.maxWork = 1_000_000_000
          var calls = 0
          var host = initHost()
          host.addData("greedy", true)
          host.addFunction("after", [], VoidValue,
            proc(args: openArray[Value]): Value =
              inc calls
              Value())
          let runtime = initRuntime(compile(Source, host, limits, backend = mode))
          expect ExecutionLimitError: discard runtime.run()
          check calls == 0
          runtime.reset()
          runtime.setData("greedy", false)
          discard runtime.run()
          check calls == 1

    test "hot reload keeps native containers and rebinds their services":
      const Before = """
var items: seq[8, int]
var tally: set[0 .. 63]
proc grow() =
  if items.len < 8:
    items.add(items.len)
thread main() =
  grow()
  tally.incl(items.len)
  echo items.len, " ", tally.len
"""
      let store = newMemoryFileStore()
      store.setFile("main.nifty", Before)
      let hot = initHotProgram("main.nifty", store.provider(),
        initHost(allowImports = true), backend = HostScript)
      let runtime = initRuntime(hot.program)
      var output = ""
      let print = proc(text: string) = output.add text
      discard runtime.run(print)
      # New services ahead of the unchanged routines renumber the old ones.
      store.setFile("main.nifty", Before.replace("proc grow() =",
        "proc first() =\n  tally.incl(40)\n  tally.excl(41)\nproc grow() =")
        .replace("thread main() =", "thread main() =\n  first()"))
      check hot.checkForChanges().changedFiles == 1
      check hot.program.backend() == HostScript
      check hot.syncRuntime(runtime)
      runtime.restart()
      discard runtime.run(print)
      check output == "1 1\n2 3\n"

    test "rejected facilities name the script line that needs them":
      var host = initHost(allowExterns = true)
      proc twice(x: int64): int64 {.cdecl.} = x * 2
      host.allowUnsafeFfi("app", "twice", cast[pointer](twice),
        [Int64Type], [Int64Type])
      const Source = "extern \"app\":\n  proc twice(x: int): int\n" &
        "thread main() =\n  discard 0\n  discard twice(21)\n"
      check compile(Source, host, backend = AutoScript).backend() == InterpretScript
      try:
        discard compile(Source, host, backend = HostScript)
        fail()
      except ScriptError as error:
        check "script.nifty:5: " in error.msg
        check "'twice'" in error.msg

    test "auto uses the interpreter under tight limits":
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
