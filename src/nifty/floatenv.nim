## Nifty's FP environment belongs to the calling thread. Scope it around
## compiler and execution entry points, including nested calls and failures.

const FloatSetupC* = """
#if defined(__x86_64__) || defined(_M_X64)
#include <xmmintrin.h>
static inline void ni_fp_reset(void) {
  // Round to nearest, mask exceptions, clear DAZ and FTZ.
  _mm_setcsr(0x1f80);
}
#elif defined(__aarch64__)
static inline void ni_fp_reset(void) {
  // Nearest, gradual underflow, no traps or alternate FP behavior.
  __asm__ volatile("msr fpcr, xzr" : : : "memory");
}
#elif defined(__wasm__)
static inline void ni_fp_reset(void) {}
#else
#error Nifty needs floating-point controls for this target
#endif
"""

type FloatState = object
  control, status: uint64

{.emit: FloatSetupC.}
{.emit: """
static void ni_fp_save(NU64 *control, NU64 *status) {
#if defined(__x86_64__) || defined(_M_X64)
  *control = _mm_getcsr();
#elif defined(__aarch64__)
  __asm__ volatile("mrs %0, fpcr" : "=r"(*control));
  __asm__ volatile("mrs %0, fpsr" : "=r"(*status));
#endif
}
static void ni_fp_restore(NU64 control, NU64 status) {
#if defined(__x86_64__) || defined(_M_X64)
  _mm_setcsr((unsigned)control);
#elif defined(__aarch64__)
  __asm__ volatile("msr fpsr, %0" : : "r"(status) : "memory");
  __asm__ volatile("msr fpcr, %0" : : "r"(control) : "memory");
#endif
}
""".}

proc save(control, status: var uint64) {.importc: "ni_fp_save", nodecl.}
proc reset() {.importc: "ni_fp_reset", nodecl.}
proc restore(control, status: uint64) {.importc: "ni_fp_restore", nodecl.}

proc resetFloatMode*() =
  ## A host callback can change the controls before returning to Nifty.
  reset()

proc enterFloats(): FloatState =
  save(result.control, result.status)
  reset()

proc leaveFloats(state: FloatState) =
  restore(state.control, state.status)

template scopeFloats*() =
  let savedFloats = enterFloats()
  defer: leaveFloats(savedFloats)

proc canonicalFloat*(x: float64): float64 {.inline.} =
  ## Integer classification also accepts signaling NaNs from the host.
  if (cast[uint64](x) and 0x7fff_ffff_ffff_ffff'u64) > 0x7ff0_0000_0000_0000'u64:
    cast[float64](0x7ff8_0000_0000_0000'u64)
  else: x
