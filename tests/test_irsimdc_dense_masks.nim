## Dense comparisons/selects must preserve bits, NaNs and inactive memory.
import std/[os, osproc, strutils, sequtils]
import nifty, nifty/[lowering, nativeoptimizations]
import nifty/backend/[irs, irsimdc, irinterpreters, iroptimizations]

doAssert paramCount() >= 1, "pass a fresh project tmp directory"
let output = paramStr(1)
let cc = if paramCount() > 1: paramStr(2) else: "gcc"
let target = if paramCount() > 2: parseSimdCTarget(paramStr(3)) else: Sse2Simd
var source = """
func choose(condition: bool, yes, no: float32): float32 =
  var answer: float32
  if condition: answer = yes
  else: answer = no
  return answer
proc combined(x, y: float32): float32 =
  let less = x < y
  let equal = x == y
  return choose(less and not equal, x, y)
proc either(x, y: float32): float32 =
  let less = x < y
  let equal = x == y
  return choose(less or equal, x, y)
proc inverted(x, y: float32): float32 =
  return choose(not (x == y), x, y)
proc fromMemory(x, y: float32, flag: bool): float32 =
  return choose(flag, x, y)
"""
let relations = ["==", "!=", "<", "<=", ">", ">="]
for i, op in relations:
  source.add("proc relation" & $i & "(x, y: float32): float32 =\n  var answer = y\n  if x " & op & " y: answer = x\n  return answer\n")
source.add("thread main() =\n  discard combined(1.0, 2.0)\n  discard either(1.0, 2.0)\n  discard inverted(1.0, 2.0)\n  discard fromMemory(1.0, 2.0, true)\n")
for i in 0 ..< relations.len: source.add("  discard relation" & $i & "(1.0, 2.0)\n")
var plan = lowerNative(checkedModule(source, "dense-mask-tests"))
var roots: seq[int]
for i, f in plan.module.functions.mpairs:
  if f.name.startsWith("relation") or f.name in ["combined", "either", "inverted", "fromMemory"]:
    roots.add(i); f.directOnly = false
plan = optimizeNative(plan, specializeMath=false)
for cleanup in 0 ..< 3:
  plan.module.optimizeIr(DefaultIrOptimizations + {SelectIrValues})
for f in plan.module.functions.mitems:
  for ins in f.instructions.mitems:
    # Exercise equivalent raw Boolean opcodes as well as the Select/Xor shapes
    # chosen by the source optimizer. The interpreter remains the bit oracle.
    if ins.op == SelectOp and f.values[ins.results.first].valueType == BoolType:
      let a = f.operands[ins.arguments.first]
      let b = f.operands[ins.arguments.first + 1]
      let c = f.operands[ins.arguments.first + 2]
      if int32(a) == int32(c):
        ins.op = AndOp
        ins.arguments.count = 2
      elif int32(a) == int32(b):
        ins.op = OrOp
        ins.arguments = Span(first: int32(f.operands.len), count: 2)
        f.operands.add([a, c])
    if f.name == "inverted" and ins.op == XorOp:
      ins.op = NotOp
      ins.arguments.count = 1
    if ins.op == ConstantOp and f.values[ins.results.first].valueType == BoolType:
      ins.bits = ins.bits or (1'u64 shl 48)
let m = plan.module
var interpreter = prepareInterpreter(m)
let special = @[0'u32, 0x80000000'u32, 0x3f800000'u32, 0xbf800000'u32,
  0x7f800000'u32, 0xff800000'u32, 0x7fc01234'u32, 0x7f801234'u32, 1'u32, 0x80000001'u32]
let cases = special.len * special.len * 2
var code = m.emitSimdC(roots, dense=true, target=target, optimizations=target.fastSimdCOptions)
for root in roots:
  writeFile(output / (m.functions[root].name & ".ir"), m.dumpFunction(root))
  doAssert denseSimdEligible(m.functions[root]), m.functions[root].name
  if m.functions[root].name != "fromMemory":
    let begin = code.find("void simd_" & $root & "(SimdState *state,unsigned initial,")
    doAssert begin >= 0, m.functions[root].name
    let body = code[begin ..< code.find("\n}\n", begin)]
    doAssert "FVec f" in body and "compare_float(" in body, "expected typed mask kernel"
var expected: seq[string]
for root in roots:
  var answers: seq[string]
  for i in 0 ..< cases:
    var input = [special[(i div 2) div special.len], special[(i div 2) mod special.len], uint32(i mod 2)]
    var answer: uint32
    discard interpreter.addr.interpret(root, [0'u64, cast[uint64](input[0].addr),
      cast[uint64](answer.addr), 0'u64], nil)
    answers.add($answer & "u")
  expected.add("{" & answers.join(",") & "}")
code.add("static const uint32_t special[]={" & special.mapIt($it & "u").join(",") & "};\n")
code.add("static const uint32_t expected[][" & $cases & "]={" & expected.join(",") & "};\n")
code.add("static __attribute__((noinline)) int packet_main(int argc,char **argv) {\n")
code.add("for(int root=0;root<" & $roots.len & ";root++) for(int g=0;g<" & $cases & ";g++) {\n")
code.add("""
for(unsigned mask=0;mask<=SIMD_FULL_MASK;mask++) {
  uint32_t inputs[SIMD_LANES][3], actual[SIMD_LANES];
  SimdState state={0}; Packet args[4]={0}, out[1]={0};
  for(int l=0;l<SIMD_LANES;l++) {
    int i=(g+l)%200;
    inputs[l][0]=special[(i/2)/10]; inputs[l][1]=special[(i/2)%10]; inputs[l][2]=i%2;
    actual[l]=0xdeadbeef;
    if(mask&(1u<<l)) { args[1].u[l]=(uintptr_t)inputs[l]; args[2].u[l]=(uintptr_t)&actual[l]; }
  }
  switch(root) {
""")
for i, root in roots: code.add("case " & $i & ": simd_" & $root & "(&state,mask,args,out); break;\n")
code.add("""
  }
  if(state.failed) return 2;
  for(int l=0;l<SIMD_LANES;l++) {
    uint32_t want=(mask&(1u<<l))?expected[root][(g+l)%200]:0xdeadbeef;
    if(actual[l]!=want) {
      fprintf(stderr,"root %d group %d mask %u lane %d: %08x != %08x\n",root,g,mask,l,actual[l],want); return 3;
    }
  }
}
}
puts("Dense comparisons, selections, Boolean memory and every tail mask passed"); return 0; }
""")
let cfile = output / "dense_masks.c"
let exe = output / "dense_masks.exe"
writeFile(cfile, code & SimdCheckedMain)
let built = execCmdEx((@[cc, "-std=c11", "-O2", "-ffp-contract=off", cfile,
  "-o", exe, "-lm"] & target.simdCFlags).quoteShellCommand)
doAssert built.exitCode == 0, built.output
let tested = execCmdEx(quoteShell(exe))
doAssert tested.exitCode in [0, 77], "exit=" & $tested.exitCode & " " & tested.output
echo tested.output
