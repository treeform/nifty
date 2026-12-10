## Run all Advent-style examples in Nifty.
##
## Usage:
##   nim r --hints:off examples/advent/run_all.nim [--backend:c|arm64|amd64|wasm64|interp] [--opt:none|speed] [--verbose]

import std/[algorithm, os, osproc, strutils]

proc main() =
  var backend = "c"
  var opt = "speed"
  var verbose = false
  for p in commandLineParams():
    if p.startsWith("--backend:"):
      backend = p[10 .. ^1]
    elif p.startsWith("--opt:"):
      opt = p[6 .. ^1]
    elif p == "--verbose" or p == "-v":
      verbose = true
    else:
      quit("unknown argument: " & p, 1)

  let dir = currentSourcePath().parentDir()
  let repoRoot = dir.parentDir().parentDir()
  let niftyBin = repoRoot / "nifty"
  if not fileExists(niftyBin):
    quit("missing compiler binary: " & niftyBin & " (build with: nim c -d:release -o:nifty src/nifty.nim)", 1)

  var files: seq[string]
  for kind, path in walkDir(dir):
    if kind == pcFile and path.endsWith(".nifty"):
      files.add(path)
  files.sort()

  let tmpDir = getTempDir() / ("nifty_advent_" & $getCurrentProcessId())
  createDir(tmpDir)
  defer:
    removeDir(tmpDir)

  var passed = 0
  var failed = 0
  for idx, file in files:
    let rel = file.extractFilename()
    let outFile = tmpDir / ("ex_" & $idx & "_" & rel.changeFileExt(""))
    var args = @["run", file, "--backend:" & backend, "--opt:" & opt]
    if backend != "interp":
      args.add(["-o", if backend == "wasm64": outFile & ".wasm" else: outFile])
    let res = execCmdEx(niftyBin & " " & args.join(" "))
    if res.exitCode == 0:
      inc passed
      echo "PASS  ", rel
      if verbose:
        for line in res.output.strip().splitLines():
          echo "      ", line
    else:
      inc failed
      echo "FAIL  ", rel
      for line in res.output.strip().splitLines():
        echo "      ", line

  echo ""
  echo passed, "/", passed + failed, " passed (backend=", backend, ", opt=", opt, ")"
  if failed > 0:
    quit(1)

main()
