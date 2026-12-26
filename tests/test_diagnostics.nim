## Source positions, several errors in one compilation, and their display.
import std/[strutils, unittest]
import nifty, nifty/[diagnostics, hotreload]

proc failure(source: string, host = initHost()): ref ScriptError =
  try: discard compile(source, host)
  except ScriptError as error: return error
  doAssert false, "expected a compile error for: " & source

suite "source positions":
  test "a column survives beside the file and line":
    let line = 3 * fileLineBase + 41
    let position = line.withColumn(17)
    check position.fileIndex == 3
    check position.lineNumber == 41
    check position.columnNumber == 17
    check position.withoutColumn == line
    # Older code that only wants the line still gets it.
    check position mod fileLineBase == 41
    check position.sameLine(line.withColumn(2))
    check line.withColumn(2).sourceBefore(position)
    check position.sourceBefore((line + 1).withColumn(1))
    check position.withColumn(5).columnNumber == 5

  test "an unknown column keeps the short format":
    let saved = srcFiles
    srcFiles = @["a.nifty", "b.nifty"]
    check locOf(fileLineBase + 7) == "b.nifty:7"
    check locOf((fileLineBase + 7).withColumn(9)) == "b.nifty:7:9"
    check fileLineBase.withColumn(0).columnNumber == 0
    check fileLineBase.withColumn(high(int)).columnNumber == 0
    srcFiles = saved

suite "several errors":
  test "structured errors match the message":
    let error = failure("""
func one(): int =
  return missing

thread main() =
  echo "héé", nope, one()
""")
    check error.diagnostics.len == 2
    check error.diagnostics[0] == Diagnostic(file: "script.nifty", line: 2,
      column: 10, message: "unknown identifier: 'missing'")
    check error.diagnostics[1].line == 5
    check error.diagnostics[1].column == 15 # Characters, not UTF-8 bytes.
    check error.msg == $error.diagnostics[0] & "\n" & $error.diagnostics[1]
    check error.describe.splitLines == [
      "script.nifty:2:10: unknown identifier: 'missing'",
      "    return missing",
      "           ^",
      "script.nifty:5:15: unknown identifier: 'nope'",
      "    echo \"héé\", nope, one()",
      "                ^"]

  test "the number of errors is limited":
    var source = ""
    for i in 1 .. 200: source.add "proc p" & $i & "() =\n  missing" & $i & "()\n"
    let error = failure(source & "thread main() =\n  p1()\n")
    check error.diagnostics.len == MaxErrors
    check error.hidden == 200 - MaxErrors
    check error.describe.endsWith("20 of 200 errors shown; fix these first")

  test "one broken generic is one error, and repeats stop early":
    var source = "func bad(x: $T): int =\n  return x + missing\n"
    for i in 1 .. 400:
      source.add "proc p" & $i & "() =\n  echo bad(1)\n"
    let error = failure(source & "thread main() =\n  p1()\n")
    check error.diagnostics.len == 1
    check "\n  while instantiating 'bad' with $T = int at script.nifty:4:8" in error.msg

  test "imported modules are named and come first":
    var host = initHost(allowImports = true)
    host.addModule("maths", "func twice(x: int): int =\n  return x * two\n")
    let error = failure("import maths\nthread main() =\n  echo twice(1), four\n", host)
    check error.diagnostics.len == 2
    check error.diagnostics[0].file == "maths.nifty"
    check error.diagnostics[1].file == "script.nifty"
    check error.diagnostics[1].line == 3
    check "    echo twice(1), four\n                   ^" in error.describe

  test "a limit has no place in the source":
    var limits = defaultLimits()
    limits.maxGlobals = 1
    try:
      discard compile("var a: int\nvar b: int\nthread main() =\n  a = b\n",
        limits = limits)
      check false
    except ScriptError as error:
      check error.diagnostics.len == 0
      check error.describe == error.msg

  test "a stopped compilation is not collected":
    var source = "proc broken() =\n  missing()\n"
    for i in 1 .. 500: source.add "proc p" & $i & "() =\n  echo " & $i & "\n"
    source.add "thread main() =\n  broken()\n"
    var calls, limit = 0
    stopCompiling = proc(): bool =
      inc calls
      limit > 0 and calls >= limit
    check failure(source).diagnostics.len == 1
    # The last calls come from the checker, after it found the error.
    limit = calls - 1
    calls = 0
    let error = failure(source)
    stopCompiling = nil
    check error.msg == "compilation was stopped by the host"
    check error.diagnostics.len == 0

  test "a failed hot reload shows the edited lines and keeps the program":
    let store = newMemoryFileStore()
    const Good = "func f(): int =\n  return 1\n\nthread main() =\n  echo f()\n"
    store.setFile("main.nifty", Good)
    let hot = initHotProgram("main.nifty", store.provider)
    let program = hot.program
    store.setFile("main.nifty", Good.replace("return 1", "return   oops"))
    try:
      discard hot.checkForChanges()
      check false
    except ScriptError as error:
      check error.diagnostics.len == 1
      check error.describe.splitLines == [
        "main.nifty:2:12: unknown identifier: 'oops'",
        "    return   oops",
        "             ^"]
    check hot.program == program
    store.setFile("main.nifty", Good.replace("return 1", "return 2"))
    discard hot.checkForChanges()
    check hot.program != program
