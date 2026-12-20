## Pure Nim arithmetic and memory kernels benchmark runner with exact Nim oracles.
import std/[json, os, strutils, tables]
import benchmark_lock

const
  KernelWorkloads* = ["dot", "histogram", "chase"]

type
  KernelVariantTiming* = object
    workload*: string
    backend*: string
    compileWallNs*: int64
    timing*: SummaryStats

  KernelSuiteResult* = object
    samples*: int
    warmups*: int
    results*: seq[KernelVariantTiming]

proc kernelOracle(workload: string, size, repeatCount: int): seq[seq[int64]] =
  if workload == "dot":
    var total = 0'i64
    for i in 1 ..< size:
      let a = int64((i * 17 + 3) mod 63 - 31)
      let b = int64((i * 29 + 11) mod 63 - 31)
      total += a * b
    result = newSeq[seq[int64]](repeatCount)
    for r in 0 ..< repeatCount:
      result[r] = @[total + int64((r mod 63) - 31) * int64(11 - 31)]
  elif workload == "histogram":
    var
      state = 12345'u64
      counts: array[256, int64]
      firstVal = -1
    for _ in 0 ..< size:
      state = (state * 1664525'u64 + 1013904223'u64) and 0xffffffff'u64
      let value = int(state shr 24)
      if firstVal < 0:
        firstVal = value
      inc counts[value]
    dec counts[firstVal]
    result = newSeq[seq[int64]](repeatCount)
    for r in 0 ..< repeatCount:
      var row = newSeq[int64](256)
      for i in 0 ..< 256:
        row[i] = counts[i] + (if i == (r mod 256): 1'i64 else: 0'i64)
      result[r] = row
  else:
    var
      state = 12345'u64
      order = newSeq[int](size)
      positions = newSeq[int](size)
    for i in 0 ..< size:
      order[i] = i
    for i in 0 ..< size:
      state = (state * 1664525'u64 + 1013904223'u64) and 0xffffffff'u64
      let j = int(state mod uint64(i + 1))
      swap(order[i], order[j])
    for i, val in order:
      positions[val] = i
    result = newSeq[seq[int64]](repeatCount)
    for r in 0 ..< repeatCount:
      let targetIdx = (positions[r mod size] + 17) mod size
      result[r] = @[int64(order[targetIdx])]

proc configureKernelSource(rawText, workload: string, size, repeatCount: int,
    host: HostInfo): string =
  let wIdx = KernelWorkloads.find(workload)
  result = rawText.replace("\r\n", "\n")
  result = replaceUniqueConst(result, "Workload", wIdx)
  result = replaceUniqueConst(result, "Size", size)
  result = replaceUniqueConst(result, "Repetitions", repeatCount)
  result = replaceUniqueConst(result, "ClockId", 1)
  if host.system == "Windows":
    let oldDecl = "extern \"libc\":\n  proc clock_gettime(clock: int32, value: var Timespec): int32"
    if result.count(oldDecl) != 1:
      raise newException(BenchmarkError, "Expected unique POSIX clock declaration in kernels.nifty")
    result = result.replace(oldDecl, WindowsClock)
    result = result.replace("clock_gettime(ClockId,", "benchmarkClock(")

proc parseKernelOutput(rawOut, workload: string, size, repeatCount: int,
    expected: seq[seq[int64]]): float64 =
  let clean = rawOut.replace("\r\n", "\n")
  var totalRows = 0
  for row in expected:
    totalRows += row.len
  if clean.len == 0 or clean[^1] != '\n' or clean.len > 1024 + totalRows * 80:
    raise newException(BenchmarkError, "Invalid kernel output framing")
  let lines = clean[0 ..< clean.len - 1].split('\n')
  if lines.len != 9 + totalRows or lines[0] != "NIFTY_KERNELS_V1":
    raise newException(BenchmarkError, "Incomplete kernel protocol")
  let
    wVal = parseHeaderField(lines[1], "workload")
    sVal = parseHeaderField(lines[2], "size")
    rVal = parseHeaderField(lines[3], "repeat")
    startSec = parseHeaderField(lines[4], "start_sec")
    startNsec = parseHeaderField(lines[5], "start_nsec")
    endSec = parseHeaderField(lines[6], "end_sec")
    endNsec = parseHeaderField(lines[7], "end_nsec")
  if wVal != int64(KernelWorkloads.find(workload)) or sVal != int64(size) or
      rVal != int64(repeatCount):
    raise newException(BenchmarkError, "Kernel workload header mismatch")
  let elapsed = (endSec - startSec) * 1_000_000_000'i64 + endNsec - startNsec
  if lines[8] != "clock_status 0 0" or elapsed <= 0 or
      startNsec >= 1_000_000_000'i64 or endNsec >= 1_000_000_000'i64:
    raise newException(BenchmarkError, "Invalid kernel clock interval or status")
  var pos = 9
  for r, values in expected:
    for i, val in values:
      let expLine = "result " & $r & " " & $i & " " & $val
      if lines[pos] != expLine:
        raise newException(BenchmarkError,
          workload & ": incorrect result at repetition " & $r & ", element " & $i)
      inc pos
  float64(elapsed) / float64(repeatCount)

proc runKernelsBenchmark*(outputDir = "", compilerPath = "", ccOverride = "",
    samples = 100, warmups = 1, opt = "speed",
    timeoutSec = 300.0): KernelSuiteResult =
  let
    root = repoRoot()
    host = detectHostInfo()
    compiler = if compilerPath.len > 0: absolutePath(compilerPath)
      else: defaultCompilerPath()
    cc = resolveCc(ccOverride)
    outDir = if outputDir.len > 0: absolutePath(outputDir)
      else: root / "benchmarks" / "output" / "kernels"
  if not fileExists(compiler):
    raise newException(BenchmarkError, "Compiler does not exist: " & compiler)
  if cc.len == 0:
    raise newException(BenchmarkError, "C compiler not found")
  createDir(outDir)
  for f in ["results.json", "results.md"]:
    if fileExists(outDir / f): removeFile(outDir / f)
  var backends: seq[string]
  if host.physicalArch == "amd64" and not host.runnerTranslated:
    backends.add("hand-asm")
  backends.add(["hand-c", "c", host.physicalArch])
  let
    defaultSizes = {"dot": 1048576, "histogram": 1048576, "chase": 65536}.toTable
    defaultReps = {"dot": 1, "histogram": 8, "chase": 8}.toTable
    niftyRaw = readFile(root / "benchmarks" / "kernels.nifty")
    extraEnv = @[("CC", cc)]

  type BuiltKernel = object
    workload: string
    backend: string
    executable: string
    compileWallNs: int64
    samplesNs: seq[float64]

  var oracles = initTable[string, seq[seq[int64]]]()
  var built: seq[BuiltKernel]
  for w in KernelWorkloads:
    let sz = defaultSizes[w]
    let rep = defaultReps[w]
    oracles[w] = kernelOracle(w, sz, rep)
    for b in backends:
      let bdir = outDir / "build" / w / b
      createDir(bdir)
      let exe = bdir / (when defined(windows): "kernel.exe" else: "kernel")
      if fileExists(exe): removeFile(exe)
      var cmd: seq[string]
      if b in ["hand-c", "hand-asm"]:
        let drv = bdir / "kernels_driver.c"
        copyFile(root / "benchmarks" / "kernels_driver.c", drv)
        let implOrig = if b == "hand-c": root / "benchmarks" / "kernels_hand.c"
          else: root / "benchmarks" / "amd64" / "kernels_hand.S"
        let implCopy = bdir / implOrig.extractFilename
        copyFile(implOrig, implCopy)
        cmd = @[cc] & StraightCFlags & @[
          "-DKERNEL_SIZE=" & $sz,
          "-DREPETITIONS=" & $rep,
          "-DWORKLOAD=" & $KernelWorkloads.find(w),
          "-DCLOCK_ID=1",
          drv, implCopy, "-o", exe
        ]
        when defined(windows):
          cmd.add("-static")
      else:
        let nSrc = bdir / "kernel.nifty"
        writeFile(nSrc, configureKernelSource(niftyRaw, w, sz, rep, host))
        cmd = @[compiler, "build", nSrc, "--backend:" & b,
          "--opt:" & opt, "-o", exe]
      let res = runLockedCommand(cmd, timeoutSec = timeoutSec, extraEnv = extraEnv)
      writeFile(bdir / "build.stdout", res.stdout)
      writeFile(bdir / "build.stderr", res.stderr)
      if binaryArchitecture(exe) != host.physicalArch:
        raise newException(BenchmarkError, "Unexpected kernel executable architecture: " & b)
      stderr.writeLine("Built " & w & "/" & b & " in " &
        formatFixed(float64(res.wallNs) / 1e9, 2) & "s")
      built.add(BuiltKernel(
        workload: w,
        backend: b,
        executable: exe,
        compileWallNs: res.wallNs
      ))

  for w in KernelWorkloads:
    var indices: seq[int]
    for idx in 0 ..< built.len:
      if built[idx].workload == w:
        indices.add(idx)
    let
      sz = defaultSizes[w]
      rep = defaultReps[w]
      exp = oracles[w]
    for roundIdx in 0 ..< (warmups + samples):
      let offset = roundIdx mod indices.len
      for step in 0 ..< indices.len:
        let bi = indices[(offset + step) mod indices.len]
        let runRes = runLockedCommand(@[built[bi].executable],
          timeoutSec = timeoutSec, extraEnv = extraEnv)
        if runRes.stderr.len > 0:
          raise newException(BenchmarkError, runRes.stderr)
        let nsPerIter = parseKernelOutput(runRes.stdout, w, sz, rep, exp)
        if roundIdx >= warmups:
          built[bi].samplesNs.add(nsPerIter)

  result = KernelSuiteResult(samples: samples, warmups: warmups)
  var mdLines = @[
    "# Arithmetic and memory kernels",
    "",
    host.system & " " & host.physicalArch & "; " & $samples &
      " timed samples. Fixed sizes and repetitions are shown per workload.",
    "",
    "Best = minimum timed batch divided by its fixed repetition count. Every result matches the independent Nim oracle.",
    "",
    "| Workload | Backend | Elements | Repetitions | Best batch (us) | Best (us/op) | Median (us/op) | Max (us/op) |",
    "| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |"
  ]
  var resultsJson = newJArray()
  for b in built:
    let stats = summarize(b.samplesNs)
    let rep = defaultReps[b.workload]
    let sz = defaultSizes[b.workload]
    result.results.add(KernelVariantTiming(
      workload: b.workload,
      backend: b.backend,
      compileWallNs: b.compileWallNs,
      timing: stats
    ))
    mdLines.add("| " & b.workload & " | " & b.backend & " | " & $sz & " | " &
      $rep & " | " & formatFixed(stats.min * float64(rep) / 1000.0, 3) &
      " | " & formatFixed(stats.min / 1000.0, 3) & " | " &
      formatFixed(stats.median / 1000.0, 3) & " | " &
      formatFixed(stats.max / 1000.0, 3) & " |")
    resultsJson.add(%*{
      "workload": b.workload,
      "backend": b.backend,
      "compile_wall_ns": b.compileWallNs,
      "timing": summaryJson(stats)
    })
  let mdText = mdLines.join("\n") & "\n"
  let reportJson = %*{
    "schema": "nifty-kernels-nim-v1",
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
    elif a == "--samples" and i + 1 < args.len:
      samples = parseInt(args[i + 1]); inc i
    elif a == "--warmups" and i + 1 < args.len:
      warmups = parseInt(args[i + 1]); inc i
    elif a == "--opt" and i + 1 < args.len:
      opt = args[i + 1]; inc i
    else:
      stderr.writeLine("run_kernels: unknown argument " & a)
      quit(2)
    inc i
  try:
    discard runKernelsBenchmark(outputDir, compilerPath, ccOverride,
      samples, warmups, opt)
  except CatchableError as e:
    stderr.writeLine("kernel benchmark failed: " & e.msg)
    quit(1)
