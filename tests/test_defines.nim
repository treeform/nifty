import std/[os, osproc, strutils]

proc main() =
  let root = currentSourcePath().parentDir.parentDir
  let nifty = root / "nifty"
  let tmpDir = getTempDir() / ("nifty_test_defines_" & $getCurrentProcessId())
  createDir(tmpDir)
  defer: removeDir(tmpDir)

  writeFile(tmpDir / "helper.nifty", """
when defined(foo):
  const HelperVal = 100
else:
  const HelperVal = 1
""")

  writeFile(tmpDir / "prog.nifty", """
import helper

when defined(foo) and defined(bar):
  const Mode = 3
elif defined(foo):
  const Mode = 2
else:
  const Mode = 1

thread main() =
  echo Mode, " ", helper.HelperVal
""")

  proc runCase(backend: string, extraArgs: seq[string], expected: string) =
    let source = tmpDir / "prog.nifty"
    let args = @["--backend:" & backend] & extraArgs & @[source]
    let res = if backend == "wasm64" and
        getEnv("NIFTY_WASMTIME", findExe("wasmtime")).len == 0:
      # The CLI uses Wasmtime for single-thread programs. Also exercise the
      # generated module on hosts that only have the repository's Node runner.
      let node = getEnv("NIFTY_NODE", findExe("node"))
      doAssert node.len > 0, "WASM64 defines tests require Wasmtime or Node"
      let wasm = tmpDir / "prog.wasm"
      let built = execCmdEx(quoteShellCommand(@[nifty, "build", "-o", wasm] & args))
      doAssert built.exitCode == 0, built.output
      execCmdEx(quoteShellCommand(@[node, root / "tools/wasm/run.mjs", wasm]))
    else:
      execCmdEx(quoteShellCommand(@[nifty, "run"] & args))
    doAssert res.exitCode == 0, backend & " failed: " & res.output
    var lines = res.output.strip().splitLines()
    if lines.len > 0 and lines[0].startsWith("built "):
      lines.delete(0)
    let actual = lines.join("\n").strip()
    doAssert actual == expected, backend & " expected '" & expected & "', got '" & actual & "'"

  # This test executes each binary, so select the host's native backend.
  for backend in ["interp", "c", hostCPU, "wasm64"]:
    runCase(backend, @[], "1 1")
    runCase(backend, @["-d:foo"], "2 100")
    runCase(backend, @["-d:foo", "-d:bar"], "3 100")

  echo "CLI -d:name defines tests passed on all 4 backends"

main()
