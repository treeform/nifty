## Nifty — nimmy's super-static brother.
## A small systems language with Nim-flavored syntax that
## compiles to C, ARM64, AMD64, or memory64 WebAssembly.
##
## Pipeline: parser -> checker + semantics -> C, or lowering -> IR -> native.

import nifty/[common, parser, checker, codegen, report, loader, types]
import nifty/[lowering, nativeunroll, wasmfiles, interpreterruntime]
import nifty/scripting
import nifty/floatenv

export common, scripting, compileShaders

var lastExternLibs*: seq[string] ## non-libc libs of the last compile

proc checkedModule*(src, moduleName: string, dir = "",
    portableIo = false, defines: seq[string] = @[]): Module =
  ## Checks imports and prepares shared semantics before backend selection.
  scopeFloats()
  result = parse(loadTokens(src, moduleName, dir, portableIo, defines = defines),
    keepGoing = true)
  check(result)

proc compileToC*(src: string, moduleName: string, dir = "",
    optimization = SpeedOptimization, defines: seq[string] = @[]): string =
  ## Compile nifty source text (plus its imports) to a C translation unit.
  var m = checkedModule(src, moduleName, dir, defines = defines)
  if optimization == SpeedOptimization:
    m = unrollNative(m, foldProven = true)
  lastExternLibs = @[]
  for lib in m.externLibs:
    if lib notin ["libc", "nifty"]:
      lastExternLibs.add lib
  generate(m, moduleName)

proc reportFor*(src: string, moduleName: string, dir = "",
    optimization = SpeedOptimization, defines: seq[string] = @[]): string =
  ## Report static storage and distinguish runtime heap and work costs.
  var m = checkedModule(src, moduleName, dir, defines = defines)
  if optimization == SpeedOptimization:
    m = unrollNative(m)
  buildReport(m, moduleName)

proc compileToWasm*(src: string, moduleName = "input", dir = "",
    optimization = SpeedOptimization, defines: seq[string] = @[]): string =
  ## Compiles checked source to a complete memory64 module without tools.
  var checked = checkedModule(src, moduleName, dir, portableIo = true,
    defines = defines)
  if optimization == SpeedOptimization:
    checked = unrollNative(checked, foldProven = true)
  buildWasmProgram(lowerNative(checked, moduleName, portableIo = true,
    optSpeed = optimization == SpeedOptimization), optimization).bytes

proc interpretSource*(src: string, moduleName = "input", dir = "",
    optimization = SpeedOptimization) =
  ## Checks and interprets source using the optimized native IR pipeline.
  var checked = checkedModule(src, moduleName, dir)
  if optimization == SpeedOptimization:
    checked = unrollNative(checked, foldProven = true)
  runInterpreted(lowerNative(checked, moduleName,
    optSpeed = optimization == SpeedOptimization), optimization)

when isMainModule:
  import std/[os, osproc, strutils]
  import nifty/[nativeruntime, nativereports, ctoolchains]

  resetFloatMode()
  try:
    if tryRunEmbedded():
      quit(0)
  except CatchableError as e:
    quit("nifty: " & e.msg, 1)

  proc fail(error: ref CatchableError) {.noreturn.} =
    ## Source errors begin with their place, so that terminals can link them.
    let source = error of NiftyError and (ref NiftyError)(error).diagnostics.len > 0
    quit((if source: "" else: "nifty: ") & error.describe, 1)

  const usage = """
nifty - a checked language with C, ARM64, AMD64, and WASM64 backends

usage:
  nifty [run] file.nifty [options]   build and, if there are no errors, run (default)
  nifty build file.nifty [options]   build only
  nifty interpret file.nifty [options]  interpret optimized IR directly
  nifty report file.nifty          backend report (static RAM, heap, ops)

options:
  --offline                       use cached URL imports without network access
  --update-imports                refresh URL imports and update nifty.lock
  --backend:c|arm64|amd64|wasm64|interp  backend (interpreter aliases interp)
  --opt:none|speed                AST and IR optimization (default: speed)
  -d:name                         define a compile-time symbol for when defined(name)
  -o path                         output path
  --emit-c                        write reference C from the checked AST
  --emit-ir                       write selected native IR without running
  --emit-native                   write a native image without running
  --emit-wasm                     write a memory64 module without running
"""
  var cmd = "run"
  var sawCmd = false
  var srcPath = ""
  var outPath = ""
  var emission = ""
  var backend = when defined(arm64): "arm64" else: "amd64"
  var optimization = SpeedOptimization
  var defines: seq[string]
  let params = commandLineParams()
  var i = 0
  while i < params.len:
    let a = params[i]
    case a
    of "run", "build", "report", "interpret":
      if sawCmd or srcPath.len > 0: quit(usage, 1)
      cmd = a
      sawCmd = true
    of "-o":
      inc i
      if i >= params.len: quit(usage, 1)
      outPath = params[i]
    of "--emit-c", "-c", "--emit-ir", "--emit-native", "--emit-wasm":
      if emission.len > 0:
        quit("nifty: choose one output format", 1)
      emission = if a == "-c": "--emit-c" else: a
    of "--backend":
      inc i
      if i >= params.len: quit(usage, 1)
      backend = params[i]
    of "-h", "--help":
      echo usage
      quit(0)
    of "--offline":
      putEnv("NIFTY_OFFLINE", "1")
    of "--update-imports":
      putEnv("NIFTY_UPDATE_IMPORTS", "1")
    else:
      if a.startsWith("--backend:") or a.startsWith("--backend="):
        backend = a[10 .. ^1]
      elif a.startsWith("--opt:") or a.startsWith("--opt="):
        case a[6 .. ^1]
        of "none": optimization = NoOptimization
        of "speed": optimization = SpeedOptimization
        else: quit("nifty: unknown optimization " & a[6 .. ^1], 1)
      elif a.startsWith("-d:") or a.startsWith("-d="):
        let name = a[3 .. ^1]
        if name.len == 0: quit("nifty: -d requires a symbol name", 1)
        defines.add name
      elif a.startsWith("--define:") or a.startsWith("--define="):
        let name = a[9 .. ^1]
        if name.len == 0: quit("nifty: --define requires a symbol name", 1)
        defines.add name
      elif a.startsWith("-"):
        quit("nifty: unknown option " & a, 1)
      else:
        if srcPath.len > 0: quit(usage, 1)
        srcPath = a
    inc i
  if srcPath == "":
    quit(usage, 1)
  if backend == "wasm":
    backend = "wasm64"
  if cmd == "interpret" or backend in ["interpret", "interpreter"]:
    backend = "interp"
  if backend == "interp":
    if cmd == "build" or outPath.len > 0 or
        emission in ["--emit-c", "--emit-native", "--emit-wasm"]:
      quit("nifty: interpreter runs IR directly; use interpret without build, -o, or binary emission", 1)
  if backend notin ["c", "arm64", "amd64", "wasm64", "interp"]:
    quit("nifty: unknown backend " & backend, 1)
  if emission == "--emit-c":
    backend = "c"
  elif emission == "--emit-wasm":
    backend = "wasm64"
  if backend == "c" and emission in ["--emit-ir", "--emit-native"]:
    quit("nifty: select arm64 or amd64 for native output", 1)
  if backend == "wasm64" and emission == "--emit-native":
    quit("nifty: wasm64 uses --emit-wasm; --emit-native requires arm64 or amd64", 1)
  let modName = srcPath # complete path: errors are openable as printed
  if cmd == "report":
    try:
      let source = readFile(srcPath)
      if backend == "c":
        stdout.write reportFor(source, modName, srcPath.parentDir, optimization,
          defines = defines)
      else:
        var checked = checkedModule(source, modName, srcPath.parentDir,
          portableIo = backend == "wasm64", defines = defines)
        if optimization == SpeedOptimization:
          checked = unrollNative(checked)
        let plan = lowerNative(checked, modName, portableIo = backend == "wasm64")
        if backend == "interp":
          stdout.write interpreterReport(plan, modName, optimization)
        elif backend == "wasm64":
          stdout.write wasmReport(buildWasmProgram(plan, optimization), modName)
        else:
          let target = if backend == "arm64": Arm64Target else: Amd64Target
          let program = buildNativeProgram(plan, target,
            optimization = optimization)
          stdout.write nativeReport(program.plan, program.image, modName, checked)
    except CatchableError as e:
      fail(e)
    quit(0)
  let base = srcPath.changeFileExt("")
  let selected = if outPath.len > 0: outPath
    elif backend == "wasm64": base & ".wasm"
    else: base
  let bin = when defined(windows):
      if backend != "wasm64" and selected.splitFile.ext.len == 0:
        selected & ".exe"
      else: selected
    else: selected
  try:
    let source = readFile(srcPath)
    if backend == "wasm64":
      validateWasmOutput(bin, srcPath)
    var wasmMultiThread = false
    if backend == "c":
      let cCode = compileToC(source, modName, srcPath.parentDir, optimization,
        defines = defines)
      let cPath = if emission == "--emit-c" and outPath.len > 0:
          outPath
        elif outPath.len > 0:
          outPath.changeFileExt("") & ".c"
        else: base & ".c"
      writeFile(cPath, cCode)
      if emission == "--emit-c":
        echo cPath
        quit(0)
      if execShellCmd(cCompileCommand(cPath, bin, lastExternLibs)) != 0:
        quit("nifty: C compilation failed", 1)
    else:
      var checked = checkedModule(source, modName, srcPath.parentDir,
        portableIo = backend == "wasm64", defines = defines)
      if optimization == SpeedOptimization:
        checked = unrollNative(checked, foldProven = true)
      let plan = lowerNative(checked, modName, portableIo = backend == "wasm64",
        optSpeed = optimization == SpeedOptimization)
      if backend == "interp":
        if emission == "--emit-ir":
          stdout.write optimizeNative(plan, optimization).module.dumpModule()
        else:
          runInterpreted(plan, optimization)
        quit(0)
      if emission == "--emit-ir":
        let path = if outPath.len > 0: outPath else: base & ".ir"
        if backend == "wasm64":
          validateWasmOutput(path, srcPath)
        let optimized = if backend == "wasm64":
            optimizeWasm(plan, optimization)
          else:
            optimizeNative(plan, optimization,
              fastMultiplyHigh = backend in ["arm64", "amd64"],
              directArm64Sqrt = backend == "arm64")
        writeFile(path, optimized.module.dumpModule())
        echo path
        quit(0)
      if backend == "wasm64":
        let program = buildWasmProgram(plan, optimization)
        wasmMultiThread = program.multiThread
        writeWasmFile(program, bin, srcPath)
        if emission == "--emit-wasm":
          echo bin
          quit(0)
      else:
        let target = if backend == "arm64": Arm64Target else: Amd64Target
        let program = buildNativeProgram(plan, target,
          optimization = optimization)
        if emission == "--emit-native":
          let path = if outPath.len > 0: outPath else: base & ".niftybin"
          writeNativeFile(program, path)
          echo path
          quit(0)
        let hostNative = when defined(arm64): backend == "arm64"
          elif defined(amd64): backend == "amd64"
          else: false
        if cmd == "run" and hostNative and outPath.len == 0:
          runNative(program)
          quit(0)
        writeStandalone(program, bin)
    echo "built ", bin
    if cmd == "run":
      let exe = bin.absolutePath()
      if backend == "wasm64":
        if wasmMultiThread:
          let node = getEnv("NIFTY_NODE", findExe("node"))
          let runner = currentSourcePath().parentDir.parentDir / "tools/wasm/run.mjs"
          if node.len == 0 or not fileExists(runner):
            quit("nifty: running multi-threaded wasm64 requires Node.js " &
              "(set NIFTY_NODE) and tools/wasm/run.mjs", 1)
          let child = startProcess(node, args = @[runner, exe],
            options = {poParentStreams})
          let status = child.waitForExit()
          child.close()
          quit(status)
        let engine = getEnv("NIFTY_WASMTIME", findExe("wasmtime"))
        if engine.len == 0:
          quit("nifty: running wasm64 requires Wasmtime; set NIFTY_WASMTIME " &
            "or run the module with tools/wasm/run.mjs", 1)
        let child = startProcess(engine, args = @[exe],
          options = {poParentStreams})
        let status = child.waitForExit()
        child.close()
        quit(status)
      when defined(macosx) and defined(arm64):
        if backend == "amd64":
          quit(execShellCmd("/usr/bin/arch -x86_64 " & quoteShell(exe)))
      when defined(windows):
        let child = startProcess(exe, options = {poParentStreams})
        let status = child.waitForExit()
        child.close()
        quit(status)
      else:
        quit(execShellCmd(quoteShell(exe)))
  except CatchableError as e:
    fail(e)
