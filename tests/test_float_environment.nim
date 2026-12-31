## Exercise a host-side prototype without changing the embedding API.
## Measure sensitivity to inherited FP settings, then run in a scoped mode.
import std/strutils
import nifty/scripting
import nifty/backend/memories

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

  proc changed(output: string): int =
    let
      baseline = Expected.splitLines()
      lines = output.splitLines()
    doAssert lines.len == baseline.len
    for i, line in lines:
      if line != baseline[i]: inc result

  for backend in Backends:
    var program: Program
    scoped(Nearest):
      program = compile(Source, backend = backend)
      doAssert program.backend == backend
      doAssert replay(program) == Expected
    for (name, mode) in [("flush", Flush), ("upward", Upward)]:
      var differences: int
      scoped(mode):
        # Run the same compiled program. A future runtime may isolate FP
        # state itself, so a difference here is informative, never required.
        differences = changed(replay(program))
        let before = control()
        scoped(Nearest):
          doAssert replay(compile(Source, backend = backend)) == Expected
        doAssert control() == before
      echo backend, " ", name, " changed ", differences, " results unguarded, 0 scoped"
