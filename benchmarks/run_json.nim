## Pure Nim JSON document and owning-tree benchmark runner with exact Nim oracle.
import std/[json, os, strutils]
import benchmark_lock

const
  JsonRecordText =
    "{\"name\":\"Nifty\\nJSON\",\"unicode\":\"\\u00e9\\uD83D\\uDE03\"," &
    "\"nul\":\"a\\u0000b\",\"integer\":9007199254740993," &
    "\"fraction\":-12.50e+2,\"enabled\":true,\"disabled\":false," &
    "\"nothing\":null,\"nested\":[1,\"x\",{\"k\":false},[]],\"empty\":{}}"

  DocLibraries = [
    "jsondoc.nifty", "jsoncommon.nifty",
    "jsonstrings.nifty", "jsonnumbers.nifty"
  ]
  TreeLibraries = [
    "json.nifty", "jsontypes.nifty", "jsoncommon.nifty",
    "jsonstrings.nifty", "jsonnumbers.nifty"
  ]

type
  JsonVariantTiming* = object
    model*: string
    backend*: string
    label*: string
    compileWallNs*: int64
    timing*: SummaryStats

  JsonSuiteResult* = object
    model*: string
    records*: int
    repeatCount*: int
    samples*: int
    warmups*: int
    inputBytes*: int
    checksum*: int64
    results*: seq[JsonVariantTiming]

proc appendUtf8Codepoint(dst: var string, cp: uint32) =
  if cp <= 0x7f'u32:
    dst.add(char(cp))
  elif cp <= 0x7ff'u32:
    dst.add(char(0xc0'u32 or (cp shr 6)))
    dst.add(char(0x80'u32 or (cp and 0x3f'u32)))
  elif cp <= 0xffff'u32:
    dst.add(char(0xe0'u32 or (cp shr 12)))
    dst.add(char(0x80'u32 or ((cp shr 6) and 0x3f'u32)))
    dst.add(char(0x80'u32 or (cp and 0x3f'u32)))
  else:
    dst.add(char(0xf0'u32 or (cp shr 18)))
    dst.add(char(0x80'u32 or ((cp shr 12) and 0x3f'u32)))
    dst.add(char(0x80'u32 or ((cp shr 6) and 0x3f'u32)))
    dst.add(char(0x80'u32 or (cp and 0x3f'u32)))

proc computeJsonOracleChecksum(data: string): int64 =
  ## Independent recursive-descent JSON checksum preserving exact number text & NULs.
  var
    pos = 0
    checksum = 0'i64
  proc feed(b: int) =
    checksum = (checksum * 257'i64 + int64(b)) mod 1000000007'i64
  proc feedText(s: string) =
    for ch in s:
      feed(ord(ch))
    feed(0)
  proc skipWs() =
    while pos < data.len and data[pos] in {' ', '\t', '\n', '\r'}:
      inc pos
  proc parseHex4(): uint32 =
    if pos + 4 > data.len:
      raise newException(BenchmarkError, "JSON oracle: truncated \\u escape")
    for _ in 0 ..< 4:
      let c = data[pos]
      inc pos
      let nib =
        if c >= '0' and c <= '9': uint32(ord(c) - ord('0'))
        elif c >= 'a' and c <= 'f': uint32(ord(c) - ord('a') + 10)
        elif c >= 'A' and c <= 'F': uint32(ord(c) - ord('A') + 10)
        else: raise newException(BenchmarkError, "JSON oracle: invalid hex")
      result = (result shl 4) or nib
  proc parseStringRaw(): string =
    if pos >= data.len or data[pos] != '"':
      raise newException(BenchmarkError, "JSON oracle: expected string")
    inc pos
    while pos < data.len:
      let c = data[pos]
      inc pos
      if c == '"':
        return
      elif c == '\\':
        if pos >= data.len:
          raise newException(BenchmarkError, "JSON oracle: truncated escape")
        let esc = data[pos]
        inc pos
        case esc
        of '"', '\\', '/': result.add(esc)
        of 'b': result.add('\b')
        of 'f': result.add('\f')
        of 'n': result.add('\n')
        of 'r': result.add('\r')
        of 't': result.add('\t')
        of 'u':
          let u1 = parseHex4()
          if u1 >= 0xd800'u32 and u1 <= 0xdbff'u32:
            if pos + 2 > data.len or data[pos] != '\\' or data[pos + 1] != 'u':
              raise newException(BenchmarkError, "JSON oracle: missing low surrogate")
            pos += 2
            let u2 = parseHex4()
            let cp = 0x10000'u32 + ((u1 - 0xd800'u32) shl 10) + (u2 - 0xdc00'u32)
            appendUtf8Codepoint(result, cp)
          else:
            appendUtf8Codepoint(result, u1)
        else:
          raise newException(BenchmarkError, "JSON oracle: unknown escape")
      else:
        result.add(c)
    raise newException(BenchmarkError, "JSON oracle: unterminated string")

  proc visitValue() =
    skipWs()
    if pos >= data.len:
      raise newException(BenchmarkError, "JSON oracle: unexpected EOF")
    case data[pos]
    of 'n':
      if pos + 4 <= data.len and data[pos ..< pos + 4] == "null":
        pos += 4
        feed(1)
      else:
        raise newException(BenchmarkError, "JSON oracle: invalid null")
    of 't':
      if pos + 4 <= data.len and data[pos ..< pos + 4] == "true":
        pos += 4
        feed(2)
        feed(1)
      else:
        raise newException(BenchmarkError, "JSON oracle: invalid true")
    of 'f':
      if pos + 5 <= data.len and data[pos ..< pos + 5] == "false":
        pos += 5
        feed(2)
        feed(0)
      else:
        raise newException(BenchmarkError, "JSON oracle: invalid false")
    of '"':
      let s = parseStringRaw()
      feed(4)
      feedText(s)
    of '[':
      inc pos
      feed(5)
      skipWs()
      if pos < data.len and data[pos] == ']':
        inc pos
        feed(255)
        return
      while true:
        visitValue()
        skipWs()
        if pos < data.len and data[pos] == ',':
          inc pos
        elif pos < data.len and data[pos] == ']':
          inc pos
          break
        else:
          raise newException(BenchmarkError, "JSON oracle: expected ',' or ']'")
      feed(255)
    of '{':
      inc pos
      feed(6)
      skipWs()
      if pos < data.len and data[pos] == '}':
        inc pos
        feed(255)
        return
      while true:
        skipWs()
        let key = parseStringRaw()
        skipWs()
        if pos >= data.len or data[pos] != ':':
          raise newException(BenchmarkError, "JSON oracle: expected ':'")
        inc pos
        feedText(key)
        visitValue()
        skipWs()
        if pos < data.len and data[pos] == ',':
          inc pos
        elif pos < data.len and data[pos] == '}':
          inc pos
          break
        else:
          raise newException(BenchmarkError, "JSON oracle: expected ',' or '}'")
      feed(255)
    else:
      let startNum = pos
      while pos < data.len and data[pos] in {'0' .. '9', '-', '+', '.', 'e', 'E'}:
        inc pos
      if pos == startNum:
        raise newException(BenchmarkError, "JSON oracle: invalid token")
      feed(3)
      feedText(data[startNum ..< pos])

  visitValue()
  skipWs()
  if pos != data.len:
    raise newException(BenchmarkError, "JSON oracle: trailing bytes")
  checksum

proc buildJsonWorkload(records: int): tuple[input: string, checksum: int64, sha256: string] =
  var parts = newSeq[string](records)
  for i in 0 ..< records:
    parts[i] = JsonRecordText
  let payload = "[" & parts.join(",") & "]"
  (payload, computeJsonOracleChecksum(payload), sha256Hex(payload))

proc configureJsonSource(rawText, model: string, records, repeatCount: int,
    host: HostInfo): string =
  let libName = if model == "document": "jsondoc" else: "json"
  result = rawText.replace("\r\n", "\n")
  let oldImp = "import \"../lib/" & libName & "\""
  if result.count(oldImp) != 1:
    raise newException(BenchmarkError, "Expected unique library import in JSON benchmark")
  result = result.replace(oldImp, "import \"lib/" & libName & "\"")
  result = replaceUniqueConst(result, "Records", records)
  result = replaceUniqueConst(result, "Repetitions", repeatCount)
  result = replaceUniqueConst(result, "ClockId", 1)
  if host.system == "Windows":
    let oldDecl = "extern \"libc\":\n  proc clock_gettime(clock: int32, value: var Timespec): int32"
    if result.count(oldDecl) != 1:
      raise newException(BenchmarkError, "Expected unique POSIX clock declaration in JSON benchmark")
    let jsonClock = WindowsClock.replace("benchmarkClock", "jsonBenchmarkClock")
    result = result.replace(oldDecl, jsonClock)
    result = result.replace("clock_gettime(ClockId, started)", "jsonBenchmarkClock(started)")
    result = result.replace("clock_gettime(ClockId, finished)", "jsonBenchmarkClock(finished)")

proc parseJsonBenchOutput(rawOut: string, records, repeatCount, inputBytes: int,
    expectedChecksum: int64): float64 =
  let clean = rawOut.replace("\r\n", "\n")
  if clean.len == 0 or clean[^1] != '\n' or '\r' in clean or
      clean.len > 1024 + repeatCount * 64:
    raise newException(BenchmarkError, "JSON parser output has invalid framing")
  let lines = clean[0 ..< clean.len - 1].split('\n')
  if lines.len != 11 + repeatCount or lines[0] != "NIFTY_JSON_V1":
    raise newException(BenchmarkError, "Incomplete NIFTY_JSON_V1 protocol")
  let
    recVal = parseHeaderField(lines[1], "records")
    repVal = parseHeaderField(lines[2], "repeat")
    bytesVal = parseHeaderField(lines[3], "input_bytes")
    startSec = parseHeaderField(lines[4], "start_sec")
    startNsec = parseHeaderField(lines[5], "start_nsec")
    endSec = parseHeaderField(lines[6], "end_sec")
    endNsec = parseHeaderField(lines[7], "end_nsec")
  if recVal != int64(records) or repVal != int64(repeatCount) or
      bytesVal != int64(inputBytes):
    raise newException(BenchmarkError, "JSON parser workload mismatch")
  if lines[8] != "clock_status 0 0" or lines[9] != "successes " & $repeatCount:
    raise newException(BenchmarkError, "JSON parser or monotonic clock failed")
  if startNsec >= 1_000_000_000'i64 or endNsec >= 1_000_000_000'i64:
    raise newException(BenchmarkError, "Invalid JSON monotonic nanosecond field")
  let elapsed = (endSec - startSec) * 1_000_000_000'i64 + endNsec - startNsec
  if elapsed <= 0:
    raise newException(BenchmarkError, "JSON monotonic clock did not advance")
  var batchSum = 0'i64
  for idx in 0 ..< repeatCount:
    let expLine = "parse_checksum " & $idx & " " & $expectedChecksum
    if lines[10 + idx] != expLine:
      raise newException(BenchmarkError,
        "Independent JSON checksum mismatch at parse " & $idx)
    batchSum += expectedChecksum
  let gotBatch = parseHeaderField(lines[^1], "batch_checksum")
  if gotBatch != batchSum:
    raise newException(BenchmarkError, "JSON batch_checksum mismatch")
  float64(elapsed) / float64(repeatCount)

proc runJsonBenchmark*(model = "document", outputDir = "", compilerPath = "",
    ccOverride = "", records = 128, repeatCount = -1, samples = -1,
    warmups = 1, opt = "speed", timeoutSec = 900.0): JsonSuiteResult =
  if model notin ["document", "tree"]:
    raise newException(BenchmarkError, "JSON model must be document or tree")
  let
    effRepeat = if repeatCount > 0: repeatCount
      elif model == "document": 32 else: 10
    effSamples = if samples > 0: samples
      elif model == "document": 100 else: 20
    root = repoRoot()
    host = detectHostInfo()
    compiler = if compilerPath.len > 0: absolutePath(compilerPath)
      else: defaultCompilerPath()
    cc = resolveCc(ccOverride)
    defaultSub = if model == "document": "jsondoc" else: "jsontree"
    outDir = if outputDir.len > 0: absolutePath(outputDir)
      else: root / "benchmarks" / "output" / defaultSub
  if not fileExists(compiler):
    raise newException(BenchmarkError, "Compiler does not exist: " & compiler)
  if cc.len == 0:
    raise newException(BenchmarkError, "C compiler not found")
  createDir(outDir)
  for f in ["results.json", "results.md"]:
    if fileExists(outDir / f): removeFile(outDir / f)
  var backends: seq[string]
  if handAsmSupported(host):
    backends.add("hand-asm")
  backends.add(["hand-c", "c", host.physicalArch])
  let
    workload = buildJsonWorkload(records)
    extraEnv = @[("CC", cc)]
    asmBaseName = if model == "document": "json_document" else: "json_parser"
    asmOrigPath = defaultHandAsmSource(asmBaseName, host)
    niftyOrigPath = root / "benchmarks" /
      (if model == "document": "json_document.nifty" else: "json_parser.nifty")
    niftyRaw = readFile(niftyOrigPath)

  type BuiltJson = object
    backend: string
    label: string
    executable: string
    compileWallNs: int64
    samplesNs: seq[float64]

  var built: seq[BuiltJson]
  for b in backends:
    let bdir = outDir / "build" / model / b
    createDir(bdir / "lib")
    if model == "document":
      for libName in DocLibraries:
        copyFile(root / "lib" / libName, bdir / "lib" / libName)
    else:
      for libName in TreeLibraries:
        copyFile(root / "lib" / libName, bdir / "lib" / libName)
    let exe = bdir / (when defined(windows): "benchmark.exe" else: "benchmark")
    if fileExists(exe): removeFile(exe)
    var cmd: seq[string]
    if b in ["hand-c", "hand-asm"]:
      for cName in ["json_parser_straight.c", "json_document_hand.c"]:
        copyFile(root / "benchmarks" / cName, bdir / cName)
      let cSrc = bdir /
        (if model == "document": "json_document_hand.c" else: "json_parser_straight.c")
      cmd = @[cc] & StraightCFlags
      var extra: seq[string]
      if b == "hand-asm":
        let sCopy = bdir / (asmBaseName & "_hand.S")
        copyFile(asmOrigPath, sCopy)
        let manifest = asmOrigPath.parentDir / (asmBaseName & "_manifest.json")
        if fileExists(manifest):
          copyFile(manifest, bdir / manifest.extractFilename)
        cmd.add(handAsmFlags(host))
        cmd.add(if model == "document": "-DJSON_DOCUMENT_HAND_ASM"
          else: "-DJSON_HAND_ASM")
        extra.add(sCopy)
      cmd.add([
        "-DRECORDS=" & $records,
        "-DREPETITIONS=" & $effRepeat,
        "-DCLOCK_ID=1",
        cSrc
      ])
      cmd.add(extra)
      cmd.add(["-o", exe])
      when defined(windows):
        cmd.add("-static")
    else:
      let nSrc = bdir / "benchmark.nifty"
      writeFile(nSrc, configureJsonSource(niftyRaw, model, records, effRepeat, host))
      cmd = @[compiler, "build", nSrc, "--backend:" & b,
        "--opt:" & opt, "-o", exe]
    let res = runLockedCommand(cmd, timeoutSec = timeoutSec, extraEnv = extraEnv)
    writeFile(bdir / "build.stdout", res.stdout)
    writeFile(bdir / "build.stderr", res.stderr)
    let arch = binaryArchitecture(exe)
    if arch != host.physicalArch:
      raise newException(BenchmarkError, "Unexpected JSON executable architecture: " & b)
    stderr.writeLine("Built " & model & "/" & b & " in " &
      formatFixed(float64(res.wallNs) / 1e9, 3) & "s")
    built.add(BuiltJson(
      backend: b,
      label: backendLabel(if b == "hand-c": "c-straight" else: b, host, arch),
      executable: exe,
      compileWallNs: res.wallNs
    ))

  for roundIdx in 0 ..< (warmups + effSamples):
    let offset = roundIdx mod built.len
    for step in 0 ..< built.len:
      let bi = (offset + step) mod built.len
      let runRes = runLockedCommand(@[built[bi].executable],
        timeoutSec = timeoutSec, extraEnv = extraEnv)
      if runRes.stderr.len > 0:
        raise newException(BenchmarkError, runRes.stderr)
      let nsPerCycle = parseJsonBenchOutput(runRes.stdout, records, effRepeat,
        workload.input.len, workload.checksum)
      if roundIdx >= warmups:
        built[bi].samplesNs.add(nsPerCycle)

  result = JsonSuiteResult(
    model: model,
    records: records,
    repeatCount: effRepeat,
    samples: effSamples,
    warmups: warmups,
    inputBytes: workload.input.len,
    checksum: workload.checksum
  )
  var mdLines = @[
    "# JSON " & model,
    "",
    host.system & " " & host.physicalArch & "; " & $records & " records, " &
      $workload.input.len & " input bytes.",
    "",
    "| Backend | Build (s) | Best cycle (ms) | Best batch (ms) | Median (ms) | Max (ms) | MiB/s |",
    "| --- | ---: | ---: | ---: | ---: | ---: | ---: |"
  ]
  var resultsJson = newJArray()
  for b in built:
    let stats = summarize(b.samplesNs)
    let mibs = float64(workload.input.len) * 1e9 / 1048576.0 / stats.min
    result.results.add(JsonVariantTiming(
      model: model,
      backend: b.backend,
      label: b.label,
      compileWallNs: b.compileWallNs,
      timing: stats
    ))
    mdLines.add("| " & b.label & " | " &
      formatFixed(float64(b.compileWallNs) / 1e9, 3) & " | " &
      formatFixed(stats.min / 1e6, 3) & " | " &
      formatFixed(stats.min * float64(effRepeat) / 1e6, 3) & " | " &
      formatFixed(stats.median / 1e6, 3) & " | " &
      formatFixed(stats.max / 1e6, 3) & " | " &
      formatFixed(mibs, 3) & " |")
    resultsJson.add(%*{
      "model": model,
      "backend": b.backend,
      "label": b.label,
      "compile_wall_ns": b.compileWallNs,
      "timing": summaryJson(stats)
    })
  writeFile(outDir / "input.json", workload.input)
  let mdText = mdLines.join("\n") & "\n"
  let reportJson = %*{
    "schema": "nifty-json-" & model & "-nim-v1",
    "model": model,
    "records": records,
    "repeat": effRepeat,
    "samples": effSamples,
    "warmups": warmups,
    "input_bytes": workload.input.len,
    "input_sha256": workload.sha256,
    "checksum": workload.checksum,
    "results": resultsJson
  }
  writeFile(outDir / "results.json", reportJson.pretty() & "\n")
  writeFile(outDir / "results.md", mdText)
  stdout.write(mdText)
  stdout.flushFile()

when isMainModule:
  var
    model = "document"
    outputDir = ""
    compilerPath = ""
    ccOverride = ""
    records = 128
    repeatCount = -1
    samples = -1
    warmups = 1
    opt = "speed"
  let args = commandLineParams()
  var i = 0
  while i < args.len:
    let a = args[i]
    if a == "--model" and i + 1 < args.len:
      model = args[i + 1]; inc i
    elif a.startsWith("--model="):
      model = a["--model=".len .. ^1]
    elif a == "--output" and i + 1 < args.len:
      outputDir = args[i + 1]; inc i
    elif a.startsWith("--output="):
      outputDir = a["--output=".len .. ^1]
    elif a == "--compiler" and i + 1 < args.len:
      compilerPath = args[i + 1]; inc i
    elif a.startsWith("--compiler="):
      compilerPath = a["--compiler=".len .. ^1]
    elif a == "--cc" and i + 1 < args.len:
      ccOverride = args[i + 1]; inc i
    elif a.startsWith("--cc="):
      ccOverride = a["--cc=".len .. ^1]
    elif a == "--records" and i + 1 < args.len:
      records = parseInt(args[i + 1]); inc i
    elif a == "--repeat" and i + 1 < args.len:
      repeatCount = parseInt(args[i + 1]); inc i
    elif a == "--samples" and i + 1 < args.len:
      samples = parseInt(args[i + 1]); inc i
    elif a == "--warmups" and i + 1 < args.len:
      warmups = parseInt(args[i + 1]); inc i
    elif a == "--opt" and i + 1 < args.len:
      opt = args[i + 1]; inc i
    else:
      stderr.writeLine("run_json: unknown argument " & a)
      quit(2)
    inc i
  try:
    discard runJsonBenchmark(model, outputDir, compilerPath, ccOverride,
      records, repeatCount, samples, warmups, opt)
  except CatchableError as e:
    stderr.writeLine("json benchmark failed: " & e.msg)
    quit(1)
