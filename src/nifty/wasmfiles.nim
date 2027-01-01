## Builds and publishes memory64 modules from the shared checked IR.
import std/[os, strutils, tempfiles]
import common, types, nativeplans, nativeoptimizations,
  wasmmetadata, wasmexterns, wasmtemplates
import backend/[irs, irwasms, wasmmodules]

export nativeplans, nativeoptimizations

const WasmStackBytes* = 4 * 1024 * 1024

type WasmProgram* = object
  plan*: NativePlan
  bytes*: string
  codeBytes*: int
  multiThread*: bool

proc isMultiThreadPlan*(plan: NativePlan): bool =
  plan.threads.len > 1 or
    (plan.threads.len == 1 and plan.threads[0].count > 1) or
    plan.channelOffsets.len > 0

proc validateWasmPlan(plan: NativePlan): seq[int] =
  ## Validates all thread entry functions for single- or multi-threaded WASM64.
  if plan.threads.len == 0:
    raise newException(NiftyError, "wasm64 requires at least one thread")
  var totalInstances = 0
  for thread in plan.threads:
    if thread.functionIndex <= 0 or thread.functionIndex >= plan.module.functions.len:
      raise newException(NiftyError, "wasm64 has an invalid thread entry")
    if thread.functionIndex notin result:
      result.add(thread.functionIndex)
    totalInstances += thread.count
  if totalInstances > 256:
    raise newException(NiftyError, "wasm64 supports at most 256 thread instances")
  if plan.hosts.len != plan.module.hosts.len:
    raise newException(NiftyError, "wasm64 host metadata does not match IR")

proc wasmContainer(host: NativeHost, layouts: seq[NativeLayout]): WasmContainer =
  ## Called only after metadata validation. Inline the common operations
  ## whose exact byte semantics follow from the receiver and argument types.
  if host.kind != ContainerHost:
    return
  let layout = layouts[host.receiverType]
  if not layout.dynamic or layout.optional:
    return
  let op = hostOperation(host.operation)
  if op == ClearOperation and host.paramTypes.len == 0 and
      (layout.kind == StringType or not layouts[layout.elem].owned):
    return WasmContainer(kind: ClearLength)
  # Lowering already handles non-owning appends and pops directly. Only
  # ownership transfers can bypass dispatch here, never a deep copy.
  if layout.kind != SeqType:
    return
  let element = layouts[layout.elem]
  if not element.owned or element.bytes <= 0:
    return
  if op == PopOperation and host.paramTypes.len == 0 and host.resultType == layout.elem:
    result = WasmContainer(kind: PopOwned, elementBytes: element.bytes)
  elif op == PushMoveOperation and host.paramTypes.len == 1 and
      host.paramTypes[0] == layout.elem and host.paramOffsets[0] == 0 and
      host.resultType >= 0 and layouts[host.resultType].kind == BoolType and
      layouts[host.resultType].bytes == 1:
    result = WasmContainer(kind: MoveOwned, elementBytes: element.bytes)

proc buildWasmProgram*(plan: NativePlan,
    optimization = SpeedOptimization): WasmProgram =
  ## Emits memory64 instructions with the precompiled portable runtime.
  let entries = validateWasmPlan(plan)
  let mt = isMultiThreadPlan(plan)
  result.multiThread = mt
  result.plan = optimizeNative(plan, optimization, specializeMath = false)
  var
    symbols: seq[string]
    containers: seq[WasmContainer]
  for i, host in result.plan.hosts:
    case host.kind
    of ContainerHost, LockHost:
      symbols.add("nifty_dispatch")
    of ExternHost:
      symbols.add(wasmExternSymbol(host,
        result.plan.module.hosts[i].signature))
    of EmbeddedHost:
      raise newException(NiftyError, "embedding callbacks require a scripting runtime")
    of ReservedHost:
      raise newException(NiftyError, "wasm64 unsupported legacy host service")
  let metadata = serializeWasmMetadata(result.plan)
  if optimization == SpeedOptimization and not mt:
    for host in result.plan.hosts:
      containers.add(wasmContainer(host, result.plan.layouts))
  let
    runtime = parseModule(if mt: wasmRuntimeMt() else: wasmRuntime())
    image = emitWasmIr(result.plan.module, runtime, entries[0], symbols,
      stackBytes = WasmStackBytes, entryFunctions = entries, containers = containers)
  result.bytes = filledModule(runtime, image.bodies, metadata,
    image.types, image.indirectTypes, tableEntries = image.offsets.len)
  result.codeBytes = image.codeBytes

when not defined(windows):
  proc renameFile(source, destination: cstring): cint
      {.importc: "rename", header: "<stdio.h>".}
    ## Atomically replaces a completed output on its destination filesystem.

proc validateWasmOutput*(path, source: string) =
  ## Preserves source files even when the destination aliases through a link.
  if path.len == 0:
    raise newException(NiftyError, "wasm64 output path is empty")
  if source.len == 0:
    return
  let
    output = path.absolutePath().normalizedPath()
    input = source.absolutePath().normalizedPath()
  if output == input or
      (fileExists(output) and fileExists(input) and sameFile(output, input)):
    raise newException(NiftyError, "wasm64 output would replace its source")

proc writeWasmFile*(program: WasmProgram, path: string, source = "") =
  ## Publishes complete bytes without invoking a compiler or linker.
  validateWasmOutput(path, source)
  if program.bytes.len < 8 or program.bytes[0 .. 7] != "\0asm\x01\0\0\0":
    raise newException(NiftyError, "wasm64 module header is invalid")
  var directory = ""
  try:
    let output = path.absolutePath()
    if dirExists(output):
      raise newException(NiftyError, "wasm64 output path is a directory")
    directory = createTempDir("nifty-wasm-", "", output.parentDir)
    let temporary = directory / "program.wasm"
    writeFile(temporary, program.bytes)
    when defined(windows):
      moveFile(temporary, output)
    else:
      if renameFile(temporary.cstring, output.cstring) != 0:
        raise newException(NiftyError,
          "cannot publish wasm64 module: " & osErrorMsg(osLastError()))
  except OSError, IOError, ValueError:
    raise newException(NiftyError,
      "cannot write wasm64 module: " & getCurrentExceptionMsg())
  finally:
    if directory.len > 0:
      removeDir(directory)

proc wasmReport*(program: WasmProgram, source: string): string =
  ## Distinguishes generated code and reserved storage from dynamic heap use.
  let thread = program.plan.threads[0]
  result = [
    "nifty wasm64 report: " & source,
    "  complete module: " & $program.bytes.len & " bytes",
    "  compiled script code: " & $program.codeBytes & " bytes",
    "  global storage: " & $program.plan.globalBytes & " bytes",
    "  thread arena: " & $thread.arenaBytes & " bytes",
    "  reserved linear stack: " & $WasmStackBytes & " bytes",
    "  owned globals: " & $program.plan.ownedGlobals.len,
    "  owned payloads grow dynamically; no static heap bound inferred",
    "  engine stack and runtime allocator overhead are separate"
  ].join("\n") & "\n"
