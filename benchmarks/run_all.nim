## Pure Nim full benchmark suite runner and sorted performance table formatter.
import std/[algorithm, json, monotimes, os, strutils, times]
import benchmark_lock, run, run_json, run_path_fill, run_snappy, run_kernels

type
  PerfTableRow* = object
    name*: string
    asmUs*: float64
    handCUs*: float64
    niftyCUs*: float64
    nativeUs*: float64
    slowdownPct*: float64

proc formatSignedPct(pct: float64): string =
  let prefix = if pct >= 0.0: "+" else: ""
  prefix & formatCommas(pct, 1) & "%"

proc formatPerformanceTable*(rows: seq[PerfTableRow]): string =
  var sorted = rows
  sorted.sort(proc(a, b: PerfTableRow): int =
    cmp(b.slowdownPct, a.slowdownPct))
  var lines = @[
    "Minimum times in µs per operation, sorted by native slowdown versus assembly. Snappy measures compression + decompression.",
    "",
    "| Benchmark | Assembly | Hand C | Nifty → C | Nifty → native | Slower than ASM |",
    "| --- | ---: | ---: | ---: | ---: | ---: |"
  ]
  for r in sorted:
    lines.add("| " & r.name & " | " &
      formatCommas(r.asmUs, 1) & " | " &
      formatCommas(r.handCUs, 1) & " | " &
      formatCommas(r.niftyCUs, 1) & " | " &
      formatCommas(r.nativeUs, 1) & " | " &
      formatSignedPct(r.slowdownPct) & " |")
  lines.join("\n") & "\n"

proc runAllBenchmarks*(outputDir = "", compilerPath = "", ccOverride = "") =
  let
    root = repoRoot()
    host = detectHostInfo()
    nativeArch = host.physicalArch
    compiler = if compilerPath.len > 0: absolutePath(compilerPath)
      else: defaultCompilerPath()
    outDir = if outputDir.len > 0: absolutePath(outputDir)
      else: root / "benchmarks" / "output" / "suite"
  createDir(outDir)
  let suiteStarted = getMonoTime()
  var runsJson = newJArray()

  template timedStage(stageName: string, body: untyped) =
    let t0 = getMonoTime()
    body
    let wallSec = float64((getMonoTime() - t0).inNanoseconds) / 1e9
    runsJson.add(%*{
      "workload": stageName,
      "wall_seconds": wallSec,
      "results": outDir / stageName / "results.json"
    })

  var
    rayRes: RaySuiteResult
    jsonDocRes: JsonSuiteResult
    jsonTreeRes: JsonSuiteResult
    pathRes: PathFillSuiteResult
    snappyRes: SnappySuiteResult
    kernelsRes: KernelSuiteResult

  timedStage("raytracer"):
    rayRes = runRayBenchmark(outDir / "raytracer", compiler, ccOverride)
  timedStage("json-document"):
    jsonDocRes = runJsonBenchmark("document", outDir / "json-document",
      compiler, ccOverride)
  timedStage("json-tree"):
    jsonTreeRes = runJsonBenchmark("tree", outDir / "json-tree",
      compiler, ccOverride, repeatCount = 10)
  timedStage("path-fill"):
    pathRes = runPathFillBenchmark(outDir / "path-fill", compiler, ccOverride)
  timedStage("snappy"):
    snappyRes = runSnappyBenchmark(outDir / "snappy", compiler, ccOverride)
  timedStage("kernels"):
    kernelsRes = runKernelsBenchmark(outDir / "kernels", compiler, ccOverride)

  var rows: seq[PerfTableRow]
  proc makeRow(name: string, asmNs, handCNs, niftyCNs, nativeNs: float64): PerfTableRow =
    let
      asmUs = asmNs / 1000.0
      handCUs = handCNs / 1000.0
      niftyCUs = niftyCNs / 1000.0
      nativeUs = nativeNs / 1000.0
      slowdown = (nativeNs / asmNs - 1.0) * 100.0
    PerfTableRow(
      name: name,
      asmUs: asmUs,
      handCUs: handCUs,
      niftyCUs: niftyCUs,
      nativeUs: nativeUs,
      slowdownPct: slowdown
    )

  # 1. Raytracing
  block:
    var asmNs, hcNs, ncNs, natNs = 0.0
    for b in rayRes.backends:
      if b.backend == "hand-asm": asmNs = b.renderNsPerFrame.min
      elif b.backend == "c-straight": hcNs = b.renderNsPerFrame.min
      elif b.backend == "c": ncNs = b.renderNsPerFrame.min
      elif b.backend == nativeArch: natNs = b.renderNsPerFrame.min
    rows.add(makeRow("Raytracing", asmNs, hcNs, ncNs, natNs))

  # 2. JSON document & JSON tree
  for (label, jRes) in [("JSON document", jsonDocRes), ("JSON tree", jsonTreeRes)]:
    var asmNs, hcNs, ncNs, natNs = 0.0
    for b in jRes.results:
      if b.backend == "hand-asm": asmNs = b.timing.min
      elif b.backend == "hand-c": hcNs = b.timing.min
      elif b.backend == "c": ncNs = b.timing.min
      elif b.backend == nativeArch: natNs = b.timing.min
    rows.add(makeRow(label, asmNs, hcNs, ncNs, natNs))

  # 3. Path filling
  block:
    var asmNs, hcNs, ncNs, natNs = 0.0
    for b in pathRes.results:
      if b.backend == "hand-asm": asmNs = b.timing.min
      elif b.backend == "hand-c": hcNs = b.timing.min
      elif b.backend == "c": ncNs = b.timing.min
      elif b.backend == nativeArch: natNs = b.timing.min
    rows.add(makeRow("Path filling", asmNs, hcNs, ncNs, natNs))

  # 4. Snappy (repetitive, mixed, random)
  for k, kind in SnappyKinds:
    var asmNs, hcNs, ncNs, natNs = 0.0
    for b in snappyRes.backends:
      let minNs = b.workloads[k].roundtripNs.min
      if b.backend == "hand-asm": asmNs = minNs
      elif b.backend == "c-straight": hcNs = minNs
      elif b.backend == "c": ncNs = minNs
      elif b.backend == nativeArch: natNs = minNs
    rows.add(makeRow("Snappy " & kind, asmNs, hcNs, ncNs, natNs))

  # 5. Kernels (dot, histogram, chase)
  for (wKey, label) in [
    ("dot", "Dot product — 1,048,576 pairs"),
    ("histogram", "Byte histogram"),
    ("chase", "Indexed chain")
  ]:
    var asmNs, hcNs, ncNs, natNs = 0.0
    for b in kernelsRes.results:
      if b.workload != wKey: continue
      if b.backend == "hand-asm": asmNs = b.timing.min
      elif b.backend == "hand-c": hcNs = b.timing.min
      elif b.backend == "c": ncNs = b.timing.min
      elif b.backend == nativeArch: natNs = b.timing.min
    rows.add(makeRow(label, asmNs, hcNs, ncNs, natNs))

  let totalWallSec = float64((getMonoTime() - suiteStarted).inNanoseconds) / 1e9
  let tableText = formatPerformanceTable(rows)
  writeFile(outDir / "performance-table.md", tableText)
  let summary = %*{
    "wall_seconds": totalWallSec,
    "runs": runsJson,
    "runner": "Pure Nim (benchmarks/run_all.nim)",
    "scope": "Benchmark compilation, warmups, measured runs, validation, and reporting; excludes building the Nifty compiler"
  }
  writeFile(outDir / "suite.json", summary.pretty() & "\n")
  stdout.writeLine("\n" & tableText)
  stdout.writeLine("Complete Pure Nim suite: " & formatFixed(totalWallSec, 1) &
    " seconds. Details: " & (outDir / "suite.json"))
  stdout.flushFile()

when isMainModule:
  var
    outputDir = ""
    compilerPath = ""
    ccOverride = ""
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
    else:
      stderr.writeLine("run_all: unknown argument " & a)
      quit(2)
    inc i
  try:
    runAllBenchmarks(outputDir, compilerPath, ccOverride)
  except CatchableError as e:
    stderr.writeLine("benchmark suite failed: " & e.msg)
    quit(1)
