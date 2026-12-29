## Experimental SIMT backend. Emits SSE2 x4 or AVX2 x8 C for a reachable IR
## call graph. The reference path prioritizes coverage; opt-in passes reduce
## predicate, constant and lane-loop overhead without changing arithmetic order.
## Callers must supply independent mutable state for each lane.
import std/[sets, strutils, tables]
import irs, irchecks

type
  SimdCError* = object of CatchableError
  SimdCTarget* = enum Sse2Simd, Avx2Simd
  SimdCOptimization* = enum
    NamedValues, DirectControl, UniformConstants, PackedPredicates, PackedMath, FuseScalarLanes

const
  FastSimdC* = {UniformConstants, PackedPredicates, PackedMath, FuseScalarLanes}
  AllSimdCOptimizations* = {low(SimdCOptimization) .. high(SimdCOptimization)}

proc fastSimdCOptions*(target: SimdCTarget): set[SimdCOptimization] =
  ## Measured experiment presets, not a general profitability analysis.
  result = FastSimdC
  if target == Avx2Simd: result.incl DirectControl

proc laneCount*(target: SimdCTarget): int =
  if target == Avx2Simd: 8 else: 4

proc simdCName*(target: SimdCTarget): string =
  if target == Avx2Simd: "avx2" else: "sse2"

proc parseSimdCTarget*(name: string): SimdCTarget =
  case name
  of "sse2": Sse2Simd
  of "avx2": Avx2Simd
  else: raise newException(ValueError, "expected sse2 or avx2, got " & name)

proc simdCFlags*(target: SimdCTarget): seq[string] =
  if target == Avx2Simd: @["-mavx2", "-mno-fma"]
  else: @["-msse2", "-mno-avx", "-mno-fma"]

const SimdCheckedMain* = """
/* packet_main is noinline and compiled for the selected ISA. This wrapper
   stays SSE2 even in an AVX2 translation unit, including its prologue. */
SIMD_BASELINE int main(int argc, char **argv) {
  if(!packet_target_supported()) {
    fputs("AVX2 requires CPU AVX2 and OS XMM/YMM context support\n",stderr);
    return 77;
  }
  if(argc>1 && strcmp(argv[1],"--check-target")==0) return 0;
  return packet_main(argc,argv);
}
"""

proc reject(message: string) =
  raise newException(SimdCError, message)

proc postdominators(f: IrFunction): seq[int] =
  ## A synthetic exit joins returns/failures. All CFG paths must be able to
  ## reach an exit; infinite CFG regions are outside this experiment.
  let n = f.blocks.len
  var successors = newSeq[seq[int]](n + 1)
  var all: HashSet[int]
  for i in 0 .. n: all.incl i
  for i, b in f.blocks:
    for e in b.terminator.edges.indices:
      successors[i].add(int(f.edges[e].target))
    if successors[i].len == 0: successors[i].add(n)
  var reaches = initHashSet[int]()
  reaches.incl n
  var changed = true
  while changed:
    changed = false
    for i in 0 ..< n:
      for s in successors[i]:
        if s in reaches and i notin reaches:
          reaches.incl i
          changed = true
  for i in 0 ..< n:
    if i notin reaches: reject(f.name & ": CFG region cannot reach an exit")
  var sets = newSeq[HashSet[int]](n + 1)
  for i in 0 ..< n: sets[i] = all
  sets[n].incl n
  changed = true
  while changed:
    changed = false
    for i in countdown(n - 1, 0):
      var next = all
      for s in successors[i]: next = next * sets[s]
      next.incl i
      if next != sets[i]:
        sets[i] = next
        changed = true
  result = newSeq[int](n)
  for i in 0 ..< n:
    var best = n
    for p in sets[i]:
      if p != i and sets[p].len > sets[best].len: best = p
    result[i] = if best == n: -1 else: best

proc signed(kind: IrType): bool =
  kind in {Int8Type, Int16Type, Int32Type, Int64Type}

proc width(kind: IrType): int = int(byteCount(kind, 8))

proc ctype(kind: IrType): string =
  case kind
  of Float32Type: "float"
  of Float64Type: "double"
  else: (if signed(kind): "int" else: "uint") & $(width(kind) * 8) & "_t"

proc bitsAccess(name: string, kind: IrType): string =
  name & (if kind == Float32Type: ".w[l]" else: ".u[l]")

proc encode(value: string, kind: IrType): string =
  case kind
  of Float32Type: "float_bits(" & value & ")"
  of Float64Type: "double_bits(" & value & ")"
  of BoolType: "((uint64_t)(" & value & ") & 1)"
  else:
    "(uint64_t)(uint" & $(width(kind) * 8) & "_t)(" & value & ")"

const Preamble = """
#include <stdint.h>
#include <string.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <immintrin.h>
#define SIMD_LANES $LANES
#define SIMD_FULL_MASK ((1u<<SIMD_LANES)-1u)
#define SIMD_TASK_CAPACITY (4*SIMD_LANES+16)
#define SIMD_BASELINE __attribute__((target("sse2,no-avx,no-avx2,no-fma")))
#if SIMD_LANES == 8
typedef __m256 FVec;
typedef __m256i IVec;
#define V(name) _mm256_##name
#define vec_cast_float _mm256_castsi256_ps
#define vec_cast_int _mm256_castps_si256
#define vec_store_bits _mm256_storeu_si256
#else
typedef __m128 FVec;
typedef __m128i IVec;
#define V(name) _mm_##name
#define vec_cast_float _mm_castsi128_ps
#define vec_cast_int _mm_castps_si128
#define vec_store_bits _mm_storeu_si128
#endif
/* The baseline entry must call this before entering an AVX-compiled worker.
   CPUID alone is insufficient: Windows must also enable XMM/YMM save state. */
SIMD_BASELINE static int packet_avx2_supported(void) {
  unsigned a,b,c,d,lo,hi;
  __asm__ __volatile__("cpuid" : "=a"(a),"=b"(b),"=c"(c),"=d"(d) : "a"(0),"c"(0));
  if(a<7) return 0;
  __asm__ __volatile__("cpuid" : "=a"(a),"=b"(b),"=c"(c),"=d"(d) : "a"(1),"c"(0));
  /* CPUID.1:ECX bits 26 XSAVE, 27 OSXSAVE, 28 AVX. */
  if((c & (7u<<26)) != (7u<<26)) return 0;
  __asm__ __volatile__("xgetbv" : "=a"(lo), "=d"(hi) : "c"(0));
  if((lo&6)!=6) return 0;
  __asm__ __volatile__("cpuid" : "=a"(a),"=b"(b),"=c"(c),"=d"(d) : "a"(7),"c"(0));
  return (b&(1u<<5))!=0; /* CPUID.7.0:EBX AVX2. */
}
SIMD_BASELINE static int packet_target_supported(void) {
  return SIMD_LANES==4 || packet_avx2_supported();
}
typedef union { uint64_t u[SIMD_LANES]; uint32_t w[SIMD_LANES]; FVec f; } Packet;
typedef struct { void *globals, *hosts; } Context;
typedef struct { unsigned failed; int depth; uint64_t steps; } SimdState;
typedef struct { int pc, stop; unsigned mask; } SimdTask;
static float as_float(uint32_t u) { float f; memcpy(&f,&u,4); return f; }
static uint32_t float_bits(float f) { uint32_t u; memcpy(&u,&f,4); return u; }
static double as_double(uint64_t u) { double f; memcpy(&f,&u,8); return f; }
static uint64_t double_bits(double f) { uint64_t u; memcpy(&u,&f,8); return u; }
/* Keep vector returns inside each generated function. In particular, avoid
   MinGW's out-of-line __m256 hidden-return temporary alignment hazard. */
static inline __attribute__((always_inline)) FVec lane_mask(unsigned m) {
  return vec_cast_float(V(set_epi32)(
#if SIMD_LANES == 8
    -(int)((m>>7)&1), -(int)((m>>6)&1), -(int)((m>>5)&1), -(int)((m>>4)&1),
#endif
    -(int)((m>>3)&1), -(int)((m>>2)&1), -(int)((m>>1)&1), -(int)(m&1)));
}
static inline __attribute__((always_inline)) FVec blend(FVec old, FVec val, FVec mask) {
  return V(or_ps)(V(andnot_ps)(mask,old), V(and_ps)(mask,val));
}
static unsigned packet_bool(Packet p) {
  unsigned m=0; for(int l=0;l<SIMD_LANES;l++) m|=(unsigned)(p.u[l]&1u)<<l;
  return m;
}
static inline __attribute__((always_inline)) FVec compare_float(FVec a,FVec b,int op) {
#if SIMD_LANES == 8
  switch(op) {
    case 0: return _mm256_cmp_ps(a,b,_CMP_EQ_OQ);
    case 1: return _mm256_cmp_ps(a,b,_CMP_NEQ_UQ);
    case 2: return _mm256_cmp_ps(a,b,_CMP_LT_OQ);
    case 3: return _mm256_cmp_ps(a,b,_CMP_LE_OQ);
    case 4: return _mm256_cmp_ps(a,b,_CMP_GT_OQ);
    default: return _mm256_cmp_ps(a,b,_CMP_GE_OQ);
  }
#else
  switch(op) {
    case 0: return _mm_cmpeq_ps(a,b);
    case 1: return _mm_cmpneq_ps(a,b);
    case 2: return _mm_cmplt_ps(a,b);
    case 3: return _mm_cmple_ps(a,b);
    case 4: return _mm_cmpgt_ps(a,b);
    default: return _mm_cmpge_ps(a,b);
  }
#endif
}
static uint64_t load_bits(uint64_t p, unsigned n) {
  uint64_t x=0; memcpy(&x,(void*)(uintptr_t)p,n); return x;
}
static void store_bits(uint64_t p, uint64_t x, unsigned n) {
  memcpy((void*)(uintptr_t)p,&x,n);
}
/* IR checks precede these operations in lowered source. These helpers also
   keep malformed/raw test IR from invoking C integer undefined behavior. */
static uint64_t signed_div(uint64_t a, uint64_t b, int rem) {
  if (!b) abort();
  if (a==UINT64_C(0x8000000000000000) && b==UINT64_MAX)
    return rem ? 0 : a;
  return rem ? (uint64_t)((int64_t)a%(int64_t)b)
             : (uint64_t)((int64_t)a/(int64_t)b);
}
static uint64_t float_int(double x, int bits, int sign) {
  double limit=ldexp(1.0, bits-sign);
  if (!isfinite(x) || trunc(x) < (sign ? -limit : 0) || trunc(x)>=limit)
    abort();
  return sign ? (uint64_t)(int64_t)x : (uint64_t)x;
}
/* Keep the scalar sqrtf exceptional-value path used by the native backend.
   Ordinary positive lanes share one packed square root. */
static inline __attribute__((always_inline)) FVec checked_sqrt_packet(FVec x) {
  IVec bits=vec_cast_int(x);
  IVec valid=V(or_si$BITS)(
    V(and_si$BITS)(V(cmpgt_epi32)(bits,V(set1_epi32)(-1)),
      V(cmpgt_epi32)(V(set1_epi32)(0x7f800001),bits)),
    V(cmpeq_epi32)(bits,V(set1_epi32)((int)0x80000000u)));
  unsigned bad=(unsigned)(~V(movemask_ps)(vec_cast_float(valid)))&SIMD_FULL_MASK;
  FVec y=V(sqrt_ps)(V(and_ps)(x,vec_cast_float(valid)));
  if(bad) {
    Packet a={0}, b={0}; a.f=x; b.f=y;
    for(int l=0;l<SIMD_LANES;l++) if(bad&(1u<<l)) b.w[l]=float_bits(sqrtf(as_float(a.w[l])));
    y=b.f;
  }
  return y;
}
"""

proc denseSimdEligible*(f: IrFunction): bool =
  ## A full packet can run a single straight-line region without reconvergence
  ## or preserving inactive SSA values. Calls must already have been inlined.
  if f.blocks.len != 1 or f.blocks[0].terminator.kind != ReturnTerminator:
    return false
  for ins in f.instructions:
    if ins.op in {CallOp, IndirectCallOp}: return false
  true

proc typedDenseFunction(module: IrModule, index: int, target: SimdCTarget): string =
  let lanes = target.laneCount
  ## Keep floating SSA values as actual FVec locals and fold address-only
  ## expressions. This avoids the generic Packet register file at the selected
  ## region boundary. Unsupported shapes use the existing dense emitter.
  let f = module.functions[index]
  if not denseSimdEligible(f): return ""
  var code = "static inline __attribute__((always_inline)) void simd_" & $index &
    "(SimdState *state,unsigned initial,const Packet *args,Packet *out) {\n" &
    "if(initial!=SIMD_FULL_MASK || state->failed) { masked_" & $index &
    "(state,initial,args,out); return; }\n"
  var scalar = newSeq[seq[string]](f.values.len)
  var origins = newSeq[tuple[slot: int, offset: int64]](f.values.len)
  for origin in origins.mitems: origin.slot = -1
  var privateMasks = initTable[tuple[slot: int, offset: int64], string]()
  for i in 0 ..< scalar.len: scalar[i] = newSeq[string](lanes)
  proc v(i: int): string = "f" & $i
  proc kind(i: int): IrType = f.values[i].valueType
  proc arg(span: Span, j: int): int = int(f.operands[int(span.first) + j])
  template line(s: string) = code.add(s & "\n")
  for j in 0 ..< f.signature.parameters.len:
    let i = int(f.blocks[0].parameters.first) + j
    if kind(i) == Float32Type: line("FVec " & v(i) & "=args[" & $j & "].f;")
    elif kind(i) in {Float64Type, BoolType}: return ""
    else:
      for lane in 0 ..< lanes: scalar[i][lane] = "args[" & $j & "].u[" & $lane & "]"
  for ii in f.blocks[0].instructions.indices:
    let ins = f.instructions[ii]
    if ins.volatile: return ""
    let d = int(ins.results.first)
    let k = if ins.results.count > 0: kind(d) else: UInt64Type
    let a = if ins.arguments.count > 0: arg(ins.arguments, 0) else: 0
    let b = if ins.arguments.count > 1: arg(ins.arguments, 1) else: 0
    var expression: string
    case ins.op
    of SlotAddressOp:
      origins[d] = (int(ins.target), 0'i64)
    of ConstantOp:
      if k == Float32Type: expression = "V(set1_ps)(as_float(" & $uint32(ins.bits) & "u))"
      elif k == BoolType:
        expression = "lane_mask(" & (if (ins.bits and 1) == 0: "0" else: "SIMD_FULL_MASK") & ")"
      elif k == Float64Type: return ""
      else:
        for lane in 0 ..< lanes: scalar[d][lane] = encode($ins.bits & "ULL", k)
    of FieldAddressOp, OffsetAddressOp:
      if origins[a].slot >= 0:
        if ins.op != FieldAddressOp: return ""
        origins[d] = (origins[a].slot,
          origins[a].offset + ins.offset + int64(module.fields[ins.target].offset))
        continue
      let offset = cast[uint64](ins.offset + (if ins.op == FieldAddressOp:
        int64(module.fields[ins.target].offset) else: 0'i64))
      for lane in 0 ..< lanes:
        scalar[d][lane] = "(" & scalar[a][lane] & "+" & $offset & "ULL" &
          (if ins.op == OffsetAddressOp: "+" & scalar[b][lane] else: "") & ")"
    of ConvertOp:
      if ins.conversion == BitcastConversion and kind(a) == AddressType and k == AddressType:
        scalar[d] = scalar[a]
        origins[d] = origins[a]
      elif ins.conversion == IntegerFloatConversion and k == Float32Type and
          kind(a) != BoolType and origins[a].slot < 0:
        var values: seq[string]
        for lane in countdown(lanes - 1, 0):
          values.add("(float)(" & ctype(kind(a)) & ")" & scalar[a][lane])
        expression = "V(set_ps)(" & values.join(",") & ")"
      else: return ""
    of LoadOp:
      if origins[a].slot >= 0:
        let region = (origins[a].slot, origins[a].offset + ins.offset)
        if k != BoolType or region[1] < 0 or region[1] >= f.slots[region[0]].byteCount: return ""
        # Private slots start zeroed. Bool stores normalize to one bit, and
        # their nonescaping loads can retain a vector predicate directly.
        expression = privateMasks.getOrDefault(region, "lane_mask(0)")
        line("FVec " & v(d) & "=" & expression & ";")
        continue
      if k in {Float64Type, BoolType}: return ""
      var loads = newSeq[string](lanes)
      for lane in 0 ..< lanes:
        loads[lane] = "load_bits(" & scalar[a][lane] & "+" &
          $cast[uint64](ins.offset) & "ULL," & $width(k) & ")"
      if k == Float32Type:
        var values: seq[string]
        for lane in countdown(lanes - 1, 0): values.add("as_float((uint32_t)" & loads[lane] & ")")
        expression = "V(set_ps)(" & values.join(",") & ")"
      else:
        for lane in 0 ..< lanes:
          scalar[d][lane] = "i" & $d & "_" & $lane
          line("uint64_t " & scalar[d][lane] & "=" & encode(loads[lane], k) & ";")
    of StoreOp:
      if origins[a].slot >= 0:
        let region = (origins[a].slot, origins[a].offset + ins.offset)
        if kind(b) != BoolType or region[1] < 0 or region[1] >= f.slots[region[0]].byteCount: return ""
        privateMasks[region] = v(b)
        continue
      if kind(b) != Float32Type: return ""
      let temp = "store" & $ii
      line("uint32_t " & temp & "[SIMD_LANES]; vec_store_bits((IVec*)" & temp &
        ",vec_cast_int(" & v(b) & "));")
      for lane in 0 ..< lanes:
        line("store_bits(" & scalar[a][lane] & "+" & $cast[uint64](ins.offset) &
          "ULL," & temp & "[" & $lane & "],4);")
    of AddOp, SubtractOp, MultiplyOp, DivideOp:
      if k != Float32Type: return ""
      let op = case ins.op
        of AddOp: "add"
        of SubtractOp: "sub"
        of MultiplyOp: "mul"
        else: "div"
      expression = "V(" & op & "_ps)(" & v(a) & "," & v(b) & ")"
    of NegateOp:
      if k != Float32Type: return ""
      expression = "V(xor_ps)(" & v(a) & ",V(set1_ps)(-0.0f))"
    of SqrtOp:
      if k != Float32Type: return ""
      expression = "V(sqrt_ps)(" & v(a) & ")"
    of CompareOp:
      if kind(a) != Float32Type or kind(b) != Float32Type: return ""
      expression = "compare_float(" & v(a) & "," & v(b) & "," & $ord(ins.comparison) & ")"
    of AndOp, OrOp, XorOp:
      if k != BoolType: return ""
      let op = if ins.op == AndOp: "and" elif ins.op == OrOp: "or" else: "xor"
      expression = "V(" & op & "_ps)(" & v(a) & "," & v(b) & ")"
    of NotOp:
      if k != BoolType: return ""
      expression = "V(xor_ps)(" & v(a) & ",lane_mask(SIMD_FULL_MASK))"
    of SelectOp:
      if k notin {Float32Type, BoolType} or kind(a) != BoolType: return ""
      expression = "blend(" & v(arg(ins.arguments, 2)) & "," & v(b) & "," & v(a) & ")"
    of HostCallOp:
      let host = module.hosts[ins.target]
      if host.name != "sqrtf" or host.signature.parameters != @[Float32Type] or
          host.signature.returns != @[Float32Type]: return ""
      expression = "checked_sqrt_packet(" & v(a) & ")"
    else: return ""
    if expression.len > 0: line("FVec " & v(d) & "=" & expression & ";")
  let t = f.blocks[0].terminator
  for j in 0 ..< int(t.arguments.count):
    let a = arg(t.arguments, j)
    if kind(a) != Float32Type: return ""
    line("out[" & $j & "].f=" & v(a) & ";")
  line("}")
  code

proc emitSimdC*(module: IrModule, roots: openArray[int],
    profile = false, dense = false, target = Sse2Simd,
    optimizations: set[SimdCOptimization] = {}): string =
  let lanes = target.laneCount
  ## No changes to the default pipeline or native emitter. Only reachable,
  ## supported IR is emitted; unsupported effects are diagnosed, never skipped.
  verifyIr(module)
  if module.pointerBytes != 8: reject("SIMD C requires 64-bit pointers")
  var reachable: HashSet[int]
  var pending: seq[int]
  for root in roots: pending.add(root)
  while pending.len > 0:
    let index = pending.pop()
    if index in reachable: continue
    if index < 0 or index >= module.functions.len: reject("invalid SIMD root")
    reachable.incl index
    for ins in module.functions[index].instructions:
      if ins.op == CallOp: pending.add(int(ins.target))
  if dense and profile: reject("profile and dense emission are separate experiments")
  var profileLines = 1
  for loc in module.locations: profileLines = max(profileLines, int(loc.line) + 1)
  result = Preamble.multiReplace(("$LANES", $lanes), ("$BITS", $(lanes * 32)))
  if profile:
    result = result.replace("typedef struct { unsigned failed; int depth; uint64_t steps; } SimdState;",
      "typedef struct { uint64_t vectors, active, full, scalar, memory, host; } SimdCounter;\n" &
      "typedef struct { unsigned failed; int depth; uint64_t steps, branches, splits; " &
      "uint64_t masks[SIMD_FULL_MASK+1]; SimdCounter profile[" & $profileLines & "]; } SimdState;\n" &
      "static unsigned lanes(unsigned m) { return __builtin_popcount(m & SIMD_FULL_MASK); }")
  if dense:
    # Keep the general masked path for partial packets, including invalid
    # inactive pointers. The fast path is only entered with all lanes live.
    result = emitSimdC(module, roots, target=target, optimizations=optimizations).replace("simd_", "masked_")
  for index in 0 ..< module.functions.len:
    if index in reachable:
      result.add("static void simd_" & $index &
        "(SimdState*, unsigned, const Packet*, Packet*);\n")
  for index, f in module.functions:
    if index notin reachable: continue
    if dense and not denseSimdEligible(f):
      result.add("static void simd_" & $index &
        "(SimdState *s,unsigned m,const Packet *a,Packet *o) { masked_" &
        $index & "(s,m,a,o); }\n")
      continue
    if dense:
      let typed = typedDenseFunction(module, index, target)
      if typed.len > 0:
        result.add(typed)
        continue
    let joins = postdominators(f)
    let direct = not dense and DirectControl in optimizations
    let predicates = not dense and PackedPredicates in optimizations
    var constants = newSeq[bool](f.values.len)
    var constantBits = newSeq[uint64](f.values.len)
    if not dense and UniformConstants in optimizations:
      for ins in f.instructions:
        if ins.op == ConstantOp:
          constants[ins.results.first] = true
          let k = f.values[ins.results.first].valueType
          let bits = if k == BoolType: 1 else: width(k) * 8
          constantBits[ins.results.first] = if bits == 64: ins.bits
            else: ins.bits and ((1'u64 shl bits) - 1)
    for v in f.values:
      if v.valueType == Float32x2Type:
        reject(f.name & ": nested float32x2 is not supported")
    var code = "\n/* " & f.name.replace("*/", "") & " */\n"
    var scalarStatements: seq[string]
    proc flushScalar() =
      if scalarStatements.len > 0:
        # Lane states must be independent. Preserve instruction order within
        # each lane while amortizing its mask test over consecutive operations.
        code.add("for(int l=0;l<SIMD_LANES;l++) if(mask&(1u<<l)) {\n" &
          scalarStatements.join("\n") & "\n}\n")
        scalarStatements.setLen(0)
    template line(s: string) =
      flushScalar()
      code.add(s & "\n")
    proc reg(i: int): string =
      if dense or NamedValues in optimizations: "v" & $i else: "v[" & $i & "]"
    proc kind(i: int): IrType = f.values[i].valueType
    proc arg(span: Span, i: int): int = int(f.operands[int(span.first) + i])
    proc bits(i: int): string =
      if constants[i]: $constantBits[i] & "ULL"
      elif predicates and kind(i) == BoolType: "((b" & $i & ">>l)&1u)"
      else: bitsAccess(reg(i), kind(i))
    proc boolean(i: int): string =
      if constants[i]: (if constantBits[i] == 0: "0u" else: "SIMD_FULL_MASK")
      else: "b" & $i
    proc vector(i: int): string =
      if constants[i]: "V(set1_ps)(as_float(" & $uint32(constantBits[i]) & "u))"
      else: reg(i) & ".f"
    proc val(span: Span, i: int): string = bits(arg(span, i))
    proc num(span: Span, i: int): string =
      let a = arg(span, i)
      let raw = bits(a)
      case kind(a)
      of Float32Type: "as_float((uint32_t)" & raw & ")"
      of Float64Type: "as_double(" & raw & ")"
      else: "(" & ctype(kind(a)) & ")" & raw
    proc edgeAssignments(e: int, mask: string): string =
      let edge = f.edges[e]
      let params = f.blocks[int(edge.target)].parameters
      if predicates:
        result = "{\n"
        var scalar = false
        for j in 0 ..< int(edge.arguments.count):
          let a = arg(edge.arguments, j)
          if kind(a) == Float32Type:
            result.add("FVec edge" & $j & "=" & vector(a) & ";\n")
          elif kind(a) == BoolType:
            result.add("unsigned edge" & $j & "=" & boolean(a) & ";\n")
          else: scalar = true
        # Copy parallel SSA edge assignments before overwriting any parameter.
        for j in 0 ..< int(edge.arguments.count):
          let p = int(params.first) + j
          if kind(p) == Float32Type:
            result.add(reg(p) & ".f=blend(" & reg(p) & ".f,edge" & $j & ",lane_mask(" & mask & "));\n")
          elif kind(p) == BoolType:
            result.add("b" & $p & "=(b" & $p & "&~(" & mask & "))|(edge" & $j & "&(" & mask & "));\n")
        if scalar:
          result.add("for(int l=0;l<SIMD_LANES;l++) if((" & mask & ")&(1u<<l)) {\n")
          for j in 0 ..< int(edge.arguments.count):
            if kind(arg(edge.arguments, j)) notin {Float32Type, BoolType}:
              result.add("tmp[" & $j & "]=" & val(edge.arguments, j) & ";\n")
          for j in 0 ..< int(edge.arguments.count):
            let p = int(params.first) + j
            if kind(p) notin {Float32Type, BoolType}:
              result.add(bitsAccess(reg(p), kind(p)) & "=tmp[" & $j & "];\n")
          result.add("}\n")
        result.add("}\n")
        return
      result = "for(int l=0;l<SIMD_LANES;l++) if((" & mask & ")&(1u<<l)) {\n"
      for j in 0 ..< int(edge.arguments.count):
        result.add("  tmp[" & $j & "]=" & val(edge.arguments, j) & ";\n")
      for j in 0 ..< int(edge.arguments.count):
        let p = int(params.first) + j
        result.add("  " & bitsAccess(reg(p), kind(p)) & "=tmp[" & $j & "];\n")
      result.add("}\n")
    var maxArgs = 1
    for e in f.edges: maxArgs = max(maxArgs, int(e.arguments.count))
    for ins in f.instructions:
      maxArgs = max(maxArgs, int(ins.arguments.count + ins.results.count))
    line((if dense: "static inline __attribute__((always_inline)) void simd_" else: "static void simd_") & $index &
      "(SimdState *state, unsigned initial, const Packet *args, Packet *out) {")
    if dense:
      line("if(initial!=SIMD_FULL_MASK || state->failed) { masked_" & $index &
        "(state,initial,args,out); return; }")
    line("if(++state->depth>256) { state->failed|=initial; --state->depth; return; }")
    if dense or NamedValues in optimizations:
      for i in 0 ..< f.values.len:
        if not constants[i] and not (predicates and kind(i) == BoolType):
          line("Packet " & reg(i) & "={0};")
    else: line("Packet v[" & $max(1, f.values.len) & "]={0};")
    if predicates:
      for i in 0 ..< f.values.len:
        if kind(i) == BoolType and not constants[i]: line("unsigned b" & $i & "=0;")
    line("Packet callargs[" & $maxArgs & "]={0}, callout[" & $maxArgs & "]={0};")
    line("uint64_t tmp[" & $maxArgs & "];")
    for j, slot in f.slots:
      line("_Alignas(" & $max(lanes * 4, slot.alignment) & ") unsigned char slot" &
        $j & "[SIMD_LANES][" & $max(1, slot.byteCount) & "]={0};")
    for j in 0 ..< f.signature.parameters.len:
      let i = int(f.blocks[0].parameters.first) + j
      if predicates and kind(i) == BoolType:
        line("b" & $i & "=packet_bool(args[" & $j & "]);")
      else: line(reg(i) & "=args[" & $j & "];")
    if dense:
      line("unsigned mask=SIMD_FULL_MASK;")
    elif direct:
      line("SimdTask stack[SIMD_TASK_CAPACITY]; int sp=0, stop=-1, pc=0;")
      line("unsigned live=initial & SIMD_FULL_MASK & ~state->failed, mask=live; FVec m;")
      line("goto block0; resume: if(!sp) goto done;")
      line("{ SimdTask task=stack[--sp]; pc=task.pc; stop=task.stop; mask=task.mask & live & ~state->failed; }")
      line("if(!mask || pc==stop || pc<0) goto resume;")
      line("switch(pc) {")
      for bi in 0 ..< f.blocks.len: line("case " & $bi & ": goto block" & $bi & ";")
      line("default: state->failed|=mask; goto done; }")
    else:
      line("SimdTask stack[SIMD_TASK_CAPACITY]; int sp=0; unsigned live=initial & SIMD_FULL_MASK;")
      line("stack[sp++]=(SimdTask){0,-1,live};")
      line("while(sp) { SimdTask task=stack[--sp]; int pc=task.pc, stop=task.stop;")
      line("unsigned mask=task.mask & live & ~state->failed;")
      line("while(mask && pc!=stop && pc>=0) {")
      line("if(++state->steps>UINT64_C(1000000000)) { state->failed|=live; goto done; }")
      if profile: line("++state->masks[mask];")
      line("FVec m=lane_mask(mask); switch(pc) {")
    for bi, blk in f.blocks:
      if direct:
        line("block" & $bi & ": if(!mask || stop==" & $bi & ") goto resume;")
        line("if(++state->steps>UINT64_C(1000000000)) { state->failed|=live; goto done; }")
        if profile: line("++state->masks[mask];")
        line("m=lane_mask(mask); {")
      elif not dense: line("case " & $bi & ": {")
      for ii in blk.instructions.indices:
        let ins = f.instructions[ii]
        let dest = int(ins.results.first)
        let k = if ins.results.count > 0: kind(dest) else: UInt64Type
        let a = if ins.arguments.count > 0: val(ins.arguments, 0) else: "0"
        let b = if ins.arguments.count > 1: val(ins.arguments, 1) else: "0"
        let d = bitsAccess(reg(dest), k)
        if ins.op == ConstantOp and constants[dest]: continue
        var statement, expression: string
        let packed = k == Float32Type and ins.op in
          {AddOp, SubtractOp, MultiplyOp, DivideOp, NegateOp, SqrtOp}
        if profile:
          let location = if int(ins.location) < 0: 0
            else: int(module.locations[int(ins.location)].line)
          let p = "state->profile[" & $location & "]"
          if packed:
            line("++" & p & ".vectors; " & p & ".active+=lanes(mask); " &
              p & ".full+=(mask==SIMD_FULL_MASK);")
          else:
            line(p & ".scalar+=lanes(mask);")
            if ins.op in {LoadOp, StoreOp, MoveBytesOp, ClearBytesOp}:
              line(p & ".memory+=lanes(mask);")
            if ins.op == HostCallOp: line(p & ".host+=lanes(mask);")
        if packed:
          let av = vector(arg(ins.arguments, 0))
          let safeA = if dense: av else: "V(and_ps)(m," & av & ")"
          var vector: string
          if ins.op == NegateOp:
            vector = "V(xor_ps)(" & safeA & ",V(set1_ps)(-0.0f))"
          elif ins.op == SqrtOp:
            vector = "V(sqrt_ps)(" & safeA & ")"
          else:
            let bv = vector(arg(ins.arguments, 1))
            let safeB = if dense: bv
              elif ins.op == DivideOp:
                "blend(V(set1_ps)(1.0f)," & bv & ",m)"
              else: "V(and_ps)(m," & bv & ")"
            let op = case ins.op
              of AddOp: "add"
              of SubtractOp: "sub"
              of MultiplyOp: "mul"
              else: "div"
            vector = "V(" & op & "_ps)(" & safeA & "," & safeB & ")"
          if dense: line(reg(dest) & ".f=" & vector & ";")
          else: line(reg(dest) & ".f=blend(" & reg(dest) & ".f," & vector & ",m);")
          continue
        if predicates and k == BoolType:
          var maskExpression: string
          if ins.op == CompareOp and kind(arg(ins.arguments, 0)) == Float32Type:
            maskExpression = "(unsigned)V(movemask_ps)(compare_float(" &
              "V(and_ps)(m," & vector(arg(ins.arguments, 0)) & ")," &
              "V(and_ps)(m," & vector(arg(ins.arguments, 1)) & ")," & $ord(ins.comparison) & "))"
          elif ins.op in {AndOp, OrOp, XorOp}:
            maskExpression = boolean(arg(ins.arguments, 0)) &
              (if ins.op == AndOp: "&" elif ins.op == OrOp: "|" else: "^") & boolean(arg(ins.arguments, 1))
          elif ins.op == NotOp: maskExpression = "~(" & boolean(arg(ins.arguments, 0)) & ")"
          elif ins.op == ConstantOp:
            maskExpression = if (ins.bits and 1) != 0: "SIMD_FULL_MASK" else: "0u"
          if maskExpression.len > 0:
            line("b" & $dest & "=(b" & $dest & "&~mask)|((" & maskExpression & ")&mask);")
            continue
        case ins.op
        of ConstantOp: expression = $ins.bits & "ULL"
        of AddOp, SubtractOp, MultiplyOp, DivideOp, RemainderOp:
          let op = case ins.op
            of AddOp: "+"
            of SubtractOp: "-"
            of MultiplyOp: "*"
            of DivideOp: "/"
            else: "%"
          if k == Float64Type:
            expression = encode(num(ins.arguments, 0) & op & num(ins.arguments, 1), k)
          elif ins.op in {DivideOp, RemainderOp} and signed(k):
            expression = "signed_div((uint64_t)" & num(ins.arguments, 0) &
              ",(uint64_t)" & num(ins.arguments, 1) & "," &
              (if ins.op == RemainderOp: "1" else: "0") & ")"
          else: expression = a & op & b
        of NegateOp:
          expression = if k == Float64Type: a & "^UINT64_C(0x8000000000000000)"
            else: "0ULL-" & a
        of AndOp, OrOp, XorOp:
          expression = a & (case ins.op
            of AndOp: "&"
            of OrOp: "|"
            else: "^") & b
        of NotOp: expression = "~" & a
        of ShiftLeftOp: expression = a & " << (" & b & "&63)"
        of ShiftRightOp: expression = a & " >> (" & b & "&63)"
        of ArithmeticRightOp:
          expression = num(ins.arguments, 0) & " >> (" & b & "&63)"
        of CompareOp:
          let op = ["==", "!=", "<", "<=", ">", ">="][ord(ins.comparison)]
          expression = num(ins.arguments, 0) & op & num(ins.arguments, 1)
        of ConvertOp:
          case ins.conversion
          of BitcastConversion, ZeroExtendConversion, TruncateConversion:
            expression = a
          of SignExtendConversion: expression = num(ins.arguments, 0)
          of IntegerFloatConversion, FloatWidthConversion:
            expression = encode("(" & ctype(k) & ")" & num(ins.arguments, 0), k)
          of FloatIntegerConversion:
            expression = "float_int(" & num(ins.arguments, 0) & "," &
              $(width(k) * 8) & "," & (if signed(k): "1" else: "0") & ")"
        of SqrtOp, FloorOp, RoundOp:
          let fun = case ins.op
            of SqrtOp: "sqrt"
            of FloorOp: "floor"
            else: "round"
          expression = encode(fun & (if k == Float32Type: "f" else: "") &
            "(" & num(ins.arguments, 0) & ")", k)
        of SlotAddressOp:
          expression = "(uintptr_t)slot" & $ins.target & "[l]"
        of GlobalAddressOp:
          expression = "(uintptr_t)((Context*)(uintptr_t)" &
            bitsAccess(reg(int(f.blocks[0].parameters.first)), AddressType) &
            ")->globals+" & $cast[uint64](module.globals[ins.target].offset) & "ULL"
        of OffsetAddressOp:
          expression = a & "+" & b & "+" & $cast[uint64](ins.offset) & "ULL"
        of FieldAddressOp:
          expression = a & "+" & $cast[uint64](int64(module.fields[ins.target].offset) + ins.offset) & "ULL"
        of LoadOp:
          expression = "load_bits(" & a & "+" & $cast[uint64](ins.offset) &
            "ULL," & $width(k) & ")"
        of StoreOp:
          statement = "store_bits(" & a & "+" & $cast[uint64](ins.offset) &
            "ULL," & b & "," & $width(kind(arg(ins.arguments, 1))) & ");"
        of MoveBytesOp:
          statement = "memmove((void*)(uintptr_t)" & a & ",(void*)(uintptr_t)" &
            b & "," & $ins.byteCount & ");"
        of ClearBytesOp:
          statement = "memset((void*)(uintptr_t)" & a & ",0," & $ins.byteCount & ");"
        of SelectOp: expression = a & "?" & b & ":" & val(ins.arguments, 2)
        of CallOp:
          for j in 0 ..< int(ins.arguments.count):
            let a = arg(ins.arguments, j)
            if constants[a] or (predicates and kind(a) == BoolType):
              line("for(int l=0;l<SIMD_LANES;l++) " & bitsAccess("callargs[" & $j & "]", kind(a)) & "=" & bits(a) & ";")
            else: line("callargs[" & $j & "]=" & reg(a) & ";")
          line("simd_" & $ins.target & "(state,mask,callargs,callout);")
          line("mask &= ~state->failed; live &= ~state->failed; m=lane_mask(mask);")
          for j in 0 ..< int(ins.results.count):
            let r = dest + j
            if predicates and kind(r) == BoolType:
              line("b" & $r & "=(b" & $r & "&~mask)|(packet_bool(callout[" & $j & "])&mask);")
            elif predicates and kind(r) == Float32Type:
              line(reg(r) & ".f=blend(" & reg(r) & ".f,callout[" & $j & "].f,m);")
            else:
              line("for(int l=0;l<SIMD_LANES;l++) if(mask&(1u<<l)) " &
                bitsAccess(reg(r), kind(r)) & "=" &
                bitsAccess("callout[" & $j & "]", kind(r)) & ";")
          continue
        of HostCallOp:
          let host = module.hosts[ins.target]
          if host.name notin ["sqrtf", "floorf", "roundf", "powf"] or
              host.signature.returns != @[Float32Type] or
              host.signature.parameters.len != (if host.name == "powf": 2 else: 1):
            reject(f.name & ": unsupported host " & host.name)
          for p in host.signature.parameters:
            if p != Float32Type: reject("non-float math host")
          if host.name == "sqrtf" and (dense or PackedMath in optimizations):
            let x = vector(arg(ins.arguments, 0))
            let value = "checked_sqrt_packet(" & (if dense: x else: "V(and_ps)(m," & x & ")") & ")"
            line(reg(dest) & ".f=" & (if dense: value else: "blend(" & reg(dest) & ".f," & value & ",m)") & ";")
            continue
          var args: seq[string]
          for j in 0 ..< int(ins.arguments.count): args.add(num(ins.arguments, j))
          expression = encode(host.name & "(" & args.join(",") & ")", k)
        else: reject(f.name & ": unsupported instruction " & $ins.op)
        if predicates and k == BoolType and expression.len > 0:
          line("{ unsigned value=0; for(int l=0;l<SIMD_LANES;l++) if(mask&(1u<<l)) { " &
            "if((" & expression & ")&1u) value|=1u<<l; } b" & $dest &
            "=(b" & $dest & "&~mask)|value; }")
          continue
        if expression.len > 0:
          # Float expressions above already produce raw bits.
          statement = d & "=" & encode(expression,
            if k == Float32Type: UInt32Type
            elif k == Float64Type: UInt64Type else: k) & ";"
        if dense:
          for lane in 0 ..< lanes: line("{ const int l=" & $lane & "; " & statement & " }")
        elif FuseScalarLanes in optimizations and ins.op != HostCallOp:
          scalarStatements.add(statement)
        else: line("for(int l=0;l<SIMD_LANES;l++) if(mask&(1u<<l)) { " & statement & " }")
      let t = blk.terminator
      case t.kind
      of JumpTerminator:
        line(edgeAssignments(int(t.edges.first), "mask"))
        let destination = $int(f.edges[t.edges.first].target)
        line(if direct: "goto block" & destination & ";" else: "pc=" & destination & "; break;")
      of BranchTerminator:
        let e = int(t.edges.first)
        let yes = int(f.edges[e].target)
        let no = int(f.edges[e + 1].target)
        if predicates:
          line("unsigned yes=mask & " & boolean(arg(t.arguments, 0)) & ", no=mask^yes;")
        else:
          line("unsigned yes=0; for(int l=0;l<SIMD_LANES;l++) if((mask&(1u<<l)) && " &
            val(t.arguments, 0) & ") yes|=1u<<l; unsigned no=mask^yes;")
        if profile: line("++state->branches; state->splits+=(yes!=0 && no!=0);")
        line(edgeAssignments(e, "yes"))
        line(edgeAssignments(e + 1, "no"))
        if direct:
          line("if(!yes) goto block" & $no & "; if(!no) goto block" & $yes & "; {")
        else: line("if(!yes) pc=" & $no & "; else if(!no) pc=" & $yes & "; else {")
        line("if(sp+2>SIMD_TASK_CAPACITY) { state->failed|=live; goto done; }")
        line("stack[sp++]=(SimdTask){" & $joins[bi] & ",stop,mask};")
        line("stack[sp++]=(SimdTask){" & $no & "," & $joins[bi] & ",no};")
        if direct:
          line("stop=" & $joins[bi] & "; mask=yes; goto block" & $yes & "; }")
        else: line("pc=" & $yes & "; stop=" & $joins[bi] & "; mask=yes; } break;")
      of ReturnTerminator:
        for j in 0 ..< int(t.arguments.count):
          let k = kind(arg(t.arguments, j))
          let assign = bitsAccess("out[" & $j & "]", k) & "=" & val(t.arguments, j) & ";"
          if dense:
            for lane in 0 ..< lanes: line("{ const int l=" & $lane & "; " & assign & " }")
          else: line("for(int l=0;l<SIMD_LANES;l++) if(mask&(1u<<l)) " & assign)
        if not dense: line("live &= ~mask; mask=0; " & (if direct: "goto resume;" else: "break;"))
      of FailTerminator, UnreachableTerminator:
        line("state->failed|=mask; live &= ~mask; mask=0; " & (if direct: "goto resume;" else: "break;"))
      else: reject(f.name & ": unsupported terminator " & $t.kind)
      if not dense: line("}")
    if dense:
      line("--state->depth; }")
    elif direct:
      line("done: --state->depth; }")
    else:
      line("default: state->failed|=mask; mask=0; break;")
      line("} } } done: --state->depth; }")
    result.add(code)
