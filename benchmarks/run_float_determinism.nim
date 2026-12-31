## Build one Nifty source per width and vary only GCC's FP/vector flags.
## Usage: nim r benchmarks/run_float_determinism.nim OUTPUT_DIR [SAMPLES [BASELINE_NIFTY [raw]]]
import std/[json, os, strutils]
import benchmark_lock

const
  Kernels = ["springs", "dot", "dot8"]
  Counts = [2 * 2048, 16384, 16384]
  Variants = ["scalar", "strict", "contract", "reorder", "native"]
  Paired = ["native", "before-native", "strict", "before-strict", "wasm64", "before-wasm64"]
  ClockDecl = "extern \"libc\":\n  proc clock_gettime(clock: int32, value: var Timespec): int32"

type Run = object
  command: seq[string]
  packed: array[Kernels.len, string]
  times: array[Kernels.len, seq[float64]]

proc source(width: string, raw: bool, wasm = false): string =
  result = readFile(repoRoot() / "benchmarks/float_determinism.nifty")
  if raw:
    # A single C call outside the timed region makes the array bytes
    # observable. Keep the hot loops identical in both versions.
    result = result.replace("thread main() =", """
extern "libc":
  proc different "memcmp"(a, b: array[Size, float32] boundedBy Size, n: int64): int32

thread main() =""").replace("  emit(a)", """
  if different(a, b, Size * """ & (if width == "float32": "4" else: "8") & """) == 0:
    echo "unexpected identical buffers"
  emit(a)""")
  result = result.replace("float32", width)
  if wasm: return
  when defined(windows):
    result = result.replace(ClockDecl, WindowsClock)
      .replace("clock_gettime(1, ts)", "benchmarkClock(ts)")
  elif defined(macosx):
    result = result.replace("clock_gettime(1, ts)", "clock_gettime(6, ts)")

proc build(directory, width, cc, baseline: string, variants: seq[string],
    raw: bool): seq[Run] =
  let input = directory / (width & ".nifty")
  writeFile(input, source(width, raw))
  let portable = directory / (width & "-wasm.nifty")
  if baseline.len > 0: writeFile(portable, source(width, raw, wasm = true))
  for variant in variants:
    let
      before = variant.startsWith("before-")
      compiler = if before: baseline else: defaultCompilerPath()
      backend = variant.replace("before-", "")
      stem = directory / (width & "-" & variant)
      exe = stem.addFileExt(ExeExt)
    var cmd: seq[string]
    var run = Run(command: @[exe])
    if backend == "native":
      cmd = @[compiler, "build", input, "--opt:speed", "-o", exe]
    elif backend == "wasm64":
      let wasm = stem & ".wasm"
      cmd = @[compiler, portable, "--emit-wasm", "--opt:speed", "-o", wasm]
      run.command = @[findExe("node"), repoRoot() / "tools/wasm/run.mjs", wasm]
    else:
      let generated = stem & ".c"
      discard runLockedCommand(@[compiler, input, "--emit-c", "-o", generated])
      cmd = @[cc, "-O3", "-pthread", "-fno-strict-aliasing", "-save-temps=obj",
        "-fopt-info-vec-optimized", "-ffp-contract=" &
          (if variant == "contract": "fast" else: "off")]
      when defined(arm64): cmd.add("-mcpu=native")
      else: cmd.add("-march=native")
      when defined(windows): cmd.add("-static")
      case variant
      of "scalar": cmd.add("-fno-tree-vectorize")
      of "reorder":
        cmd.add(["-fno-signed-zeros", "-fno-trapping-math", "-fassociative-math"])
      else: discard
      cmd.add([generated, "-o", exe, "-lm"])
    let compiled = runLockedCommand(cmd)
    writeFile(stem & ".log", cmd.join(" ") & "\n" & compiled.stderr)
    result.add(run)

proc measure(run: var Run, warmup: bool, size: int) =
  let output = runLockedCommand(run.command)
  if output.stderr.len > 0:
    raise newException(BenchmarkError, output.stderr)
  var at = 0
  for i, name in Kernels:
    let newline = output.stdout.find('\n', at)
    let limit = newline + 1 + Counts[i] * size
    if newline < at or limit > output.stdout.len:
      raise newException(BenchmarkError, "Short output: " & name)
    let fields = output.stdout[at ..< newline].splitWhitespace()
    if fields.len != 3 or fields[0] != name:
      raise newException(BenchmarkError, "Invalid result: " & name)
    let
      start = parseBiggestInt(fields[1])
      stop = parseBiggestInt(fields[2])
      packed = output.stdout[newline + 1 ..< limit]
    at = limit
    if start < 0 or stop <= start:
      raise newException(BenchmarkError, "Invalid clock: " & name)
    if warmup:
      run.packed[i] = packed
    else:
      if packed != run.packed[i]:
        raise newException(BenchmarkError, "Result changed between runs: " & run.command.join(" "))
      run.times[i].add(float64(stop - start) / 1e6)
  if at != output.stdout.len:
    raise newException(BenchmarkError, "Unexpected trailing output: " & run.command.join(" "))

proc differences(a, b: string, size: int): int =
  for offset in countup(0, a.len - 1, size):
    if not equalMem(unsafeAddr a[offset], unsafeAddr b[offset], size):
      inc result

proc main() =
  if paramCount() notin 1 .. 4 or (paramCount() == 4 and paramStr(4) != "raw"):
    quit("Usage: run_float_determinism OUTPUT_DIR [SAMPLES [BASELINE_NIFTY [raw]]]", 1)
  let
    directory = absolutePath(paramStr(1))
    samples = if paramCount() >= 2: parseInt(paramStr(2)) else: 9
    baseline = if paramCount() >= 3: absolutePath(paramStr(3)) else: ""
    raw = paramCount() == 4
    variants = if baseline.len > 0: @Paired else: @Variants
    cc = resolveCc(getEnv("CC", "gcc"))
  if baseline.len > 0 and (not fileExists(baseline) or findExe("node").len == 0):
    quit("Paired comparison requires the baseline Nifty compiler and Node", 1)
  if samples < 1 or cc.len == 0:
    quit("Expected a positive sample count and GCC on PATH", 1)
  createDir(directory)
  var report = %*{"cpu": hostCPU, "os": hostOS, "samples": samples, "raw": raw,
    "gcc": runLockedCommand(@[cc, "--version"]).stdout.splitLines()[0]}
  if baseline.len > 0:
    report["node"] = %runLockedCommand(@[findExe("node"), "--version"]).stdout.strip()
    report["before"] = %sha256Hex(readFile(baseline))
    report["after"] = %sha256Hex(readFile(defaultCompilerPath()))
  echo "width kernel variant median_ms changed_values"
  for width in ["float32", "float64"]:
    let size = if width == "float32": 4 else: 8
    var runs = build(directory, width, cc, baseline, variants, raw)
    for round in 0 .. samples:
      for step in 0 ..< runs.len:
        runs[(round + step) mod runs.len].measure(round == 0, size)
    report[width] = newJObject()
    let grouped = differences(runs[0].packed[1], runs[0].packed[2], size)
    report[width]["dotVsDot8"] = %grouped
    echo width, " dot vs dot8 changed ", grouped, " of ", Counts[1]
    for i, kernel in Kernels:
      report[width][kernel] = newJObject()
      for j, variant in variants:
        let
          stats = summarize(runs[j].times[i])
          changed = differences(runs[j].packed[i], runs[0].packed[i], size)
        echo width, " ", kernel, " ", variant, " ", formatFixed(stats.median, 3),
          " ", changed, "/", Counts[i]
        report[width][kernel][variant] = %*{"ms": summaryJson(stats),
          "changed": changed, "values": Counts[i]}
        if changed != 0 and variant notin ["contract", "reorder"]:
          raise newException(BenchmarkError, "Strict result mismatch: " &
            width & " " & kernel & " " & variant)
  writeFile(directory / "float-results.json", report.pretty & "\n")

when isMainModule:
  main()
