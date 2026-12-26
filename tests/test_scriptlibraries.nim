## Audits the standard library that sandboxed scripts may import.
import std/[os, strutils, unittest]
import ../src/nifty/[common, hotreload, lexer, scriptlibraries, scripting]
import ../src/nifty/backend/memories

const Backends = when Arm64Supported: @[InterpretScript, Arm64Script]
  elif NativeSupported: @[InterpretScript, Amd64Script]
  else: @[InterpretScript]

proc output(source: string, host: Host, backend: ScriptBackend): string =
  var text = ""
  discard initRuntime(compile(source, host, backend = backend)).run(
    proc(part: string) = text.add part)
  text

proc needsForeignCode(path: string): bool =
  ## Reads the sources: does this module, or anything it imports, use extern?
  var tokens: seq[Token]
  for name, source in libraryModules():
    if name == path: tokens = tokenize(source)
  doAssert tokens.len > 0, path
  for i, token in tokens:
    if token.kind != IdentToken: continue
    if token.text == "extern": return true
    if token.text == "import" and (i == 0 or tokens[i - 1].kind == NewlineToken):
      var request = tokens[i + 1].text
      if tokens[i + 1].kind == IdentToken:
        if tokens[i + 2].text == "/": request.add "/" & tokens[i + 3].text
        if needsForeignCode(libraryPath(request)): return true
      else:
        let target = normalizedPath(path[0 .. path.rfind('/')] & request)
        if needsForeignCode(target.replace(DirSep, '/')): return true

suite "Sandboxed standard library":
  test "foreign code decides what a script may import, not a list of names":
    let host = initHost(allowImports = true)
    var allowed, blocked = 0
    for path, _ in libraryModules():
      let name = path.changeFileExt("")["nifty/".len .. ^1]
      let source = "import " & name & " as tested\nthread main() =\n  echo 1\n"
      for backend in Backends:
        checkpoint name
        if path.needsForeignCode:
          inc blocked
          try:
            discard compile(source, host, backend = backend)
            fail()
          except ScriptError as error:
            check "externs are disabled for scripts" in error.msg
            check "nifty/core/" in error.msg # Names the library source line.
        else:
          inc allowed
          check output(source, host, backend) == "1\n"
    check allowed > 0 and blocked > 0

  test "a host must allow each foreign routine, also inside the library":
    # Enabling externs grants nothing by itself.
    let host = initHost(allowImports = true, allowExterns = true)
    for name in ["io", "net", "time"]:
      try:
        discard compile("import " & name & "\nthread main() =\n  echo 1\n", host)
        fail()
      except ScriptError as error:
        check "FFI is disabled for scripts" in error.msg

  test "imports never reach the disk":
    let host = initHost(allowImports = true)
    for request in ["core/../core/math", "nifty/core/math", "missing",
        "\"core/math.nifty\"", "\"../core/math.nifty\"",
        "\"nifty/core/math.nifty\"", "\"C:/p/nifty/core/math.nifty\""]:
      checkpoint request
      expect NiftyError:
        discard compile("import " & request & " as tested\nthread main() =\n  echo 1\n", host)

  test "a host without imports offers no library":
    try:
      discard compile("import math\nthread main() =\n  echo 1\n")
      fail()
    except ScriptError as error:
      check "imports are disabled" in error.msg

  test "a game module wins by name but cannot replace library internals":
    var host = initHost(allowImports = true)
    host.addModule("math", "func gcd(a: int, b: int): int =\n  discard a\n  discard b\n  return 77\n")
    for path in ["jsontypes", "lib/jsontypes.nifty", "nifty/lib/jsontypes.nifty",
        "nifty/lib/json.nifty"]:
      host.addModule(path, "const Broken = 1\n")
    for backend in Backends:
      check output("import math\nthread main() =\n  echo math.gcd(4, 6)\n",
        host, backend) == "77\n"
      check output("import core/math as m\nimport core/json as j\n" &
        "thread main() =\n  echo m.gcd(4, 6)\n  var error: j.JsonError\n" &
        "  let node = j.parseOwned(\"[1]\", error)\n  echo node.ok\n",
        host, backend) == "2\ntrue\n"

  test "hot reload resolves the same library":
    let store = newMemoryFileStore()
    store.setFile("main.nifty", "import bits\nthread main() =\n  echo bits.popcount32(7)\n")
    let hot = initHotProgram("main.nifty", store.provider(), backend = Backends[^1])
    let runtime = initRuntime(hot.program)
    var text = ""
    let print = proc(part: string) = text.add part
    discard runtime.run(print)
    store.setFile("main.nifty", "import bits\nthread main() =\n  echo bits.popcount32(3)\n")
    check hot.checkForChanges().changedFiles == 1
    discard hot.syncRuntime(runtime)
    runtime.restart()
    discard runtime.run(print)
    check text == "3\n2\n"
    store.setFile("main.nifty", "import os\nthread main() =\n  echo 1\n")
    expect NiftyError: discard hot.checkForChanges()
