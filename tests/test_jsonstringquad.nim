## Hex quads retain the optional API and update positions only on success.
import std/[os, osproc, strutils, sequtils]

let root = currentSourcePath().parentDir.parentDir
let directory = getTempDir() / ("nifty-json-quad-" & $getCurrentProcessId())
createDir(directory)
let suffix = when defined(windows): ".exe" else: ""
let compiler = root / ("nifty" & suffix)
let source = directory / "quad.nifty"
let importPath = (root / "lib/jsonstrings.nifty").replace('\\', '/')
writeFile(source, "import \"" & importPath & "\"\n" & """
proc quad(text: string[16], start: int, expected: int): bool =
  var input: string
  if not input.add(text):
    return false
  var scalarPosition = start
  var optionalPosition = start
  let value = jsonStringQuadValue(input, scalarPosition)
  let wrapped = jsonStringQuad(input, optionalPosition)
  if expected < 0:
    return value == -1 and not wrapped.ok and scalarPosition == start and optionalPosition == start
  if start < 0 or start > 9223372036854775803:
    return false
  return value == expected and wrapped.ok and wrapped.or(-1) == expected and scalarPosition == start + 4 and optionalPosition == start + 4

thread main() =
  echo quad("0000", 0, 0)
  echo quad("007f", 0, 127)
  echo quad("00e9", 0, 233)
  echo quad("d800", 0, 55296)
  echo quad("DFFF", 0, 57343)
  echo quad("fFfF", 0, 65535)
  echo quad("1234more", 0, 4660)
  echo quad("xxxxAbCdmore", 4, 43981)
  echo quad("", 0, -1)
  echo quad("123", 0, -1)
  echo quad("x000", 0, -1)
  echo quad("0x00", 0, -1)
  echo quad("00x0", 0, -1)
  echo quad("000x", 0, -1)
  echo quad("000g", 0, -1)
  echo quad("000G", 0, -1)
  echo quad("000/", 0, -1)
  echo quad("000:", 0, -1)
  echo quad("FFFF", -1, -1)
  echo quad("FFFF", 1, -1)
  echo quad("FFFF", 4, -1)
  echo quad("FFFF", 9223372036854775807, -1)
""")
try:
  for backend in ["c", when defined(arm64): "arm64" else: "amd64", "interp"]:
    for optimization in ["none", "speed"]:
      let arguments = if backend == "interp":
          " interpret " & quoteShell(source)
        else:
          " " & quoteShell(source) & " -o " & quoteShell(directory / ("quad" & suffix))
      let response = execCmdEx(quoteShell(compiler) & arguments &
        " --backend:" & backend & " --opt:" & optimization)
      doAssert response.exitCode == 0, backend & ": " & response.output
      var output = response.output.replace("\r\n", "\n").splitLines()
      output.keepItIf(it.len > 0 and not it.startsWith("built "))
      doAssert output.len == 22, $output
      for line in output: doAssert line == "true", backend & ": " & $output
      echo "JSON hex quad passed: ", backend, "/", optimization
finally:
  removeDir(directory)
