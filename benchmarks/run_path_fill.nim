## Pure Nim line-only A path-filling benchmark runner with point-in-polygon oracle.
import std/[json, os, strutils]
import benchmark_lock

type
  PathFillVariantTiming* = object
    backend*: string
    compileWallNs*: int64
    timing*: SummaryStats

  PathFillSuiteResult* = object
    size*: int
    repeatCount*: int
    samples*: int
    warmups*: int
    results*: seq[PathFillVariantTiming]

proc pathFillOracle(size: int): tuple[masks: array[16, seq[uint8]], checksums: array[16, int64]] =
  const
    Contour0 = [(4, 60), (25, 4), (39, 4), (60, 60), (47, 60), (42, 46), (22, 46), (17, 60)]
    Contour1 = [(26, 35), (32, 17), (38, 35)]
  let
    subsize = size * 4
    stride = subsize + 1
  var
    prefix = newSeq[int32](stride * stride)
    edges: seq[tuple[ex, ey, dx, dy: int64]]
  proc addContour(pts: openArray[(int, int)]) =
    for i in 0 ..< pts.len:
      var a = pts[i]
      var b = pts[(i + 1) mod pts.len]
      if a[1] == b[1]:
        continue
      if a[1] > b[1]:
        swap(a, b)
      edges.add((int64(a[0] * size), int64(a[1] * size),
        int64((b[0] - a[0]) * size), int64((b[1] - a[1]) * size)))
  addContour(Contour0)
  addContour(Contour1)
  for y in 0 ..< subsize:
    let py = int64(y * 16 + 8)
    var active: seq[tuple[ex, ey, dx, dy: int64]]
    for e in edges:
      if e.ey <= py and py < e.ey + e.dy:
        active.add(e)
    var rowSum = 0'i32
    let
      previous = y * stride
      current = (y + 1) * stride
    for x in 0 ..< subsize:
      let px = int64(x * 16 + 8)
      var inside = false
      for e in active:
        if (e.ex - px) * e.dy + (py - e.ey) * e.dx > 0:
          inside = not inside
      if inside:
        inc rowSum
      prefix[current + x + 1] = prefix[previous + x + 1] + rowSum
  for phase in 0 ..< 16:
    let
      shiftX = phase mod 4
      shiftY = phase div 4
    var mask = newSeq[uint8](size * size)
    var sumVal = 0'i64
    var idx = 0
    for y in 0 ..< size:
      let
        top = max(0, y * 4 - shiftY) * stride
        bottom = (y * 4 + 4 - shiftY) * stride
      for x in 0 ..< size:
        let
          left = max(0, x * 4 - shiftX)
          right = x * 4 + 4 - shiftX
          cov = uint8(prefix[bottom + right] - prefix[top + right] -
            prefix[bottom + left] + prefix[top + left])
        mask[idx] = cov
        sumVal += int64(cov) * int64(idx + 1)
        inc idx
    result.masks[phase] = mask
    result.checksums[phase] = sumVal

proc configurePathFillSource(rawText: string, size, repeatCount: int,
    host: HostInfo): string =
  result = rawText.replace("\r\n", "\n")
  result = replaceUniqueConst(result, "ImageSize", size)
  result = replaceUniqueConst(result, "Repetitions", repeatCount)
  result = replaceUniqueConst(result, "ClockId", 1)
  if host.system == "Windows":
    let oldDecl = "extern \"libc\":\n  proc clock_gettime(clock: int32, value: var Timespec): int32"
    if result.count(oldDecl) != 1:
      raise newException(BenchmarkError, "Expected unique POSIX clock declaration in path_fill.nifty")
    let pathClock = WindowsClock.replace("benchmarkClock", "pathBenchmarkClock")
    result = result.replace(oldDecl, pathClock)
    result = result.replace("clock_gettime(ClockId,", "pathBenchmarkClock(")

proc parsePathFillOutput(rawOut: string, size, repeatCount: int,
    masks: array[16, seq[uint8]], checksums: array[16, int64]): float64 =
  let clean = rawOut.replace("\r\n", "\n")
  if clean.len == 0 or clean[^1] != '\n' or
      clean.len > 16 * size * size + repeatCount * 80 + 4096:
    raise newException(BenchmarkError, "Invalid path-fill output size or framing")
  let lines = clean[0 ..< clean.len - 1].split('\n')
  if lines.len != 8 + repeatCount + 16 or lines[0] != "NIFTY_PATH_FILL_V1":
    raise newException(BenchmarkError, "Incomplete path-fill protocol")
  let
    szVal = parseHeaderField(lines[1], "size")
    repVal = parseHeaderField(lines[2], "repeat")
    startSec = parseHeaderField(lines[3], "start_sec")
    startNsec = parseHeaderField(lines[4], "start_nsec")
    endSec = parseHeaderField(lines[5], "end_sec")
    endNsec = parseHeaderField(lines[6], "end_nsec")
  if szVal != int64(size) or repVal != int64(repeatCount) or
      lines[7] != "clock_status 0 0":
    raise newException(BenchmarkError, "Path-fill workload or clock failure")
  let elapsed = (endSec - startSec) * 1_000_000_000'i64 + endNsec - startNsec
  if elapsed <= 0 or startNsec >= 1_000_000_000'i64 or
      endNsec >= 1_000_000_000'i64:
    raise newException(BenchmarkError, "Invalid path-fill monotonic interval")
  for idx in 0 ..< repeatCount:
    let expLine = "fill_checksum " & $idx & " " & $checksums[idx mod 16]
    if lines[8 + idx] != expLine:
      raise newException(BenchmarkError, "Fill checksum mismatch at repetition " & $idx)
  for phase in 0 ..< 16:
    var expCoverage = newStringOfCap(12 + masks[phase].len)
    expCoverage.add("coverage " & $phase & " ")
    for cov in masks[phase]:
      expCoverage.add(char(int(cov) + 97))
    if lines[8 + repeatCount + phase] != expCoverage:
      raise newException(BenchmarkError,
        "Exact coverage differs from point-in-polygon oracle at phase " & $phase)
  float64(elapsed) / float64(repeatCount)

proc runPathFillBenchmark*(outputDir = "", compilerPath = "", ccOverride = "",
    size = 128, repeatCount = 32, samples = 100, warmups = 1,
    opt = "speed", timeoutSec = 300.0): PathFillSuiteResult =
  let
    root = repoRoot()
    host = detectHostInfo()
    compiler = if compilerPath.len > 0: absolutePath(compilerPath)
      else: defaultCompilerPath()
    cc = resolveCc(ccOverride)
    outDir = if outputDir.len > 0: absolutePath(outputDir)
      else: root / "benchmarks" / "output" / "path-fill"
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
    (masks, checksums) = pathFillOracle(size)
    handCText = readFile(root / "benchmarks" / "path_fill_hand.c")
    niftyText = readFile(root / "benchmarks" / "path_fill.nifty")
    asmSource = defaultHandAsmSource("path_fill", host)
    asmBytes = if "hand-asm" in backends: readFile(asmSource) else: ""
    asmManifest = asmSource.parentDir / "path_fill_manifest.json"
    extraEnv = @[("CC", cc)]

  type BuiltPath = object
    backend: string
    executable: string
    compileWallNs: int64
    samplesNs: seq[float64]

  var built: seq[BuiltPath]
  for b in backends:
    let bdir = outDir / "build" / ($size & "-r" & $repeatCount) / b
    createDir(bdir)
    let exe = bdir / (when defined(windows): "path_fill.exe" else: "path_fill")
    if fileExists(exe): removeFile(exe)
    var cmd: seq[string]
    if b in ["hand-asm", "hand-c"]:
      let cSrc = bdir / "path_fill.c"
      writeFile(cSrc, handCText.replace("\r\n", "\n"))
      cmd = @[cc] & StraightCFlags & @[
        "-DIMAGE_SIZE=" & $size,
        "-DREPETITIONS=" & $repeatCount,
        "-DCLOCK_ID=1",
        cSrc, "-o", exe
      ]
      if b == "hand-asm":
        let sPath = bdir / "path_fill_hand.S"
        writeFile(sPath, asmBytes)
        if fileExists(asmManifest):
          copyFile(asmManifest, bdir / "path_fill_manifest.json")
        cmd.add(handAsmFlags(host))
        cmd.add(["-DPATH_FILL_HAND_ASM", sPath])
      when defined(windows):
        cmd.add("-static")
    else:
      let nSrc = bdir / "path_fill.nifty"
      writeFile(nSrc, configurePathFillSource(niftyText, size, repeatCount, host))
      cmd = @[compiler, "build", nSrc, "--backend:" & b,
        "--opt:" & opt, "-o", exe]
    let res = runLockedCommand(cmd, timeoutSec = timeoutSec, extraEnv = extraEnv)
    writeFile(bdir / "build.stdout", res.stdout)
    writeFile(bdir / "build.stderr", res.stderr)
    if binaryArchitecture(exe) != host.physicalArch:
      raise newException(BenchmarkError, "Unexpected path-fill executable architecture: " & b)
    stderr.writeLine("Built path-fill/" & b & " in " &
      formatFixed(float64(res.wallNs) / 1e9, 3) & "s")
    built.add(BuiltPath(
      backend: b,
      executable: exe,
      compileWallNs: res.wallNs
    ))

  for roundIdx in 0 ..< (warmups + samples):
    let offset = roundIdx mod built.len
    for step in 0 ..< built.len:
      let bi = (offset + step) mod built.len
      let runRes = runLockedCommand(@[built[bi].executable],
        timeoutSec = timeoutSec, extraEnv = extraEnv)
      if runRes.stderr.len > 0:
        raise newException(BenchmarkError, runRes.stderr)
      let nsPerFill = parsePathFillOutput(runRes.stdout, size, repeatCount,
        masks, checksums)
      if roundIdx >= warmups:
        built[bi].samplesNs.add(nsPerFill)

  result = PathFillSuiteResult(
    size: size,
    repeatCount: repeatCount,
    samples: samples,
    warmups: warmups
  )
  var mdLines = @[
    "# Line-only A path filling",
    "",
    host.system & " " & host.physicalArch & "; " & $size & " x " & $size &
      " pixels, 11 line segments, two contours, even-odd fill, 4x4 sampling.",
    "",
    "| Backend | Build (ms) | Best (us/fill) | Best batch (ms) | Median (us) | Max (us) | Fills/s |",
    "| --- | ---: | ---: | ---: | ---: | ---: | ---: |"
  ]
  var resultsJson = newJArray()
  for b in built:
    let stats = summarize(b.samplesNs)
    let label =
      if b.backend == "hand-asm": backendLabel("hand-asm", host, host.physicalArch)
      elif b.backend == "hand-c": "Hand C"
      elif b.backend == "c": "Nifty C"
      else: b.backend.toUpperAscii()
    result.results.add(PathFillVariantTiming(
      backend: b.backend,
      compileWallNs: b.compileWallNs,
      timing: stats
    ))
    mdLines.add("| " & label & " | " &
      formatFixed(float64(b.compileWallNs) / 1e6, 3) & " | " &
      formatFixed(stats.min / 1000.0, 3) & " | " &
      formatFixed(stats.min * float64(repeatCount) / 1e6, 3) & " | " &
      formatFixed(stats.median / 1000.0, 3) & " | " &
      formatFixed(stats.max / 1000.0, 3) & " | " &
      formatFixed(1e9 / stats.min, 0) & " |")
    resultsJson.add(%*{
      "backend": b.backend,
      "compile_wall_ns": b.compileWallNs,
      "timing": summaryJson(stats)
    })
  let mdText = mdLines.join("\n") & "\n"
  let reportJson = %*{
    "schema": "nifty-path-fill-nim-v1",
    "size": size,
    "repeat": repeatCount,
    "samples": samples,
    "warmups": warmups,
    "results": resultsJson
  }
  writeFile(outDir / "results.json", reportJson.pretty() & "\n")
  writeFile(outDir / "results.md", mdText)
  stdout.write(mdText)
  stdout.flushFile()

when isMainModule:
  var
    outputDir = ""
    compilerPath = ""
    ccOverride = ""
    size = 128
    repeatCount = 32
    samples = 100
    warmups = 1
    opt = "speed"
  let args = commandLineParams()
  var i = 0
  while i < args.len:
    let a = args[i]
    if a == "--output" and i + 1 < args.len:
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
    elif a == "--size" and i + 1 < args.len:
      size = parseInt(args[i + 1]); inc i
    elif a == "--repeat" and i + 1 < args.len:
      repeatCount = parseInt(args[i + 1]); inc i
    elif a == "--samples" and i + 1 < args.len:
      samples = parseInt(args[i + 1]); inc i
    elif a == "--warmups" and i + 1 < args.len:
      warmups = parseInt(args[i + 1]); inc i
    elif a == "--opt" and i + 1 < args.len:
      opt = args[i + 1]; inc i
    else:
      stderr.writeLine("run_path_fill: unknown argument " & a)
      quit(2)
    inc i
  try:
    discard runPathFillBenchmark(outputDir, compilerPath, ccOverride,
      size, repeatCount, samples, warmups, opt)
  except CatchableError as e:
    stderr.writeLine("path-fill benchmark failed: " & e.msg)
    quit(1)
