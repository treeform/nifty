## Packed predicates must preserve unordered comparisons, Boolean call ABI,
## parallel phi copies and masks across nested divergent loops.
import std/[os, osproc, strutils, sequtils]
import nifty, nifty/lowering
import nifty/backend/[irs, irsimdc, irinterpreters, iroptimizations]

doAssert paramCount() >= 1, "pass a fresh project tmp directory"
let output = paramStr(1)
let cc = if paramCount() > 1: paramStr(2) else: "gcc"
let target = if paramCount() > 2: parseSimdCTarget(paramStr(3)) else: Avx2Simd
let optimizations = if paramCount() > 3 and paramStr(4) == "all": AllSimdCOptimizations else: target.fastSimdCOptions
let source = """
proc relation(x, y: float32, which: 0 .. 5): bool =
  if which == 0: return x == y
  if which == 1: return x != y
  if which == 2: return x < y
  if which == 3: return x <= y
  if which == 4: return x > y
  return x >= y
proc invert(flag: bool): bool =
  return not flag
proc score(x, y: float32): uint64 =
  var a = x
  var b = y
  var left = false
  var right = true
  var result: uint64 = 0
  for outer in 0 ..< 3:
    for which in 0 ..< 6:
      let test = relation(a, b, which)
      left = (left or test) and invert(right)
      if result < 1000000:
        result *= 2
        if invert(test): result += 1
      if left or right:
        let saved = a
        a = b
        b = saved
      let savedFlag = left
      left = right
      right = savedFlag
  if left: result = result bitor (1 shl 20)
  if right: result = result bitor (1 shl 21)
  return result
thread main() =
  discard score(1.0, 2.0)
"""
var plan = lowerNative(checkedModule(source, "predicate-tests"))
var root = -1
for i, f in plan.module.functions.mpairs:
  if f.name == "score": root = i; f.directOnly = false
plan.module.optimizeIr()
for f in plan.module.functions.mitems:
  for ins in f.instructions.mitems:
    if ins.op == ConstantOp and f.values[ins.results.first].valueType == BoolType:
      ins.bits = ins.bits or (1'u64 shl 48)
let m = plan.module
let storage = m.storageTypes[m.functions[root].signature.parameterStorage[1] - 1]
doAssert storage.byteCount == 8
doAssert m.fields[storage.fields.first].offset == 0
doAssert m.fields[storage.fields.first + 1].offset == 4
let special = @[0'u32, 0x80000000'u32, 0x3f800000'u32, 0xbf800000'u32,
  0x7f800000'u32, 0xff800000'u32, 0x7fc01234'u32, 0x7f801234'u32, 1'u32, 0x80000001'u32]
var interpreter = prepareInterpreter(m)
var code = m.emitSimdC([root], target=target, optimizations=optimizations)
code.add("static __attribute__((noinline)) int packet_main(int argc,char **argv) {\n")
for group in 0 ..< special.len * special.len:
  var x, y: seq[uint32]
  var expected: seq[int64]
  for lane in 0 ..< target.laneCount:
    let i = (group + lane) mod (special.len * special.len)
    x.add(special[i div special.len]); y.add(special[i mod special.len])
    var args = [x[^1], y[^1]]
    var answer: int64
    discard interpreter.addr.interpret(root, [0'u64, cast[uint64](args[0].addr),
      cast[uint64](answer.addr), 0'u64], nil)
    expected.add(answer)
  code.add("{ uint32_t xs[SIMD_LANES]={" & x.mapIt($it & "u").join(",") & "};\n")
  code.add("uint32_t ys[SIMD_LANES]={" & y.mapIt($it & "u").join(",") & "};\n")
  code.add("int64_t expected[SIMD_LANES]={" & expected.mapIt($it & "LL").join(",") & "};\n")
  code.add("""
for(unsigned mask=0;mask<=SIMD_FULL_MASK;mask++) {
  uint32_t inputs[SIMD_LANES][2]; int64_t actual[SIMD_LANES];
  SimdState s={0}; Packet args[4]={0}, out[1]={0};
  for(int l=0;l<SIMD_LANES;l++) {
    inputs[l][0]=xs[l]; inputs[l][1]=ys[l]; actual[l]=-1;
    if(mask&(1u<<l)) { args[1].u[l]=(uintptr_t)inputs[l]; args[2].u[l]=(uintptr_t)&actual[l]; }
  }
  simd_$ROOT(&s,mask,args,out);
  if(s.failed) return 2;
  for(int l=0;l<SIMD_LANES;l++) if(actual[l]!=((mask&(1u<<l))?expected[l]:-1)) {
    fprintf(stderr,"predicate group $GROUP mask %u lane %d: %lld != %lld\n",mask,l,
      (long long)actual[l],(long long)expected[l]); return 3;
  }
}
}
""".multiReplace(("$ROOT", $root), ("$GROUP", $group)))
code.add("puts(\"Packed predicates, NaNs, Boolean calls and loop phi values passed\"); return 0; }\n")
let cfile = output / "predicates.c"
let exe = output / "predicates.exe"
writeFile(cfile, code & SimdCheckedMain)
let built = execCmdEx((@[cc, "-std=c11", "-O2", "-ffp-contract=off", cfile,
  "-o", exe, "-lm"] & target.simdCFlags).quoteShellCommand)
doAssert built.exitCode == 0, built.output
let tested = execCmdEx(quoteShell(exe))
doAssert tested.exitCode in [0, 77], "exit=" & $tested.exitCode & " " & tested.output
echo tested.output
