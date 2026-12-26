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

suite "Sandboxed standard library":
  test "no module can reach foreign code or a module outside the list":
    for path, source in libraryModules():
      let tokens = tokenize(source)
      for i, token in tokens:
        checkpoint path
        check token.kind != IdentToken or token.text != "extern"
        if token.kind == IdentToken and token.text == "import" and
            (i == 0 or tokens[i - 1].kind == NewlineToken):
          let request = tokens[i + 1].text
          let folder = path[0 .. path.rfind('/')]
          let target = normalizedPath(folder & request.changeFileExt("nifty"))
            .replace(DirSep, '/')
          check target.isLibraryPath

  test "every module compiles and runs on each backend":
    let host = initHost(allowImports = true)
    for path, _ in libraryModules():
      let name = path.changeFileExt("")["nifty/".len .. ^1]
      let source = "import " & name & " as tested\nthread main() =\n  echo 1\n"
      for backend in Backends:
        checkpoint name
        check output(source, host, backend) == "1\n"

  test "modules with system access stay unavailable":
    let host = initHost(allowImports = true)
    for request in ["io", "os", "net", "http", "request", "time", "console",
        "_console", "_echo", "_io_platform", "_io_windows", "_io_posix",
        "core/io", "core/os", "core/net", "core/time", "core/_console",
        "core/../core/io", "nifty/core/os",
        "\"core/io.nifty\"", "\"../core/io.nifty\"", "\"nifty/core/os.nifty\"",
        "\"nifty/core/math.nifty\"", "\"C:/p/nifty/core/io.nifty\""]:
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
    host.addModule("math", "func gcd(a: int, b: int): int =\n  return 77\n")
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
