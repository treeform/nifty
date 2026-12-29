## Scalar native renderer with a condensed four-light SIMD island.
import std/[os, strutils, sequtils, tables, json]
import nifty, nifty/[lowering, nativeoptimizations]
import nifty/backend/[irs, irsimdc, engine, iroptimizations]
import benchmark_lock

const Roots = ["render", "newCamera", "fourLights", "fourOriginalLights", "lightKernel", "originalLightTerms"]
const MainOnly = """
thread main() =
  let camera = newCamera()
  var pixels: array[ChannelCount, uint8]
  render(pixels, camera)
"""
const Natural = """
extern "tight":
  proc lightTermsBatch(pos, normal, reflectNorm: var Vec3, terms: var array[4, LightTerms] boundedBy 4)
proc naturalColor(thing: 0 .. 2, pos, normal, reflectDir: Vec3): Vec3 =
  var color = vector(0.0, 0.0, 0.0)
  let reflectNorm = normalize(reflectDir)
  let properties = getProperties(thing, pos)
  var terms: array[4, LightTerms]
  var batchPos = pos
  var batchNormal = normal
  var batchReflect = reflectNorm
  lightTermsBatch(batchPos, batchNormal, batchReflect, terms)
  for i in 0 ..< 4:
    if terms[i].shadow == 0.0:
      let illumination = terms[i].illumination
      let specular = terms[i].specular
      var diffuse = vector(0.0, 0.0, 0.0)
      var specularColor = vector(0.0, 0.0, 0.0)
      if illumination > 0.0:
        diffuse = scale(lightColor(i), illumination)
      if specular > 0.0:
        specularColor = scale(lightColor(i), powf(specular, properties.roughness))
      diffuse = multiply(diffuse, properties.diffuse)
      specularColor = multiply(specularColor, properties.specular)
      color = add(add(color, diffuse), specularColor)
  return color

"""
const Extra = """
proc fourLights(pos, normal, reflectNorm: Vec3): array[4, LightTerms] =
  var terms: array[4, LightTerms]
  for i in 0 ..< 4:
    terms[i] = lightKernel(pos, normal, reflectNorm, lightPosition(i))
  return terms
proc fourOriginalLights(pos, normal, reflectNorm: Vec3): array[4, LightTerms] =
  var terms: array[4, LightTerms]
  for i in 0 ..< 4:
    terms[i] = originalLightTerms(pos, normal, reflectNorm, lightPosition(i))
  return terms
thread main() =
  let camera = newCamera()
  var pixels: array[ChannelCount, uint8]
  render(pixels, camera)
  let condensed = fourLights(camera.pos, camera.up, camera.forward)
  let original = fourOriginalLights(camera.pos, camera.up, camera.forward)
  discard condensed
  discard original
"""

proc buildTightRay*(output, cc: string, size: int, target: SimdCTarget): string =
  let path = "benchmarks/raytracer_float32.nifty"
  var source = readFile(path).replace("\r\n", "\n")
  source = replaceUniqueConst(source, "ImageSize", size)
  source = source[0 ..< source.find("thread main()")]
  let original = source
  let insertion = source.find("proc naturalColor(")
  source.insert(readFile("benchmarks/ray_light_kernel.nifty") & "\n", insertion)
  source.add(Extra)
  let split = original.find("proc naturalColor(")
  let tail = original.find("proc traceRay(")
  let terms = "object LightTerms =\n  illumination: float32\n  specular: float32\n  shadow: float32\n\n"
  var hybrid = original[0 ..< split] & terms & Natural & original[tail .. ^1] & MainOnly
  let positions = hybrid.find("func lightPosition(")
  let colors = hybrid.find("func lightColor(")
  doAssert positions >= 0 and colors > positions
  hybrid.delete(positions ..< colors)
  let baseline = original & MainOnly
  writeFile(output / "scalar.nifty", baseline)
  writeFile(output / "hybrid.nifty", hybrid)
  writeFile(output / "kernels.nifty", source)
  var code, declarations, hostInitializers: string
  var rootIds: array[3, Table[string, int]]
  for variant, text in [baseline, hybrid, source]:
    var plan = lowerNative(checkedModule(text, path, path.parentDir), path)
    for i, f in plan.module.functions.mpairs:
      if f.name in Roots and (variant == 2 or f.name in ["render", "newCamera"]):
        rootIds[variant][f.name] = i; f.directOnly = false
    if variant == 2:
      var packet = optimizeNative(plan, specializeMath=false)
      # Dense numeric regions explicitly opt into value selection. Keep the
      # ordinary native renderer on its unmodified optimization pipeline.
      for cleanup in 0 ..< 3:
        packet.module.optimizeIr(DefaultIrOptimizations + {SelectIrValues})
      let m = packet.module
      let kernel = rootIds[variant]["lightKernel"]
      writeFile(output / "light.ir", m.dumpFunction(kernel))
      echo "light kernel blocks: ", m.functions[kernel].blocks.len
      doAssert denseSimdEligible(m.functions[kernel]), "light kernel must be a single condensed block"
      code = m.emitSimdC([kernel], dense=true, target=target, optimizations=target.fastSimdCOptions)
      let begin = code.find("void simd_" & $kernel & "(SimdState *state,unsigned initial,")
      doAssert begin >= 0 and "FVec f" in code[begin ..< code.find("\n}\n", begin)],
        "light kernel must use typed SIMD registers"
      proc layout(name: string, parameter: int): IrStorage =
        m.storageTypes[m.functions[rootIds[variant][name]].signature.parameterStorage[parameter] - 1]
      let input = layout("lightKernel", 1)
      doAssert input.byteCount == 48 and input.fields.count == 4
      for j, field in ["pos", "normal", "reflectNorm", "light"]:
        doAssert m.fields[input.fields.first + int32(j)].name == field
        doAssert m.fields[input.fields.first + int32(j)].offset == j * 12
      doAssert layout("lightKernel", 2).byteCount == 12
      doAssert layout("fourLights", 1).byteCount == 36
      doAssert layout("fourLights", 2).byteCount == 48
      doAssert layout("newCamera", 2).byteCount == 48
      doAssert layout("render", 1).byteCount == 56
      doAssert m.fields[layout("render", 1).fields.first].offset == 0
      doAssert m.fields[layout("render", 1).fields.first + 1].offset == 8
      declarations.add("#define LIGHT_ROOT " & $kernel & "\n")
    let native = optimizeNative(plan)
    let image = emitNative(native.module, Amd64Target)
    declarations.add("static const unsigned char code" & $variant & "[]={" & image.bytes.mapIt($it).join(",") & "};\n")
    declarations.add("static const int offsets" & $variant & "[]={" &
      Roots.mapIt($image.offsets[rootIds[variant].getOrDefault(it)]).join(",") & "};\n")
    declarations.add("static unsigned char globals" & $variant & "[" & $max(1, native.globalBytes) & "]={" &
      (if native.initialData.len == 0: "0" else: native.initialData.mapIt($it).join(",")) & "};\n")
    var hosts = 1
    for h in native.module.hosts: hosts = max(hosts, int(h.binding) + 1)
    declarations.add("static void *hosts" & $variant & "[" & $hosts & "];\n")
    for h in native.module.hosts:
      if h.name == "lightTermsBatch":
        doAssert h.signature.parameters == @[AddressType, AddressType, AddressType, AddressType]
        declarations.add("#define BATCH_HOST " & $h.binding & "\n")
      else:
        doAssert h.name in ["sqrtf", "floorf", "powf", "roundf"], h.name
        hostInitializers.add("hosts" & $variant & "[" & $h.binding & "]=(void*)" & h.name & ";\n")
  var unrolled: string
  for lane in 0 ..< target.laneCount:
    let l = $lane
    unrolled.add("memcpy(inputs[" & l & "],pos,12); memcpy(inputs[" & l & "]+3,normal,12);\n" &
      "memcpy(inputs[" & l & "]+6,reflect,12); memcpy(inputs[" & l & "]+9,light_positions[" & $(lane mod 4) & "],12);\n" &
      "args[1].u[" & l & "]=(uintptr_t)inputs[" & l & "]; args[2].u[" & l & "]=(uintptr_t)terms[" & l & "];\n")
  code.add(readFile("benchmarks/ray_tight_harness.c").multiReplace(
    ("$DECLARATIONS", declarations), ("$HOSTS", hostInitializers),
    ("$SIZE", $size), ("$UNROLLED", unrolled), ("$KERNEL", $rootIds[2]["lightKernel"])))
  let cfile = output / "tight.c"
  result = output / "tight.exe"
  writeFile(cfile, code & SimdCheckedMain)
  discard runLockedCommand(@[cc, "-std=c11", "-O2", "-ffp-contract=off", "-fno-strict-aliasing",
    cfile, "-o", result, "-lm"] & target.simdCFlags, timeoutSec=300)

when isMainModule:
  if paramCount() < 1: quit("usage: run_ray_tight OUTPUT [SIZE=64] [SAMPLES=21] [sse2|avx2] [CC]", 2)
  let output = absolutePath(paramStr(1))
  let size = if paramCount() > 1: parseInt(paramStr(2)) else: 64
  let samples = if paramCount() > 2: parseInt(paramStr(3)) else: 21
  if size < 1 or size > 512 or samples < 1 or samples > 64:
    quit("size must be 1..512 and samples must be 1..64", 2)
  let target = if paramCount() > 3: parseSimdCTarget(paramStr(4)) else: Sse2Simd
  let cc = resolveCc(if paramCount() > 4: paramStr(5) else: "")
  createDir(output)
  let exe = buildTightRay(output, cc, size, target)
  let tested = runLockedCommand(@[exe, "validate", output / "raytracer.rgb"], timeoutSec=300)
  echo tested.stdout
  let reference = readFile(output / "raytracer.rgb")
  if size == 64: doAssert sha256Hex(reference) == "4398197cf90d216be4ff1c5f1b6d1cb446a1f42b7dbebd07d999c03c3ccffbf9"
  let measured = parseJson(runLockedCommand(@[exe, "bench", $samples], timeoutSec=300).stdout)
  var timings = newJArray()
  let labels = ["native-original", "scalar-original-island", "scalar-condensed-island",
    "SIMD-packed-island", "SIMD-direct-island"]
  for i, sample in measured["samplesNs"].getElems():
    let stats = summarize(sample.getElems().mapIt(it.getFloat()))
    timings.add(%*{"name": labels[i], "nsPerFrame": summaryJson(stats)})
    echo labels[i], " ", formatFixed(stats.median / 1e6, 4), " ms/frame"
  writeFile(output / "comparison.json", pretty(%*{"target": target.simdCName,
    "lanes": target.laneCount, "usefulLights": 4, "size": size, "samples": samples,
    "framesPerSample": 8, "warmupRounds": 1, "rotatingOrder": true,
    "rgbExact": true, "pixelSha256": sha256Hex(reference), "cc": cc,
    "sourceSha256": fileSha256("benchmarks/ray_light_kernel.nifty"), "timings": timings}) & "\n")
