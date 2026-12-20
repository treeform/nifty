## Pure Nim Snappy benchmark runner with independent raw Snappy decoder oracle.
import std/[json, os, strutils, tables]
import benchmark_lock

const
  SnappyKinds* = ["repetitive", "mixed", "random"]
  SnappyLibraryFiles = [
    "snappy.nifty", "snappytypes.nifty",
    "snappycompress.nifty", "snappydecompress.nifty"
  ]
  SnappyTimingScope =
    "Compression and decompression batches are timed separately with monotonic clocks. " &
    "Input generation, hex output, checksums and exact roundtrip comparisons are untimed. " &
    "Each process prewarms both output buffers and reuses their capacities; any codec " &
    "internal allocation remains timed. Clock-call overhead remains included. " &
    "Every call's success is checked; the final bytes of each batch are validated. " &
    "Every sample is a fresh process. Each interval is divided by batch_repeat; " &
    "Snappy timing sums the per-call compression and decompression costs, " &
    "reports the minimum paired roundtrip across all measured batches. " &
    "MiB/s uses uncompressed input bytes once per roundtrip."

type
  SnappyWorkloadTiming* = object
    kind*: string
    compressedBytes*: int
    compressNs*: SummaryStats
    decompressNs*: SummaryStats
    roundtripNs*: SummaryStats

  SnappyBackendResult* = object
    backend*: string
    label*: string
    compileWallNs*: int64
    workloads*: array[3, SnappyWorkloadTiming]

  SnappySuiteResult* = object
    size*: int
    repeatCount*: int
    batchRepeat*: int
    samples*: int
    warmups*: int
    backends*: seq[SnappyBackendResult]

  SnappyFixture = object
    kind: string
    input: string
    checksum: int64
    sha256: string

  SnappyParsedWorkload = object
    kind: string
    compressedBytes: int
    compressedSha256: string
    compressNs: seq[float64]
    decompressNs: seq[float64]
    roundtripNs: seq[float64]

proc rollingDigest(data: string): int64 =
  for ch in data:
    result = (result * 257'i64 + int64(ord(ch))) mod 1000000007'i64

proc snappyDecodeOracle*(data: string, maxOutput: int): string =
  ## Independent raw Snappy reference decoder rejecting malformed blocks.
  var
    cursor = 0
    size = 0'i64
    finishedVarint = false
  for index in 0 ..< 5:
    if cursor >= data.len:
      raise newException(BenchmarkError, "Snappy oracle: truncated length")
    let b = int64(ord(data[cursor]))
    inc cursor
    if index == 4 and b > 15:
      raise newException(BenchmarkError, "Snappy oracle: overflowing length")
    size = size or ((b and 127'i64) shl (7 * index))
    if b < 128:
      finishedVarint = true
      break
  if not finishedVarint:
    raise newException(BenchmarkError, "Snappy oracle: overflowing length")
  if maxOutput < 0 or size > int64(maxOutput):
    raise newException(BenchmarkError, "Snappy oracle: exceeds maxOutput")
  result = newStringOfCap(int(size))
  while cursor < data.len:
    let tag = ord(data[cursor])
    inc cursor
    let kind = tag and 3
    if kind == 0:
      var count = tag shr 2
      if count >= 60:
        let width = count - 59
        if cursor + width > data.len:
          raise newException(BenchmarkError, "Snappy oracle: truncated literal length")
        var ext = 0'u64
        for w in 0 ..< width:
          ext = ext or (uint64(ord(data[cursor + w])) shl (8 * w))
        cursor += width
        if ext > uint64(maxOutput):
          raise newException(BenchmarkError, "Snappy oracle: literal length overflow")
        count = int(ext)
      inc count
      if count > int(size) - result.len or cursor + count > data.len:
        raise newException(BenchmarkError, "Snappy oracle: invalid literal length")
      let oldLen = result.len
      result.setLen(oldLen + count)
      copyMem(addr result[oldLen], unsafeAddr data[cursor], count)
      cursor += count
    else:
      let width = case kind
        of 1: 1
        of 2: 2
        else: 4
      if cursor + width > data.len:
        raise newException(BenchmarkError, "Snappy oracle: truncated copy offset")
      var offset = 0'u64
      for w in 0 ..< width:
        offset = offset or (uint64(ord(data[cursor + w])) shl (8 * w))
      cursor += width
      var count = 0
      if kind == 1:
        offset = offset or (uint64(tag and 224) shl 3)
        count = 4 + ((tag shr 2) and 7)
      else:
        count = 1 + (tag shr 2)
      if offset == 0'u64 or offset > uint64(result.len) or
          count > int(size) - result.len:
        raise newException(BenchmarkError, "Snappy oracle: invalid copy")
      let dist = int(offset)
      for _ in 0 ..< count:
        result.add(result[result.len - dist])
  if result.len != int(size):
    raise newException(BenchmarkError, "Snappy oracle: final length mismatch")

proc expectedFixtures(size: int): array[3, SnappyFixture] =
  const Text = "The quick brown fox jumps over the lazy dog.\n"
  var
    rep = newString(size)
    mix = newString(size)
    rnd = newString(size)
    state = 1'i64
  for i in 0 ..< size:
    rep[i] = Text[i mod Text.len]
    let mv =
      if (i mod 97) < 70: 65 + (i mod 7)
      else: 32 + ((i div 97 + (i mod 13)) mod 95)
    mix[i] = char(mv)
    state = (state * 48271'i64) mod 2147483647'i64
    rnd[i] = char(state mod 256'i64)
  let payloads = [rep, mix, rnd]
  for k in 0 ..< 3:
    result[k] = SnappyFixture(
      kind: SnappyKinds[k],
      input: payloads[k],
      checksum: rollingDigest(payloads[k]),
      sha256: sha256Hex(payloads[k])
    )

proc decodeHexBytes(hexStr: string): string =
  if hexStr.len == 0 or (hexStr.len and 1) != 0:
    raise newException(BenchmarkError, "Invalid compressed hex length")
  result = newString(hexStr.len div 2)
  for i in 0 ..< result.len:
    let hi = hexStr[i * 2]
    let lo = hexStr[i * 2 + 1]
    proc nib(c: char): int =
      if c >= '0' and c <= '9': ord(c) - ord('0')
      elif c >= 'a' and c <= 'f': ord(c) - ord('a') + 10
      else: raise newException(BenchmarkError, "Non-lowercase-hex char in Snappy output")
    result[i] = char((nib(hi) shl 4) or nib(lo))

proc configureSnappySource(rawSource: string, size, repeatCount,
    batchRepeat: int, host: HostInfo): string =
  result = rawSource.replace("\r\n", "\n")
  result = replaceUniqueConst(result, "Size", size)
  result = replaceUniqueConst(result, "Repetitions", repeatCount)
  result = replaceUniqueConst(result, "ClockId", 1)
  result = replaceUniqueConst(result, "BatchRepetitions", batchRepeat)
  result = replaceUniqueLine(result, "import \"../lib/snappy\"", "import \"lib/snappy\"")
  if host.system == "Windows" and "proc clock_gettime" in result:
    let oldDecl = "extern \"libc\":\n  proc clock_gettime(clock: int32, value: var Timespec): int32"
    if result.count(oldDecl) != 1:
      raise newException(BenchmarkError, "Expected unique POSIX clock declaration in snappy.nifty")
    result = result.replace(oldDecl, WindowsClock)
    result = result.replace("clock_gettime(ClockId,", "benchmarkClock(")

proc parseSnappyOutput(rawOut: string, size, repeatCount, batchRepeat: int,
    fixtures: array[3, SnappyFixture]): array[3, SnappyParsedWorkload] =
  let clean = rawOut.replace("\r\n", "\n")
  if clean.len == 0 or clean[^1] != '\n' or '\r' in clean or
      clean.len > 12 * size + 2048 + repeatCount * 1200:
    raise newException(BenchmarkError, "Invalid Snappy output framing")
  let lines = clean[0 ..< clean.len - 1].split('\n')
  let batched = lines.len > 0 and lines[0] == "NIFTY_SNAPPY_V2"
  let header = if batched: 6 else: 5
  if lines.len != 3 * (header + repeatCount):
    raise newException(BenchmarkError, "Incomplete Snappy protocol output")
  for k in 0 ..< 3:
    let startIdx = k * (header + repeatCount)
    let blk = lines[startIdx ..< startIdx + header + repeatCount]
    let proto = if batched: "NIFTY_SNAPPY_V2" else: "NIFTY_SNAPPY_V1"
    if blk[0] != proto or blk[1] != "kind " & $k or
        blk[2] != "size " & $size or blk[3] != "repeat " & $repeatCount:
      raise newException(BenchmarkError, "Snappy workload header mismatch")
    if (batched and blk[4] != "batch_repeat " & $batchRepeat) or
        (not batched and batchRepeat != 1):
      raise newException(BenchmarkError, "Snappy batch_repeat mismatch")
    let hexLine = blk[header - 1]
    if not hexLine.startsWith("compressed_hex "):
      raise newException(BenchmarkError, "Missing Snappy compressed_hex line")
    let compressed = decodeHexBytes(hexLine["compressed_hex ".len .. ^1])
    let decoded = snappyDecodeOracle(compressed, maxOutput = size)
    if decoded != fixtures[k].input:
      raise newException(BenchmarkError,
        "Independent Snappy decode payload mismatch for " & fixtures[k].kind)
    let compChecksum = rollingDigest(compressed)
    var parsed = SnappyParsedWorkload(
      kind: fixtures[k].kind,
      compressedBytes: compressed.len,
      compressedSha256: sha256Hex(compressed)
    )
    for iterIdx in 0 ..< repeatCount:
      let parts = blk[header + iterIdx].split(' ')
      if parts.len != 17 or parts[0] != "iteration":
        raise newException(BenchmarkError, "Malformed Snappy iteration line")
      var vals = newSeq[int64](16)
      for vi in 0 ..< 16:
        vals[vi] = parseBiggestInt(parts[vi + 1])
      if vals[0] != int64(iterIdx) or vals[9] != 0 or vals[10] != 0 or
          vals[11] != 0 or vals[12] != 0:
        raise newException(BenchmarkError, "Snappy iteration index or clock status failed")
      if vals[13] != int64(compressed.len) or vals[14] != compChecksum or
          vals[15] != fixtures[k].checksum:
        raise newException(BenchmarkError, "Snappy iteration checksum or length mismatch")
      let cDur = (vals[3] - vals[1]) * 1_000_000_000'i64 + vals[4] - vals[2]
      let dDur = (vals[7] - vals[5]) * 1_000_000_000'i64 + vals[8] - vals[6]
      if vals[2] >= 1_000_000_000'i64 or vals[4] >= 1_000_000_000'i64 or
          vals[6] >= 1_000_000_000'i64 or vals[8] >= 1_000_000_000'i64 or
          cDur <= 0 or dDur <= 0:
        raise newException(BenchmarkError, "Invalid Snappy monotonic clock interval")
      let cNs = float64(cDur) / float64(batchRepeat)
      let dNs = float64(dDur) / float64(batchRepeat)
      parsed.compressNs.add(cNs)
      parsed.decompressNs.add(dNs)
      parsed.roundtripNs.add(cNs + dNs)
    result[k] = parsed

proc runSnappyBenchmark*(outputDir = "", compilerPath = "", ccOverride = "",
    size = 262144, repeatCount = 1, batchRepeat = 100,
    samples = 10, warmups = 1, opt = "speed",
    timeoutSec = 300.0): SnappySuiteResult =
  let
    root = repoRoot()
    host = detectHostInfo()
    compiler = if compilerPath.len > 0: absolutePath(compilerPath)
      else: defaultCompilerPath()
    cc = resolveCc(ccOverride)
    outDir = if outputDir.len > 0: absolutePath(outputDir)
      else: root / "benchmarks" / "output" / "snappy"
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
  backends.add(["c-straight", "c", host.physicalArch])
  let
    fixtures = expectedFixtures(size)
    straightBytes = readFile(root / "benchmarks" / "snappy_straight.c")
    asmSourcePath = defaultHandAsmSource("snappy", host)
    asmBytes = if "hand-asm" in backends: readFile(asmSourcePath) else: ""
    asmManifestPath = asmSourcePath.parentDir / "snappy_manifest.json"
    niftyRaw = readFile(root / "benchmarks" / "snappy.nifty")
    extraEnv = @[("CC", cc)]

  type BuiltVariant = object
    backend: string
    label: string
    executable: string
    compileWallNs: int64
    compressSamples: array[3, seq[float64]]
    decompressSamples: array[3, seq[float64]]
    roundtripSamples: array[3, seq[float64]]
    compressedBytes: array[3, int]

  var variants: seq[BuiltVariant]
  for backend in backends:
    let bdir = outDir / "build" / ("n" & $size & "-r" & $repeatCount) / backend
    createDir(bdir)
    let exe = bdir / (when defined(windows): "snappy.exe" else: "snappy")
    if fileExists(exe): removeFile(exe)
    var cmd: seq[string]
    if backend in ["hand-asm", "c-straight"]:
      let cSrc = bdir / "snappy_straight.c"
      writeFile(cSrc, straightBytes)
      cmd = @[cc] & StraightCFlags
      if backend == "hand-asm":
        let sPath = bdir / "snappy_hand.S"
        writeFile(sPath, asmBytes)
        if fileExists(asmManifestPath):
          copyFile(asmManifestPath, bdir / "snappy_manifest.json")
        cmd.add(handAsmFlags(host))
        cmd.add("-DSNAPPY_HAND_ASM")
        cmd.add([
          "-DSNAPPY_SIZE=" & $size,
          "-DSNAPPY_REPETITIONS=" & $repeatCount,
          "-DSNAPPY_BATCH_REPETITIONS=" & $batchRepeat,
          "-DSNAPPY_CLOCK_ID=1",
          cSrc, sPath
        ])
      else:
        cmd.add([
          "-DSNAPPY_SIZE=" & $size,
          "-DSNAPPY_REPETITIONS=" & $repeatCount,
          "-DSNAPPY_BATCH_REPETITIONS=" & $batchRepeat,
          "-DSNAPPY_CLOCK_ID=1",
          cSrc
        ])
      when defined(windows):
        cmd.add("-static")
      cmd.add(["-o", exe])
    else:
      createDir(bdir / "lib")
      for libName in SnappyLibraryFiles:
        copyFile(root / "lib" / libName, bdir / "lib" / libName)
      let nSrc = bdir / "snappy.nifty"
      writeFile(nSrc, configureSnappySource(niftyRaw, size, repeatCount,
        batchRepeat, host))
      cmd = @[compiler, "build", nSrc, "--backend:" & backend,
        "--opt:" & opt, "-o", exe]
    let res = runLockedCommand(cmd, timeoutSec = timeoutSec, extraEnv = extraEnv)
    writeFile(bdir / "build.stdout", res.stdout)
    writeFile(bdir / "build.stderr", res.stderr)
    let arch = binaryArchitecture(exe)
    if arch != host.physicalArch:
      raise newException(BenchmarkError,
        "Unexpected Snappy executable architecture for " & backend & ": " & arch)
    variants.add(BuiltVariant(
      backend: backend,
      label: backendLabel(backend, host, arch),
      executable: exe,
      compileWallNs: res.wallNs
    ))

  var compressedIdentity = initTable[string, (int, string)]()
  for roundIdx in 0 ..< (warmups + samples):
    let offset = roundIdx mod variants.len
    for step in 0 ..< variants.len:
      let vi = (offset + step) mod variants.len
      let runRes = runLockedCommand(@[variants[vi].executable],
        timeoutSec = timeoutSec, extraEnv = extraEnv)
      if runRes.stderr.len > 0:
        raise newException(BenchmarkError,
          "Unexpected Snappy stderr (" & variants[vi].backend & "): " &
          runRes.stderr[0 ..< min(2000, runRes.stderr.len)])
      let parsed = parseSnappyOutput(runRes.stdout, size, repeatCount,
        batchRepeat, fixtures)
      for k in 0 ..< 3:
        let id = (parsed[k].compressedBytes, parsed[k].compressedSha256)
        if parsed[k].kind notin compressedIdentity:
          compressedIdentity[parsed[k].kind] = id
        elif compressedIdentity[parsed[k].kind] != id:
          raise newException(BenchmarkError,
            "Compressed Snappy bytes differ across samples or backends for " &
            parsed[k].kind)
        variants[vi].compressedBytes[k] = parsed[k].compressedBytes
        if roundIdx >= warmups:
          variants[vi].compressSamples[k].add(parsed[k].compressNs)
          variants[vi].decompressSamples[k].add(parsed[k].decompressNs)
          variants[vi].roundtripSamples[k].add(parsed[k].roundtripNs)

  result = SnappySuiteResult(
    size: size,
    repeatCount: repeatCount,
    batchRepeat: batchRepeat,
    samples: samples,
    warmups: warmups
  )
  var mdLines = @[
    "Nifty raw Snappy benchmark: " & $size & " bytes per workload, " &
      $repeatCount & " repetitions, " & $samples & " samples, " & $warmups & " warmups.",
    "",
    "Native optimization: " & opt & ". C uses -O2.",
    "",
    "Each timer surrounds " & $batchRepeat &
      " codec calls; per-call costs divide by that fixed count.",
    "",
    SnappyTimingScope,
    "",
    "Every baseline decoded independently in Nim; final output of every timed batch compared byte for byte by each codec; every iteration checksum and length validated in Nim.",
    "",
    "| Backend | Compile ms | Workload | Compressed bytes | Best roundtrip (ms) | Best compress batch (ms) | Best decompress batch (ms) | MiB/s |",
    "| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: |"
  ]
  var backendsJson = newJArray()
  for v in variants:
    var bRes = SnappyBackendResult(
      backend: v.backend,
      label: v.label,
      compileWallNs: v.compileWallNs
    )
    var wJson = newJArray()
    for k in 0 ..< 3:
      let
        cStats = summarize(v.compressSamples[k])
        dStats = summarize(v.decompressSamples[k])
        rStats = summarize(v.roundtripSamples[k])
        mibs = float64(size) * 1e9 / 1048576.0 / rStats.min
      bRes.workloads[k] = SnappyWorkloadTiming(
        kind: SnappyKinds[k],
        compressedBytes: v.compressedBytes[k],
        compressNs: cStats,
        decompressNs: dStats,
        roundtripNs: rStats
      )
      mdLines.add("| " & v.label & " | " &
        formatFixed(float64(v.compileWallNs) / 1e6, 3) & " | " &
        SnappyKinds[k] & " | " & $v.compressedBytes[k] & " | " &
        formatFixed(rStats.min / 1e6, 3) & " | " &
        formatFixed(cStats.min * float64(batchRepeat) / 1e6, 3) & " | " &
        formatFixed(dStats.min * float64(batchRepeat) / 1e6, 3) & " | " &
        formatFixed(mibs, 3) & " |")
      wJson.add(%*{
        "kind": SnappyKinds[k],
        "compressed_bytes": v.compressedBytes[k],
        "compress_ns": summaryJson(cStats),
        "decompress_ns": summaryJson(dStats),
        "roundtrip_ns": summaryJson(rStats),
        "roundtrip_mib_per_second": mibs
      })
    result.backends.add(bRes)
    backendsJson.add(%*{
      "backend": v.backend,
      "label": v.label,
      "compile_wall_ns": v.compileWallNs,
      "workloads": wJson
    })
  let mdText = mdLines.join("\n") & "\n"
  let reportJson = %*{
    "schema": "nifty-snappy-benchmark-nim-v1",
    "settings": {
      "size": size,
      "repeat": repeatCount,
      "batch_repeat": batchRepeat,
      "samples": samples,
      "warmups": warmups,
      "opt": opt
    },
    "benchmark": {
      "backends": backendsJson
    }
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
    size = 262144
    repeatCount = 1
    batchRepeat = 100
    samples = 10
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
    elif a == "--batch-repeat" and i + 1 < args.len:
      batchRepeat = parseInt(args[i + 1]); inc i
    elif a == "--samples" and i + 1 < args.len:
      samples = parseInt(args[i + 1]); inc i
    elif a == "--warmups" and i + 1 < args.len:
      warmups = parseInt(args[i + 1]); inc i
    elif a == "--opt" and i + 1 < args.len:
      opt = args[i + 1]; inc i
    elif a.startsWith("--opt:"):
      opt = a["--opt:".len .. ^1]
    else:
      stderr.writeLine("run_snappy: unknown argument " & a)
      quit(2)
    inc i
  try:
    discard runSnappyBenchmark(outputDir, compilerPath, ccOverride, size,
      repeatCount, batchRepeat, samples, warmups, opt)
  except CatchableError as e:
    stderr.writeLine("snappy benchmark failed: " & e.msg)
    quit(1)
