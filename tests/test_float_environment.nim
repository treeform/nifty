## The caller owns the FP controls. Every Nifty entry and return from host
## code must restore Nifty semantics, even if a callback changes them.
import nifty/[scripting, interpreterffi]
import nifty/backend/[irs, memories]

const
  Source = staticRead("scripts/float_determinism.nifty")
  Expected = staticRead("scripts/float_determinism.txt")
  Backends = when Arm64Supported: [InterpretScript, Arm64Script]
    elif Amd64Supported: [InterpretScript, Amd64Script]
    else: [InterpretScript]

when defined(amd64):
  proc control(): cuint {.importc: "_mm_getcsr", header: "<xmmintrin.h>".}
  proc setControl(mode: cuint) {.importc: "_mm_setcsr", header: "<xmmintrin.h>".}
  const
    Nearest = 0x1f80'u32 # All exceptions masked, gradual underflow.
    Flush = Nearest or (1'u32 shl 15)
    Upward = Nearest or (2'u32 shl 13)
elif defined(arm64):
  {.emit: """
  static unsigned long long readFpcr(void) {
    unsigned long long x;
    __asm__ volatile("mrs %0, fpcr" : "=r"(x));
    return x;
  }
  static void writeFpcr(unsigned long long x) {
    __asm__ volatile("msr fpcr, %0" : : "r"(x) : "memory");
  }
  """.}
  proc control(): uint64 {.importc: "readFpcr", nodecl.}
  proc setControl(mode: uint64) {.importc: "writeFpcr", nodecl.}
  const
    Nearest = 0'u64
    Flush = 1'u64 shl 24
    Upward = 1'u64 shl 22

when defined(amd64) or defined(arm64):
  template scoped(mode, body: untyped) =
    block:
      let previous = control()
      try:
        setControl(mode)
        body
      finally:
        setControl(previous)

  proc replay(program: Program): string =
    var output = ""
    discard initRuntime(program).run(proc(part: string) = output.add(part))
    output

  proc foreignScalars(backend: ScriptBackend) =
    # No borrowed float buffers in this script. Observe the scalar ABI
    # directly so that packing or the host's Value API cannot mask errors.
    if backend == InterpretScript and not foreignAvailable(): return
    proc inspect32(x: float32): int64 {.cdecl.} =
      setControl(Upward)
      int64(cast[uint32](x))
    proc inspect64(x: float64): int64 {.cdecl.} =
      setControl(Flush)
      cast[int64](x)
    proc change(x: float64): float64 {.cdecl.} =
      setControl(Upward or Flush)
      x
    var host = initHost(allowExterns = true)
    host.allowUnsafeFfi("app", "inspect32", cast[pointer](inspect32),
      [Float32Type], [Int64Type])
    host.allowUnsafeFfi("app", "inspect64", cast[pointer](inspect64),
      [Float64Type], [Int64Type])
    host.allowUnsafeFfi("app", "change", cast[pointer](change),
      [Float64Type], [Float64Type])
    let rt = initRuntime(compile("""
extern "app":
  proc inspect32(x: float32): int64
  proc inspect64(x: float64): int64
  proc change(x: float64): float64
var z: float32
var d: float64
var single: int64
var wide: int64
var third: float64
var half: float64
thread main() =
  single = inspect32(z / z)
  wide = inspect64(d / d)
  third = change(1.0) / 3
  half = change(2.2250738585072014e-308) / 2
""", host, backend = backend))
    discard rt.run()
    doAssert rt.getGlobal("single").asInt() == 0x7fc00000
    doAssert rt.getGlobal("wide").asInt() == 0x7ff8000000000000'i64
    doAssert cast[uint64](rt.getGlobal("third").asFloat()) == 0x3fd5555555555555'u64
    doAssert cast[uint64](rt.getGlobal("half").asFloat()) == 0x0008000000000000'u64

  proc callbacks(backend: ScriptBackend) =
    var host = initHost()
    host.addData("seed", 1.0)
    host.addFunction("change", [FloatValue], FloatValue,
      proc(args: openArray[Value]): Value =
        setControl(Upward)
        args[0])
    host.addFunction("integer", 0, proc(args: openArray[int64]): int64 =
      setControl(Flush)
      2)
    host.addFunction("invalid", [], FloatValue,
      proc(args: openArray[Value]): Value =
        Value(kind: FloatValue, number: cast[float64](0xfff8_0000_0000_8765'u64)))
    let rt = initRuntime(compile("""
var narrow: float32
var rounded: float64
var tiny: float64
var afterPrint: float64
var invalidValue: float64
thread main() =
  rounded = change(seed) / 3
  tiny = 2.2250738585072014e-308 / float64(integer())
  echo narrow
  afterPrint = seed / 6
  invalidValue = invalid()
""", host, backend = backend))
    scoped(Upward):
      let before = control()
      rt.setGlobal("narrow", 1.000000059604644775390625)
      doAssert rt.getGlobal("narrow").asFloat() == 1.0
      discard rt.run(proc(part: string) = setControl(Flush or Upward))
      doAssert control() == before
      doAssert cast[uint64](rt.getGlobal("rounded").asFloat()) == 0x3fd5555555555555'u64
      doAssert cast[uint64](rt.getGlobal("tiny").asFloat()) == 0x0008000000000000'u64
      doAssert cast[uint64](rt.getGlobal("afterPrint").asFloat()) == 0x3fc5555555555555'u64
      doAssert cast[uint64](rt.getGlobal("invalidValue").asFloat()) == 0x7ff8000000000000'u64
      rt.reset()
      try:
        discard rt.run(proc(part: string) =
          setControl(Flush)
          raise newException(ValueError, "print failed"))
        doAssert false, "callback must fail"
      except ValueError:
        doAssert control() == before
      try:
        discard compile("thread main() =\n  echo 1.2 +\n", backend = backend)
        doAssert false, "invalid source must fail"
      except ScriptError:
        doAssert control() == before

  for backend in Backends:
    var program: Program
    scoped(Nearest):
      program = compile(Source, backend = backend)
      doAssert program.backend == backend
      doAssert replay(program) == Expected
    for mode in [Flush, Upward, Flush or Upward]:
      scoped(mode):
        let before = control()
        doAssert replay(program) == Expected
        doAssert control() == before
        let other = compile(Source, backend = backend)
        doAssert control() == before
        doAssert replay(other) == Expected
        doAssert control() == before
    callbacks(backend)
    foreignScalars(backend)
    echo backend, " floating-point isolation passed"
