## Standard modules resolve independently of the user's working directory.
import std/[os, sequtils, strutils, tables]
import ../src/nifty/[common, lexer, loader]

let directory = getTempDir() / ("nifty-loader-" & $getCurrentProcessId())
let previousLibrary = getEnv("NIFTY_STDLIB")
createDir(directory / "application")
createDir(directory / "library")
try:
  putEnv("NIFTY_STDLIB", directory / "library")
  writeFile(directory / "library" / "helper.nifty", "const Helper = 19\n")
  writeFile(directory / "library" / "sample.nifty",
    "import helper\nconst Sample = Helper + 4\n")
  let loaded = loadTokens("import sample\n", "main.nifty",
    directory / "application")
  doAssert loaded.anyIt(it.kind == IdentToken and it.sourceName == "Helper")
  doAssert srcFiles[1].endsWith("sample.nifty")
  doAssert sameFile(srcFiles[2], directory / "library" / "helper.nifty")
  writeFile(directory / "application" / "sample.nifty", "const Local = 1\n")
  let local = loadTokens("import sample\n", "main.nifty",
    directory / "application")
  doAssert local.anyIt(it.kind == IdentToken and it.sourceName == "Local")
  doAssert not local.anyIt(it.kind == IdentToken and it.sourceName == "Helper")
  writeFile(directory / "library" / "_io_posix.nifty",
    "const PortableWrite = 1\n")
  writeFile(directory / "library" / "_io_windows.nifty",
    "const WindowsWrite = 1\n")
  writeFile(directory / "library" / "support.nifty", "import _io_platform\n")
  let portable = loadTokens("import support\n", "portable.nifty",
    directory / "application", portableIo = true)
  doAssert portable.anyIt(it.kind == IdentToken and it.sourceName == "PortableWrite")
  doAssert not portable.anyIt(it.kind == IdentToken and it.sourceName == "WindowsWrite")
  let implicit = loadStandardTokens("support", portableIo = true)
  doAssert implicit.anyIt(it.kind == IdentToken and it.sourceName == "PortableWrite")
  let host = loadTokens("import support\n", "native.nifty",
    directory / "application")
  when defined(windows):
    doAssert host.anyIt(it.kind == IdentToken and it.sourceName == "WindowsWrite")
  else:
    doAssert host.anyIt(it.kind == IdentToken and it.sourceName == "PortableWrite")
  try:
    discard loadTokens("import missing\n", "main.nifty",
      directory / "application")
    doAssert false, "missing imports must be rejected"
  except NiftyError as error:
    doAssert "cannot find import 'missing'" in error.msg
finally:
  if previousLibrary.len == 0:
    delEnv("NIFTY_STDLIB")
  else:
    putEnv("NIFTY_STDLIB", previousLibrary)
  removeDir(directory)

echo "Standard library lookup checks passed"

block:
  let sources = {
    "shared.nifty": "\nconst Values = [\n  4,\n  7\n]\n",
    "left.nifty": "import shared\nwhen defined(cachedTest):\n  const Index = 0\n" &
      "else:\n  const Index = 1\nfunc first(): int =\n  return Values[Index]\n",
    "right.nifty": "import shared\nfunc last(): int =\n  return Values[1]\n",
    "empty.nifty": ""
  }.toTable
  var prepared: Table[string, seq[Token]]
  for path, source in sources: prepared[path] = tokenize(source)
  var expected: seq[tuple[kind: TokKind, text, sourceName: string, line: int]]
  const Main = "import left\nimport right\nimport empty\n" &
    "thread main() =\n  echo first(), last()\n"
  for cached in [false, true]:
    let resolver: ImportResolver = proc(parent, request: string, bare: bool): ImportSource =
      let path = request & ".nifty"
      ImportSource(identity: path, source: sources[path],
        tokens: if cached: prepared[path] else: @[])
    let loaded = loadTokens(Main, "main.nifty", "",
      resolver = resolver, defines = @["cachedTest"], mainLineOffset = -1,
      mainTokens = if cached: tokenize(Main) else: @[])
    var actual: typeof(expected)
    var positioned = false
    for token in loaded:
      actual.add((token.kind, token.text, token.sourceName, token.line))
      if token.kind == IntToken and token.text == "7":
        positioned = true
        doAssert srcFiles[token.line.fileIndex] == "shared.nifty"
        doAssert token.line.lineNumber == 4
        when sizeof(int) >= 8: doAssert token.line.columnNumber == 3
    doAssert positioned
    if cached: doAssert actual == expected
    else: expected = actual
  # Binding a prepared stream must not rewrite the caller's cached positions.
  for tokens in prepared.values:
    for token in tokens: doAssert token.line.fileIndex == 0
  echo "Prepared import tokens match freshly tokenized modules"

block:
  # Every spelling has its own cached binding. In particular, '-=' must not
  # inherit the unary hook attached to '-'. Missing hooks stay missing.
  const Main = "import arithmetic\nthread main() =\n" &
    "  var x = 4\n  echo x + 1, x - 1, x * 2, x / 2, -x\n" &
    "  x += 1\n  x -= 1\n  x *= 2\n  x /= 2\n" &
    "  echo x + 1, x - 1, x * 2, x / 2, -x\n"
  for supplied in [false, true]:
    var arithmetic = ""
    if supplied:
      for name in ["add", "sub", "mul", "div"]:
        arithmetic.add "func " & name & "(a: int, b: int): int =\n  return a\n"
      arithmetic.add "func neg(a: int): int =\n  return a\n"
    let provider: ImportResolver = proc(parent, request: string, bare: bool): ImportSource =
      ImportSource(identity: "arithmetic.nifty", source: arithmetic)
    let loaded = loadProject(Main, "main.nifty", "", resolver = provider)
    var seen: seq[string]
    for token in loaded.tokens:
      if token.kind != OpToken: continue
      let name = case token.text
        of "+", "+=": "add"
        of "-", "-=": "sub"
        of "*", "*=": "mul"
        of "/", "/=": "div"
        else: ""
      if not supplied or name.len == 0:
        doAssert token.dotHooks == nil
      else:
        doAssert token.dotHooks != nil
        doAssert token.dotHooks.routine == loaded.project.internalName("arithmetic.nifty", name)
        doAssert token.dotHooks.negate ==
          (if token.text == "-": loaded.project.internalName("arithmetic.nifty", "neg") else: "")
      if name.len > 0 and token.text notin seen: seen.add token.text
    doAssert seen.len == 8
  echo "Arithmetic operator hooks preserve ordinary, compound and unary bindings"

block:
  # User identifiers can occupy several generated-name candidates in a row.
  const Occupied = ["niftyModule1_s_Value", "niftyModule1_1_s_Value",
    "niftyModule2_1_s_Value"]
  var main = "import helper\n"
  for name in Occupied: main.add "const " & name & " = 1\n"
  main.add "thread main() =\n  echo Value\n"
  let provider: ImportResolver = proc(parent, request: string, bare: bool): ImportSource =
    ImportSource(identity: "helper.nifty", source: "const Value = 7\n")
  let loaded = loadProject(main, "main.nifty", "", resolver = provider)
  let bound = loaded.project.internalName("helper.nifty", "Value")
  doAssert bound notin Occupied
  var references = 0
  for token in loaded.tokens:
    if token.sourceName == "Value":
      doAssert token.text == bound
      inc references
    elif token.sourceName in Occupied:
      doAssert token.text == token.sourceName
  doAssert references == 2 # Imported declaration and its use in main.
  echo "Generated module names avoid consecutive user-name collisions"
