## Compare the same float32 image under native scalar, SSE2 x4 and AVX2 x8.
## Every timed child independently takes and releases the shared benchmark lock.
import std/[os, strutils, json]
import nifty/backend/irsimdc
import benchmark_lock, run, run_ray_simd

when isMainModule:
  if paramCount() < 2:
    quit("usage: run_ray_simd_widths OUTPUT NIFTY_COMPILER [SIZE=64] [SAMPLES=21] [CC]", 2)
  let output = absolutePath(paramStr(1))
  let compiler = absolutePath(paramStr(2))
  let size = if paramCount() > 2: parseInt(paramStr(3)) else: 64
  let samples = if paramCount() > 3: parseInt(paramStr(4)) else: 21
  let cc = resolveCc(if paramCount() > 4: paramStr(5) else: "")
  doAssert size > 0 and samples > 0
  createDir(output)
  discard runRayBenchmark(output / "scalar", compiler, cc,
    size=size, repeatCount=8, samples=1, warmups=1, singlePrecision=true)
  let reference = readFile(output / "scalar" / "raytracer.rgb")
  let native = output / "scalar" / "build" / ($size & "x" & $size & "-r8") /
    "amd64" / "raytracer.exe"
  var commands = @[@[native]]
  var labels = @["native-scalar"]
  var variants = @[%*{"target": "native", "activeLanes": 1, "grouping": "adjacent"}]
  var availability = newJObject()
  for target in [Sse2Simd, Avx2Simd]:
    let dir = output / target.simdCName
    createDir(dir)
    let exe = buildSimdRay(dir, cc, size, target=target)
    let probe = runProcessUnlocked(@[exe, "--check-target"])
    doAssert probe.exitCode in [0, 77], probe.stderr
    availability[target.simdCName] = %(probe.exitCode == 0)
    if probe.exitCode == 77:
      echo "Skipping unavailable ", target.simdCName, ": ", probe.stderr.strip()
      continue
    # All prefix masks and all groupings must produce the scalar image.
    # Arbitrary non-prefix masks are covered by test_irsimdc and its dense test.
    for active in 1 .. target.laneCount:
      for order in 0 .. 2:
        let rendered = runLockedCommand(@[exe, "1", $active, "unused", $order])
        doAssert parseRayOutput(rendered.stdout, size, 1).pixels == reference,
          target.simdCName & " RGB mismatch: lanes=" & $active & " order=" & $order
    for active in [1, 4, 8]:
      if active > target.laneCount: continue
      for order in 0 .. 1:
        if order == 1 and active != target.laneCount: continue
        let grouping = if order == 0: "adjacent"
          elif target == Sse2Simd: "tile2x2" else: "tile4x2"
        labels.add(target.simdCName & "-" & $active & "-" & grouping)
        commands.add(@[exe, "8", $active, "unused", $order])
        variants.add(%*{"target": target.simdCName, "activeLanes": active,
          "width": target.laneCount, "grouping": grouping})
  var timings = newSeq[seq[float64]](commands.len)
  # One warmup round, then rotated process order; no profiled executables timed.
  for sample in 0 .. samples:
    for step in 0 ..< commands.len:
      let index = (sample + step) mod commands.len
      let rendered = parseRayOutput(runLockedCommand(commands[index]).stdout, size, 8)
      doAssert rendered.pixels == reference, labels[index]
      if sample > 0: timings[index].add(float64(rendered.elapsedNs) / 8)
  var reports = newJArray()
  for i, label in labels:
    let stats = summarize(timings[i])
    let report = variants[i]
    report["name"] = %label
    report["nsPerFrame"] = summaryJson(stats)
    report["samplesNs"] = %timings[i]
    reports.add(report)
    echo label, ": ", formatFixed(stats.median / 1e6, 4), " ms/frame median"
  writeFile(output / "comparison.json", pretty(%*{
    "size": size, "repeat": 8, "samples": samples,
    "precision": "float32", "rgbExact": true, "availability": availability,
    "order": "rotating processes, one warmup round; each timed frame includes RGB checksum",
    "pixelSha256": sha256Hex(reference),
    "sourceSha256": fileSha256("benchmarks/raytracer_float32.nifty"),
    "compilerSha256": fileSha256(compiler), "cc": cc,
    "implementations": "native scalar; experimental IR-to-C SSE2/AVX2, packed float32, scalar lane integers/memory/libm",
    "results": reports}) & "\n")
