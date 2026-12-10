## Compile and run all Rosetta Code examples in a temporary directory.
## Usage:
##   nim r examples/rosetta/run_all.nim
##   nim r examples/rosetta/run_all.nim --backend:arm64
##   nim r examples/rosetta/run_all.nim --backend:interp --verbose

import std/[algorithm, os, osproc, strutils]

proc main() =
  var backend = "c"
  var opt = "speed"
  var verbose = false

  for arg in commandLineParams():
    if arg.startsWith("--backend:"):
      backend = arg["--backend:".len .. ^1]
    elif arg.startsWith("--opt:"):
      opt = arg["--opt:".len .. ^1]
    elif arg == "--verbose" or arg == "-v":
      verbose = true
    elif arg == "--help" or arg == "-h":
      echo "Usage: nim r examples/rosetta/run_all.nim [--backend:c|arm64|amd64|wasm64|interp] [--opt:none|speed] [--verbose]"
      quit(0)
    else:
      stderr.writeLine("unknown argument: " & arg)
      quit(1)

  let rosettaDir = currentSourcePath().parentDir()
  let repoRoot = rosettaDir.parentDir().parentDir()
  let niftyBin = repoRoot / "nifty"
  if not fileExists(niftyBin):
    stderr.writeLine("error: nifty compiler not found at " & niftyBin)
    quit(1)

  var examples: seq[string] = @[]
  for kind, catPath in walkDir(rosettaDir):
    if kind == pcDir:
      for fKind, filePath in walkDir(catPath):
        if fKind == pcFile and filePath.endsWith(".nifty"):
          examples.add(filePath)
  examples.sort()

  if examples.len == 0:
    stderr.writeLine("No .nifty examples found.")
    quit(1)

  let tmpDir = getTempDir() / ("nifty_rosetta_" & $getCurrentProcessId())
  createDir(tmpDir)
  defer:
    removeDir(tmpDir)

  var passed = 0
  var failed = 0

  for idx, src in examples:
    let rel = relativePath(src, rosettaDir)
    var args: seq[string]
    if backend == "interp":
      args = @["interpret", src, "--opt:" & opt]
    else:
      let outPath = tmpDir / ("ex_" & $idx & "_" & splitFile(src).name)
      args = @["run", src, "--backend:" & backend, "--opt:" & opt, "-o", outPath]

    let (output, exitCode) = execCmdEx(
      quoteShellCommand(@[niftyBin] & args),
      workingDir = repoRoot,
    )
    if exitCode == 0:
      inc passed
      echo "PASS  ", rel
      if verbose:
        for line in output.strip().splitLines():
          if line.len > 0:
            echo "      ", line
    else:
      inc failed
      echo "FAIL  ", rel
      for line in output.strip().splitLines():
        echo "      ", line

  echo ""
  echo passed, "/", examples.len, " passed (backend=", backend, ", opt=", opt, ")"
  if failed > 0:
    quit(1)

main()
