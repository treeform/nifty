## Experimental four-instance SIMT backend. Emits SSE2 C for a reachable IR
## call graph. This deliberately prioritizes execution coverage over speed.
## Float32 arithmetic is packed; integers, memory and math-library calls are
## serialized over active lanes. Callers must supply independent mutable state.
import std/[sets, strutils]
import irs, irchecks

type SimdCError* = object of CatchableError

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

proc number(name: string, kind: IrType): string =
  let bits = bitsAccess(name, kind)
  case kind
  of Float32Type: "as_float(" & bits & ")"
  of Float64Type: "as_double(" & bits & ")"
  else: "(" & ctype(kind) & ")" & bits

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
#include <emmintrin.h>
typedef union { uint64_t u[4]; uint32_t w[4]; __m128 f; } Packet;
typedef struct { void *globals, *hosts; } Context;
typedef struct { unsigned failed; int depth; uint64_t steps; } SimdState;
typedef struct { int pc, stop; unsigned mask; } SimdTask;
static float as_float(uint32_t u) { float f; memcpy(&f,&u,4); return f; }
static uint32_t float_bits(float f) { uint32_t u; memcpy(&u,&f,4); return u; }
static double as_double(uint64_t u) { double f; memcpy(&f,&u,8); return f; }
static uint64_t double_bits(double f) { uint64_t u; memcpy(&u,&f,8); return u; }
static __m128 lane_mask(unsigned m) {
  return _mm_castsi128_ps(_mm_set_epi32(-(int)((m>>3)&1),
    -(int)((m>>2)&1), -(int)((m>>1)&1), -(int)(m&1)));
}
static __m128 blend(__m128 old, __m128 val, __m128 mask) {
  return _mm_or_ps(_mm_andnot_ps(mask,old), _mm_and_ps(mask,val));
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
static __m128 checked_sqrt4(__m128 x) {
  __m128i bits=_mm_castps_si128(x);
  __m128i valid=_mm_or_si128(
    _mm_and_si128(_mm_cmpgt_epi32(bits,_mm_set1_epi32(-1)),
      _mm_cmplt_epi32(bits,_mm_set1_epi32(0x7f800001))),
    _mm_cmpeq_epi32(bits,_mm_set1_epi32((int)0x80000000u)));
  unsigned bad=(unsigned)(~_mm_movemask_ps(_mm_castsi128_ps(valid)))&15;
  __m128 y=_mm_sqrt_ps(_mm_and_ps(x,_mm_castsi128_ps(valid)));
  if(bad) {
    Packet a={0}, b={0}; a.f=x; b.f=y;
    for(int l=0;l<4;l++) if(bad&(1u<<l)) b.w[l]=float_bits(sqrtf(as_float(a.w[l])));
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

proc typedDenseFunction(module: IrModule, index: int): string =
  ## Keep floating SSA values as actual __m128 locals and fold address-only
  ## expressions. This avoids the generic Packet register file at the selected
  ## region boundary. Unsupported shapes use the existing dense emitter.
  let f = module.functions[index]
  if not denseSimdEligible(f): return ""
  var code = "static inline __attribute__((always_inline)) void simd_" & $index &
    "(SimdState *state,unsigned initial,const Packet *args,Packet *out) {\n" &
    "if(initial!=15 || state->failed) { masked_" & $index &
    "(state,initial,args,out); return; }\n"
  var scalar = newSeq[array[4, string]](f.values.len)
  proc v(i: int): string = "f" & $i
  proc kind(i: int): IrType = f.values[i].valueType
  proc arg(span: Span, j: int): int = int(f.operands[int(span.first) + j])
  template line(s: string) = code.add(s & "\n")
  for j in 0 ..< f.signature.parameters.len:
    let i = int(f.blocks[0].parameters.first) + j
    if kind(i) == Float32Type: line("__m128 " & v(i) & "=args[" & $j & "].f;")
    elif kind(i) == Float64Type: return ""
    else:
      for lane in 0 ..< 4: scalar[i][lane] = "args[" & $j & "].u[" & $lane & "]"
  for ii in f.blocks[0].instructions.indices:
    let ins = f.instructions[ii]
    let d = int(ins.results.first)
    let k = if ins.results.count > 0: kind(d) else: UInt64Type
    let a = if ins.arguments.count > 0: arg(ins.arguments, 0) else: 0
    let b = if ins.arguments.count > 1: arg(ins.arguments, 1) else: 0
    var expression: string
    case ins.op
    of ConstantOp:
      if k == Float32Type: expression = "_mm_set1_ps(as_float(" & $uint32(ins.bits) & "u))"
      elif k == Float64Type: return ""
      else:
        for lane in 0 ..< 4: scalar[d][lane] = encode($ins.bits & "ULL", k)
    of FieldAddressOp, OffsetAddressOp:
      let offset = cast[uint64](ins.offset + (if ins.op == FieldAddressOp:
        int64(module.fields[ins.target].offset) else: 0'i64))
      for lane in 0 ..< 4:
        scalar[d][lane] = "(" & scalar[a][lane] & "+" & $offset & "ULL" &
          (if ins.op == OffsetAddressOp: "+" & scalar[b][lane] else: "") & ")"
    of ConvertOp:
      if ins.conversion == BitcastConversion and kind(a) == AddressType and k == AddressType:
        scalar[d] = scalar[a]
      elif ins.conversion == IntegerFloatConversion and k == Float32Type:
        var values: seq[string]
        for lane in countdown(3, 0):
          values.add("(float)(" & ctype(kind(a)) & ")" & scalar[a][lane])
        expression = "_mm_set_ps(" & values.join(",") & ")"
      else: return ""
    of LoadOp:
      if k == Float64Type: return ""
      var loads: array[4, string]
      for lane in 0 ..< 4:
        loads[lane] = "load_bits(" & scalar[a][lane] & "+" &
          $cast[uint64](ins.offset) & "ULL," & $width(k) & ")"
      if k == Float32Type:
        var values: seq[string]
        for lane in countdown(3, 0): values.add("as_float((uint32_t)" & loads[lane] & ")")
        expression = "_mm_set_ps(" & values.join(",") & ")"
      else:
        for lane in 0 ..< 4:
          scalar[d][lane] = "i" & $d & "_" & $lane
          line("uint64_t " & scalar[d][lane] & "=" & encode(loads[lane], k) & ";")
    of StoreOp:
      if kind(b) != Float32Type: return ""
      let temp = "store" & $ii
      line("uint32_t " & temp & "[4]; _mm_storeu_si128((__m128i*)" & temp &
        ",_mm_castps_si128(" & v(b) & "));")
      for lane in 0 ..< 4:
        line("store_bits(" & scalar[a][lane] & "+" & $cast[uint64](ins.offset) &
          "ULL," & temp & "[" & $lane & "],4);")
    of AddOp, SubtractOp, MultiplyOp, DivideOp:
      if k != Float32Type: return ""
      let op = case ins.op
        of AddOp: "add"
        of SubtractOp: "sub"
        of MultiplyOp: "mul"
        else: "div"
      expression = "_mm_" & op & "_ps(" & v(a) & "," & v(b) & ")"
    of NegateOp:
      if k != Float32Type: return ""
      expression = "_mm_xor_ps(" & v(a) & ",_mm_set1_ps(-0.0f))"
    of SqrtOp:
      if k != Float32Type: return ""
      expression = "_mm_sqrt_ps(" & v(a) & ")"
    of HostCallOp:
      let host = module.hosts[ins.target]
      if host.name != "sqrtf" or host.signature.parameters != @[Float32Type] or
          host.signature.returns != @[Float32Type]: return ""
      expression = "checked_sqrt4(" & v(a) & ")"
    else: return ""
    if expression.len > 0: line("__m128 " & v(d) & "=" & expression & ";")
  let t = f.blocks[0].terminator
  for j in 0 ..< int(t.arguments.count):
    let a = arg(t.arguments, j)
    if kind(a) != Float32Type: return ""
    line("out[" & $j & "].f=" & v(a) & ";")
  line("}")
  code

proc emitSimdC*(module: IrModule, roots: openArray[int],
    profile = false, dense = false): string =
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
  result = Preamble
  if profile:
    result = result.replace("typedef struct { unsigned failed; int depth; uint64_t steps; } SimdState;",
      "typedef struct { uint64_t vectors, active, full, scalar, memory, host; } SimdCounter;\n" &
      "typedef struct { unsigned failed; int depth; uint64_t steps, branches, splits; " &
      "uint64_t masks[16]; SimdCounter profile[" & $profileLines & "]; } SimdState;\n" &
      "static unsigned lanes(unsigned m) { return (m&1)+((m>>1)&1)+((m>>2)&1)+((m>>3)&1); }")
  if dense:
    # Keep the general masked path for partial packets, including invalid
    # inactive pointers. The fast path is only entered with all lanes live.
    result = emitSimdC(module, roots).replace("simd_", "masked_")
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
      let typed = typedDenseFunction(module, index)
      if typed.len > 0:
        result.add(typed)
        continue
    let joins = postdominators(f)
    for v in f.values:
      if v.valueType == Float32x2Type:
        reject(f.name & ": nested float32x2 is not supported")
    var code = "\n/* " & f.name.replace("*/", "") & " */\n"
    template line(s: string) = code.add(s & "\n")
    proc reg(i: int): string =
      if dense: "v" & $i else: "v[" & $i & "]"
    proc kind(i: int): IrType = f.values[i].valueType
    proc arg(span: Span, i: int): int = int(f.operands[int(span.first) + i])
    proc val(span: Span, i: int): string =
      let a = arg(span, i)
      bitsAccess(reg(a), kind(a))
    proc num(span: Span, i: int): string =
      let a = arg(span, i)
      number(reg(a), kind(a))
    proc edgeAssignments(e: int, mask: string): string =
      let edge = f.edges[e]
      let params = f.blocks[int(edge.target)].parameters
      result = "for(int l=0;l<4;l++) if((" & mask & ")&(1u<<l)) {\n"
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
      line("if(initial!=15 || state->failed) { masked_" & $index &
        "(state,initial,args,out); return; }")
    line("if(++state->depth>256) { state->failed|=initial; --state->depth; return; }")
    if dense:
      for i in 0 ..< f.values.len: line("Packet " & reg(i) & "={0};")
    else: line("Packet v[" & $max(1, f.values.len) & "]={0};")
    line("Packet callargs[" & $maxArgs & "]={0}, callout[" & $maxArgs & "]={0};")
    line("uint64_t tmp[" & $maxArgs & "];")
    for j, slot in f.slots:
      line("_Alignas(" & $max(16, slot.alignment) & ") unsigned char slot" &
        $j & "[4][" & $max(1, slot.byteCount) & "]={0};")
    for j in 0 ..< f.signature.parameters.len:
      line(reg(int(f.blocks[0].parameters.first) + j) & "=args[" & $j & "];")
    if dense:
      line("unsigned mask=15;")
    else:
      line("SimdTask stack[32]; int sp=0; unsigned live=initial & 15u;")
      line("stack[sp++]=(SimdTask){0,-1,live};")
      line("while(sp) { SimdTask task=stack[--sp]; int pc=task.pc, stop=task.stop;")
      line("unsigned mask=task.mask & live & ~state->failed;")
      line("while(mask && pc!=stop && pc>=0) {")
      line("if(++state->steps>UINT64_C(1000000000)) { state->failed|=live; goto done; }")
      if profile: line("++state->masks[mask];")
      line("__m128 m=lane_mask(mask); switch(pc) {")
    for bi, blk in f.blocks:
      if not dense: line("case " & $bi & ": {")
      for ii in blk.instructions.indices:
        let ins = f.instructions[ii]
        let dest = int(ins.results.first)
        let k = if ins.results.count > 0: kind(dest) else: UInt64Type
        let a = if ins.arguments.count > 0: val(ins.arguments, 0) else: "0"
        let b = if ins.arguments.count > 1: val(ins.arguments, 1) else: "0"
        let d = bitsAccess(reg(dest), k)
        var statement, expression: string
        let packed = k == Float32Type and ins.op in
          {AddOp, SubtractOp, MultiplyOp, DivideOp, NegateOp, SqrtOp}
        if profile:
          let location = if int(ins.location) < 0: 0
            else: int(module.locations[int(ins.location)].line)
          let p = "state->profile[" & $location & "]"
          if packed:
            line("++" & p & ".vectors; " & p & ".active+=lanes(mask); " &
              p & ".full+=(mask==15);")
          else:
            line(p & ".scalar+=lanes(mask);")
            if ins.op in {LoadOp, StoreOp, MoveBytesOp, ClearBytesOp}:
              line(p & ".memory+=lanes(mask);")
            if ins.op == HostCallOp: line(p & ".host+=lanes(mask);")
        if packed:
          let av = reg(arg(ins.arguments, 0)) & ".f"
          let safeA = if dense: av else: "_mm_and_ps(m," & av & ")"
          var vector: string
          if ins.op == NegateOp:
            vector = "_mm_xor_ps(" & safeA & ",_mm_set1_ps(-0.0f))"
          elif ins.op == SqrtOp:
            vector = "_mm_sqrt_ps(" & safeA & ")"
          else:
            let bv = reg(arg(ins.arguments, 1)) & ".f"
            let safeB = if dense: bv
              elif ins.op == DivideOp:
                "blend(_mm_set1_ps(1.0f)," & bv & ",m)"
              else: "_mm_and_ps(m," & bv & ")"
            let op = case ins.op
              of AddOp: "add"
              of SubtractOp: "sub"
              of MultiplyOp: "mul"
              else: "div"
            vector = "_mm_" & op & "_ps(" & safeA & "," & safeB & ")"
          if dense: line(reg(dest) & ".f=" & vector & ";")
          else: line(reg(dest) & ".f=blend(" & reg(dest) & ".f," & vector & ",m);")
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
            line("callargs[" & $j & "]=" & reg(arg(ins.arguments, j)) & ";")
          line("simd_" & $ins.target & "(state,mask,callargs,callout);")
          line("mask &= ~state->failed; live &= ~state->failed; m=lane_mask(mask);")
          for j in 0 ..< int(ins.results.count):
            let r = dest + j
            line("for(int l=0;l<4;l++) if(mask&(1u<<l)) " &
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
          if dense and host.name == "sqrtf":
            line(reg(dest) & ".f=checked_sqrt4(" & reg(arg(ins.arguments, 0)) & ".f);")
            continue
          var args: seq[string]
          for j in 0 ..< int(ins.arguments.count): args.add(num(ins.arguments, j))
          expression = encode(host.name & "(" & args.join(",") & ")", k)
        else: reject(f.name & ": unsupported instruction " & $ins.op)
        if expression.len > 0:
          # Float expressions above already produce raw bits.
          statement = d & "=" & encode(expression,
            if k == Float32Type: UInt32Type
            elif k == Float64Type: UInt64Type else: k) & ";"
        if dense:
          for lane in 0 ..< 4: line("{ const int l=" & $lane & "; " & statement & " }")
        else: line("for(int l=0;l<4;l++) if(mask&(1u<<l)) { " & statement & " }")
      let t = blk.terminator
      case t.kind
      of JumpTerminator:
        line(edgeAssignments(int(t.edges.first), "mask"))
        line("pc=" & $int(f.edges[t.edges.first].target) & "; break;")
      of BranchTerminator:
        let e = int(t.edges.first)
        let yes = int(f.edges[e].target)
        let no = int(f.edges[e + 1].target)
        line("unsigned yes=0; for(int l=0;l<4;l++) if((mask&(1u<<l)) && " &
          val(t.arguments, 0) & ") yes|=1u<<l; unsigned no=mask^yes;")
        if profile: line("++state->branches; state->splits+=(yes!=0 && no!=0);")
        line(edgeAssignments(e, "yes"))
        line(edgeAssignments(e + 1, "no"))
        line("if(!yes) pc=" & $no & "; else if(!no) pc=" & $yes & "; else {")
        line("if(sp+2>32) { state->failed|=live; goto done; }")
        line("stack[sp++]=(SimdTask){" & $joins[bi] & ",stop,mask};")
        line("stack[sp++]=(SimdTask){" & $no & "," & $joins[bi] & ",no};")
        line("pc=" & $yes & "; stop=" & $joins[bi] & "; mask=yes; } break;")
      of ReturnTerminator:
        for j in 0 ..< int(t.arguments.count):
          let k = kind(arg(t.arguments, j))
          let assign = bitsAccess("out[" & $j & "]", k) & "=" & val(t.arguments, j) & ";"
          if dense:
            for lane in 0 ..< 4: line("{ const int l=" & $lane & "; " & assign & " }")
          else: line("for(int l=0;l<4;l++) if(mask&(1u<<l)) " & assign)
        if not dense: line("live &= ~mask; mask=0; break;")
      of FailTerminator, UnreachableTerminator:
        line("state->failed|=mask; live &= ~mask; mask=0; break;")
      else: reject(f.name & ": unsupported terminator " & $t.kind)
      if not dense: line("}")
    if dense:
      line("--state->depth; }")
    else:
      line("default: state->failed|=mask; mask=0; break;")
      line("} } } done: --state->depth; }")
    result.add(code)
