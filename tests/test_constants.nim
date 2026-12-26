## Constant tables and starting values in embedded scripts: size, reset,
## restart, and hot reload. Language behavior is covered by golden fixtures.
import std/[strutils, times]
import ../src/nifty/[scripting, hotreload]

const Backends = when defined(arm64) or defined(amd64): @[InterpretScript, AutoScript]
  else: @[InterpretScript]

proc output(runtime: Runtime): string =
  ## Runs one invocation and returns everything it echoed.
  var text = ""
  discard runtime.run(proc(part: string) = text.add part)
  text.strip()

block largeTable:
  const Rows = 5000
  var source = "object Town =\n  name: string[12]\n  x, y: float64\n" &
    "  size: 1 .. 9\n  port: bool\n  roads: array[2, int]\n\n" &
    "const Towns: array[" & $Rows & ", Town] = [\n"
  for i in 0 ..< Rows:
    source.add "  Town(\"town" & $i & "\", " & $i & ".5, -" & $i & ".25, " &
      $(1 + i mod 9) & ", " & (if i mod 2 == 0: "true" else: "false") &
      ", [" & $i & ", " & $(-i) & "]),\n"
  source.add "]\n\nthread main() =\n  var sum = 0.0\n" &
    "  for i in 0 ..< " & $Rows & ":\n    sum += Towns[i].x + Towns[i].y\n" &
    "  echo sum, \" \", Towns[4999].name, \" \", Towns[4999].roads[1]\n"
  let limits = block:
    var limits = defaultLimits()
    limits.maxCodeInstructions = 500 # Rows must not become instructions.
    limits
  var work: seq[int64]
  for backend in Backends:
    let start = cpuTime()
    let runtime = initRuntime(compile(source, limits = limits, backend = backend))
    echo "large table compiled in ", formatFloat(cpuTime() - start, ffDecimal, 3), " s"
    doAssert runtime.output() == "1250 town4999 -4999"
    work.add runtime.workUsed()
  doAssert work[0] == work[^1]

block resetAndRestart:
  const Source = """
const Bonus = [1, 2, 3]
var hp: 1 .. 100 = 40
var name: string[8] = "Ada"
var visits: 0 .. 1000

proc step() =
  if hp < 90:
    hp += Bonus[2]
  if visits < 100:
    visits += 1
  name = "Bo"

thread main() =
  echo hp, " ", name, " ", visits, " ", Bonus[0]
  step()
"""
  for backend in Backends:
    let runtime = initRuntime(compile(Source, backend = backend))
    doAssert runtime.output() == "40 Ada 0 1"
    runtime.restart()
    doAssert runtime.output() == "43 Bo 1 1"
    runtime.reset()
    doAssert runtime.getGlobal("hp").asInt() == 40
    doAssert runtime.getGlobal("name").asString() == "Ada"
    doAssert runtime.output() == "40 Ada 0 1"
    # Constants are not host-visible variables.
    doAssertRaises(ScriptError):
      discard runtime.getGlobal("Bonus")

block unusedTables:
  let program = compile("const A = [1, 2]\nthread main() =\n  echo 1\n")
  doAssert initRuntime(program).output() == "1"

block hotReload:
  const Source = """
const Scale = 1.5
const Next = Scale * 2.0
const Bonus = [1, 2, 3]
var hp: 1 .. 100 = 40

func bonus(): int =
  const Extra = [7, 8]
  return Bonus[0] + Extra[0]

proc step() =
  if hp < 90:
    hp += 5

thread main() =
  step()
  echo hp, " ", bonus(), " ", Next
"""
  for backend in Backends:
    let store = newMemoryFileStore()
    var source = Source
    store.setFile("main.nifty", source)
    let hot = initHotProgram("main.nifty", store.provider(), backend = backend)
    let runtime = initRuntime(hot.program)
    doAssert runtime.output() == "45 8 3"
    proc edit(before, after: string): ReloadStats =
      doAssert before in source
      source = source.replace(before, after)
      store.setFile("main.nifty", source)
      result = hot.checkForChanges()
      doAssert hot.syncRuntime(runtime)
      runtime.restart()
    # Every edit below keeps the live hp.
    let scalar = edit("Scale = 1.5", "Scale = 2.0")
    doAssert not scalar.fullRecompile
    doAssert runtime.output() == "50 8 4"
    discard edit("Bonus = [1, 2, 3]", "Bonus = [10, 2, 3]")
    doAssert runtime.output() == "55 17 4"
    # New rows move only constants.
    discard edit("Bonus = [10, 2, 3]", "Bonus = [20, 2, 3, 4, 5, 6]")
    doAssert runtime.output() == "60 27 4"
    let body = edit("Extra = [7, 8]", "Extra = [9, 8, 7, 6]")
    doAssert not body.fullRecompile
    doAssert runtime.output() == "65 29 4"
    let unrelated = edit("hp += 5", "hp += 1")
    doAssert not unrelated.fullRecompile
    doAssert runtime.output() == "66 29 4"
    # A new starting value waits for the next reset.
    discard edit("100 = 40", "100 = 70")
    doAssert runtime.output() == "67 29 4"
    runtime.reset()
    doAssert runtime.output() == "71 29 4"
    # Two constants may change kind together.
    const
      Floats = "Scale = 2.0\nconst Next = Scale * 2.0"
      Ints = "Scale = 2\nconst Next = Scale * 3"
    discard edit(Floats, Ints)
    runtime.reset()
    doAssert runtime.output() == "71 29 6"
    discard edit(Ints, Floats)
    # A rejected edit leaves the last good program, and undoing it recovers.
    store.setFile("main.nifty", source.replace("Extra[0]", "Extra[9]"))
    doAssertRaises(ScriptError):
      discard hot.checkForChanges()
    store.setFile("main.nifty", source)
    discard hot.checkForChanges()
    discard edit("hp += 1", "hp += 2")
    runtime.reset()
    doAssert runtime.output() == "72 29 4"
    # A constant may change between a number and a table.
    discard edit("const Scale = 2.0", "const Scale = 3.0\nconst Kind = 4")
    runtime.reset()
    discard edit("const Kind = 4", "const Kind = [4]")
    discard edit("const Kind = [4]", "const Kind = 5")
    doAssert runtime.output() == "72 29 6"

echo "constants ok"
