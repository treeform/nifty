## Execute differing loop counts, nested calls, local arrays, early returns,
## arbitrary lane masks and independent globals against the scalar interpreter.
import std/[os, strutils, osproc, sequtils]
import nifty, nifty/lowering
import nifty/backend/[irs, irsimdc, irinterpreters, iroptimizations, context]

let output = if paramCount() > 0: paramStr(1) else: ""
doAssert output.len > 0, "pass a fresh project tmp directory"
let target = if paramCount() > 2: parseSimdCTarget(paramStr(3)) else: Sse2Simd
let lanes = target.laneCount
let optimizations = if paramCount() > 3 and paramStr(4) == "all": AllSimdCOptimizations
  elif paramCount() > 3 and paramStr(4) == "fast": target.fastSimdCOptions else: {}
let source = """
var state: float32 = 0.0
proc inner(x: float32, n: 0 .. 8): float32 =
  var values: array[8, float32]
  for j in 0 ..< 8:
    values[j] = x + float32(j) * 0.25
  var v = x
  var i: 0 .. 8 = 0
  while i < n:
    if i % 3 == 1:
      v = v * 0.75 + values[i]
    else:
      v = v * 0.5 - values[i]
    if v > 10.0:
      return v - 0.25
    i += 1
  return v
proc compute(x: float32, n: 0 .. 8): float32 =
  var v = inner(x, n)
  for j in 0 ..< 3:
    v = inner(v + float32(j), n)
  state += v
  return state
thread main() =
  discard compute(2.0, 3)
"""
var plan = lowerNative(checkedModule(source, "simd-tests"))
var root = -1
for i, f in plan.module.functions.mpairs:
  if f.name == "compute":
    root = i
    f.directOnly = false
# No call inlining: this explicitly tests the SIMD call ABI and nested masks.
plan.module.optimizeIr()
doAssert root >= 0
var calls = 0
for ins in plan.module.functions[root].instructions:
  if ins.op == CallOp: inc calls
doAssert calls >= 1
let m = plan.module
let sig = m.functions[root].signature
let argsLayout = m.storageTypes[sig.parameterStorage[1] - 1]
var xf, nf: IrField
for field in argsLayout.fields.indices:
  if m.fields[field].name == "x": xf = m.fields[field]
  if m.fields[field].name == "n": nf = m.fields[field]
doAssert xf.name == "x" and nf.name == "n"
var interpreter = prepareInterpreter(m)
var generated = m.emitSimdC([root], target=target, optimizations=optimizations)
generated.add("static __attribute__((noinline)) int packet_main(int argc, char **argv) {\n")
for group in 0 ..< 20:
  var expected = newSeq[uint32](lanes)
  var input = newSeq[uint32](lanes)
  var count = newSeq[int64](lanes)
  for lane in 0 ..< lanes:
    input[lane] = cast[uint32](float32(group * lanes + lane - 40) * 0.75)
    count[lane] = int64((group * 3 + lane * 5) mod 9)
    var data = newSeq[byte](max(plan.globalBytes, 1))
    for i, v in plan.initialData: data[i] = v
    var ctx = RuntimeContext(globals: data[0].addr)
    var args = newSeq[byte](int(argsLayout.byteCount))
    copyMem(args[xf.offset].addr, input[lane].addr, 4)
    copyMem(args[nf.offset].addr, count[lane].addr, 8)
    discard interpreter.addr.interpret(root, [cast[uint64](ctx.addr),
      cast[uint64](args[0].addr), cast[uint64](expected[lane].addr), 0'u64], nil)
    # A second invocation observes that lane's own state.
    discard interpreter.addr.interpret(root, [cast[uint64](ctx.addr),
      cast[uint64](args[0].addr), cast[uint64](expected[lane].addr), 0'u64], nil)
  generated.add("{\nconst uint32_t inputs[SIMD_LANES]={" & input.mapIt($it & "u").join(",") & "};\n")
  generated.add("const int64_t counts[SIMD_LANES]={" & count.mapIt($it).join(",") & "};\n")
  generated.add("const uint32_t expected[SIMD_LANES]={" & expected.mapIt($it & "u").join(",") & "};\n")
  generated.add("""
for(unsigned mask=0;mask<=SIMD_FULL_MASK;mask++) {
  unsigned char globals[SIMD_LANES][$GLOBALS]={0}, args[SIMD_LANES][$ARGS]={0};
  Context ctx[SIMD_LANES]={0}; Packet a[4]={0}, out[1]={0}; SimdState s={0};
  uint32_t actual[SIMD_LANES];
  for(int l=0;l<SIMD_LANES;l++) actual[l]=0xdeadbeef;
  for(int l=0;l<SIMD_LANES;l++) {
    ctx[l].globals=globals[l];
    memcpy(args[l]+$XOFF,inputs+l,4); memcpy(args[l]+$NOFF,counts+l,8);
    /* Inactive lanes have invalid addresses: any unmasked memory access dies. */
    if(mask&(1u<<l)) {
      a[0].u[l]=(uintptr_t)&ctx[l]; a[1].u[l]=(uintptr_t)args[l];
      a[2].u[l]=(uintptr_t)&actual[l];
    }
  }
  simd_$ROOT(&s,mask,a,out); simd_$ROOT(&s,mask,a,out);
  if(s.failed) { fprintf(stderr,"failed mask %u\n",mask); return 2; }
  for(int l=0;l<SIMD_LANES;l++) {
    uint32_t want=(mask&(1u<<l)) ? expected[l] : 0xdeadbeef;
    if(actual[l]!=want) {
      fprintf(stderr,"group $GROUP mask %u lane %d: %08x != %08x\n",mask,l,actual[l],want);
      return 3;
    }
  }
}
}
""".multiReplace(("$GLOBALS", $max(1, plan.globalBytes)),
    ("$ARGS", $argsLayout.byteCount), ("$XOFF", $xf.offset),
    ("$NOFF", $nf.offset), ("$ROOT", $root), ("$GROUP", $group)))
generated.add("puts(\"SIMD loops, calls, masks, arrays and independent globals passed\"); return 0; }\n")
let cfile = output / "simd_tests.c"
let exe = output / "simd_tests.exe"
writeFile(cfile, generated & SimdCheckedMain)
writeFile(output / "simd_tests.ir", m.dumpModule())
let cc = if paramCount() > 1: paramStr(2) else: "gcc"
let command = @[cc, "-std=c11", "-O2", "-ffp-contract=off", cfile,
  "-o", exe, "-lm"] & target.simdCFlags
let built = execCmdEx(command.quoteShellCommand)
doAssert built.exitCode == 0, built.output
let tested = execCmdEx(quoteShell(exe))
doAssert tested.exitCode in [0, 77], "exit=" & $tested.exitCode & " " & tested.output
echo tested.output
