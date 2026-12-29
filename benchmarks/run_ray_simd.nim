## Compare the ordinary native renderer with a SSE2 x4 and AVX2 x8 IR-to-C prototypes.
## Each process takes the shared benchmark lock. Generated files stay in the
## caller's fresh output directory, never in the source tree/build cache.
import std/[os, strutils, json]
import nifty, nifty/[lowering, nativeoptimizations]
import nifty/backend/[irs, irsimdc]
import benchmark_lock, run

proc checkedCommand(command: seq[string]): string =
  let r = runLockedCommand(command, timeoutSec = 300)
  if r.exitCode != 0:
    raise newException(BenchmarkError, command.join(" ") & "\n" & r.stdout & r.stderr)
  r.stdout

proc buildSimdRay*(output, cc: string, size: int, profile = false,
    target = Sse2Simd, optimizations: set[SimdCOptimization] = {}): string =
  let path = "benchmarks/raytracer_float32.nifty"
  var source = readFile(path).replace("\r\n", "\n")
  source = replaceUniqueConst(source, "ImageSize", size)
  # Preserve the complete pixel algorithm and helper call graph. Only the
  # outer image loops and timing/printing wrapper are supplied by the harness.
  source = source[0 ..< source.find("proc render(")] & """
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
thread main() =
  let rgb = pixel(0, 0, newCamera())
  discard rgb[0]
"""
  writeFile(output / "pixel.nifty", source)
  var plan = lowerNative(checkedModule(source, path, path.parentDir), path)
  var pixel = -1
  var camera = -1
  for i, f in plan.module.functions.mpairs:
    if f.name == "pixel": pixel = i
    if f.name == "newCamera": camera = i
    if f.name in ["pixel", "newCamera"]: f.directOnly = false
  doAssert pixel >= 0 and camera >= 0
  plan = optimizeNative(plan, specializeMath=PackedMath notin optimizations)
  let m = plan.module
  let signature = m.functions[pixel].signature
  doAssert signature.parameters == @[AddressType, AddressType, AddressType, AddressType]
  let args = m.storageTypes[signature.parameterStorage[1] - 1]
  let returned = m.storageTypes[signature.parameterStorage[2] - 1]
  let cam = m.storageTypes[m.functions[camera].signature.parameterStorage[2] - 1]
  doAssert args.kind == StructStorage and args.fields.count == 3
  doAssert returned.kind == ArrayStorage and returned.length == 3 and returned.byteCount == 3
  let x = m.fields[args.fields.first]
  let y = m.fields[args.fields.first + 1]
  let c = m.fields[args.fields.first + 2]
  doAssert x.name == "x" and y.name == "y" and c.name == "camera"
  doAssert m.storageTypes[x.storage - 1].byteCount == 8
  doAssert m.storageTypes[y.storage - 1].byteCount == 8
  writeFile(output / "pixel.ir", m.dumpFunction(pixel))
  var generated = m.emitSimdC([pixel, camera], profile=profile, target=target, optimizations=optimizations)
  var profileLines = 1
  for loc in m.locations: profileLines = max(profileLines, int(loc.line) + 1)
  let profileOutput = if profile: """
  if(argc>3) {
    FILE *fp=fopen(argv[3],"w"); if(!fp) return 5;
    fprintf(fp,"branches %llu %llu\n",(unsigned long long)state.branches,(unsigned long long)state.splits);
    for(int i=0;i<=SIMD_FULL_MASK;i++) fprintf(fp,"mask %d %llu\n",i,(unsigned long long)state.masks[i]);
    for(int i=0;i<$LINES;i++) {
      SimdCounter *p=&state.profile[i];
      if(p->vectors || p->scalar) fprintf(fp,"line %d %llu %llu %llu %llu %llu %llu\n",i,
        (unsigned long long)p->vectors,(unsigned long long)p->active,(unsigned long long)p->full,
        (unsigned long long)p->scalar,(unsigned long long)p->memory,(unsigned long long)p->host);
    }
    fclose(fp);
  }
""".replace("$LINES", $profileLines) else: ""
  generated.add("""
#include <windows.h>
static int pixel_index(int p,int order) {
  const int tileWidth=SIMD_LANES/2;
  if(order==1 && ($SIZE%tileWidth)==0 && ($SIZE%2)==0)
    return (p/SIMD_LANES/($SIZE/tileWidth))*2*$SIZE+
      (p/SIMD_LANES%($SIZE/tileWidth))*tileWidth+(p%SIMD_LANES/tileWidth)*$SIZE+p%tileWidth;
  if(order==2 && ($SIZE*$SIZE%SIMD_LANES)==0)
    return (p%SIMD_LANES)*($SIZE*$SIZE/SIMD_LANES)+p/SIMD_LANES;
  return p;
}
static uint64_t now_ns(void) {
  LARGE_INTEGER t,f; QueryPerformanceCounter(&t); QueryPerformanceFrequency(&f);
  return (uint64_t)(t.QuadPart/f.QuadPart)*1000000000ULL +
    (uint64_t)(t.QuadPart%f.QuadPart)*1000000000ULL/f.QuadPart;
}
static __attribute__((noinline)) int packet_main(int argc, char **argv) {
  int repeat=argc>1?atoi(argv[1]):8;
  int lanes=argc>2?atoi(argv[2]):SIMD_LANES;
  int order=argc>4?atoi(argv[4]):0;
  if(repeat<1 || repeat>1024 || lanes<1 || lanes>SIMD_LANES) return 2;
  SimdState state={0}; Context ctx={0};
  Packet a[4]={0}, out[1]={0};
  unsigned char camera[$CAM]={0};
  a[0].u[0]=(uintptr_t)&ctx; a[2].u[0]=(uintptr_t)camera;
  simd_$CAMERA(&state,1,a,out);
  if(state.failed) return 3;
  state=(SimdState){0};
  unsigned char pixels[$SIZE*$SIZE*3]={0};
  unsigned char args[SIMD_LANES][$ARGS]={0}, rgb[SIMD_LANES][3]={0};
  for(int l=0;l<SIMD_LANES;l++) {
    memcpy(args[l]+$COFF,camera,$CAM);
    a[0].u[l]=(uintptr_t)&ctx; a[1].u[l]=(uintptr_t)args[l];
    a[2].u[l]=(uintptr_t)rgb[l]; a[3].u[l]=0;
  }
  uint64_t batch=0;
  uint64_t start=now_ns();
  for(int r=0;r<repeat;r++) {
    for(int p=0;p<$SIZE*$SIZE;p+=lanes) {
      unsigned mask=0;
      for(int l=0;l<lanes && p+l<$SIZE*$SIZE;l++) {
        int index=pixel_index(p+l,order);
        int64_t x=index%$SIZE, y=index/$SIZE;
        memcpy(args[l]+$XOFF,&x,8); memcpy(args[l]+$YOFF,&y,8);
        mask |= 1u<<l;
      }
      simd_$PIXEL(&state,mask,a,out);
      if(state.failed) { fprintf(stderr,"failed lanes %u\n",state.failed); return 4; }
      for(int l=0;l<lanes && p+l<$SIZE*$SIZE;l++) memcpy(pixels+pixel_index(p+l,order)*3,rgb[l],3);
    }
    for(int i=0;i<sizeof(pixels);i++) batch+=pixels[i];
  }
  uint64_t end=now_ns(), sum=0;
  for(int i=0;i<sizeof(pixels);i++) sum+=pixels[i];
  printf("NIFTY_RAY_V1\nsize %d\nrepeat %d\n",$SIZE,repeat);
  printf("start_sec %llu\nstart_nsec %llu\nend_sec %llu\nend_nsec %llu\n",
    (unsigned long long)(start/1000000000ULL),(unsigned long long)(start%1000000000ULL),
    (unsigned long long)(end/1000000000ULL),(unsigned long long)(end%1000000000ULL));
  printf("clock_status 0 0\nchecksum %llu\nbatch_checksum %llu\n",
    (unsigned long long)sum,(unsigned long long)batch);
  for(int p=0;p<$SIZE*$SIZE;p++) printf("rgb %u %u %u\n",pixels[p*3],pixels[p*3+1],pixels[p*3+2]);
$PROFILE
  return 0;
}
""".multiReplace(("$CAMERA", $camera), ("$PIXEL", $pixel),
    ("$SIZE", $size), ("$ARGS", $args.byteCount), ("$CAM", $cam.byteCount),
    ("$COFF", $c.offset), ("$XOFF", $x.offset), ("$YOFF", $y.offset),
    ("$PROFILE", profileOutput)))
  let cfile = output / "ray_simd.c"
  result = output / "ray_simd.exe"
  writeFile(cfile, generated & SimdCheckedMain)
  discard checkedCommand(@[cc, "-std=c11", "-O2", "-fno-strict-aliasing",
    "-ffp-contract=off", cfile, "-o", result, "-lm"] & target.simdCFlags)

when isMainModule:
  if paramCount() < 2:
    quit("usage: run_ray_simd OUTPUT NIFTY_COMPILER [SIZE=64] [SAMPLES=20] [CC]", 2)
  let output = absolutePath(paramStr(1))
  let compiler = absolutePath(paramStr(2))
  let size = if paramCount() >= 3: parseInt(paramStr(3)) else: 64
  let samples = if paramCount() >= 4: parseInt(paramStr(4)) else: 20
  let cc = resolveCc(if paramCount() >= 5: paramStr(5) else: "")
  createDir(output)
  let exe = buildSimdRay(output, cc, size)
  # Both backends render exactly the same frames and consume every RGB byte.
  discard runRayBenchmark(output / "scalar", compiler, cc,
    size=size, repeatCount=8, samples=1, warmups=1, singlePrecision=true)
  let reference = readFile(output / "scalar" / "raytracer.rgb")
  let native = output / "scalar" / "build" / ($size & "x" & $size & "-r8") /
    "amd64" / "raytracer.exe"
  for lanes in [1, 2, 3, 4]:
    let warmup = checkedCommand(@[exe, "1", $lanes])
    doAssert parseRayOutput(warmup, size, 1).pixels == reference,
      "RGB mismatch with " & $lanes & " active lanes"
  var timings: array[3, seq[float64]]
  let commands = [@[native], @[exe, "8", "1"], @[exe, "8", "4"]]
  # Rotate process order each round to reduce drift/order bias. Each command
  # releases the shared lock, allowing other worktrees their turn.
  for sample in 0 .. samples:
    for step in 0 ..< commands.len:
      let index = (sample + step) mod commands.len
      let rendered = parseRayOutput(checkedCommand(commands[index]), size, 8)
      doAssert rendered.pixels == reference
      if sample > 0: timings[index].add(float64(rendered.elapsedNs) / 8)
  let normal = summarize(timings[0])
  var reports = newJArray()
  for index in 1 .. 2:
    let lanes = if index == 1: 1 else: 4
    let stats = summarize(timings[index])
    reports.add(%*{"lanes": lanes, "nsPerFrame": summaryJson(stats)})
    echo "SIMD ", lanes, " active lanes: ", stats.median / 1e6, " ms/frame median"
  let report = %*{"size": size, "repeat": 8, "samples": samples,
    "precision": "float32", "rgbExact": true,
    "order": "rotating scalar, SIMD one lane, SIMD four lanes; one warmup round",
    "pixelSha256": sha256Hex(reference),
    "sourceSha256": fileSha256("benchmarks/raytracer_float32.nifty"),
    "compilerSha256": fileSha256(compiler), "cc": cc,
    "implementation": "experimental IR-to-C SSE2, packed float32, scalar lane integers/memory/libm",
    "scalarNativeNsPerFrame": summaryJson(normal), "simd": reports}
  writeFile(output / "comparison.json", pretty(report) & "\n")
  echo "Native scalar: ", normal.median / 1e6, " ms/frame median"
