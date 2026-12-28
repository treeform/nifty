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
    "shared.nifty": "\r\nconst Values = [\r\n  4,\r\n  7\r\n]\r\n",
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
