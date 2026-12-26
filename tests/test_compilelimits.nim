## A host can stop a long compilation and weigh a shader before drawing it.
import std/[monotimes, strutils, times, unittest]
import ../src/nifty/scripting

proc routines(count: int): string =
  for i in 0 ..< count:
    result.add "proc f$1(a: int): int =\n  var t: 0 .. 100000 = 0\n" % $i
    result.add "  for i in 0 ..< 50:\n    if a > i and t < 90000: t += 3\n  return t\n"
  result.add "var sum: int\nthread main() =\n"
  for i in 0 ..< count: result.add "  sum = f$1(3)\n" % $i

proc oneRoutine(count: int): string =
  result = "var sum: int\nthread main() =\n"
  for i in 0 ..< count:
    result.add "  let v$1 = sum % 1000\n  if v$1 > $1: sum = v$1\n" % $i

proc shaderSteps(body: string, helpers = ""): seq[int64] =
  let source = "shader heavy:\n" & (if helpers.len > 0: helpers.strip(leading = false).indent(2) & "\n" else: "") & """
  proc fragment(color: var Vec4) =
    var x = 0.0
""" & body.indent(4) & "\n    color = vec4(x)\n"
  for stage in compile(source & "thread main() =\n  discard 0\n").shaders:
    result.add stage.loopSteps

suite "Compile limits":
  teardown: stopCompiling = nil

  test "a host can stop any stage soon after asking":
    var limits = defaultLimits()
    limits.maxSourceBytes = 8 * 1024 * 1024
    limits.maxTokens = 2_000_000
    limits.maxCodeInstructions = 2_000_000
    for source in [routines(3000), oneRoutine(1500)]:
      var
        last = getMonoTime()
        longest: Duration
        calls: int
      stopCompiling = proc(): bool =
        let now = getMonoTime()
        longest = max(longest, now - last)
        last = now
        inc calls
        false
      let program = compile(source, limits = limits, backend = AutoScript)
      echo "  ", calls, " checks, longest gap ", longest.inMilliseconds, " ms"
      check program.backend != InterpretScript
      check calls > 100
      check longest < initDuration(seconds = 3)
      # Stop at several points across the whole run.
      for part in 1 .. 4:
        var left = calls * part div 5
        stopCompiling = proc(): bool =
          dec left
          left <= 0
        expect ScriptError: discard compile(source, limits = limits, backend = AutoScript)
      stopCompiling = nil
      discard compile(source, limits = limits, backend = AutoScript)

  test "shader steps multiply through loops and helper calls":
    check shaderSteps("x = 1.0") == @[0'i64]
    check shaderSteps("for i in 0 ..< 10:\n  x += 1.0") == @[10'i64]
    check shaderSteps("for i in 1 .. 10:\n  for j in 0 ..< 5:\n    x += 1.0") == @[60'i64]
    check shaderSteps("for i in 0 ..< 10:\n  x += 1.0\nfor i in 0 ..< 7:\n  x += 1.0") == @[17'i64]
    const Helper = "func sum(n: float32): float32 =\n  var t = n\n  for i in 0 ..< 8:\n    t += 1.0\n  return t\n"
    check shaderSteps("x = sum(x) + sum(x)", Helper) == @[16'i64]
    check shaderSteps("for i in 0 ..< 3:\n  x = sum(x)", Helper) == @[27'i64]
    let stages = compile("shader s:\n  proc fragment(color: var Vec4) =\n    var x = 0.0\n    for i in 0 ..< 3:\n" &
      "      for j in 0 ..< 40:\n        x += 1.0\n    color = vec4(x)\nthread main() =\n  discard 0\n").shaders
    check stages[0].longestLoop == 40 and stages[0].loopSteps == 123

  test "huge shader loops saturate instead of overflowing":
    let loop = "for $1 in 0 ..< 2000000000:\n"
    check shaderSteps(loop % "i" & "  " & loop % "j" & "    " & loop % "k" & "      x += 1.0") == @[high(int64)]

  test "many branches in one loop do not multiply compile time":
    # Joining the paths of each if once doubled a set, so 40 never finished.
    var source = "thread main() =\n"
    for i in 0 ..< 200: source.add "  var v" & $i & ": 0 .. 9 = 0\n"
    source.add "  var k: 0 .. 100 = 0\n  while k < 100:\n    k += 1\n"
    for i in 0 ..< 200: source.add "    if v" & $i & " < 9: v" & $i & " += 1\n"
    for i in 0 ..< 200: source.add "  if v" & $i & " > 20: k = 0\n"
    let start = getMonoTime()
    discard compile(source)
    check getMonoTime() - start < initDuration(seconds = 10)

  test "nested generics around deep expressions end in an error":
    # The checker must not exhaust the stack of the program that embeds it.
    const Levels = 31
    var source = ""
    for i in 0 ..< Levels:
      source.add "func f" & $i & "(x: $$T): int =\n".replace("$$", "$")
      for depth in 1 .. 25:
        source.add spaces(depth * 2) & "if x == " & $depth & ":\n"
      source.add spaces(52) & "return " & "(1 % 7 + ".repeat(25) &
        (if i + 1 < Levels: "f" & $(i + 1) & "(x)" else: "1") & " % 7" &
        ")".repeat(25) & "\n  return 0\n"
    source.add "thread main() =\n  echo f0(3)\n"
    try: discard compile(source)
    except ScriptError as error: check "nested too deeply" in error.msg
