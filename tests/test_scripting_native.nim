## Differential tests for the bounded, in-process scripting backends.
import std/[importutils, strutils, unittest]
import ../src/nifty/[scripting, hotreload, interpreterffi, threadstacks]
import ../src/nifty/backend/[irs, memories]

when NativeSupported:
  const
    HostScript = when Arm64Supported: Arm64Script else: Amd64Script
    OtherScript = when Arm64Supported: Amd64Script else: Arm64Script

  type
    Effect = tuple[tag, work: int64]
    CallbackFailure = object of CatchableError

  suite "Native Nim scripting context":
    test "integer dispatch preserves wide arguments, failures and recovery":
      for mode in [InterpretScript, HostScript]:
        for narrow in [false, true]:
          for arity in [0, 1, 8, 9, 60]:
            let low = if narrow: int32.low.int64 else: int64.low
            let high = if narrow: int32.high.int64 else: int64.high
            var host = initHost()
            host.addData("low", low)
            host.addData("high", high)
            var seen: seq[int64]
            var throws = false
            var calls = 0
            if narrow:
              host.addInt32Function("sample", arity,
                proc(args: openArray[int32]): int32 =
                  inc calls
                  seen.setLen(0)
                  for item in args: seen.add(item.int64)
                  if throws: raise newException(CallbackFailure, "integer failure")
                  int32.high)
            else:
              host.addFunction("sample", arity,
                proc(args: openArray[int64]): int64 =
                  inc calls
                  seen = @args
                  if throws: raise newException(CallbackFailure, "integer failure")
                  int64.high)
            var arguments: seq[string]
            var expected: seq[int64]
            for i in 0 ..< arity:
              arguments.add(if i mod 2 == 0: "low" else: "high")
              expected.add(if i mod 2 == 0: low else: high)
            let source = "var answer: int\nthread main() =\n  answer = sample(" &
              arguments.join(", ") & ")\n"
            let runtime = initRuntime(compile(source, host, backend = mode))
            for _ in 0 ..< 2:
              discard runtime.run()
              check runtime.getGlobal("answer").asInt == high
              check seen == expected
              check runtime.getGlobal("host.low").asInt == low
              runtime.restart()
            throws = true
            expect CallbackFailure: discard runtime.run()
            check calls == 3
            throws = false
            runtime.reset()
            if narrow and arity > 0:
              for invalid in [int32.low.int64 - 1, int32.high.int64 + 1]:
                runtime.setData("low", invalid)
                expect ScriptError: discard runtime.run()
                check calls == 3
                runtime.reset()
              runtime.setData("low", low)
            discard runtime.run()
            check calls == 4
            check seen == expected
            check runtime.getGlobal("answer").asInt == high

    test "hot reload rebinds integer and general callback services":
      for mode in [InterpretScript, HostScript]:
        var host = initHost(allowImports = true)
        host.addFunction("wide", 1, proc(args: openArray[int64]): int64 = args[0] + 10)
        host.addInt32Function("narrow", 1,
          proc(args: openArray[int32]): int32 = args[0] * 2)
        host.addFunction("text", [IntValue], StringValue,
          proc(args: openArray[Value]): Value = value($args[0].asInt))
        const Before = """
var items: seq[8, int]
var answer: int
proc step() =
  if items.len < 8: items.add(3)
  answer = wide(narrow(items.len))
thread main() =
  step()
  echo text(answer)
"""
        let store = newMemoryFileStore()
        store.setFile("main.nifty", Before)
        let hot = initHotProgram("main.nifty", store.provider(), host, backend = mode)
        let runtime = initRuntime(hot.program)
        var output = ""
        let print = proc(text: string) = output.add text
        discard runtime.run(print)
        store.setFile("main.nifty", Before.replace("proc step() =",
          "proc first() =\n  items.clear()\n  items.add(7)\nproc step() =")
          .replace("thread main() =", "thread main() =\n  first()")
          .replace("wide(narrow(items.len))", "narrow(wide(items.len))"))
        check hot.checkForChanges().changedFiles == 1
        check hot.syncRuntime(runtime)
        runtime.restart()
        discard runtime.run(print)
        check output == "12\n24\n"

    test "callbacks can release the caller's runtime during an invocation":
      for mode in [InterpretScript, HostScript]:
        for throws in [false, true]:
          var owner: Runtime
          var effects: seq[int64]
          var host = initHost()
          host.addFunction("releaseOwner", 0, proc(args: openArray[int64]): int64 =
            owner = nil
            GC_fullCollect()
            effects.add(1)
            if throws: raise newException(CallbackFailure, "released owner")
            42)
          host.addFunction("observe", 1, proc(args: openArray[int64]): int64 =
            effects.add(args[0])
            GC_fullCollect()
            0)
          owner = initRuntime(compile("""
var answer: int
thread main() =
  answer = releaseOwner()
  discard observe(answer)
""", host, backend = mode))
          var caught = false
          try:
            let stats = owner.run()
            check stats.peakMemoryBytes > 0
          except CallbackFailure as error:
            caught = true
            check error.msg == "released owner"
          check owner == nil
          check caught == throws
          check effects == (if throws: @[1'i64] else: @[1'i64, 42])
          GC_fullCollect()

    test "auto selects the local CPU and preserves scalar callbacks":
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

    test "finite loops complete despite legacy work limits":
      const Source = """
var total: int
thread main() =
  for index in 0 ..< turns:
    total = index
  done()
"""
      for mode in [InterpretScript, HostScript, AutoScript]:
        var calls = 0
        var host = initHost()
        host.addData("turns", 1_000_000)
        host.addFunction("done", [], VoidValue,
          proc(args: openArray[Value]): Value =
            inc calls
            Value(), workUnits = int64.high)
        var limits = defaultLimits()
        limits.maxWork = 1
        let runtime = initRuntime(compile(Source, host, limits, backend = mode))
        check runtime.run().work == 0
        check runtime.getGlobal("total").asInt() == 999_999
        check calls == 1
        runtime.restart()
        runtime.setData("turns", 4)
        check runtime.run().work == 0
        check runtime.getGlobal("total").asInt() == 3
        check calls == 2

    test "stores, branches and loops preserve callback observations":
      const Source = """
type Cell = 0 .. 100
var path: bool
var endOfTrail: 3 .. 8
var trail: array[16, Cell]

proc fill() =
  trail[0] = 10
  trail[1] = 20
  if path: trail[2] = 30
  else: trail[2] = 40
  for index in 3 ..< endOfTrail:
    trail[index] = index
  observe(trail[0] + trail[1] + trail[2])
  trail[8] = 50
  trail[9] = 60

thread main() =
  drain()
  var scratch: array[16, Cell]
  scratch[0] = 7
  trail = scratch
  observe(trail[0])
  fill()
  trail[10] = 70
  observe(trail[8] + trail[9] + trail[10])
"""
      type Outcome = tuple[failed: bool, work: int64, effects: seq[Effect]]
      proc exercise(mode: ScriptBackend): seq[Outcome] =
        var runtime: Runtime
        var effects: seq[Effect]
        var limits = defaultLimits()
        limits.maxWork = 20_000
        var host = initHost()
        host.addFunction("drain", [], VoidValue,
          proc(args: openArray[Value]): Value =
            runtime.chargeWork(int64.high)
            Value())
        host.addFunction("observe", [IntValue], VoidValue,
          proc(args: openArray[Value]): Value =
            effects.add((args[0].asInt(), runtime.workUsed()))
            runtime.chargeWork(7)
            Value(), workUnits = 5)
        runtime = initRuntime(compile(Source, host, limits, backend = mode))
        check runtime.backend() == mode
        for path in [false, true]:
          for ending in [3, 5, 8]:
            effects = @[]
            runtime.reset()
            runtime.setGlobal("path", path)
            runtime.setGlobal("endOfTrail", ending)
            var failed = false
            try: discard runtime.run()
            except ExecutionLimitError: failed = true
            result.add((failed, runtime.workUsed(), effects))
        check not result[0].failed
        check not result[^1].failed
        check result[^1].effects.len == 3
      check exercise(HostScript) == exercise(InterpretScript)

    test "byte operations complete without work charges":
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
        discard runtime.run()
        check effects == @[1'i64, 2, 2, 3]
        check runtime.workUsed() == 0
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
        check failedWork == 0
        expect ScriptError: discard runtime.run()
        runtime.reset()
        throw = false
        let recovered = runtime.run()
        check effects.len == 7
        for i in 0 ..< 5: check effects[i + 2].tag == i + 1
        (effects, failedWork, recovered.work)
      check exercise(AutoScript) == exercise(InterpretScript)

    test "scalar floats cross native callbacks unchanged":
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

    test "every container matches the interpreter across restart and reset":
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

    test "container values do not depend on reserved capacity":
      proc exercise(capacity: int, mode: ScriptBackend): seq[int64] =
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
        var seen: seq[int64]
        host.addFunction("note", 1, proc(args: openArray[int64]): int64 =
          seen.add(args[0])
          0)
        # The callback result is unused by this script.
        let program = compile(source.replace("note(first.hp)",
          "discard note(first.hp)"), host, backend = mode)
        discard initRuntime(program).run()
        seen
      for mode in [InterpretScript, HostScript]:
        check exercise(1024, mode) == exercise(4, mode)
        check exercise(4, mode) == @[9'i64, 9, 9, 9, 9, 9, 9, 9, 9, 9]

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
      for mode in [InterpretScript, HostScript]:
        var limits = defaultLimits()
        limits.maxMemoryBytes = 512 * 1024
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

    test "native scripts call enabled extern routines directly":
      const Source = """
extern "app":
  proc blend(a: int, b: float64, c: float32, d: int8, e: int32, f: int64, g: float64, h: uint8): float64
  proc bump(value: var int32)
  proc measure(text: string boundedBy count, count: int64): int64
  proc negative(x: int32): int32

var total: float64
var count: int32
var length: int64
thread main() =
  total = blend(1, 2.5, 0.5, 1, -7, 100, 0.25, 200)
  bump(count)
  bump(count)
  let text: string[8] = "hello"
  length = measure(text, 5)
  echo negative(5), " ", count
"""
      proc blend(a: int64, b: float64, c: float32, d: int8, e: int32,
          f: int64, g: float64, h: uint8): float64 {.cdecl.} =
        float64(a) + b + float64(c) + float64(d) + float64(e) +
          float64(f) + g + float64(h)
      proc bump(value: ptr int32) {.cdecl.} = value[] += 21
      proc measure(text: pointer, count: int64): int64 {.cdecl.} =
        for i in 0 ..< count:
          result += int64(cast[ptr UncheckedArray[byte]](text)[i])
      proc negative(x: int32): int32 {.cdecl.} = -x
      proc positive(x: int32): int32 {.cdecl.} = x
      proc host(sign: pointer): Host =
        result = initHost(allowExterns = true)
        result.allowUnsafeFfi("app", "blend", cast[pointer](blend),
          [Int64Type, Float64Type, Float32Type, Int8Type, Int32Type, Int64Type,
            Float64Type, UInt8Type], [Float64Type])
        result.allowUnsafeFfi("app", "bump", cast[pointer](bump), [AddressType], [])
        result.allowUnsafeFfi("app", "measure", cast[pointer](measure),
          [AddressType, Int64Type], [Int64Type])
        result.allowUnsafeFfi("app", "negative", sign, [Int32Type], [Int32Type])
      proc exercise(mode: ScriptBackend): tuple[output: string, work: int64] =
        let program = compile(Source, host(cast[pointer](negative)), backend = mode)
        check program.backend() == (if mode == AutoScript: HostScript else: mode)
        let runtime = initRuntime(program)
        var output = ""
        let print = proc(text: string) = output.add text
        result.work = runtime.run(print).work
        check runtime.getGlobal("total").asFloat() == 298.25
        check runtime.getGlobal("length").asInt() == 532
        check runtime.getGlobal("count").asInt() == 42
        # Another runtime may grant a different address for the same routine.
        let other = initRuntime(program, host(cast[pointer](positive)))
        discard other.run(print)
        result.output = output
      let native = exercise(HostScript)
      check native.output == "-5 42\n5 42\n"
      check exercise(AutoScript) == native
      if foreignAvailable(): check exercise(InterpretScript) == native
      expect ScriptError:
        let revoked = compile(Source, host(cast[pointer](negative)), backend = HostScript)
        discard initRuntime(revoked, initHost(allowExterns = true))

    test "limits stop native scripts exactly where they stop the interpreter":
      const Source = """
var path: 0 .. 3
var trail: array[8, int]

proc leaf(x: int): int =
  var scratch: array[64, int]
  scratch[3] = x
  note(1)
  return scratch[3]

proc middle(x: int): int =
  note(2)
  let first = leaf(x)
  return first % 100 + leaf(first) % 100

proc deep(x: int): int =
  let half = middle(x)
  trail[1] = half
  return half

thread main() =
  note(0)
  if path == 1:
    trail[0] = leaf(4)
  if path == 2:
    trail[0] = deep(5)
  note(9)
  echo trail[0], " ", trail[1]
"""
      type Result = tuple[log, error: string, work, peak: int64]
      proc exercise(mode: ScriptBackend, limits: Limits, path: int): Result =
        var log = ""
        var host = initHost()
        host.addFunction("note", [IntValue], VoidValue,
          proc(args: openArray[Value]): Value =
            log.add $args[0].asInt()
            Value())
        let program = compile(Source, host, limits, backend = mode)
        check program.backend() == mode
        var runtime: Runtime
        try: runtime = initRuntime(program)
        except ExecutionLimitError as error: return (log, error.msg, 0'i64, 0'i64)
        proc attempt(path: int): Result =
          log = ""
          runtime.setGlobal("path", path)
          try:
            let stats = runtime.run(proc(text: string) = log.add text)
            result.peak = stats.peakMemoryBytes
          except ExecutionLimitError as error: result.error = error.msg
          result.log = log
          result.work = runtime.workUsed()
        result = attempt(path)
        # A refused call returns all of its logical memory and depth.
        for i in 0 ..< 3:
          runtime.reset()
          let again = attempt(path)
          check again == result
      var stopped, finished = 0
      template compare(limits: Limits, samePeak: bool) =
        for path in 0 .. 2:
          var expected = exercise(InterpretScript, limits, path)
          var actual = exercise(HostScript, limits, path)
          if not samePeak:
            expected.peak = 0
            actual.peak = 0
          check actual == expected
          if expected.error.len > 0: inc stopped else: inc finished
      for depth in 1 .. 6:
        var limits = defaultLimits()
        limits.maxCallDepth = depth
        # Unguarded programs reserve their deepest call chain up front.
        compare(limits, samePeak = depth < 4)
      for memory in countup(1000, 9000, 40):
        var limits = defaultLimits()
        limits.maxAllocations = 8
        limits.maxMemoryBytes = memory
        compare(limits, samePeak = false)
      check stopped > 100
      check finished > 100

    test "large native frames run when the thread has room":
      privateAccess(Program)
      var source = ""
      const Count = 2500
      for i in 0 ..< Count: source.add "var g" & $i & ": 0 .. 9\n"
      source.add "proc fill() =\n"
      for i in 0 ..< Count: source.add "  g" & $i & " = 3\n"
      source.add "proc tally() =\n  var sum: 0 .. 1000000\n"
      for i in 0 ..< Count:
        source.add "  if g" & $i & " > 2 and sum < 1000000: sum += 1\n"
      source.add "  echo sum\nthread main() =\n  fill()\n  tally()\n"
      let strict = compile(source, backend = HostScript)
      let relaxed = compile(source, backend = AutoScript)
      # Keep a conservative stack bound so this guard test does not depend
      # on spills that better block layout/register allocation can eliminate.
      # Guest arrays live in the runtime arena, not on the machine stack.
      for program in [strict, relaxed]:
        program.nativeStackBytes = max(program.nativeStackBytes, 128 * 1024)
      proc output(program: Program): string =
        var text = ""
        discard initRuntime(program).run(proc(part: string) = text.add part)
        text
      check output(strict) == "2500\n"
      # A cramped thread reports the shortage, or interprets under AutoScript.
      proc consume(depth: int, program: Program): string =
        var padding {.volatile.}: array[4096, byte]
        padding[depth mod 4096] = 1
        if remainingStack() < 200 * 1024: return output(program)
        result = consume(depth + 1, program)
        padding[0] = byte(result.len and 1)
      check consume(0, relaxed) == "2500\n"
      try:
        discard consume(0, strict)
        fail()
      except ExecutionLimitError as error:
        check "KB of stack" in error.msg

    test "auto keeps the native backend under tight limits":
      var limits = defaultLimits()
      limits.maxCallDepth = 1
      const Nested = "proc helper() =\n  discard 0\nthread main() =\n  helper()\n"
      let deep = initRuntime(compile(Nested, limits = limits, backend = AutoScript))
      check deep.backend() == HostScript
      expect ExecutionLimitError: discard deep.run()
      limits = defaultLimits()
      limits.maxAllocations = 1
      limits.maxMemoryBytes = 1152
      let shallow = initRuntime(compile("thread main() =\n  discard 0\n",
        limits = limits, backend = AutoScript))
      check shallow.backend() == HostScript
      expect ExecutionLimitError: discard shallow.run()
else:
  test "auto uses the interpreter without a local native backend":
    const Source = "thread main() =\n  discard 0\n"
    let program = compile(Source, backend = AutoScript)
    check program.backend() == InterpretScript
    discard initRuntime(program).run()
    expect ScriptError: discard compile(Source, backend = Arm64Script)
    expect ScriptError: discard compile(Source, backend = Amd64Script)
