## Focused replay check for an AMD64 or ARM64 host with Node memory64.
## Usage: nim r tests/test_float_matrix.nim OUTPUT_DIR
import std/[os, osproc, strutils, tempfiles]
import nifty/[nativefiles, ctoolchains]
import processstreams

const
  Root = currentSourcePath().parentDir.parentDir
  Fixtures = ["scripts/float_determinism", "scripts/float_corpus",
    "native/float_raw", "native/float_fields", "native/optimization_floats",
    "native/float_literals", "scripts/math_functions", "scripts/math_logs",
    "scripts/math_rounding", "scripts/math_float32", "scripts/range_builtins_float"]

proc capture(command: varargs[string]): string =
  let child = startProcess(command[0], args = command[1 .. ^1],
    options = {poStdErrToStdOut})
  defer: child.close()
  result = child.outputStream.readToEnd().replace("\r\n", "\n").strip()
  if child.waitForExit() != 0:
    quit(command.join(" ") & "\n" & result, 1)

proc checkInstructions(compiler, path, opt, stem: string) =
  # Inspect both targets even on hosts which can run only one. This is a
  # smoke check for separate width-specific operations and the return from
  # C. The numeric fixtures test the semantics, including contraction.
  for target in ["amd64", "arm64"]:
    let file = stem & "-" & target & ".niftybin"
    discard capture(compiler, path, "--backend:" & target, opt,
      "--emit-native", "-o", file)
    let code = readNativeFile(file).image.bytes
    var reset = false
    var operations: set[byte]
    if target == "arm64":
      var previous = 0'u32
      for i in countup(0, code.len - 4, 4):
        var word: uint32
        copyMem(addr word, unsafeAddr code[i], 4)
        if word == 0xd51b441f'u32 and previous == 0xd63f0200'u32:
          reset = true # blr x16 / msr fpcr, xzr
        case word and 0xffe0fc00'u32
        of 0x1e202800'u32: operations.incl(0)
        of 0x1e200800'u32: operations.incl(1)
        of 0x1e602800'u32: operations.incl(2)
        of 0x1e600800'u32: operations.incl(3)
        else: discard
        previous = word
    else:
      const Restore = "\xff\xd0\x0f\xae\x15\x02\0\0\0\xeb\x04\x80\x1f\0\0"
      for i in 0 .. code.len - 5:
        if code[i] == 0xff and i + Restore.len <= code.len and
            equalMem(unsafeAddr code[i], cstring(Restore), Restore.len):
          reset = true # call rax / ldmxcsr / skip inline control word
        if code[i] notin [0xf2'u8, 0xf3'u8]: continue
        let j = i + (if code[i + 1] in 0x40'u8 .. 0x4f'u8: 2 else: 1)
        if code[j] == 0x0f and code[j+1] in [0x58'u8, 0x59'u8] and code[j+2] >= 0xc0:
          operations.incl((0xf3'u8 - code[i]) * 2 + code[j+1] - 0x58)
    doAssert operations == {0'u8 .. 3'u8}, target & " missing add/multiply"
    doAssert reset, target & " missing FP reset on return from foreign code"

proc checkForeignC(compiler, work: string) =
  # Execute a real C callback that changes the rounding and flush modes.
  let
    source = work / "foreign.nifty"
    generated = work / "foreign.c"
    exe = (work / "foreign").addFileExt(ExeExt)
  writeFile(source, """
extern "app":
  proc changeMode(x: float64): float64
  proc observe(x: float64): int64
thread main() =
  let one = changeMode(1.0)
  echo observe(one / 3) == 0x3fd5555555555555
  let tiny = changeMode(2.2250738585072014e-308)
  echo observe(tiny / 2) == 0x0008000000000000
  let z = changeMode(0.0)
  echo observe(z / z) == 0x7ff8000000000000
""")
  discard capture(compiler, source, "--emit-c", "-o", generated)
  writeFile(generated, readFile(generated) & """
double changeMode(double x) {
#if defined(__aarch64__)
  uint64_t mode = (1ULL << 22) | (1ULL << 24);
  __asm__ volatile("msr fpcr, %0" : : "r"(mode) : "memory");
#else
  _mm_setcsr(0xdfc0);
#endif
  return x;
}
int64_t observe(double x) {
  int64_t bits;
  memcpy(&bits, &x, sizeof bits);
  return bits;
}
""")
  let built = execCmdEx(cCompileCommand(generated, exe))
  doAssert built.exitCode == 0, built.output
  doAssert capture(exe) == "true\ntrue\ntrue", "foreign C rounding, underflow or NaN"

proc main() =
  if paramCount() > 1: quit("Usage: test_float_matrix [OUTPUT_DIR]", 1)
  createDir(Root / "tmp")
  let
    work = if paramCount() == 1: absolutePath(paramStr(1))
      else: createTempDir("runway-build.", "", Root / "tmp")
    compiler = Root / addFileExt("nifty", ExeExt)
    node = findExe("node")
    wasmtime = findExe("wasmtime")
  if node.len == 0: quit("Node with memory64 support is required", 1)
  if wasmtime.len == 0: echo "Wasmtime unavailable, using Node for WASM64"
  createDir(work)
  checkForeignC(compiler, work)
  var passed = 0
  for fixture in Fixtures:
    let
      path = Root / "tests" / (fixture & ".nifty")
      expected = readFile(path.changeFileExt("txt")).strip().replace("\r\n", "\n")
    for mode in ["none", "speed"]:
      let
        opt = "--opt:" & mode
        stem = work / (path.splitFile.name & "-" & mode)
        wasm = stem & ".wasm"
        exe = (stem & "-c").addFileExt(ExeExt)
      template check(backend, output: string) =
        let actual = output
        if actual != expected:
          let failure = stem & "-" & backend & ".txt"
          writeFile(failure, actual & "\n")
          quit(fixture & " " & opt & " differs on " & backend &
            ". Actual output in " & failure, 1)
        inc passed
      if fixture == "scripts/float_corpus":
        checkInstructions(compiler, path, opt, stem)
      check(hostCPU, capture(compiler, path, "--backend:" & hostCPU, opt))
      check("interp", capture(compiler, "interpret", path, opt))
      discard capture(compiler, "build", path, "--backend:c", opt, "-o", exe)
      check("c", capture(exe))
      discard capture(compiler, path, "--emit-wasm", opt, "-o", wasm)
      check("node", capture(node, Root / "tools/wasm/run.mjs", wasm))
      if wasmtime.len > 0:
        check("wasmtime", capture(wasmtime, "run", "-W", "memory64=y", wasm))
  echo passed, " float checks passed on ", hostCPU

when isMainModule:
  main()
