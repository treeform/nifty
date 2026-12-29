## Selective SIMD experiments: real ray helper kernels and an end-to-end hybrid.
import std/[os, strutils, json, sequtils, tables]
import nifty, nifty/[lowering, nativeoptimizations]
import nifty/backend/[irs, irsimdc, engine]
import benchmark_lock, run_ray_simd, run

const KernelNames = ["dot", "normalize", "getPoint", "intersections"]
const MapNames = ["mapDot", "mapNormalize", "mapPoint", "mapIntersections"]

proc command(args: seq[string]): string =
  runLockedCommand(args, timeoutSec=120).stdout

proc buildRegions*(output, cc: string, target = Sse2Simd,
    optimizations: set[SimdCOptimization] = {}): string =
  let path = "benchmarks/raytracer_float32.nifty"
  let raw = readFile(path).replace("\r\n", "\n")
  let source = raw[0 ..< raw.find("proc render(")] & """
proc pixel(x, y: 0 .. ImageSize - 1, camera: Camera): array[3, uint8] =
  var ray: Ray
  ray.start = camera.pos
  ray.dir = getPoint(x, y, camera)
  let color = traceRay(ray)
  var rgb: array[3, uint8]
  rgb[0] = channel(color.x)
  rgb[1] = channel(color.y)
  rgb[2] = channel(color.z)
  return rgb
proc shadeDirection(direction: Vec3, camera: Camera): array[3, uint8] =
  var ray: Ray
  ray.start = camera.pos
  ray.dir = direction
  let color = traceRay(ray)
  var rgb: array[3, uint8]
  rgb[0] = channel(color.x)
  rgb[1] = channel(color.y)
  rgb[2] = channel(color.z)
  return rgb
object DotInputs =
  a: Vec3
  b: Vec3
object PointInputs =
  x: 0 .. ImageSize - 1
  y: 0 .. ImageSize - 1
  camera: Camera
proc mapDot(inputs: array[4099, DotInputs], outputs: var array[4099, float32], count: 0 .. 4099) =
  for i in 0 ..< count:
    outputs[i] = dot(inputs[i].a, inputs[i].b)
proc mapNormalize(inputs: array[4099, Vec3], outputs: var array[4099, Vec3], count: 0 .. 4099) =
  for i in 0 ..< count:
    outputs[i] = normalize(inputs[i])
proc mapPoint(inputs: array[4099, PointInputs], outputs: var array[4099, Vec3], count: 0 .. 4099) =
  for i in 0 ..< count:
    outputs[i] = getPoint(inputs[i].x, inputs[i].y, inputs[i].camera)
proc mapIntersections(inputs: array[4099, Ray], outputs: var array[4099, Intersection], count: 0 .. 4099) =
  for i in 0 ..< count:
    outputs[i] = intersections(inputs[i])
thread main() =
  let camera = newCamera()
  let rgb = pixel(0, 0, camera)
  let second = shadeDirection(getPoint(0, 0, camera), camera)
  discard rgb[0] + second[0]
  var dots: array[4099, DotInputs]
  var points: array[4099, PointInputs]
  var vectors: array[4099, Vec3]
  var vectorsOut: array[4099, Vec3]
  var rays: array[4099, Ray]
  var hits: array[4099, Intersection]
  var scalars: array[4099, float32]
  dots[0].a.x = 1.0
  points[0].x = 1
  vectors[0].x = 1.0
  rays[0].dir.x = 1.0
  mapDot(dots, scalars, 0)
  mapNormalize(vectors, vectorsOut, 0)
  mapPoint(points, vectorsOut, 0)
  mapIntersections(rays, hits, 0)
"""
  writeFile(output / "regions.nifty", source)
  var plan = lowerNative(checkedModule(source, path, path.parentDir), path)
  let names = @KernelNames & @["newCamera", "pixel", "shadeDirection"] & @MapNames
  var ids = initTable[string, int]()
  for i, f in plan.module.functions.mpairs:
    if f.name in names:
      ids[f.name] = i
      f.directOnly = false
  let nativePlan = optimizeNative(plan)
  # Retain math-call identity so the SIMD backend can lower sqrtf as a
  # checked packed operation instead of inheriting scalar guard diamonds.
  plan = optimizeNative(plan, specializeMath=false)
  let m = plan.module
  proc storage(name: string, param: int): IrStorage =
    m.storageTypes[m.functions[ids[name]].signature.parameterStorage[param] - 1]
  proc offset(name, field: string): int =
    for i in storage(name, 1).fields.indices:
      if m.fields[i].name == field: return int(m.fields[i].offset)
    raise newException(ValueError, name & "." & field)
  var roots: seq[int]
  for name in KernelNames: roots.add(ids[name])
  let image = emitNative(nativePlan.module, Amd64Target)
  var code = m.emitSimdC(roots, dense=true, target=target, optimizations=optimizations)
  var declarations = "static const unsigned char native_code[]={" &
    image.bytes.mapIt($it).join(",") & "};\n"
  declarations.add("static const int native_offsets[]={" &
    names.mapIt($image.offsets[ids[it]]).join(",") & "};\n")
  declarations.add("static unsigned char globals[" & $max(1, plan.globalBytes) & "]={" &
    (if plan.initialData.len == 0: "0" else: plan.initialData.mapIt($it).join(",")) & "};\n")
  var hostCount = 1
  for h in nativePlan.module.hosts: hostCount = max(hostCount, int(h.binding) + 1)
  declarations.add("static void *hosts[" & $hostCount & "];\n")
  var hostInit: string
  for h in nativePlan.module.hosts:
    doAssert h.name in ["sqrtf", "floorf", "roundf", "powf"], h.name
    hostInit.add("hosts[" & $h.binding & "]=(void*)" & h.name & ";\n")
  declarations.add("static const Kernel kernels[]={\n")
  for i, name in KernelNames:
    let mapped = MapNames[i]
    doAssert storage(mapped, 1).byteCount == 24
    for j, field in ["inputs", "outputs", "count"]:
      doAssert offset(mapped, field) == j * 8
    declarations.add("{\"" & name & "\"," & $storage(name, 1).byteCount & "," &
      $storage(name, 2).byteCount & "," & $i & "," & $names.find(mapped) & "," &
      (if denseSimdEligible(m.functions[ids[name]]): "1" else: "0") &
      ",masked_" & $ids[name] & ",simd_" & $ids[name] & "},\n")
    writeFile(output / (name & ".ir"), m.dumpFunction(ids[name]))
    writeFile(output / (mapped & ".ir"), nativePlan.module.dumpFunction(ids[mapped]))
  declarations.add("};\n")
  let camera = storage("newCamera", 2)
  var camPos, rayStart, rayDir: int
  for i in camera.fields.indices:
    if m.fields[i].name == "pos": camPos = int(m.fields[i].offset)
  let hitArgs = storage("intersections", 1)
  let ray = m.storageTypes[m.fields[hitArgs.fields.first].storage - 1]
  for i in ray.fields.indices:
    if m.fields[i].name == "start": rayStart = int(m.fields[i].offset)
    if m.fields[i].name == "dir": rayDir = int(m.fields[i].offset)
  doAssert storage("getPoint", 1).byteCount == storage("pixel", 1).byteCount
  for field in ["x", "y", "camera"]:
    doAssert offset("getPoint", field) == offset("pixel", field)
  code.add(readFile("benchmarks/simd_regions_harness.c").multiReplace(
    ("$DECLARATIONS", declarations), ("$HOSTS", hostInit),
    ("$ENTRY_COUNT", $names.len), ("$CAM_BYTES", $camera.byteCount),
    ("$CAM_ENTRY", $names.find("newCamera")), ("$CAM_POS", $camPos),
    ("$POINT_ENTRY", $names.find("getPoint")), ("$POINT_ARGS", $storage("getPoint", 1).byteCount),
    ("$POINT_X", $offset("getPoint", "x")), ("$POINT_Y", $offset("getPoint", "y")),
    ("$POINT_CAM", $offset("getPoint", "camera")), ("$POINT_IR", $ids["getPoint"]),
    ("$DOT_IR", $ids["dot"]), ("$NORM_IR", $ids["normalize"]),
    ("$DOT_A", $offset("dot", "a")), ("$DOT_B", $offset("dot", "b")),
    ("$NORM_A", $offset("normalize", "a")), ("$HIT_RAY", $offset("intersections", "ray")),
    ("$RAY_START", $rayStart), ("$RAY_DIR", $rayDir),
    ("$PIXEL_ENTRY", $names.find("pixel")), ("$SHADE_ENTRY", $names.find("shadeDirection")),
    ("$SHADE_ARGS", $storage("shadeDirection", 1).byteCount),
    ("$SHADE_CAM", $offset("shadeDirection", "camera")),
    ("$SHADE_DIR", $offset("shadeDirection", "direction"))))
  writeFile(output / "regions.c", code & SimdCheckedMain)
  result = output / "regions.exe"
  discard command(@[cc, "-std=c11", "-O2", "-fno-strict-aliasing",
    "-ffp-contract=off", output / "regions.c", "-o", result, "-lm"] & target.simdCFlags)

proc summarized(node: JsonNode, labels: openArray[string]): JsonNode =
  result = node
  result["timings"] = newJArray()
  for i, sample in node["samplesNs"].getElems():
    let stats = summarize(sample.getElems().mapIt(it.getFloat()))
    result["timings"].add(%*{"version": labels[i], "ns": summaryJson(stats)})
  result.delete("samplesNs")

proc profileRay*(output, cc, reference: string, target = Sse2Simd): JsonNode =
  let dir = output / "profile"
  createDir(dir)
  let exe = buildSimdRay(dir, cc, 64, profile=true, target=target)
  let source = readFile(dir / "pixel.nifty").splitLines()
  var owner = newSeq[string](source.len + 1)
  var current = "unknown"
  for i, line in source:
    if line.startsWith("proc ") or line.startsWith("func "):
      current = line.split(' ')[1].split('(')[0]
    owner[i + 1] = current
  owner[0] = "unknown"
  result = newJArray()
  for order, name in ["adjacent", (if target == Sse2Simd: "tile2x2" else: "tile4x2"), "separated"]:
    let counters = dir / (name & ".txt")
    let rendered = parseRayOutput(command(@[exe, "1", $target.laneCount, counters, $order]), 64, 1)
    doAssert rendered.pixels == reference
    var groups = initOrderedTable[string, array[6, int64]]()
    var masks = newJArray()
    var branches, splits: int64
    for line in readFile(counters).splitLines():
      let parts = line.splitWhitespace()
      if parts.len == 0: continue
      case parts[0]
      of "branches":
        branches = parseBiggestInt(parts[1]); splits = parseBiggestInt(parts[2])
      of "mask": masks.add(%*{"mask": parseInt(parts[1]), "blocks": parseBiggestInt(parts[2])})
      of "line":
        let name = owner[parseInt(parts[1])]
        var totals = groups.getOrDefault(name)
        for i in 0 ..< 6: totals[i] += parseBiggestInt(parts[i + 2])
        groups[name] = totals
      else: doAssert false
    var entries = newJArray()
    var total: array[6, int64]
    for name, counts in groups:
      for i, v in counts: total[i] += v
      entries.add(%*{"function": name, "vectorInstructions": counts[0],
        "activeFloatLanes": counts[1], "fullVectors": counts[2],
        "scalarLaneInstructions": counts[3], "memoryLaneInstructions": counts[4],
        "hostLaneCalls": counts[5],
        "floatOccupancy": (if counts[0] == 0: 0.0 else: float64(counts[1])/float64(target.laneCount*counts[0]))})
    result.add(%*{"grouping": name, "branches": branches, "splits": splits,
      "vectorInstructions": total[0], "activeFloatLanes": total[1],
      "floatOccupancy": float64(total[1])/float64(target.laneCount*total[0]),
      "fullVectorFraction": float64(total[2])/float64(total[0]),
      "scalarLaneInstructions": total[3], "memoryLaneInstructions": total[4],
      "hostLaneCalls": total[5], "masks": masks, "functions": entries})

when isMainModule:
  if paramCount() < 1: quit("usage: run_simd_regions OUTPUT [SAMPLES=15] [CC] [sse2|avx2] [fast|reference|all]", 2)
  let output = absolutePath(paramStr(1))
  let samples = if paramCount() > 1: parseInt(paramStr(2)) else: 15
  let cc = resolveCc(if paramCount() > 2: paramStr(3) else: "")
  let target = if paramCount() > 3: parseSimdCTarget(paramStr(4)) else: Sse2Simd
  let mode = if paramCount() > 4: paramStr(5) else: "fast"
  doAssert mode in ["fast", "reference", "all"]
  let optimizations = if mode == "fast": target.fastSimdCOptions
    elif mode == "all": AllSimdCOptimizations else: {}
  createDir(output)
  let exe = buildRegions(output, cc, target, optimizations)
  let supported = runProcessUnlocked(@[exe, "--check-target"])
  if supported.exitCode == 77: quit(supported.stderr, 77)
  doAssert supported.exitCode == 0, supported.stderr
  var kernels = newJArray()
  for i, name in KernelNames:
    for count in [1, 3, 4, 7, 8, 16, 256, 4099]:
      let report = summarized(parseJson(command(@[exe, $i, $count, $samples])),
        ["native", "masked", "dense"])
      kernels.add(report)
      var medians: seq[string]
      for timing in report["timings"]:
        medians.add(timing["version"].getStr() & "=" &
          formatFixed(timing["ns"]["median"].getFloat(), 1) & "ns")
      echo name, " n=", count, " ", medians.join(" ")
  let frame = summarized(parseJson(command(@[exe, "-1", "4096", $samples,
    output / "raytracer.rgb"])), ["native-pixel", "scalar-factored", "SIMD-primary-rays"])
  let rgb = readFile(output / "raytracer.rgb")
  # Reference was independently established by the separate float32 C renderer.
  doAssert sha256Hex(rgb) == "4398197cf90d216be4ff1c5f1b6d1cb446a1f42b7dbebd07d999c03c3ccffbf9"
  let profiles = profileRay(output, cc, rgb, target)
  let report = %*{"target": target.simdCName, "lanes": target.laneCount,
    "optimizations": $optimizations, "profileOptimizations": "reference",
    "samples": samples, "cc": cc, "pixelSha256": sha256Hex(rgb),
    "sourceSha256": fileSha256("benchmarks/raytracer_float32.nifty"),
    "kernels": kernels, "frame": frame, "profiles": profiles}
  writeFile(output / "regions.json", pretty(report) & "\n")
  echo "Frame results: ", frame
  for profile in profiles:
    echo profile["grouping"], " float occupancy=", profile["floatOccupancy"]
