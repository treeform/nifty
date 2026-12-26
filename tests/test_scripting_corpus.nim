## Runs the language golden files through the embedding API on every local
## scripting backend. A fixture that the interpreter accepts must also compile
## to machine code, print its golden output and charge the same work.
## A cross-compiled binary takes the tests directory as its only argument.
import std/[algorithm, os, strutils]
import ../src/nifty/scripting
import ../src/nifty/backend/memories
import fixtures

const
  Unsupported = [
    # Scripts run on the calling thread, inside the host's capabilities.
    "scripts require exactly one thread entry",
    "externs are disabled",
    "not provided by the host",
    "script syntax depth limit exceeded"
  ]
  Directories = ["scripts", "native"]
  # Losing coverage silently is how native containers stayed broken.
  FewestFixtures = 100

type Outcome = object
  output: string
  work: int64

proc corpusLimits(): Limits =
  result = defaultLimits()
  result.maxWork = 2_000_000_000
  result.maxMemoryBytes = 512 * 1024 * 1024
  result.maxAllocations = 65_536

proc corpusHost(directory: string): Host =
  ## Supplies the helper modules that import fixtures expect beside them.
  result = initHost(allowImports = true)
  for path in walkFiles(directory / "_*.nifty"):
    result.addModule(path.extractFilename, readFile(path))

proc run(source: string, host: Host, backend: ScriptBackend): Outcome =
  let program = compile(source, host, corpusLimits(), backend = backend)
  doAssert program.backend == backend
  let runtime = initRuntime(program)
  var output = ""
  result.work = runtime.run(proc(text: string) = output.add text).work
  result.output = output
  # Owners must also survive a second invocation with cleared globals.
  runtime.reset()
  output = ""
  doAssert runtime.run(proc(text: string) = output.add text).work == result.work
  doAssert output == result.output

proc normalized(text: string): string =
  text.replace("\r\n", "\n").strip()

var
  passed, skipped = 0
  failures: seq[string]
let root = if paramCount() > 0: paramStr(1) else: currentSourcePath().parentDir
for name in Directories:
  let directory = root / name
  let host = corpusHost(directory)
  var paths: seq[string]
  for path in walkFiles(directory / "*.nifty"): paths.add path
  paths.sort()
  for path in paths:
    let base = path.extractFilename
    let golden = path.changeFileExt("txt")
    if base.startsWith("_") or not supportsFixture(path) or not fileExists(golden):
      continue
    let source = readFile(path)
    var baseline: Outcome
    try:
      baseline = run(source, host, InterpretScript)
    except ScriptError as error:
      var expected = false
      for reason in Unsupported: expected = expected or reason in error.msg
      if expected: inc skipped
      else: failures.add name & "/" & base & " interpreter: " & error.msg
      continue
    if normalized(baseline.output) != normalized(readFile(golden)):
      failures.add name & "/" & base & " interpreter output differs"
      continue
    when NativeSupported:
      const Local = when Arm64Supported: Arm64Script else: Amd64Script
      try:
        let native = run(source, host, Local)
        if native.output != baseline.output:
          failures.add name & "/" & base & " native output differs"
          continue
        if native.work != baseline.work:
          failures.add name & "/" & base & " native work " & $native.work &
            " differs from " & $baseline.work
          continue
      except CatchableError as error:
        failures.add name & "/" & base & " native: " & error.msg
        continue
    inc passed

for failure in failures: echo "FAIL ", failure
echo passed, " fixtures match, ", skipped, " need facilities scripts lack, ",
  failures.len, " failures"
doAssert failures.len == 0
doAssert passed >= FewestFixtures
