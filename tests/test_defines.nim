import std/[os, osproc, strutils]

proc main() =
  let root = currentSourcePath().parentDir.parentDir
  let nifty = root / "nifty"
  let tmpDir = getTempDir() / "nifty_test_defines"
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
    var args = @["run", "--backend:" & backend] & extraArgs & @[tmpDir / "prog.nifty"]
    let res = execCmdEx(quoteShellCommand(@[nifty] & args))
    doAssert res.exitCode == 0, backend & " failed: " & res.output
    var lines = res.output.strip().splitLines()
    if lines.len > 0 and lines[0].startsWith("built "):
      lines.delete(0)
    let actual = lines.join("\n").strip()
    doAssert actual == expected, backend & " expected '" & expected & "', got '" & actual & "'"

  for backend in ["interp", "c", "arm64", "wasm64"]:
    runCase(backend, @[], "1 1")
    runCase(backend, @["-d:foo"], "2 100")
    runCase(backend, @["-d:foo", "-d:bar"], "3 100")

  echo "CLI -d:name defines tests passed on all 4 backends"

main()
