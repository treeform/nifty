## Full-packet specialization must agree with scalar IR and retain safe tails.
import std/[os, osproc, strutils, sequtils]
import nifty, nifty/[lowering, nativeoptimizations]
import nifty/backend/[irs, irsimdc, irinterpreters]

doAssert paramCount() >= 1, "pass a fresh tmp directory"
let output = paramStr(1)
let cc = if paramCount() > 1: paramStr(2) else: "gcc"
let target = if paramCount() > 2: parseSimdCTarget(paramStr(3)) else: Sse2Simd
let lanes = target.laneCount
let optimizations = if paramCount() > 3 and paramStr(4) == "all": AllSimdCOptimizations
  elif paramCount() > 3 and paramStr(4) == "fast": target.fastSimdCOptions else: {}
let source = """
extern "m":
  proc sqrtf(x: float32): float32
proc straight(x: float32): float32 =
  let a = x * 0.875 + 0.125
  let b = x * x + 1.0
  return -a / b
proc square(x: float32): float32 =
  return sqrtf(x)
thread main() =
  discard straight(2.0)
  discard square(2.0)
"""
var plan = lowerNative(checkedModule(source, "dense-test"))
var root, square = -1
for i, f in plan.module.functions.mpairs:
  if f.name == "straight": root = i; f.directOnly = false
  if f.name == "square": square = i; f.directOnly = false
plan = optimizeNative(plan, specializeMath=false)
# Raw IR permits unused high bits in narrow constants. Their typed value must
# remain identical when the uniform-constant path substitutes literals.
for f in plan.module.functions.mitems:
  for ins in f.instructions.mitems:
    if ins.op == ConstantOp and f.values[ins.results.first].valueType == Float32Type:
      ins.bits = ins.bits or (1'u64 shl 48)
let m = plan.module
doAssert denseSimdEligible(m.functions[root])
var interp = prepareInterpreter(m)
var harness = "static __attribute__((noinline)) int packet_main(int argc, char **argv) {\n"
for group in 0 ..< 20:
  var inputs = newSeq[uint32](lanes)
  var expected = newSeq[uint32](lanes)
  for lane in 0 ..< lanes:
    inputs[lane] = cast[uint32](float32(group * lanes + lane - 40) / 8)
    discard interp.addr.interpret(root, [0'u64, cast[uint64](inputs[lane].addr),
      cast[uint64](expected[lane].addr), 0'u64], nil)
  harness.add("{ uint32_t input[SIMD_LANES]={" & inputs.mapIt($it & "u").join(",") & "};\n")
  harness.add("uint32_t expected[SIMD_LANES]={" & expected.mapIt($it & "u").join(",") & "};\n")
  harness.add("""
for(unsigned mask=0;mask<=SIMD_FULL_MASK;mask++) {
  Packet args[4]={0}, out[1]={0}; SimdState state={0};
  uint32_t actual[SIMD_LANES];
  for(int l=0;l<SIMD_LANES;l++) actual[l]=0xdeadbeef;
  for(int l=0;l<SIMD_LANES;l++) if(mask&(1u<<l)) {
    args[1].u[l]=(uintptr_t)(input+l); args[2].u[l]=(uintptr_t)(actual+l);
  }
  simd_$ROOT(&state,mask,args,out);
  if(state.failed) return 2;
  for(int l=0;l<SIMD_LANES;l++) if(actual[l]!=((mask&(1u<<l))?expected[l]:0xdeadbeef)) {
    fprintf(stderr,"group $GROUP mask %u lane %d\n",mask,l); return 3;
  }
  $PROFILE_CHECK
}
}
""".multiReplace(("$ROOT", $root), ("$GROUP", $group)))
harness.add("""
{
uint32_t special[]={0,0x80000000u,1,0x80000001u,0x3f800000u,0xbf800000u,
  0x7f800000u,0xff800000u,0x7f7fffffu,0x7fc01234u,0xffc01234u,0x7f801234u};
for(int g=0;g<12;g++) for(unsigned mask=0;mask<=SIMD_FULL_MASK;mask++) {
  Packet args[4]={0}, out[1]={0}; SimdState state={0};
  uint32_t input[SIMD_LANES], actual[SIMD_LANES];
  for(int l=0;l<SIMD_LANES;l++) actual[l]=0xdeadbeef;
  for(int l=0;l<SIMD_LANES;l++) {
    input[l]=special[(g+l*3)%12];
    if(mask&(1u<<l)) { args[1].u[l]=(uintptr_t)(input+l); args[2].u[l]=(uintptr_t)(actual+l); }
  }
  simd_$SQUARE(&state,mask,args,out);
  if(state.failed) return 5;
  for(int l=0;l<SIMD_LANES;l++) {
    if(!(mask&(1u<<l))) { if(actual[l]!=0xdeadbeef) return 6; continue; }
    uint32_t want=float_bits(sqrtf(as_float(input[l])));
    if(actual[l]!=want && !(isnan(as_float(actual[l])) && isnan(as_float(want)))) return 7;
  }
}
}
puts("Dense/masked SIMD, exceptional sqrt and profile counters passed"); return 0; }
""".replace("$SQUARE", $square))
var packed = 0
for ins in m.functions[root].instructions:
  if ins.op in {AddOp, SubtractOp, MultiplyOp, DivideOp, NegateOp, SqrtOp} and
      ins.results.count > 0 and m.functions[root].values[ins.results.first].valueType == Float32Type:
    inc packed
for profile in [false, true]:
  let mode = if profile: "profile" else: "dense"
  let cfile = output / (mode & ".c")
  let exe = output / (mode & ".exe")
  let check = if profile: """
  uint64_t issues=0, active=0, full=0;
  for(int i=0;i<sizeof(state.profile)/sizeof(state.profile[0]);i++) {
    issues+=state.profile[i].vectors; active+=state.profile[i].active; full+=state.profile[i].full;
  }
  if(issues!=(mask?$PACKED:0) || active!=$PACKED*lanes(mask) || full!=(mask==SIMD_FULL_MASK?$PACKED:0)) return 4;
""".replace("$PACKED", $packed) else: ""
  writeFile(cfile, m.emitSimdC([root, square], profile=profile, dense=not profile, target=target, optimizations=optimizations) &
    harness.replace("$PROFILE_CHECK", check) & SimdCheckedMain)
  let built = execCmdEx((@[cc, "-std=c11", "-O2", "-ffp-contract=off",
    cfile, "-o", exe, "-lm"] & target.simdCFlags).quoteShellCommand)
  doAssert built.exitCode == 0, built.output
  let tested = execCmdEx(quoteShell(exe))
  doAssert tested.exitCode in [0, 77], "exit=" & $tested.exitCode & " " & tested.output
  echo mode, ": ", tested.output.strip()
