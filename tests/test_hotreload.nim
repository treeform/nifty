## Tests for incremental compilation and hot-code reload of embedded Nifty scripts.
import std/[unittest, os, tempfiles, tables, strutils]
import ../src/nifty/[scripting, hotreload]
import ../src/nifty/backend/memories

const
  # Only one checked definition changes. Native code also changes in its
  # inlined caller, which must not reuse a stale machine-code cache entry.
  NativeBodyEditMisses = when defined(niftyNoScriptInlining) or
      defined(niftyNoScriptLocalOptimization): 1 else: 2

  MathSourceV1 = """
const SCALE = 10

func doubleVal(x: 0 .. 100): 0 .. 200 =
  return x * 2

func scaledVal(x: 0 .. 100): 0 .. 10000 =
  return x * SCALE

func unrelated(x: 0 .. 100): 0 .. 200 =
  return x + 1
"""

  MainSourceV1 = """
import math

var runs: 0 .. 10000
var lastOut: 0 .. 100000

proc step() =
  let a = math.doubleVal(7)
  let b = math.scaledVal(5)
  let c = math.unrelated(3)
  if lastOut <= 100000 - (a + b + c):
    lastOut = a + b + c
  if runs < 10000:
    runs += 1

thread main() =
  step()
"""

suite "Hot-code reload and incremental script compilation":
  test "compile and reload accept the same number of distinct script modules":
    let store = newMemoryFileStore()
    var host = initHost(allowImports = true)
    var imports = ""
    for i in 0 .. MaxScriptModules:
      let name = "part" & $i
      let source = "const value" & $i & " = " & $i & "\n"
      host.addModule(name, source)
      store.setFile(name & ".nifty", source)
      if i < MaxScriptModules:
        imports.add "import " & name & "\n"
    let entry = imports & "thread main() =\n  echo value0\n"
    discard compile(entry, host)
    store.setFile("main.nifty", entry)
    let hot = initHotProgram("main.nifty", store.provider())
    let overflow = "import part" & $MaxScriptModules & "\n" & entry
    store.setFile("main.nifty", overflow)
    expect ScriptError: discard compile(overflow, host)
    expect ScriptError: discard hot.checkForChanges()

  test "definition rewrites reuse namespaces across failed and reverted edits":
    const Library = "import helper as base\nexport calculate\n" &
      "forwarded = base.value\nfunc calculate(): int =\n" &
      "  let scratch = forwarded()\n  return scratch\n"
    let store = newMemoryFileStore()
    store.setFile("helper.nifty", "func value(): 0 .. 10 =\n  return 4\n")
    store.setFile("calc.nifty", Library)
    store.setFile("main.nifty", "import calc\nvar answer: int\n" &
      "thread main() =\n  answer = calculate()\n")
    let hot = initHotProgram("main.nifty", store.provider(), backend = AutoScript)
    proc answer(): int64 =
      let rt = initRuntime(hot.program)
      discard rt.run()
      rt.getGlobal("answer").asInt()
    check answer() == 4
    store.setFile("calc.nifty", Library.replace("return scratch", "return scratch + 5"))
    check not hot.checkForChanges().fullRecompile
    check answer() == 9
    store.setFile("calc.nifty", Library.replace("return scratch", "return missing"))
    expect ScriptError: discard hot.checkForChanges()
    check answer() == 9
    store.setFile("calc.nifty", Library.replace("return scratch",
      "let missing = 3\n  return scratch + missing"))
    check not hot.checkForChanges().fullRecompile
    check answer() == 7
    store.setFile("calc.nifty", Library)
    check not hot.checkForChanges().fullRecompile
    check answer() == 4

  test "prepared main tokens survive comment and body edits":
    const Source = "const Values = [\n  3,\n  7\n]\n" &
      "var answer: int\nfunc pick(): int =\n  return Values[1]\n" &
      "thread main() =\n  answer = pick()\n"
    let store = newMemoryFileStore()
    store.setFile("main.nifty", Source)
    let hot = initHotProgram("main.nifty", store.provider(), backend = AutoScript)
    proc answer(): int64 =
      let rt = initRuntime(hot.program)
      discard rt.run()
      rt.getGlobal("answer").asInt()
    check answer() == 7
    let commented = "# shifted main definitions\n\n" & Source
    store.setFile("main.nifty", commented)
    check hot.checkForChanges().recompiledDefs == 0
    check answer() == 7
    store.setFile("main.nifty", commented.replace("return Values[1]", "return Values[0]"))
    let edited = hot.checkForChanges()
    check not edited.fullRecompile
    check edited.recompiledDefs == 1
    check answer() == 3

  test "validated multiline tokens survive edits, rejected limits, and table changes":
    const Data = "const Values = [\n  3,\n  7,\n  11\n]\n" &
      "func pick(): int =\n  return Values[1]\n"
    let store = newMemoryFileStore()
    store.setFile("data.nifty", Data)
    store.setFile("main.nifty", "import data\nvar answer: int\n" &
      "thread main() =\n  answer = data.pick()\n")
    var limits = defaultLimits()
    limits.maxTokens = 1024
    let hot = initHotProgram("main.nifty", store.provider(),
      host = initHost(allowImports = true), limits = limits, backend = AutoScript)
    proc answer(): int64 =
      let rt = initRuntime(hot.program)
      discard rt.run()
      rt.getGlobal("answer").asInt()
    check answer() == 7
    let edited = "# new header\n\n" & Data
    store.setFile("data.nifty", edited)
    let comment = hot.checkForChanges()
    check comment.changedFiles == 1
    check comment.recompiledDefs == 0
    check not comment.fullRecompile
    check answer() == 7

    store.setFile("data.nifty", "const Values = [" & "1,".repeat(1500) & "1]\n")
    try:
      discard hot.checkForChanges()
      check false
    except ScriptError as error:
      check "script token limit exceeded" in error.msg
    check answer() == 7
    store.setFile("data.nifty", edited)
    check hot.checkForChanges().recompiledDefs == 0

    store.setFile("data.nifty", edited.replace("  7,", "  8,"))
    check hot.checkForChanges().fullRecompile
    check answer() == 8

  for backend in [InterpretScript, AutoScript]:
    let label = $backend

    test "no-op check and comment-only edits recompile zero defs (" & label & ")":
      let store = newMemoryFileStore()
      store.setFile("math.nifty", MathSourceV1)
      store.setFile("main.nifty", MainSourceV1)

      let hot = initHotProgram("main.nifty", store.provider(),
        host = initHost(allowImports = true), backend = backend)
      let rt = initRuntime(hot.program)
      discard rt.run()
      check rt.getGlobal("lastOut").asInt() == 14 + 50 + 4
      check rt.getGlobal("runs").asInt() == 1

      # 1. No file changed -> instant no-op.
      let s0 = hot.checkForChanges()
      check s0.checkedFiles == 2
      check s0.changedFiles == 0
      check s0.recompiledDefs == 0
      check not s0.fullRecompile

      # 2. Comment & whitespace edit -> 0 defs recompiled!
      store.setFile("math.nifty", "# header comment\n\n" & MathSourceV1 & "\n# trailing\n")
      let s1 = hot.checkForChanges()
      check s1.changedFiles == 1
      check s1.unchangedDefs == 4
      check s1.recompiledDefs == 0
      check not s1.fullRecompile

    test "single-routine body edit recompiles only 1 def and preserves live globals (" & label & ")":
      let store = newMemoryFileStore()
      store.setFile("math.nifty", MathSourceV1)
      store.setFile("main.nifty", MainSourceV1)

      let hot = initHotProgram("main.nifty", store.provider(),
        host = initHost(allowImports = true), backend = backend)
      let rt = initRuntime(hot.program)
      discard rt.run()
      check rt.getGlobal("runs").asInt() == 1
      check rt.getGlobal("lastOut").asInt() == 68

      # Edit ONLY doubleVal's body: x * 2 -> x * 2 + 5
      let mathV2 = """
const SCALE = 10

func doubleVal(x: 0 .. 100): 0 .. 200 =
  if x <= 97:
    return x * 2 + 5
  return 200

func scaledVal(x: 0 .. 100): 0 .. 10000 =
  return x * SCALE

func unrelated(x: 0 .. 100): 0 .. 200 =
  return x + 1
"""
      store.setFile("math.nifty", mathV2)
      let st = hot.checkForChanges()
      check st.changedFiles == 1
      check st.unchangedDefs == 3
      check st.recompiledDefs == 1
      check not st.fullRecompile
      when NativeSupported:
        if backend == AutoScript:
          check st.nativeCacheHits >= 3
          check st.nativeCacheMisses == NativeBodyEditMisses

      # Hot-swap into live runtime: `runs` global must be preserved!
      let preserved = hot.syncRuntime(rt)
      check preserved
      discard rt.run()
      check rt.getGlobal("runs").asInt() == 2
      check rt.getGlobal("lastOut").asInt() == (14 + 5) + 50 + 4

    test "repeated edits reuse generic specializations and imported overloads (" & label & ")":
      let store = newMemoryFileStore()
      store.setFile("first.nifty", """
func choose(v: int): int =
  return v
func passthrough(v: $T): $T =
  return v
""")
      store.setFile("second.nifty", """
func choose(v: bool): int =
  if v: return 3
  return 4
""")
      const src = """
import first
import second
var answer: int
proc update() =
  answer = passthrough(choose(7))
thread main() =
  update()
"""
      store.setFile("main.nifty", src)
      let hot = initHotProgram("main.nifty", store.provider(), backend = backend)
      let runtime = initRuntime(hot.program)
      for n in 8..11:
        store.setFile("main.nifty", src.replace("choose(7)", "choose(" & $n & ")"))
        let edit = hot.checkForChanges()
        check not edit.fullRecompile
        check edit.recompiledDefs == 1
        when NativeSupported:
          if backend == AutoScript:
            check edit.nativeCacheMisses == NativeBodyEditMisses
        check runtime.canPreserveGlobals(hot.program)
        check hot.syncRuntime(runtime)
        discard runtime.run()
        check runtime.getGlobal("answer").asInt == n
      store.setFile("main.nifty", src.replace("var answer: int", "var answer: 0 .. 50")
        .replace("passthrough(choose(7))", "17"))
      check hot.checkForChanges().fullRecompile
      check not runtime.canPreserveGlobals(hot.program)
      check runtime.getGlobal("answer").asInt == 11

    test "const change recompiles const and transitive dependents only (" & label & ")":
      let store = newMemoryFileStore()
      store.setFile("math.nifty", MathSourceV1)
      store.setFile("main.nifty", MainSourceV1)

      let hot = initHotProgram("main.nifty", store.provider(),
        host = initHost(allowImports = true), backend = backend)
      let rt = initRuntime(hot.program)
      discard rt.run()
      check rt.getGlobal("lastOut").asInt() == 68

      # Change SCALE from 10 to 20: only SCALE + scaledVal depend on it (not doubleVal or unrelated!).
      let mathV2 = MathSourceV1.replace("const SCALE = 10", "const SCALE = 20")
      store.setFile("math.nifty", mathV2)
      let st = hot.checkForChanges()
      check st.changedFiles == 1
      check st.unchangedDefs == 3
      check not st.fullRecompile
      # SCALE + scaledVal (2 defs); doubleVal and unrelated stay untouched!
      check st.recompiledDefs == 2

      check hot.syncRuntime(rt)
      discard rt.run()
      check rt.getGlobal("runs").asInt() == 2
      check rt.getGlobal("lastOut").asInt() == 14 + 100 + 4

    test "signature change recompiles routine and its transitive callers (" & label & ")":
      let store = newMemoryFileStore()
      store.setFile("math.nifty", MathSourceV1)
      store.setFile("main.nifty", MainSourceV1)

      let hot = initHotProgram("main.nifty", store.provider(),
        host = initHost(allowImports = true), backend = backend)
      let rt = initRuntime(hot.program)
      discard rt.run()
      check rt.getGlobal("lastOut").asInt() == 68

      # Widen doubleVal's return range from 0 .. 200 to 0 .. 300 and return x * 3.
      let mathV2 = """
const SCALE = 10

func doubleVal(x: 0 .. 100): 0 .. 300 =
  return x * 3

func scaledVal(x: 0 .. 100): 0 .. 10000 =
  return x * SCALE

func unrelated(x: 0 .. 100): 0 .. 200 =
  return x + 1
"""
      store.setFile("math.nifty", mathV2)
      let st = hot.checkForChanges()
      check not st.fullRecompile
      # doubleVal + direct caller step (2 defs); main, scaledVal, and unrelated stay clean!
      check st.recompiledDefs == 2

      check hot.syncRuntime(rt)
      discard rt.run()
      check rt.getGlobal("runs").asInt() == 2
      check rt.getGlobal("lastOut").asInt() == 21 + 50 + 4

    test "compile error during reload preserves last good program and recovers (" & label & ")":
      let store = newMemoryFileStore()
      store.setFile("math.nifty", MathSourceV1)
      store.setFile("main.nifty", MainSourceV1)

      let hot = initHotProgram("main.nifty", store.provider(),
        host = initHost(allowImports = true), backend = backend)
      let rt = initRuntime(hot.program)
      discard rt.run()
      check rt.getGlobal("lastOut").asInt() == 68

      # Introduce a range-proof error in doubleVal.
      let broken = MathSourceV1.replace("return x * 2", "return x * 5")
      store.setFile("math.nifty", broken)
      expect ScriptError:
        discard hot.checkForChanges()

      # Previous program still works!
      rt.restart()
      discard rt.run()
      check rt.getGlobal("runs").asInt() == 2
      check rt.getGlobal("lastOut").asInt() == 68

      # Fix the error and reload.
      let fixed = MathSourceV1.replace("return x * 2", "return x")
      store.setFile("math.nifty", fixed)
      let st = hot.checkForChanges()
      check st.recompiledDefs == 1
      check not st.fullRecompile
      check hot.syncRuntime(rt)
      discard rt.run()
      check rt.getGlobal("runs").asInt() == 3
      check rt.getGlobal("lastOut").asInt() == 7 + 50 + 4

  test "filesystem provider detects real edits on disk":
    let tmpDir = createTempDir("nifty_hotreload_", "")
    defer: removeDir(tmpDir)
    writeFile(tmpDir / "math.nifty", MathSourceV1)
    writeFile(tmpDir / "main.nifty", MainSourceV1)

    let hot = initHotProgram("main.nifty", fsFileProvider(tmpDir),
      host = initHost(allowImports = true), backend = AutoScript)
    let rt = initRuntime(hot.program)
    discard rt.run()
    check rt.getGlobal("lastOut").asInt() == 68

    # Modify math.nifty on disk (change size + mtime).
    writeFile(tmpDir / "math.nifty", MathSourceV1.replace("return x + 1", "return x + 10"))
    let st = hot.checkForChanges()
    check st.changedFiles == 1
    check st.recompiledDefs == 1
    check not st.fullRecompile
    check hot.syncRuntime(rt)
    discard rt.run()
    check rt.getGlobal("lastOut").asInt() == 14 + 50 + 13

  test "custom zip-like archive provider reloads by CRC/size stamp":
    var archive = {
      "math.nifty": (crc: 1001'i64, data: MathSourceV1),
      "main.nifty": (crc: 2001'i64, data: MainSourceV1),
    }.toTable
    let zipProvider = customFileProvider(
      statFile = proc(path: string): tuple[exists: bool, stamp: FileStamp] =
        if path notin archive: return (false, FileStamp())
        let e = archive[path]
        (true, FileStamp(revision: e.crc, size: int64(e.data.len))),
      readFile = proc(path: string): string =
        archive[path].data
    )
    let hot = initHotProgram("main.nifty", zipProvider,
      host = initHost(allowImports = true), backend = AutoScript)
    let rt = initRuntime(hot.program)
    discard rt.run()
    check rt.getGlobal("lastOut").asInt() == 68

    # Simulate replacing an entry in the zip archive.
    archive["math.nifty"] = (crc: 1002'i64, data: MathSourceV1.replace("return x * 2", "return x + 2"))
    let st = hot.checkForChanges()
    check st.changedFiles == 1
    check st.recompiledDefs == 1
    check hot.syncRuntime(rt)
    discard rt.run()
    check rt.getGlobal("lastOut").asInt() == 9 + 50 + 4

  test "const used in routine signature propagates to callers":
    let store = newMemoryFileStore()
    store.setFile("cfg.nifty", """
const LIMIT = 100

func clampVal(x: 0 .. 500): 0 .. LIMIT =
  if x <= LIMIT:
    return x
  return LIMIT
""")
    store.setFile("main.nifty", """
import cfg

var answer: 0 .. 1000

thread main() =
  answer = cfg.clampVal(150)
""")
    let hot = initHotProgram("main.nifty", store.provider(),
      host = initHost(allowImports = true), backend = AutoScript)
    let rt = initRuntime(hot.program)
    discard rt.run()
    check rt.getGlobal("answer").asInt() == 100

    # Raising LIMIT to 200 changes clampVal's return range AND propagates to main.
    store.setFile("cfg.nifty", """
const LIMIT = 200

func clampVal(x: 0 .. 500): 0 .. LIMIT =
  if x <= LIMIT:
    return x
  return LIMIT
""")
    let st = hot.checkForChanges()
    check not st.fullRecompile
    check st.recompiledDefs == 3 # LIMIT + clampVal + main
    check hot.syncRuntime(rt)
    discard rt.run()
    check rt.getGlobal("answer").asInt() == 150

  test "structural edit (adding a helper proc) succeeds and reuses native code cache":
    let store = newMemoryFileStore()
    store.setFile("math.nifty", MathSourceV1)
    store.setFile("main.nifty", MainSourceV1)
    let hot = initHotProgram("main.nifty", store.provider(),
      host = initHost(allowImports = true), backend = AutoScript)
    let rt = initRuntime(hot.program)
    discard rt.run()
    check rt.getGlobal("lastOut").asInt() == 68

    let mathWithHelper = MathSourceV1 & "\nfunc bonus(x: 0 .. 10): 0 .. 20 =\n  return x * 2\n"
    store.setFile("math.nifty", mathWithHelper)
    let st = hot.checkForChanges()
    check st.fullRecompile
    when NativeSupported:
      check st.nativeCacheHits >= 3
    check hot.syncRuntime(rt)
    discard rt.run()
    check rt.getGlobal("runs").asInt() == 2
    check rt.getGlobal("lastOut").asInt() == 68

  test "edited routines reuse and extend expanded pack calls":
    var source = """
object Point =
  x: 0 .. 100
  y: 0 .. 1000

var total: int

proc roundTrip(point: Point) =
  var data: string[40]
  var position = 0
  var copy: Point
  if pack(data, point) and unpack(data, position, copy):
    total = copy.x + data.len

thread main() =
  roundTrip(Point(x: 7, y: 900))
"""
    let store = newMemoryFileStore()
    store.setFile("main.nifty", source)
    let hot = initHotProgram("main.nifty", store.provider(),
      host = initHost(allowImports = true), backend = AutoScript)
    let rt = initRuntime(hot.program)
    discard rt.run()
    check rt.getGlobal("total").asInt() == 10
    # The second version packs a type that no routine packed before.
    for (before, after, expected) in [
        ("copy.x + data.len", "copy.y + data.len", 903),
        ("copy.y + data.len", "copy.y + data.len * 10", 930),
        ("pack(data, point)", "pack(data, point) and pack(data, copy.x)", 940)]:
      check before in source
      source = source.replace(before, after)
      store.setFile("main.nifty", source)
      check not hot.checkForChanges().fullRecompile
      check hot.syncRuntime(rt)
      discard rt.run()
      check rt.getGlobal("total").asInt() == expected
  test "an edit may start using builtin maths and object operators":
    const Source = """
object Vec =
  x: float64

func add(a: Vec, b: Vec): Vec =
  return Vec(a.x + b.x)

var output: float64

thread main() =
  output = VALUE
  output += (Vec(0) + Vec(0)).x
"""
    let store = newMemoryFileStore()
    store.setFile("main.nifty", Source.replace("VALUE", "1.0"))
    let hot = initHotProgram("main.nifty", store.provider(), backend = AutoScript)
    let rt = initRuntime(hot.program)
    for (value, expected) in [("sin(0.0) + sqrt(4)", 2.0),
        ("cos(0.0) + sin(0.0)", 1.0), ("(Vec(1) + Vec(2)).x", 3.0),
        ("atan2(0.0, 1) + sin(0)", 0.0)]:
      store.setFile("main.nifty", Source.replace("VALUE", value))
      check not hot.checkForChanges().fullRecompile
      check hot.syncRuntime(rt)
      discard rt.run()
      check rt.getGlobal("output").asFloat() == expected

  for backend in [InterpretScript, AutoScript]:
    test "defaults and routine arguments are dependencies (" & $backend & ")":
      const
        Library = """
const WIDE = 5
func area(x: 0 .. 100, wide: 0 .. 100 = 2, tall: 0 .. 100 = WIDE): 0 .. 10100 =
  return x * wide + tall
proc twice(act: proc()) =
  act()
  act()
proc visit(value: $T, act: proc(item: $T)) =
  act(value)
"""
        Main = """
import library
var sum: 0 .. 100000
var level: 0 .. 100
proc plus() =
  sum = (sum + 1) % 100000
proc times() =
  sum = (sum * 3) % 100000
proc take(item: 0 .. 100) =
  sum = (sum + item) % 100000
proc drop(item: 0 .. 100) =
  sum = (sum + item * 2) % 100000
proc work() =
  level = 4
  sum = area(level)
  library.twice(plus)
  library.visit(level, take)
thread main() =
  work()
  if level > 99: # The edits below switch between these.
    plus()
    times()
    take(1)
    drop(1)
"""
      let store = newMemoryFileStore()
      store.setFile("library.nifty", Library)
      store.setFile("main.nifty", Main)
      let hot = initHotProgram("main.nifty", store.provider(),
        host = initHost(allowImports = true), backend = backend)
      var library = Library
      var main = Main
      proc sum(program: Program): int64 =
        let runtime = initRuntime(program)
        discard runtime.run()
        runtime.getGlobal("sum").asInt()
      proc edit(source: var string, path, before, after: string, expected: int64) =
        ## A reload must match both the expected value and a fresh compile.
        doAssert before in source
        source = source.replace(before, after)
        store.setFile(path, source)
        check hot.checkForChanges().changedFiles == 1
        check hot.program.sum == expected
        check initHotProgram("main.nifty", store.provider(),
          host = initHost(allowImports = true), backend = backend).program.sum == expected
      check hot.program.sum == 19
      library.edit("library.nifty", "wide: 0 .. 100 = 2", "wide: 0 .. 100 = 3", 23)
      library.edit("library.nifty", "WIDE = 5", "WIDE = 6", 24)
      main.edit("main.nifty", "sum + 1", "sum + 2", 26)
      main.edit("main.nifty", "library.twice(plus)", "library.twice(times)", 18 * 9 + 4)
      main.edit("main.nifty", "visit(level, take)", "visit(level, drop)", 18 * 9 + 8)
      # The instance made by the previous edit must not keep the old signature.
      let accepted = main
      store.setFile("main.nifty", main.replace("drop(item: 0 .. 100)", "drop(item: 0 .. 90)"))
      expect ScriptError: discard hot.checkForChanges()
      main = accepted
      main.edit("main.nifty", "proc drop(item: 0 .. 100) =\n  sum = (sum + item * 2)",
        "proc drop(other: 0 .. 100) =\n  sum = (sum + other * 3)", 18 * 9 + 12)
      library.edit("library.nifty", "  act()\n  act()\n", "  act()\n", 18 * 3 + 12)
  test "an edited enum is a tracked definition and never reinterprets live ordinals":
    const Units = "enum Side =\n  Neutral\n  French\n\n" &
      "object Unit =\n  side: Side\n\n" &
      "func next(side: Side): Side =\n  case side\n" &
      "  of Neutral: return French\n  of French: return Neutral\n"
    let store = newMemoryFileStore()
    store.setFile("units.nifty", Units)
    store.setFile("main.nifty", "import units\n\nvar unit: Unit\n\n" &
      "thread main() =\n  unit.side = units.next(unit.side)\n  echo unit.side\n")
    let hot = initHotProgram("main.nifty", store.provider(),
      host = initHost(allowImports = true), backend = AutoScript)
    let rt = initRuntime(hot.program)
    var output = ""
    proc capture(text: string) = output.add text
    discard rt.run(capture)
    check output == "French\n"

    # A body edit keeps the live unit, and re-checks only that body.
    store.setFile("main.nifty", "import units\n\nvar unit: Unit\n\n" &
      "thread main() =\n  unit.side = units.next(unit.side)\n" &
      "  case unit.side\n  of Neutral: echo \"none\"\n  of French: echo 1\n")
    check hot.checkForChanges().recompiledDefs == 1
    check hot.syncRuntime(rt)
    output = ""
    discard rt.run(capture)
    check output == "none\n"

    # Reordered members have the same storage but another meaning.
    store.setFile("units.nifty", Units.replace("  Neutral\n  French\n\n",
      "  French\n  Neutral\n\n"))
    let st = hot.checkForChanges()
    check st.fullRecompile
    check st.recompiledDefs >= 3 # Side, next and main
    check not hot.syncRuntime(rt)
    output = ""
    discard rt.run(capture)
    check output == "none\n"

    # The last good program survives an edit that breaks a case.
    store.setFile("units.nifty", Units.replace("  French\n\n", "  French\n  Russian\n\n"))
    expect ScriptError: discard hot.checkForChanges()
  test "an edit that changes global effects rechecks untouched callers":
    const Caller = """
import tools

object Unit =
  hp: 0 .. 100

var units: array[2, Unit]
var level: 0 .. 100

proc use(unit: var Unit) =
  if level > 0:
    unit.hp = 1
    tools.tick()
    level = 100 / level

thread main() =
  level = 5
  for var unit in units:
    use(unit)
"""
    let store = newMemoryFileStore()
    store.setFile("tools.nifty", "var ticks: 0 .. 100\n\nproc tick() =\n  ticks = 1\n")
    store.setFile("main.nifty", Caller)
    let hot = initHotProgram("main.nifty", store.provider(),
      host = initHost(allowImports = true), backend = AutoScript)
    discard initRuntime(hot.program).run()

    # A new alias: use() now also reads the array its parameter points into.
    store.setFile("main.nifty", Caller.replace("level = 5", "level = units[0].hp"))
    check hot.checkForChanges().recompiledDefs > 0
    store.setFile("main.nifty", Caller.replace("    tools.tick()\n",
      "    if units[1].hp > 0:\n      unit.hp = 0\n      level = 1 / units[1].hp\n"))
    expect ScriptError:
      discard hot.checkForChanges()

  test "a resolved property does not look like a changed global effect":
    const Source = """
object Node =
  id: int
var hero: Node
var moved: int
proc setPosition(node: Node, value: int) =
  moved = node.id % 9 + value % 9
func getPosition(node: Node): int = return node.id
proc walk() =
  hero.position = 3
proc wake() =
  hero.id = 1
thread main() =
  wake()
  walk()
  walk()
  echo moved, hero.position, 5
"""
    let store = newMemoryFileStore()
    store.setFile("main.nifty", Source)
    let hot = initHotProgram("main.nifty", store.provider(), backend = AutoScript)
    for text in ["6", "7"]:
      store.setFile("main.nifty", Source.replace("position, 5", "position, " & text))
      let stats = hot.checkForChanges()
      check not stats.fullRecompile
      check stats.recompiledDefs == 1

  test "a live edit reports unused names like a fresh compile":
    const Source = """
var total: 0 .. 100
func double(x: 0 .. 50): 0 .. 100 =
  return x * 2
proc visit(value: $T, act: proc(item: $T)) =
  act(value)
proc keep(item: 0 .. 100) =
  total = item
proc work() =
  visit(double(4), keep)
thread main() =
  work()
"""
    let store = newMemoryFileStore()
    store.setFile("main.nifty", Source)
    let hot = initHotProgram("main.nifty", store.provider(), backend = AutoScript)
    for (before, after, message) in [
        ("visit(double(4), keep)", "visit(total, keep)", "'double' is never used"),
        ("  total = item", "  let spare = 1\n  total = item", "'spare' is never used"),
        ("  total = item", "  total = 3", "parameter 'item' of 'keep'")]:
      let edited = Source.replace(before, after)
      var fresh = ""
      try: discard compile(edited)
      except ScriptError as error: fresh = error.msg
      store.setFile("main.nifty", edited)
      if message.startsWith("parameter"):
        check fresh == "" # Its caller decides the signature.
        discard hot.checkForChanges()
      else:
        check message in fresh
        expect ScriptError: discard hot.checkForChanges()
      store.setFile("main.nifty", Source)
      discard hot.checkForChanges()
    # An unrelated edit keeps generics and their routine arguments in use.
    store.setFile("main.nifty", Source.replace("x * 2", "x + x"))
    check not hot.checkForChanges().fullRecompile

  test "a callee body edit cannot invalidate proofs in a clean caller":
    let store = newMemoryFileStore()
    store.setFile("main.nifty", """
var level: 0 .. 100
var ticks: 0 .. 100

proc tick() =
  ticks = level

proc use() =
  if level > 0:
    tick()
    ticks = 100 / level

thread main() =
  level = 5
  use()
""")
    let hot = initHotProgram("main.nifty", store.provider(),
      host = initHost(allowImports = true), backend = AutoScript)
    discard initRuntime(hot.program).run()
    store.setFile("main.nifty", """
var level: 0 .. 100
var ticks: 0 .. 100

proc tick() =
  ticks = level
  level = 0

proc use() =
  if level > 0:
    tick()
    ticks = 100 / level

thread main() =
  level = 5
  use()
""")
    expect ScriptError:
      discard hot.checkForChanges()
