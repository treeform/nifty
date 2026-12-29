## Pure Nim raytracer benchmark runner validating against independent RGB goldens.
import std/[json, os, strutils]
import benchmark_lock

type
  RayBackendTiming* = object
    backend*: string
    label*: string
    compileWallNs*: int64
    renderNsPerFrame*: SummaryStats

  RaySuiteResult* = object
    size*: int
    repeatCount*: int
    samples*: int
    warmups*: int
    backends*: seq[RayBackendTiming]

proc loadRayReference(refDir: string, size: int): string =
  let rgbPath = refDir / ($size & ".rgb")
  let manifestPath = refDir / "manifest.json"
  if not fileExists(rgbPath):
    return ""
  if not fileExists(manifestPath):
    raise newException(BenchmarkError,
      "Raytracer reference manifest missing: " & manifestPath)
  let
    manifest = parseJson(readFile(manifestPath))
    entry = manifest{"images", $size}
  if entry.isNil:
    raise newException(BenchmarkError,
      "Raytracer reference lacks manifest entry for size " & $size)
  let pixels = readFile(rgbPath)
  var sumBytes = 0'i64
  for ch in pixels:
    sumBytes += int64(ord(ch))
  if pixels.len != size * size * 3 or
      entry{"bytes"}.getBiggestInt() != int64(size * size * 3) or
      entry{"checksum"}.getBiggestInt() != sumBytes or
      entry{"sha256"}.getStr() != sha256Hex(pixels):
    raise newException(BenchmarkError,
      "Independent raytracer golden failed manifest validation: " & rgbPath)
  pixels

proc configureRaySource(rawText: string, size, repeatCount: int,
    host: HostInfo): string =
  result = rawText.replace("\r\n", "\n")
  result = replaceUniqueConst(result, "ImageSize", size)
  result = replaceUniqueConst(result, "Repetitions", repeatCount)
  result = replaceUniqueConst(result, "EmitPixels", 1)
  result = replaceUniqueConst(result, "ClockId", 1)
  if host.system == "Windows" and "proc clock_gettime" in result:
    let oldDecl = "extern \"libc\":\n  proc clock_gettime(clock: int32, value: var Timespec): int32"
    if result.count(oldDecl) != 1:
      raise newException(BenchmarkError, "Expected unique POSIX clock declaration in raytracer.nifty")
    result = result.replace(oldDecl, WindowsClock)
    result = result.replace("clock_gettime(ClockId,", "benchmarkClock(")

proc parseRayOutput*(rawOut: string, size, repeatCount: int): tuple[elapsedNs: int64, pixels: string] =
  let clean = rawOut.replace("\r\n", "\n")
  if clean.len == 0 or clean[^1] != '\n' or '\r' in clean or
      clean.len > 1024 + size * size * 16:
    raise newException(BenchmarkError, "Raytracer output has invalid framing")
  let lines = clean[0 ..< clean.len - 1].split('\n')
  if lines.len != 10 + size * size or lines[0] != "NIFTY_RAY_V1":
    raise newException(BenchmarkError, "Incomplete NIFTY_RAY_V1 protocol")
  let
    szVal = parseHeaderField(lines[1], "size")
    repVal = parseHeaderField(lines[2], "repeat")
    startSec = parseHeaderField(lines[3], "start_sec")
    startNsec = parseHeaderField(lines[4], "start_nsec")
    endSec = parseHeaderField(lines[5], "end_sec")
    endNsec = parseHeaderField(lines[6], "end_nsec")
  if szVal != int64(size) or repVal != int64(repeatCount) or
      lines[7] != "clock_status 0 0":
    raise newException(BenchmarkError, "Raytracer dimensions, repeat, or clock failed")
  let
    checksum = parseHeaderField(lines[8], "checksum")
    batchChecksum = parseHeaderField(lines[9], "batch_checksum")
    elapsed = (endSec - startSec) * 1_000_000_000'i64 + endNsec - startNsec
  if startNsec >= 1_000_000_000'i64 or endNsec >= 1_000_000_000'i64 or
      elapsed <= 0:
    raise newException(BenchmarkError, "Invalid raytracer monotonic interval")
  if batchChecksum != int64(repeatCount) * checksum:
    raise newException(BenchmarkError, "Raytracer batch_checksum mismatch")
  var pixels = newString(size * size * 3)
  var pixelSum = 0'i64
  for idx in 0 ..< (size * size):
    let line = lines[10 + idx]
    let parts = line.split(' ')
    if parts.len != 4 or parts[0] != "rgb":
      raise newException(BenchmarkError, "Invalid RGB pixel line")
    let r = parseInt(parts[1])
    let g = parseInt(parts[2])
    let b = parseInt(parts[3])
    if r < 0 or r > 255 or g < 0 or g > 255 or b < 0 or b > 255:
      raise newException(BenchmarkError, "RGB channel outside 0..255")
    pixels[idx * 3] = char(r)
    pixels[idx * 3 + 1] = char(g)
    pixels[idx * 3 + 2] = char(b)
    pixelSum += int64(r + g + b)
  if pixelSum != checksum:
    raise newException(BenchmarkError, "Raytracer checksum does not match RGB pixels")
  (elapsed, pixels)

proc runRayBenchmark*(outputDir = "", compilerPath = "", ccOverride = "",
    size = 64, repeatCount = 8, samples = 20, warmups = 1,
    timeoutSec = 300.0, singlePrecision = false): RaySuiteResult =
  let
    root = repoRoot()
    host = detectHostInfo()
    compiler = if compilerPath.len > 0: absolutePath(compilerPath)
      else: defaultCompilerPath()
    cc = resolveCc(ccOverride)
    outDir = if outputDir.len > 0: absolutePath(outputDir)
      else: root / "benchmarks" / "output" /
        (if singlePrecision: "raytracer-float32" else: "raytracer")
  if not fileExists(compiler):
    raise newException(BenchmarkError, "Compiler does not exist: " & compiler)
  if cc.len == 0:
    raise newException(BenchmarkError, "C compiler not found")
  createDir(outDir)
  for f in ["results.json", "results.md"]:
    if fileExists(outDir / f): removeFile(outDir / f)
  var backends: seq[string]
  if handAsmSupported(host) and not singlePrecision:
    backends.add("hand-asm")
  backends.add(["c-straight", "c", host.physicalArch])
  var expectedPixels = if singlePrecision: ""
    else: loadRayReference(root / "benchmarks" / "reference", size)
  let
    sourceStem = if singlePrecision: "raytracer_float32" else: "raytracer"
    straightBytes = readFile(root / "benchmarks" / (sourceStem & "_straight.c"))
    niftyRaw = readFile(root / "benchmarks" / (sourceStem & ".nifty"))
    asmSource = defaultHandAsmSource("raytracer", host)
    asmBytes = if "hand-asm" in backends: readFile(asmSource) else: ""
    asmManifest = asmSource.parentDir / "raytracer_manifest.json"
    extraEnv = @[("CC", cc)]

  type BuiltRay = object
    backend: string
    label: string
    executable: string
    compileWallNs: int64
    samplesNs: seq[float64]

  var built: seq[BuiltRay]
  for b in backends:
    let bdir = outDir / "build" / ($size & "x" & $size & "-r" & $repeatCount) / b
    createDir(bdir)
    let exe = bdir / (when defined(windows): "raytracer.exe" else: "raytracer")
    if fileExists(exe): removeFile(exe)
    var cmd: seq[string]
    if b in ["hand-asm", "c-straight"]:
      let cSrc = bdir / "raytracer_straight.c"
      writeFile(cSrc, straightBytes)
      cmd = @[cc] & StraightCFlags & @[
        "-DIMAGE_SIZE=" & $size,
        "-DREPETITIONS=" & $repeatCount,
        "-DCLOCK_ID=1",
        "-DEMIT_PIXELS=1",
        "-o", exe, cSrc, "-lm"
      ]
      when defined(windows):
        cmd.add("-static")
      if b == "hand-asm":
        let sPath = bdir / "raytracer_hand.S"
        writeFile(sPath, asmBytes)
        if fileExists(asmManifest):
          copyFile(asmManifest, bdir / "raytracer_manifest.json")
        cmd.add("-DRAY_HAND_ASM")
        cmd.add(handAsmFlags(host))
        cmd.add(sPath)
    else:
      let nSrc = bdir / "raytracer.nifty"
      writeFile(nSrc, configureRaySource(niftyRaw, size, repeatCount, host))
      cmd = @[compiler, "build", nSrc, "--backend:" & b, "-o", exe]
    let res = runLockedCommand(cmd, timeoutSec = timeoutSec, extraEnv = extraEnv)
    writeFile(bdir / "build.stdout", res.stdout)
    writeFile(bdir / "build.stderr", res.stderr)
    let arch = binaryArchitecture(exe)
    if arch != host.physicalArch:
      raise newException(BenchmarkError, "Unexpected raytracer executable architecture: " & b)
    stderr.writeLine("Built raytracer/" & b & " in " &
      formatFixed(float64(res.wallNs) / 1e9, 3) & "s")
    built.add(BuiltRay(
      backend: b,
      label: backendLabel(b, host, arch),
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
        raise newException(BenchmarkError,
          "Unexpected raytracer stderr (" & built[bi].backend & "): " &
          runRes.stderr[0 ..< min(2000, runRes.stderr.len)])
      let (elapsedNs, pixels) = parseRayOutput(runRes.stdout, size, repeatCount)
      if expectedPixels.len == 0:
        expectedPixels = pixels
      elif pixels != expectedPixels:
        raise newException(BenchmarkError,
          "Raytracer RGB mismatch for " & built[bi].backend)
      if roundIdx >= warmups:
        built[bi].samplesNs.add(float64(elapsedNs) / float64(repeatCount))

  result = RaySuiteResult(
    size: size,
    repeatCount: repeatCount,
    samples: samples,
    warmups: warmups
  )
  var mdLines = @[
    "Nifty raytracer " & (if singlePrecision: "float32" else: "float64") &
      ": " & $size & " x " & $size,
    "",
    "| Backend | Compile (ms) | Best (ms/frame) | Best batch (ms) | Median (ms) | Max (ms) |",
    "| --- | ---: | ---: | ---: | ---: | ---: |"
  ]
  var backendsJson = newJArray()
  for b in built:
    let stats = summarize(b.samplesNs)
    result.backends.add(RayBackendTiming(
      backend: b.backend,
      label: b.label,
      compileWallNs: b.compileWallNs,
      renderNsPerFrame: stats
    ))
    mdLines.add("| " & b.label & " | " &
      formatFixed(float64(b.compileWallNs) / 1e6, 3) & " | " &
      formatFixed(stats.min / 1e6, 3) & " | " &
      formatFixed(stats.min * float64(repeatCount) / 1e6, 3) & " | " &
      formatFixed(stats.median / 1e6, 3) & " | " &
      formatFixed(stats.max / 1e6, 3) & " |")
    backendsJson.add(%*{
      "backend": b.backend,
      "label": b.label,
      "compile_wall_ns": b.compileWallNs,
      "render_ns_per_frame": summaryJson(stats)
    })
  let mdText = mdLines.join("\n") & "\n"
  let reportJson = %*{
    "schema": "nifty-ray-benchmark-nim-v1",
    "benchmark": {
      "size": size,
      "repeat": repeatCount,
      "precision": (if singlePrecision: "float32" else: "float64"),
      "reference": (if singlePrecision: "separate float32 C renderer"
        elif fileExists(root / "benchmarks" / "reference" / ($size & ".rgb")):
          "Nimkey float64 golden"
        else: "cross-backend comparison"),
      "pixel_sha256": sha256Hex(expectedPixels),
      "backends": backendsJson
    }
  }
  writeFile(outDir / "results.json", reportJson.pretty() & "\n")
  writeFile(outDir / "results.md", mdText)
  writeFile(outDir / "raytracer.rgb", expectedPixels)
  stdout.write(mdText)
  stdout.flushFile()

when isMainModule:
  var
    outputDir = ""
    compilerPath = ""
    ccOverride = ""
    size = 64
    repeatCount = 8
    samples = 20
    warmups = 1
    singlePrecision = false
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
    elif a == "--float32":
      singlePrecision = true
    else:
      stderr.writeLine("run: unknown argument " & a)
      quit(2)
    inc i
  try:
    discard runRayBenchmark(outputDir, compilerPath, ccOverride,
      size, repeatCount, samples, warmups, singlePrecision = singlePrecision)
  except CatchableError as e:
    stderr.writeLine("raytracer benchmark failed: " & e.msg)
    quit(1)
