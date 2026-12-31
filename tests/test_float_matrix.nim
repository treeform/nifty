## Focused replay check for an AMD64 or ARM64 host with Node memory64.
## Usage: nim r tests/test_float_matrix.nim OUTPUT_DIR
import std/[os, osproc, strutils]
import processstreams

const
  Root = currentSourcePath().parentDir.parentDir
  Fixtures = ["scripts/float_determinism", "native/optimization_floats",
    "native/float_literals", "scripts/math_functions", "scripts/math_logs",
    "scripts/math_rounding", "scripts/math_float32", "scripts/range_builtins_float"]

proc capture(command: varargs[string]): string =
  let child = startProcess(command[0], args = command[1 .. ^1],
    options = {poStdErrToStdOut})
  defer: child.close()
  result = child.outputStream.readToEnd().replace("\r\n", "\n").strip()
  if child.waitForExit() != 0:
    quit(command.join(" ") & "\n" & result, 1)

proc main() =
  if paramCount() != 1: quit("Usage: test_float_matrix OUTPUT_DIR", 1)
  let
    work = absolutePath(paramStr(1))
    compiler = Root / addFileExt("nifty", ExeExt)
    node = findExe("node")
    wasmtime = findExe("wasmtime")
  if node.len == 0: quit("Node with memory64 support is required", 1)
  if wasmtime.len == 0: echo "Wasmtime unavailable, using Node for WASM64"
  createDir(work)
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
