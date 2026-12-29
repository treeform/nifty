## Compare general SIMD code generation changes with fresh matched controls.
import std/[os, strutils, json]
import nifty/backend/irsimdc
import benchmark_lock, run, run_ray_simd

when isMainModule:
  if paramCount() < 2:
    quit("usage: run_simd_codegen OUTPUT NIFTY_COMPILER [SIZE=64] [SAMPLES=21] [CC] [ablation]", 2)
  let output = absolutePath(paramStr(1))
  let compiler = absolutePath(paramStr(2))
  let size = if paramCount() > 2: parseInt(paramStr(3)) else: 64
  let samples = if paramCount() > 3: parseInt(paramStr(4)) else: 21
  let cc = resolveCc(if paramCount() > 4: paramStr(5) else: "")
  createDir(output)
  discard runRayBenchmark(output / "scalar", compiler, cc,
    size=size, repeatCount=8, samples=1, warmups=1, singlePrecision=true)
  let reference = readFile(output / "scalar" / "raytracer.rgb")
  let native = output / "scalar" / "build" / ($size & "x" & $size & "-r8") /
    "amd64" / "raytracer.exe"
  var commands = @[@[native]]
  var labels = @["native"]
  var settings = @["ordinary native scalar"]
  var variants: seq[tuple[name: string, target: SimdCTarget, opts: set[SimdCOptimization]]]
  for target in [Sse2Simd, Avx2Simd]:
    variants.add((target.simdCName & "-reference", target, {}))
    variants.add((target.simdCName & "-fast", target, target.fastSimdCOptions))
  if paramCount() > 5 and paramStr(6) == "ablation":
    let selected = Avx2Simd.fastSimdCOptions
    for opt in SimdCOptimization:
      if opt in selected:
        variants.add(("avx2-without-" & $opt, Avx2Simd, selected - {opt}))
    variants.add(("avx2-with-NamedValues", Avx2Simd, AllSimdCOptimizations))
  for variant in variants:
    let dir = output / variant.name
    createDir(dir)
    let exe = buildSimdRay(dir, cc, size, target=variant.target, optimizations=variant.opts)
    let probe = runProcessUnlocked(@[exe, "--check-target"])
    doAssert probe.exitCode in [0, 77], probe.stderr
    if probe.exitCode == 77: echo "Skipping ", variant.name; continue
    for active in 1 .. variant.target.laneCount:
      let rendered = parseRayOutput(runLockedCommand(@[exe, "1", $active]).stdout, size, 1)
      doAssert rendered.pixels == reference, variant.name & " active=" & $active
    labels.add(variant.name)
    settings.add($variant.opts)
    commands.add(@[exe, "8", $variant.target.laneCount])
    echo "Validated ", variant.name
  var times = newSeq[seq[float64]](commands.len)
  for sample in 0 .. samples:
    for step in 0 ..< commands.len:
      let index = (sample + step) mod commands.len
      let rendered = parseRayOutput(runLockedCommand(commands[index]).stdout, size, 8)
      doAssert rendered.pixels == reference, labels[index]
      if sample > 0: times[index].add(float64(rendered.elapsedNs) / 8)
  var results = newJArray()
  for i, label in labels:
    let stats = summarize(times[i])
    results.add(%*{"name": label, "optimizations": settings[i], "nsPerFrame": summaryJson(stats)})
    echo label, " median ", formatFixed(stats.median / 1e6, 4), " ms/frame"
  writeFile(output / "comparison.json", pretty(%*{
    "size": size, "repeat": 8, "samples": samples, "rgbExact": true,
    "pixelSha256": sha256Hex(reference), "cc": cc,
    "sourceSha256": fileSha256("benchmarks/raytracer_float32.nifty"),
    "emitterSha256": fileSha256("src/nifty/backend/irsimdc.nim"),
    "compilerSha256": fileSha256(compiler), "results": results}) & "\n")
