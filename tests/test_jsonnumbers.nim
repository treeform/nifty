## Number grammar transitions retain exact offsets, messages and lexeme ends.
import std/[os, osproc, strutils, sequtils]

let root = currentSourcePath().parentDir.parentDir
let directory = getTempDir() / ("nifty-json-numbers-" & $getCurrentProcessId())
createDir(directory)
let suffix = when defined(windows): ".exe" else: ""
let compiler = root / ("nifty" & suffix)
let source = directory / "numbers.nifty"
let importPath = (root / "lib/jsonnumbers.nifty").replace('\\', '/')
var fixture = "import \"" & importPath & "\"\n" & """
proc scan(value: string[1024], start: int, expected: int, offset: int, message: string[128]): bool =
  var input: string
  if not input.add(value):
    return false
  var error: JsonError
  error.code = 77
  error.offset = 66
  error.message = "retained"
  let next = jsonScanNumber(input, start, error)
  if next != expected:
    return false
  if next >= 0:
    return error.code == 77 and error.offset == 66 and error.message.startsWith("retained")
  return error.code == JsonNumberError and error.offset == offset and error.message.len == message.len and error.message.startsWith(message)

thread main() =
"""
var checks = 0
proc quoted(text: string): string =
  "\"" & text.replace("\\", "\\\\").replace("\"", "\\\"").replace(
    "\t", "\\t").replace("\r", "\\r").replace("\n", "\\n") & "\""

proc add(text: string, start, expected: int, offset = 0, message = "") =
  fixture.add "  echo scan(" & quoted(text) & ", " & $start & ", " &
    $expected & ", " & $offset & ", " & quoted(message) & ")\n"
  inc checks

for number in ["0", "-0", "9007199254740993", "-12.50e+2", "1E-10",
    "0.000000001", "-1e99999", repeat("9", 512)]:
  for delimiter in ["", ",x", "]x", "}x", " x", "\tx", "\rx", "\nx"]:
    add(number & delimiter, 0, number.len)
for test in [
    ("", 0, "Expected a JSON number"),
    ("-", 1, "Incomplete JSON number"),
    ("+1", 0, "Expected a digit in JSON number"),
    ("--1", 1, "Expected a digit in JSON number"),
    ("01", 1, "Leading zero in JSON number"),
    ("-01", 2, "Leading zero in JSON number"),
    ("1.", 2, "Incomplete JSON number"),
    ("1.e2", 2, "Expected a fractional digit"),
    ("1.0.2", 3, "Invalid character in JSON number"),
    ("1e", 2, "Incomplete JSON number"),
    ("1e+", 3, "Incomplete JSON number"),
    ("1e-", 3, "Incomplete JSON number"),
    ("1e]", 2, "Expected an exponent digit"),
    ("1e++1", 3, "Expected an exponent digit"),
    ("1e1e2", 3, "Invalid character in JSON number"),
    ("1e1.0", 3, "Invalid character in JSON number"),
    ("123x", 3, "Invalid character in JSON number")]:
  add(test[0], 0, -1, test[1], test[2])
add("0", -1, -1, -1, "Expected a JSON number")
add("0", 1, -1, 1, "Expected a JSON number")
add("xxx12.5E-6]", 3, 10)
add("xxx01", 3, -1, 4, "Leading zero in JSON number")
writeFile(source, fixture)
try:
  for backend in ["c", when defined(arm64): "arm64" else: "amd64", "interp"]:
    for optimization in ["none", "speed"]:
      let arguments = if backend == "interp":
          " interpret " & quoteShell(source)
        else:
          " " & quoteShell(source) & " -o " & quoteShell(directory / ("numbers" & suffix))
      let response = execCmdEx(quoteShell(compiler) & arguments &
        " --backend:" & backend & " --opt:" & optimization)
      doAssert response.exitCode == 0, backend & ": " & response.output
      var output = response.output.replace("\r\n", "\n").splitLines()
      output.keepItIf(it.len > 0 and not it.startsWith("built "))
      doAssert output.len == checks, $output
      for line in output: doAssert line == "true", backend & ": " & $output
      echo "JSON number scanner passed: ", backend, "/", optimization
finally:
  removeDir(directory)
