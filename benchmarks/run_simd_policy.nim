## Compare experimental native SIMD policies without changing workload algorithms.
## All timed child commands cooperate with the machine-wide benchmark lock.
import std/[os, strutils, json, tables, algorithm]
import benchmark_lock

proc checked(command: seq[string], env: seq[(string, string)], log: string,
    timed = true, timeout = 300.0): CommandResult =
  try:
    result = if timed: runLockedCommand(command, timeout, env)
      else: runProcessUnlocked(command, timeout, env)
  except CatchableError as e:
    writeFile(log, e.msg & "\n")
    raise
  writeFile(log, result.stdout & "\n" & result.stderr)
  if result.exitCode != 0:
    raise newException(BenchmarkError, "Command failed (" & $result.exitCode & "): " & log)

proc outputTiming(raw: string): tuple[normalized: string, ns: float64] =
  var fields = initTable[string, int64]()
  var batch = 1'i64
  var snappy = false
  for line in raw.splitLines:
    let words = line.splitWhitespace
    if words.len == 0: continue
    let key = words[0]
    if "_error" in line or key == "mismatch":
      raise newException(BenchmarkError, "Benchmark reported " & line)
    if key in ["start_sec", "start_nsec", "end_sec", "end_nsec", "repeat"]:
      fields[key] = parseBiggestInt(words[1])
      if key == "repeat": result.normalized.add(line & "\n")
    elif key == "iteration":
      snappy = true
      doAssert words.len == 17
      for i in 10..13: doAssert words[i] == "0", "Clock failure"
      let a = (parseBiggestInt(words[4])-parseBiggestInt(words[2]))*1000000000 +
        parseBiggestInt(words[5])-parseBiggestInt(words[3])
      let b = (parseBiggestInt(words[8])-parseBiggestInt(words[6]))*1000000000 +
        parseBiggestInt(words[9])-parseBiggestInt(words[7])
      result.ns += float64(a+b)/float64(batch)
      result.normalized.add(words[0..1].join(" ") & " " & words[10..16].join(" ") & "\n")
    else:
      if key == "batch_repeat": batch = parseBiggestInt(words[1])
      if key == "clock_status": doAssert words[1..2] == @["0", "0"]
      result.normalized.add(line & "\n")
  if not snappy:
    result.ns = float64((fields["end_sec"]-fields["start_sec"])*1000000000 +
      fields["end_nsec"]-fields["start_nsec"])/float64(fields["repeat"])
  doAssert result.ns > 0

proc original(compiler, output: string, samples: int) =
  let inputs = output / "inputs"
  createDir(inputs / "benchmarks")
  copyDir(repoRoot() / "lib", inputs / "lib")
  var results = newJArray()
  for name in ["raytracer", "raytracer_float32", "json_document", "json_parser",
      "path_fill", "snappy", "dot", "histogram", "chase"]:
    let kernel = name in ["dot", "histogram", "chase"]
    let source = repoRoot() / "benchmarks" / (if kernel: "kernels" else: name) & ".nifty"
    let original = readFile(source)
    var sourceText = original.replace("\r\n", "\n")
    when defined(windows):
      let oldClock = "extern \"libc\":\n  proc clock_gettime(clock: int32, value: var Timespec): int32"
      doAssert sourceText.count(oldClock) == 1
      sourceText = sourceText.replace(oldClock, WindowsClock)
      sourceText = sourceText.replace("clock_gettime(ClockId, ", "benchmarkClock(")
    if kernel:
      sourceText = replaceUniqueConst(sourceText, "Workload",
        if name == "dot": 0 elif name == "histogram": 1 else: 2)
    let input = inputs / "benchmarks" / name & ".nifty"
    writeFile(input, sourceText)
    var record = %*{"name": name, "source": source, "sourceSha256": sha256Hex(original),
      "inputSha256": sha256Hex(sourceText), "modes": {}}
    let modes = if name == "raytracer_float32": @["off", "auto", "strict", "all"] else: @["off", "auto"]
    for mode in modes:
      let base = output / (name & "-" & mode)
      let env = @[("NIFTY_SIMD_POLICY", mode), ("NIFTY_SIMD_AUDIT", base & ".audit.jsonl")]
      discard checked(@[compiler, "build", input, "--backend:amd64", "--opt:speed", "-o", base & ".exe"],
        env, base & ".build.log", false)
      record["modes"][mode] = %*{"exeSha256": fileSha256(base & ".exe"), "samplesNs": []}
    var reference: string
    for round in -1 ..< samples:
      for offset in 0..<modes.len:
        let mode = modes[(offset + round + modes.len) mod modes.len]
        let base = output / (name & "-" & mode)
        let run = checked(@[base & ".exe"], @[], base & "." & $round & ".log")
        let parsed = outputTiming(run.stdout)
        if reference.len == 0: reference = parsed.normalized
        doAssert parsed.normalized == reference, "Output mismatch: " & name & " " & mode
        if round >= 0: record["modes"][mode]["samplesNs"].add(%parsed.ns)
    for mode in modes:
      var values: seq[float64]
      for n in record["modes"][mode]["samplesNs"]: values.add(n.getFloat)
      record["modes"][mode]["timing"] = summaryJson(summarize(values))
    record["outputsMatch"] = %true
    record["sourceUnchanged"] = %(fileSha256(source) == record["sourceSha256"].getStr)
    results.add(record)
    writeFile(output / "original.json", pretty(results) & "\n")
    echo name, " ", record["modes"]

proc sourceHashes(game: string): JsonNode =
  result = newJObject()
  var paths: seq[string]
  for path in walkDirRec(game):
    if path.endsWith(".nifty") or path.endsWith(".json"): paths.add(path)
  paths.sort()
  for path in paths: result[relativePath(path, game)] = %fileSha256(path)

proc games(probe, root, output: string, repeats, frames: int, audit: bool, scenario: string) =
  var games: seq[string]
  for kind, path in walkDir(root):
    if kind == pcDir and fileExists(path / "game/game.json") and
        (getEnv("NIFTY_SIMD_GAME_FILTER").len == 0 or
          path.lastPathPart in getEnv("NIFTY_SIMD_GAME_FILTER").split(',')):
      games.add(path / "game")
  games.sort()
  var results = newJArray()
  for game in games:
    let name = game.parentDir.lastPathPart
    let before = sourceHashes(game)
    var record = %*{"name": name, "sources": before, "runs": []}
    for round in 0..<repeats:
      var modes = if audit: @["auto"] elif scenario == "gota-match": @["off", "auto", "strict", "all"]
        else: @["off", "auto"]
      if not audit and getEnv("NIFTY_SIMD_POLICIES").len > 0:
        modes = getEnv("NIFTY_SIMD_POLICIES").split(',')
        for mode in modes: doAssert mode in ["off", "auto", "strict", "all"]
      if round mod 2 != 0: modes.reverse()
      for mode in modes:
        let base = output / (name & "-" & mode & "-" & $round)
        let env = @[("NIFTY_SIMD_AUDIT", if audit: base & ".audit.jsonl" else: ""),
          ("WINDY_FILE_STORE_DIR", base & ".storage")]
        try:
          let warmup = if audit: "0" elif scenario == "gota-match": "4000" else: "60"
          discard checked(@[probe, game, mode, base & ".json", warmup, $frames, scenario],
            env, base & ".log", timeout=180.0)
        except CatchableError as e:
          echo name, " ", mode, ": ", e.msg
        if fileExists(base & ".json"):
          record["runs"].add(parseFile(base & ".json"))
        else:
          record["runs"].add(%*{"policy": mode, "ok": false, "error": "See " & base & ".log"})
    record["sourcesUnchanged"] = %(before == sourceHashes(game))
    results.add(record)
    writeFile(output / "games.json", pretty(results) & "\n")
    echo name, " completed (", record["runs"].len, " runs)"

when isMainModule:
  doAssert paramCount() >= 4,
    "original COMPILER OUTPUT SAMPLES | games PROBE OUTPUT ROOT REPEATS FRAMES [audit|activity|gota-match]"
  let output = absolutePath(paramStr(3))
  createDir(output)
  putEnv("TMP", output)
  putEnv("TEMP", output)
  case paramStr(1)
  of "original": original(absolutePath(paramStr(2)), output, parseInt(paramStr(4)))
  of "games": games(absolutePath(paramStr(2)), paramStr(4), output,
    parseInt(paramStr(5)), parseInt(paramStr(6)), paramCount() > 6 and paramStr(7) == "audit",
    if paramCount() > 6 and paramStr(7) != "audit": paramStr(7) else: "activity")
  else: quit("Unknown suite", 2)
