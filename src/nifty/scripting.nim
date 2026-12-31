## Capability-based embedding of checked Nifty source in a Nim application.
## No filesystem, network, native library loading, or OS workers are implicit.
import std/[algorithm, sequtils, tables, sets, strutils]
import common, diagnostics, lexer, loader, parser, checker, types, lowering, nativefiles,
  nativecontainers, nativeplans, interpreterffi,
  scriptlibraries
import backend/[irs, context, irinterpreters, memories]
import floatenv

when NativeSupported:
  import backend/[engine, ircache]
  import scriptnativeir, scriptnativechecks, threadstacks
  export ircache

export ExecutionLimitError, IrType
export ShaderSource, ShaderStage, stopCompiling, Diagnostic, describe

const MaxScriptModules* = 160 ## Distinct imported script modules, excluding the entry point and host prelude.

type
  ScriptError* = object of NiftyError
  ScriptBackend* = enum
    InterpretScript, AutoScript, Arm64Script, Amd64Script
  ValueKind* = enum
    VoidValue, IntValue, FloatValue, BoolValue, StringValue
  Value* = object
    case kind*: ValueKind
    of IntValue: integer*: int64
    of FloatValue: number*: float64
    of BoolValue: boolean*: bool
    of StringValue: text*: string
    of VoidValue: discard
  HostProc* = proc(args: openArray[Value]): Value {.closure.}
  IntHostProc* = proc(args: openArray[int64]): int64 {.closure.}
  Int32HostProc* = proc(args: openArray[int32]): int32 {.closure.}
  PrintProc* = proc(text: string) {.closure.}
  Limits* = object
    maxSourceBytes*, maxMemoryBytes*, maxOutputBytes*: int64
    maxWork*: int64 ## Compatibility only; execution work is no longer counted or limited.
    maxCallDepth*, maxAllocations*, maxSyntaxDepth*, maxCodeInstructions*: int
    maxTokens*, maxGlobals*, maxRoutines*, maxTypes*, maxConsts*: int
  HostFunction = object
    name: string
    parameters: seq[ValueKind]
    returns: ValueKind
    callback: HostProc
    integer: IntHostProc
    integer32: Int32HostProc
    query: bool
    scalars: bool
  HostData = object
    name: string
    value: Value
  UnsafeFfi = object
    library, symbol: string
    address: pointer
    parameters: seq[IrType]
    returns: seq[IrType]
  Host* = object
    functions: seq[HostFunction]
    data: seq[HostData]
    modules: Table[string, string]
    foreign: seq[UnsafeFfi]
    allowImports, allowExterns: bool
    defines: seq[string]
  Global = object
    offset, layout: int
    readonly: bool
  Input = object
    storage: Global
    stringSlot: int
  Program* = ref object
    shaders*: seq[ShaderSource]
    plan: NativePlan
    interpreter: IrInterpreterPlan
    host: Host
    hostCallbacks: seq[int]
    hostOperations: seq[HostOperation]
    globals: Table[string, Global]
    inputs: Table[string, int]
    inputSlots: seq[Input]
    stringInputs: seq[int]
    resetRanges: seq[tuple[offset, bytes: int]]
    limits: Limits
    executionBackend: ScriptBackend
    when NativeSupported:
      nativeCode: CodeBuffer
      nativeEntry: proc(context, arguments, output, arena: pointer) {.cdecl.}
      nativeFrameBytes: int64 ## Logical memory of the deepest call chain.
      nativeStackBytes: int64 ## Machine stack of the deepest call chain.
      nativeGuarded: bool ## Routines check the call-depth and memory limits.
      requiresNative: bool
  Allocation = object
    address: pointer
    bytes: int64
  MemoryPool = object
    allocations: seq[Allocation]
    touchedSlots: int
    budget: ptr ExecutionBudget
    liveBytes: int64
    failed: bool
  RunStats* = object
    peakMemoryBytes*, outputBytes*: int64
    work*: int64 ## Compatibility only; always zero.
  Runtime* = ref object
    program: Program
    host: Host
    budget: ExecutionBudget
    pool: MemoryPool
    globals, arena: seq[byte]
    inputStrings: seq[string]
    prefix: RuntimeContext
    foreign: seq[ForeignCall]
    running, failed, finished: bool
    outputBytes: int64
    print: PrintProc
    when NativeSupported:
      nativeContext: ScriptNativeContext
      nativeHosts: seq[pointer]
      nativeError: ref Exception

proc backend*(program: Program): ScriptBackend =
  program.executionBackend

proc backend*(runtime: Runtime): ScriptBackend =
  runtime.program.backend()

proc fixedRuntimeBytes(plan: NativePlan, limits: Limits): int64 =
  int64(plan.globalBytes) + int64(plan.threads[0].arenaBytes) +
    int64(limits.maxAllocations) * 16 + 1056

proc defaultLimits*(): Limits =
  Limits(maxSourceBytes: 1024 * 1024,
    maxMemoryBytes: 64 * 1024 * 1024, maxOutputBytes: 1024 * 1024,
    maxCallDepth: 64, maxAllocations: 4096, maxSyntaxDepth: 64,
    maxCodeInstructions: 200_000, maxTokens: 250_000, maxGlobals: 10_000,
    maxRoutines: 10_000, maxTypes: 10_000, maxConsts: 12_500)

proc value*(number: SomeInteger): Value =
  Value(kind: IntValue, integer: int64(number))
proc value*(number: SomeFloat): Value =
  when number is float32:
    scopeFloats()
    result = Value(kind: FloatValue, number: canonicalFloat(float64(number)))
  else:
    result = Value(kind: FloatValue, number: canonicalFloat(number))
proc value*(boolean: bool): Value = Value(kind: BoolValue, boolean: boolean)
proc value*(text: string): Value = Value(kind: StringValue, text: text)
proc asInt*(v: Value): int64 =
  if v.kind != IntValue: raise newException(ScriptError, "expected an integer")
  v.integer
proc asFloat*(v: Value): float64 =
  if v.kind != FloatValue: raise newException(ScriptError, "expected a float")
  v.number
proc asBool*(v: Value): bool =
  if v.kind != BoolValue: raise newException(ScriptError, "expected a bool")
  v.boolean
proc asString*(v: Value): string =
  if v.kind != StringValue: raise newException(ScriptError, "expected a string")
  v.text

proc fail(message: string) {.noreturn.} = raise newException(ScriptError, message)

proc validate(limits: Limits) =
  if limits.maxSourceBytes <= 0 or limits.maxSourceBytes > 16 * 1024 * 1024 or
      limits.maxMemoryBytes <= 0 or
      limits.maxMemoryBytes > 1024 * 1024 * 1024 or
      limits.maxOutputBytes < 0 or limits.maxCallDepth <= 0 or
      limits.maxCallDepth > 1024 or limits.maxAllocations <= 0 or
      limits.maxAllocations > 65536 or limits.maxSyntaxDepth <= 0 or
      limits.maxSyntaxDepth > 128 or limits.maxCodeInstructions <= 0 or
      limits.maxTokens <= 0 or limits.maxTokens > 4_000_000 or
      limits.maxGlobals <= 0 or limits.maxGlobals > 100_000 or
      limits.maxRoutines <= 0 or limits.maxRoutines > 100_000 or
      limits.maxTypes <= 0 or limits.maxTypes > 100_000 or
      limits.maxConsts <= 0 or limits.maxConsts > 100_000:
    fail("invalid scripting limits")

proc validName(name: string) =
  if name.len == 0 or not (name[0].isAlphaAscii or name[0] == '_'):
    fail("invalid host name: " & name)
  for c in name:
    if not (c.isAlphaNumeric or c == '_'): fail("invalid host name: " & name)
  if name in ["const", "var", "let", "type", "opaque", "object", "enum", "case", "of",
      "extern",
      "func", "proc", "thread", "return", "break", "echo", "discard", "if",
      "elif", "else", "while", "for", "in", "loop", "block", "with", "and",
      "or", "not", "true", "false", "none", "host", "import", "as", "int",
      "bool", "string", "float64", "seq", "array", "table", "set"]:
    fail("reserved host name: " & name)

proc ensureFree(host: Host, name: string) =
  validName(name)
  for f in host.functions:
    if f.name == name: fail("duplicate host name: " & name)
  for d in host.data:
    if d.name == name: fail("duplicate host name: " & name)

proc initHost*(allowImports = false, allowExterns = false, defines: seq[string] = @[]): Host =
  ## Creates an isolated host. Imports and externs are off by default.
  Host(allowImports: allowImports, allowExterns: allowExterns, defines: defines)

proc hostDefines*(host: Host): seq[string] = host.defines

proc addData*(host: var Host, name: string, v: Value) =
  host.ensureFree(name)
  if v.kind == VoidValue: fail("host data cannot be void")
  host.data.add(HostData(name: name, value: v))

proc addData*(host: var Host, name: string, v: SomeInteger) = host.addData(name, value(v))
proc addData*(host: var Host, name: string, v: SomeFloat) = host.addData(name, value(v))
proc addData*(host: var Host, name: string, v: bool) = host.addData(name, value(v))
proc addData*(host: var Host, name, v: string) = host.addData(name, value(v))

const MaxHostArguments = 64

proc addCallable(host: var Host, entry: sink HostFunction) =
  host.ensureFree(entry.name)
  if (entry.callback == nil and entry.integer == nil and entry.integer32 == nil) or
      entry.parameters.len > MaxHostArguments:
    fail("invalid host callback")
  for kind in entry.parameters:
    if kind == VoidValue: fail("host parameters cannot be void")
  let scalars = entry.returns != StringValue and
    entry.parameters.allIt(it != StringValue)
  host.functions.add(entry)
  host.functions[^1].scalars = scalars

proc addFunction*(host: var Host, name: string, parameters: openArray[ValueKind],
    returns: ValueKind, callback: HostProc, workUnits = 1'i64) =
  ## workUnits is accepted for compatibility and ignored.
  host.addCallable(HostFunction(name: name, parameters: @parameters, returns: returns,
    callback: callback))

proc addQuery*(host: var Host, name: string, parameters: openArray[ValueKind],
    returns: ValueKind, callback: HostProc, workUnits = 1'i64) =
  host.addCallable(HostFunction(name: name, parameters: @parameters, returns: returns,
    callback: callback, query: true))

proc integerParameters(arity: int): seq[ValueKind] =
  if arity notin 0 .. MaxHostArguments: fail("invalid host arity")
  result = newSeq[ValueKind](arity)
  for p in result.mitems: p = IntValue

proc addFunction*(host: var Host, name: string, arity: int,
    callback: IntHostProc, workUnits = 1'i64) =
  host.addCallable(HostFunction(name: name, parameters: integerParameters(arity),
    returns: IntValue, integer: callback))

proc addQuery*(host: var Host, name: string, arity: int,
    callback: IntHostProc, workUnits = 1'i64) =
  host.addCallable(HostFunction(name: name, parameters: integerParameters(arity),
    returns: IntValue, integer: callback, query: true))

proc addInt32Function*(host: var Host, name: string, arity: int,
    callback: Int32HostProc, workUnits = 1'i64) =
  ## Exposes an integer callback. Arguments outside int32 raise ScriptError
  ## before the callback runs. The script signature still uses Nifty int.
  host.addCallable(HostFunction(name: name, parameters: integerParameters(arity),
    returns: IntValue, integer32: callback))

proc modulePath(parent, request: string, bare: bool): string =
  ## Virtual POSIX paths; never consult the filesystem or environment.
  var path = request.replace('\\', '/')
  if bare: path.add ".nifty"
  if path == "host.nifty": return path
  if not path.contains("://") and not path.startsWith("/"):
    let slash = parent.rfind('/')
    if slash >= 0: path = parent[0 .. slash] & path
  var parts: seq[string]
  if path.contains("://"): return path
  for part in path.split('/'):
    if part in ["", "."]: continue
    if part == "..":
      if parts.len == 0: return ""
      parts.setLen(parts.len - 1)
    else: parts.add part
  parts.join("/")

proc addModule*(host: var Host, name, source: string) =
  ## Adds a virtual module. Requires a host created with allowImports.
  if not host.allowImports:
    fail("imports are disabled for this host: use initHost(allowImports = true)")
  let path = modulePath("", name, not name.endsWith(".nifty") and not name.contains('/'))
  if path.len == 0 or path == "host.nifty": fail("reserved or invalid module path")
  if path in host.modules: fail("duplicate host module: " & path)
  host.modules[path] = source

proc allowUnsafeFfi*(host: var Host, library, symbol: string, address: pointer,
    parameters: openArray[IrType], returns: openArray[IrType]) =
  ## Explicit escape hatch. The host resolves and keeps this address alive.
  ## This grants native code the full powers of the embedding process.
  ## Requires a host created with allowExterns.
  if not host.allowExterns:
    fail("externs are disabled for this host: use initHost(allowExterns = true)")
  if address == nil or library.len == 0 or symbol.len == 0:
    fail("unsafe FFI requires a named, non-null host-provided address")
  for previous in host.foreign:
    if previous.library == library and previous.symbol == symbol:
      fail("duplicate unsafe FFI permission")
  host.foreign.add(UnsafeFfi(library: library, symbol: symbol, address: address,
    parameters: @parameters, returns: @returns))

proc niftyType(kind: ValueKind): string =
  case kind
  of VoidValue: ""
  of IntValue: "int"
  of FloatValue: "float64"
  of BoolValue: "bool"
  of StringValue: "string"

proc prelude(host: Host): string =
  for data in host.data:
    result.add "var " & data.name & ": " & niftyType(data.value.kind) & "\n"
  for f in host.functions:
    result.add (if f.query: "func " else: "proc ") & f.name & "("
    for i, p in f.parameters:
      if i > 0: result.add ", "
      result.add "arg" & $i & ": " & niftyType(p)
    result.add ")"
    if f.returns != VoidValue: result.add ": " & niftyType(f.returns)
    result.add " =\n  discard 0\n"

const echoSource = """
proc echoStart() =
  discard 0
proc echoFinish() =
  discard 0
proc echoText(value: string) =
  discard 0
proc echoInt(value: int) =
  discard 0
proc echoChar(value: char) =
  discard 0
proc echoBool(value: bool) =
  discard 0
proc echoFloat(value: float64) =
  discard 0
"""

proc validateScriptTokens*(source: string, limits: Limits,
    filename: string): seq[Token] =
  ## Checks source limits and returns the validated, file-local tokens.
  if int64(source.len) > limits.maxSourceBytes: fail("script source limit exceeded")
  # Source positions encode file identity in the high digits. Do not allow
  # a long file to impersonate the trusted host module's source positions.
  if source.count('\n') + source.count('\r') >= fileLineBase - 2:
    fail("script source line limit exceeded")
  let previousFiles = srcFiles
  let previousNames = symbolNames
  srcFiles = @[filename]
  symbolNames = initTable[string, string]()
  defer:
    srcFiles = previousFiles
    symbolNames = previousNames
  var depth, expressionDepth, lineTokens: int
  var literalBrackets: seq[bool] # Whether each open bracket is a '['.
  var signature = false
  let tokens = lexer.tokenize(source)
  if tokens.len > limits.maxTokens: fail("script token limit exceeded")
  for i, token in tokens:
    case token.kind
    of IndentToken:
      inc depth
      if depth > limits.maxSyntaxDepth: fail("script syntax depth limit exceeded")
    of DedentToken: dec depth
    of NewlineToken:
      signature = false
      lineTokens = 0
    else:
      # A shader may declare dozens of independent uniforms in one signature.
      # Keep the expression limit per parameter, including its nested types.
      if lineTokens == 0 and token.kind == IdentToken and token.text == "proc" and
          i + 2 < tokens.len and tokens[i+1].text in ["vertex", "fragment", "compute"] and
          tokens[i+2].text == "(":
        signature = true
      if signature and expressionDepth == 1:
        if token.text == ",": lineTokens = 0
        elif token.text == ")": signature = false
      inc lineTokens
      if lineTokens > 256: fail("script expression size limit exceeded")
      # Array elements are separate expressions, so tables can have many rows.
      if token.text == "," and literalBrackets.len > 0 and literalBrackets[^1]:
        lineTokens = 0
      if token.text in ["(", "["]:
        literalBrackets.add token.text == "["
        inc expressionDepth
        if expressionDepth > limits.maxSyntaxDepth: fail("script syntax depth limit exceeded")
      elif token.text in [")", "]"]:
        dec expressionDepth
        if literalBrackets.len > 0: discard literalBrackets.pop()
  result = tokens

proc checkSource(source: string, limits: Limits, filename: string): int =
  validateScriptTokens(source, limits, filename).len

proc scriptEntryTokens*(tokens: sink seq[Token]): seq[Token] =
  ## Match the source with its synthetic host import. The loader subtracts
  ## that prefix line again when binding source positions for diagnostics.
  var prefix = lexer.tokenize("import host\n")
  let count = prefix.len - 1 # Discard the prefix's EOF, retaining the script's.
  result = tokens
  let originalLen = result.len
  result.setLen(originalLen + count)
  for i in countdown(originalLen - 1, 0):
    result[i + count] = move(result[i])
    inc result[i + count].line
  for i in 0 ..< count:
    result[i] = move(prefix[i])

proc validateLimits*(limits: Limits) = validate(limits)
proc scriptPrelude*(host: Host): string = host.prelude()
proc scriptModulePath*(parent, request: string, bare: bool): string =
  modulePath(parent, request, bare)
proc validateScriptSource*(source: string, limits: Limits, filename: string): int =
  checkSource(source, limits, filename)
proc hostAllowImports*(host: Host): bool = host.allowImports
proc hostAllowExterns*(host: Host): bool = host.allowExterns
proc hostModules*(host: Host): Table[string, string] = host.modules

proc getEchoLibrary(): Module =
  let lib = parse(lexer.tokenize(echoSource &
    "thread niftyEchoBootstrap() =\n  discard 0\n"))
  for r in lib.routines:
    if r.kind != ThreadRoutine:
      r.hostBinding = true
      r.externLib = "nifty.host"
      r.cname = "$" & r.name
  lib.library = true
  check(lib)
  for i in countdown(lib.routines.high, 0):
    if lib.routines[i].kind == ThreadRoutine: lib.routines.delete(i)
  lib

proc prepareScriptModule*(m: Module, host: Host, limits: Limits,
    skipChecked: HashSet[string] = initHashSet[string]()): Table[string, string] =
  ## Validates script limits, tags host/FFI bindings, adds observer, and runs checker.
  if not host.allowExterns and m.externLibs.len > 0:
    # This is the only gate between a script and foreign code. It covers the
    # script, its modules and the standard library alike.
    for r in m.routines:
      if r.externLib != "":
        err(r.line, "externs are disabled for scripts: '" &
          m.sourceNames.getOrDefault(r.name, r.name) & "' calls " & r.externLib)
    fail("externs are disabled for scripts: " & m.externLibs[0])
  proc fromHost(line: int): bool =
    line.fileIndex < m.files.len and
      m.files[line.fileIndex] == "host.nifty"
  var globals, routines, types, consts: int
  for g in m.globals:
    if g.constant:
      if g.owner.len == 0: inc consts
    elif not fromHost(g.line): inc globals
  for r in m.routines:
    if not fromHost(r.line) and not r.observer: inc routines
  for t in m.types:
    if not fromHost(t.line): inc types
  for c in m.consts:
    if not fromHost(c.line): inc consts
  if globals > limits.maxGlobals: fail("script global limit exceeded")
  if routines > limits.maxRoutines: fail("script routine limit exceeded")
  if types > limits.maxTypes: fail("script type limit exceeded")
  if consts > limits.maxConsts: fail("script const limit exceeded")
  for r in m.routines:
    if fromHost(r.line):
      r.hostBinding = true
      r.externLib = "nifty.host"
      r.cname = m.sourceNames.getOrDefault(r.name, r.name)
    elif r.externLib != "":
      var allowed = false
      for f in host.foreign:
        if f.library == r.externLib and f.symbol == (if r.cname == "": r.name else: r.cname):
          allowed = true
      if not allowed: fail("FFI is disabled for scripts: " & r.externLib & "." & r.name)
  for g in m.globals:
    if fromHost(g.line):
      result[g.name] = m.sourceNames.getOrDefault(g.name, g.name)
  # Ensure exactly one observer routine exists when globals are present.
  for i in countdown(m.routines.high, 0):
    if m.routines[i].observer:
      m.routines.delete(i)
  if m.globals.anyIt(not it.constant):
    var observer = "niftyScriptObserve"
    var occupied: HashSet[string]
    for r in m.routines: occupied.incl r.name
    for g in m.globals: occupied.incl g.name
    while observer in occupied: observer.add "_"
    var body: seq[Stmt]
    for g in m.globals:
      if g.constant: continue
      body.add Stmt(kind: DiscardStmt, line: g.line,
        value: Expr(kind: IdentExpr, sval: g.name, line: g.line))
    m.routines.add Routine(kind: ProcRoutine, name: observer, line: 1,
      body: body, observer: true)
  var roots = 0
  for r in m.routines:
    if r.kind == ThreadRoutine:
      roots += r.instances
  if roots == 0 and m.errors != nil: m.errors.finish() # Perhaps it did not parse.
  if roots != 1: fail("scripts require exactly one thread entry (run on the host thread)")
  check(m, skipChecked)
  routines = 0
  for r in m.routines:
    if not r.hostBinding and not r.observer:
      inc routines
  if routines > limits.maxRoutines: fail("script routine limit exceeded")

proc finishScriptProgram*(m: Module, dataNames: Table[string, string],
    host: Host, limits: Limits, mainName: string,
    backend = InterpretScript,
    guardCache: ptr Table[uint64, IrFunction] = nil,
    codeCache: ptr NativeCodeCache = nil): Program

proc compileSource(source: string, host: Host,
    limits = defaultLimits(), filename = "script.nifty",
    backend = InterpretScript): Program =
  ## Compiles checked source using only the modules and capabilities supplied.
  limits.validate()
  # Host prelude tokens are trusted and do not count against the script.
  var entryTokens = validateScriptTokens(source, limits, filename)
  var totalTokens = entryTokens.len
  var totalSource = int64(source.len)
  let hostSource = host.prelude()
  var hostTokens = validateScriptTokens(hostSource, limits, "host.nifty")
  totalSource += int64(hostSource.len)
  if totalSource > limits.maxSourceBytes: fail("script source limit exceeded")
  var seen = initHashSet[string]()
  let resolver: ImportResolver = proc(parent, request: string, bare: bool): ImportSource =
    var path = modulePath(parent, request, bare)
    if path == "host.nifty":
      return ImportSource(identity: path, source: hostSource, tokens: move(hostTokens))
    if not host.allowImports: fail("imports are disabled for scripts: " & request)
    if parent.isLibraryPath:
      path = libraryImport(path, request, bare)
      if path.len == 0: return
      return ImportSource(identity: path, source: librarySource(path))
    if bare and path notin host.modules: path = modulePath("", request, true)
    if path notin host.modules:
      if bare: path = libraryPath(request)
      if bare and path.len > 0:
        return ImportSource(identity: path, source: librarySource(path))
      return
    var tokens: seq[Token]
    if path notin seen:
      seen.incl path
      totalSource += int64(host.modules[path].len)
      if totalSource > limits.maxSourceBytes: fail("script source limit exceeded")
      tokens = validateScriptTokens(host.modules[path], limits, path)
      totalTokens += tokens.len
      if totalTokens > limits.maxTokens: fail("script token limit exceeded")
      if seen.len > MaxScriptModules: fail("script module limit exceeded")
    ImportSource(identity: path, source: host.modules[path], tokens: move(tokens))
  let mainName = if filename == "host.nifty": "script.nifty" else: filename
  let (tokens, loaded) = loadProject("import host\n" & source, mainName, "",
    resolver = resolver, mainLineOffset = -1, defines = host.defines,
    mainTokens = scriptEntryTokens(move(entryTokens)))
  let m = parse(tokens, keepGoing = true)
  let dataNames = prepareScriptModule(m, host, limits)
  result = finishScriptProgram(m, dataNames, host, limits, mainName, backend)
  result.shaders = loaded.shaders

proc buildProgramFromChecked(m: Module, dataNames: Table[string, string],
    host: Host, limits: Limits, mainName: string, skipIrVerify = false): Program =
  var routineTab: Table[string, Routine]
  for r in m.routines: routineTab[r.name] = r
  proc dataRoot(e: Expr): bool =
    if e == nil: return false
    if e.kind == IdentExpr: return e.sval in dataNames
    if e.kind in {FieldExpr, IndexExpr, UnionProjectExpr} and e.kids.len > 0:
      return dataRoot(e.kids[0])
  proc auditExpr(e: Expr) =
    if e == nil: return
    if e.kind == CallExpr and e.sval in routineTab:
      let callee = routineTab[e.sval]
      for i, param in callee.params:
        if param.isVar and i < e.kids.len and dataRoot(e.kids[i]):
          fail("host data is read-only")
    if e.kind == MethodExpr and e.sval in mutMethods and e.kids.len > 0 and
        dataRoot(e.kids[0]): fail("host data is read-only")
    for kid in e.kids: auditExpr(kid)
  var auditedTypes: HashSet[pointer]
  proc auditType(t: Typ, depth = 0) =
    if t == nil: return
    if cast[pointer](t) in auditedTypes: return
    if depth > limits.maxSyntaxDepth: fail("script type depth limit exceeded")
    auditedTypes.incl cast[pointer](t)
    if t.kind in {LockType, ChannelType}: fail("scripts cannot create OS locks or channels")
    auditType(t.elem, depth + 1)
    auditType(t.val, depth + 1)
    for field in t.fields: auditType(field.typ, depth + 1)
    for member in t.members: auditType(member, depth + 1)
    if t.kind != TypeVarType and typeSize(t) > limits.maxMemoryBytes:
      fail("script static storage exceeds memory limit")
  proc auditBody(body: seq[Stmt]) =
    for s in body:
      if s.kind in {AssignStmt, WithStmt} and dataRoot(s.lhs): fail("host data is read-only")
      auditType(s.typ)
      for e in [s.init, s.lhs, s.rhs, s.value, s.cond, s.lo, s.hi]: auditExpr(e)
      for e in s.args: auditExpr(e)
      auditBody(s.body)
      auditBody(s.elseBody)
      for branch in s.elifs:
        auditExpr(branch.cond)
        auditBody(branch.body)
  var globalSize = 0'i64
  for g in m.globals:
    auditType(g.typ)
    globalSize += typeSize(g.typ) + 16
    if globalSize > limits.maxMemoryBytes: fail("script globals exceed memory limit")
  for r in m.routines:
    for p in r.params: auditType(p.typ)
    auditType(r.ret)
    auditBody(r.body)
  let echoLibrary = getEchoLibrary()
  # lowerEcho consumes these already-typed callback declarations and generates
  # the same capture/order semantics as the command-line compiler.
  new(result)
  result.plan = lowerNative(m, mainName, echoLibrary = echoLibrary)
  result.host = host
  result.limits = limits
  validateNativePlan(result.plan, result.plan.module.functions.len, allowEmbedded = true)
  var instructions = 0
  for f in result.plan.module.functions:
    instructions += f.instructions.len + f.blocks.len
  if instructions > limits.maxCodeInstructions: fail("script code size limit exceeded")
  if result.plan.lockOffsets.len > 0 or result.plan.channelOffsets.len > 0:
    fail("scripts cannot create OS synchronization")
  var callbackIndices: Table[string, int]
  for i, callback in host.functions:
    callbackIndices[callback.name] = i
  result.hostCallbacks = newSeq[int](result.plan.hosts.len)
  result.hostOperations = newSeq[HostOperation](result.plan.hosts.len)
  for binding, entry in result.plan.hosts:
    if entry.kind == ContainerHost:
      result.hostOperations[binding] = hostOperation(entry.operation)
    if entry.kind == EmbeddedHost:
      if entry.operation.startsWith("$"):
        result.hostCallbacks[binding] = -1
      else:
        let callback = callbackIndices.getOrDefault(entry.operation, -1)
        if callback < 0: fail("host callback is not registered: " & entry.operation)
        result.hostCallbacks[binding] = callback
  # Index globals and layouts once; scripts may declare many globals.
  # Later entries win, matching a scan without an early exit.
  var
    offsets: Table[string, int]
    layouts: Table[(TypKind, int64, bool, int64, bool, int64, int64), int]
    inputStorage: Table[string, Global]
  for irGlobal in result.plan.module.globals:
    offsets[irGlobal.name] = int(irGlobal.offset)
  # All host/global layouts are canonicalized by the lowering pass.
  for i, l in result.plan.layouts:
    layouts[(l.kind, l.bytes, l.dynamic, l.capacity, l.optional,
      l.lower, l.upper)] = i
  for g in m.globals:
    if g.constant or g.name notin offsets:
      continue
    let key = (g.typ.kind, typeSize(g.typ), g.typ.dynamic,
      int64(g.typ.len), g.typ.opt, g.typ.rlo, g.typ.rhi)
    if key notin layouts:
      continue
    let descriptor = Global(offset: offsets[g.name],
      layout: layouts[key], readonly: g.name in dataNames)
    if g.name in dataNames: inputStorage[dataNames[g.name]] = descriptor
    else: result.globals[g.name] = descriptor
  var retained: seq[tuple[offset, bytes: int]]
  for i, data in host.data:
    if data.name notin inputStorage: fail("missing host data layout: " & data.name)
    let storage = inputStorage[data.name]
    result.inputs[data.name] = i
    var stringSlot = -1
    if data.value.kind == StringValue:
      stringSlot = result.stringInputs.len
      result.stringInputs.add(i)
    else:
      retained.add((storage.offset, int(result.plan.layouts[storage.layout].bytes)))
    result.inputSlots.add(Input(storage: storage, stringSlot: stringSlot))
  # The script cannot mutate host inputs. Fixed scalar data can stay in its
  # original storage, while strings must be restored after their allocations
  # are released along with the script-owned allocations.
  retained.sort()
  var next = 0
  for (offset, bytes) in retained:
    if offset > next: result.resetRanges.add((next, offset - next))
    next = offset + bytes
  # Constant tables cannot change, so a reset leaves them alone.
  if next < result.plan.constantOffset:
    result.resetRanges.add((next, result.plan.constantOffset - next))
  result.interpreter = prepareInterpreter(result.plan.module, verify = not skipIrVerify)

when NativeSupported:
  proc scriptHost(context: ptr ScriptNativeContext, binding: int64,
      receiver, args, output: pointer) {.cdecl, raises: [].}

  proc scriptIntegerHost(context: ptr ScriptNativeContext, binding: int64,
      receiver, args, output: pointer) {.cdecl, raises: [].}

  proc prepareNative(program: Program, requested: ScriptBackend,
      guardCache: ptr Table[uint64, IrFunction] = nil,
      codeCache: ptr NativeCodeCache = nil) =
    const local = when Arm64Supported: Arm64Script else: Amd64Script
    if requested notin {AutoScript, local}:
      fail("the requested scripting backend does not match this host CPU")
    let limits = program.limits
    let available = limits.maxMemoryBytes - fixedRuntimeBytes(program.plan, limits)
    let bounds = scriptNativeLimits(program.plan, program.interpreter,
      limits.maxCallDepth, available)
    if bounds.reason.len > 0:
      if requested != AutoScript: fail(bounds.reason)
      return
    try:
      const target = when Arm64Supported: Arm64Target else: Amd64Target
      var guards = ScriptGuards(guarded: bounds.guarded)
      for i in 0 ..< program.plan.module.functions.len:
        guards.frameCharges.add(program.interpreter.frameCharge(i))
      var guarded = guardScriptModule(program.plan.module, guards,
        cache = guardCache)
      discard guarded.optimizeScriptNative()
      let image = emitNative(guarded, target, cache = codeCache)
      program.nativeStackBytes = scriptNativeStack(program.plan, image)
      if program.nativeStackBytes < 0: fail("invalid native script stack")
      let entryOffset = image.offsets[program.plan.threads[0].functionIndex]
      program.nativeCode = initCodeBuffer(image.bytes)
      program.nativeEntry = cast[typeof(program.nativeEntry)](
        cast[uint](program.nativeCode.entry) + entryOffset.uint)
      program.nativeFrameBytes = bounds.frameBytes
      program.nativeGuarded = bounds.guarded
      program.requiresNative = requested != AutoScript
      program.executionBackend = local
    except CompileStopped: raise
    except NiftyError:
      if requested != AutoScript: raise

proc finishScriptProgram*(m: Module, dataNames: Table[string, string],
    host: Host, limits: Limits, mainName: string,
    backend = InterpretScript,
    guardCache: ptr Table[uint64, IrFunction] = nil,
    codeCache: ptr NativeCodeCache = nil): Program =
  let skipVerify = when defined(release) and not defined(niftyVerifyIrPasses):
      codeCache != nil
    else: false
  result = buildProgramFromChecked(m, dataNames, host, limits, mainName, skipVerify)
  if backend != InterpretScript:
    when NativeSupported: result.prepareNative(backend, guardCache, codeCache)
    else:
      if backend != AutoScript: fail("native scripting is unavailable on this platform")

proc scriptError*(error: ref NiftyError): ref ScriptError =
  ## Keeps the message and the structured errors of a failed compilation.
  result = newException(ScriptError, error.msg)
  result.diagnostics = error.diagnostics
  result.hidden = error.hidden

proc compile*(source: string, host: Host = initHost(),
    limits = defaultLimits(), filename = "script.nifty",
    backend = InterpretScript): Program =
  scopeFloats()
  try:
    result = compileSource(source, host, limits, filename, backend)
  except ScriptError:
    raise
  except NiftyError as error:
    raise scriptError(error)

proc cRealloc(address: pointer, bytes: csize_t): pointer
    {.importc: "realloc", header: "<stdlib.h>", raises: [].}
proc cFree(address: pointer)
    {.importc: "free", header: "<stdlib.h>", raises: [].}
proc snprintf(buffer: pointer, count: csize_t, format: cstring): cint
    {.importc, varargs, header: "<stdio.h>".}

proc echoFloat(number: float64): string =
  ## The same bounded %g presentation as the command-line echo library.
  var buffer: array[64, char]
  let count = int(snprintf(addr buffer[0], csize_t(buffer.len), "%g", number))
  if count < 0 or count >= buffer.len: fail("script float formatting failed")
  result = newString(count)
  if count > 0: copyMem(addr result[0], addr buffer[0], count)

proc `=destroy`(pool: var MemoryPool) =
  for i in 0 ..< pool.touchedSlots:
    if pool.allocations[i].address != nil: cFree(pool.allocations[i].address)
  `=destroy`(pool.allocations)

var activePool {.threadvar.}: ptr MemoryPool

{.push checks: off.}
proc trackedReallocate(address: pointer, bytes: csize_t): pointer
    {.cdecl, raises: [].} =
  ## NativeMemory has no user pointer; save/restore this thread-local scope
  ## around execution, including when a callback runs a different runtime.
  let pool = activePool
  if pool == nil: return nil
  var slot = -1
  for i, allocation in pool.allocations:
    if allocation.address == address and (address != nil or slot < 0):
      slot = i
      break
  if slot < 0 or bytes > csize_t(pool.budget.maxMemory):
    pool.failed = true
    return nil
  let old = pool.allocations[slot].bytes
  let size = int64(bytes)
  let growth = size - old
  if growth > pool.budget.maxMemory - pool.budget.memory:
    pool.failed = true
    return nil
  result = cRealloc(address, bytes)
  if result == nil and bytes != 0:
    pool.failed = true
    return
  pool.allocations[slot] = Allocation(address: result, bytes: size)
  if result != nil: pool.touchedSlots = max(pool.touchedSlots, slot + 1)
  pool.liveBytes += growth
  pool.budget.memory += growth
  pool.budget.peakMemory = max(pool.budget.peakMemory, pool.budget.memory)

proc trackedRelease(address: pointer) {.cdecl, raises: [].} =
  if activePool == nil or address == nil: return
  for allocation in activePool.allocations.mitems:
    if allocation.address == address:
      cFree(address)
      activePool.liveBytes -= allocation.bytes
      activePool.budget.memory -= allocation.bytes
      allocation = Allocation()
      return
{.pop.}

when NativeSupported:
  const
    SmallScriptStack = 64 * 1024 ## Every supported thread has this much room.
    HostStackReserve = 128 * 1024 ## Left free for callbacks into the host.

const scriptMemory = NativeMemory(reallocate: trackedReallocate, release: trackedRelease)

proc checkAllocation(runtime: Runtime) =
  if runtime.pool.failed:
    runtime.failed = true
    raise newException(ExecutionLimitError, "script allocation or resource limit exceeded")

proc idle(runtime: Runtime) =
  if runtime == nil: fail("nil scripting runtime")
  if runtime.running: fail("runtime is already executing")

proc readValue(runtime: Runtime, address: pointer, layout: NativeLayout): Value =
  if layout.optional: fail("optional globals require a script accessor")
  case layout.kind
  of IntType: value(integer(address, layout))
  of FloatType:
    if layout.bytes == 4: value(cast[ptr float32](address)[])
    else: value(cast[ptr float64](address)[])
  of BoolType: value(cast[ptr uint8](address)[] != 0)
  of StringType:
    let count = cast[ptr int64](address)[]
    if count < 0 or count > runtime.budget.maxMemory:
      fail("invalid script string length")
    var text = newString(int(count))
    if count > 0:
      let source = if layout.dynamic: cast[ptr pointer](at(address, 16))[]
        else: at(address, layout.dataOffset)
      if source == nil: fail("invalid script string storage")
      copyMem(addr text[0], source, int(count))
    value(text)
  else: fail("aggregate globals require a script accessor")

proc writeValue(runtime: Runtime, address: pointer, layout: NativeLayout, v: Value) =
  if layout.optional: fail("optional globals require a script accessor")
  case layout.kind
  of IntType:
    let number = v.asInt()
    if number < layout.lower or number > layout.upper:
      fail("host integer is outside the script type's range")
    writeInteger(address, layout, number)
  of FloatType:
    let number = canonicalFloat(v.asFloat())
    if layout.bytes == 4:
      scopeFloats()
      cast[ptr float32](address)[] = float32(number)
    else: cast[ptr float64](address)[] = number
  of BoolType: cast[ptr uint8](address)[] = uint8(v.asBool())
  of StringType:
    let text = v.asString()
    if int64(text.len) > runtime.budget.maxMemory: fail("host string exceeds memory limit")
    if layout.dynamic:
      let previousPool = activePool
      activePool = addr runtime.pool
      defer: activePool = previousPool
      let previous = cast[ptr pointer](at(address, 16))[]
      let allocated = trackedReallocate(previous, csize_t(text.len + 24))
      runtime.checkAllocation()
      cast[ptr int64](at(address, 8))[] = int64(text.len)
      cast[ptr pointer](at(address, 16))[] = allocated
      if text.len > 0: copyMem(allocated, unsafeAddr text[0], text.len)
    else:
      if int64(text.len) > layout.capacity: fail("host string exceeds fixed string capacity")
      if text.len > 0: copyMem(at(address, layout.dataOffset), unsafeAddr text[0], text.len)
    cast[ptr int64](address)[] = int64(text.len)
  else: fail("aggregate globals require a script accessor")

proc global(runtime: Runtime, name: string): Global =
  if name in runtime.program.globals: return runtime.program.globals[name]
  if name in runtime.program.inputs:
    return runtime.program.inputSlots[runtime.program.inputs[name]].storage
  if name.startsWith("host.") and name[5 .. ^1] in runtime.program.inputs:
    return runtime.program.inputSlots[runtime.program.inputs[name[5 .. ^1]]].storage
  fail("unknown script global: " & name)

proc inputId*(program: Program, name: string): int =
  ## Resolves a host input ID for reuse with this compiled program's runtimes.
  if program == nil: fail("nil scripting program")
  result = program.inputs.getOrDefault(name, -1)
  if result < 0: fail("unknown host data: " & name)

proc getGlobal*(runtime: Runtime, name: string): Value =
  runtime.idle()
  if runtime.failed: fail("reset the runtime after a failed invocation")
  let g = runtime.global(name)
  runtime.readValue(at(runtime.prefix.globals, g.offset), runtime.program.plan.layouts[g.layout])

proc setGlobal*(runtime: Runtime, name: string, v: Value) =
  runtime.idle()
  if runtime.failed: fail("reset the runtime after a failed invocation")
  let g = runtime.global(name)
  if g.readonly: fail("host data is read-only; use setData")
  runtime.writeValue(at(runtime.prefix.globals, g.offset), runtime.program.plan.layouts[g.layout], v)

proc setData*(runtime: Runtime, id: int, v: Value) =
  ## Updates a host input using its registration index or a prebound inputId.
  runtime.idle()
  if runtime.failed: fail("reset the runtime after a failed invocation")
  if id < 0 or id >= runtime.program.inputSlots.len: fail("unknown host data id")
  let slot = runtime.program.inputSlots[id]
  let g = slot.storage
  runtime.writeValue(at(runtime.prefix.globals, g.offset), runtime.program.plan.layouts[g.layout], v)
  if slot.stringSlot >= 0: runtime.inputStrings[slot.stringSlot] = v.asString()

proc setData*(runtime: Runtime, name: string, v: Value) =
  runtime.idle()
  if runtime.failed: fail("reset the runtime after a failed invocation")
  runtime.setData(runtime.program.inputId(name), v)

proc reset*(runtime: Runtime) =
  ## Clears globals and abandoned allocations, preserving host data/callbacks.
  runtime.idle()
  for i in 0 ..< runtime.pool.touchedSlots:
    template allocation: untyped = runtime.pool.allocations[i]
    if allocation.address != nil: cFree(allocation.address)
    allocation = Allocation()
  runtime.pool.touchedSlots = 0
  runtime.budget.memory -= runtime.pool.liveBytes
  runtime.pool.liveBytes = 0
  runtime.pool.failed = false
  runtime.budget.peakMemory = runtime.budget.memory
  runtime.outputBytes = 0
  runtime.failed = false
  runtime.finished = false
  let program = runtime.program
  for (offset, bytes) in program.resetRanges:
    copyMem(at(runtime.prefix.globals, offset), unsafeAddr program.plan.initialData[offset], bytes)
  for i in program.stringInputs:
    let slot = program.inputSlots[i]
    let g = slot.storage
    runtime.writeValue(at(runtime.prefix.globals, g.offset), program.plan.layouts[g.layout],
      value(runtime.inputStrings[slot.stringSlot]))

proc restart*(runtime: Runtime) =
  ## Replenishes invocation budgets and preserves persistent script globals.
  runtime.idle()
  if runtime.failed: fail("reset the runtime after a failed invocation")
  runtime.budget.peakMemory = runtime.budget.memory
  runtime.outputBytes = 0
  runtime.finished = false

proc alignedAddress(bytes: var seq[byte]): pointer =
  cast[pointer]((cast[uint](addr bytes[0]) + 15'u) and not 15'u)

proc foreignAddress(runtime: Runtime, irHost: IrHost, host: NativeHost): pointer =
  ## Finds the address that this runtime's host granted for an extern routine.
  for permission in runtime.host.foreign:
    if permission.library == host.library and permission.symbol == host.symbol and
        permission.parameters == irHost.signature.parameters and
        permission.returns == irHost.signature.returns:
      return permission.address
  fail("FFI signature is not enabled by the host: " & host.library & "." & host.symbol)

proc bindForeign(runtime: Runtime) =
  ## Prepares libffi calls, which only the interpreter needs.
  let program = runtime.program
  runtime.foreign.setLen(0)
  for i, irHost in program.plan.module.hosts:
    let host = addr program.plan.hosts[int(irHost.binding)]
    if host.kind == ExternHost:
      if runtime.foreign.len == 0:
        runtime.foreign = newSeq[ForeignCall](program.plan.module.hosts.len)
      runtime.foreign[i] = prepareForeign(irHost.signature,
        runtime.foreignAddress(irHost, host[]))

proc bindProgram(runtime: Runtime) =
  ## Connects compiled code to this runtime's storage and host services.
  let program = runtime.program
  when NativeSupported:
    if program.nativeEntry != nil:
      runtime.foreign.setLen(0)
      runtime.nativeHosts = newSeq[pointer](program.plan.hosts.len)
      for address in runtime.nativeHosts.mitems: address = cast[pointer](scriptHost)
      for irHost in program.plan.module.hosts:
        let host = addr program.plan.hosts[int(irHost.binding)]
        if host.kind == ExternHost:
          # Native code calls the routine directly through its C signature.
          runtime.nativeHosts[irHost.binding] = runtime.foreignAddress(irHost, host[])
        when not defined(niftyNoNativeIntegerDispatch):
          if host.kind == EmbeddedHost:
            let index = program.hostCallbacks[int(irHost.binding)]
            if index >= 0:
              let callback = addr runtime.host.functions[index]
              if callback.integer != nil or callback.integer32 != nil:
                runtime.nativeHosts[irHost.binding] = cast[pointer](scriptIntegerHost)
      runtime.nativeContext = ScriptNativeContext(
        prefix: RuntimeContext(globals: runtime.prefix.globals,
          hosts: if runtime.nativeHosts.len > 0: addr runtime.nativeHosts[0] else: nil),
        maxDepth: program.limits.maxCallDepth,
        memory: addr runtime.budget.memory,
        peakMemory: addr runtime.budget.peakMemory,
        maxMemory: program.limits.maxMemoryBytes,
        user: cast[pointer](runtime))
      return
  runtime.bindForeign()

proc loadConstants(runtime: Runtime) =
  ## Copies the read-only tables of a new program into this runtime.
  let plan = addr runtime.program.plan
  let bytes = plan.globalBytes - plan.constantOffset
  if bytes > 0:
    copyMem(at(runtime.prefix.globals, plan.constantOffset),
      addr plan.initialData[plan.constantOffset], bytes)

proc initRuntimeWithHost(program: Program, host: Host): Runtime =
  if program == nil: fail("nil scripting program")
  new(result)
  result.program = program
  result.host = host
  let limits = program.limits
  result.budget = ExecutionBudget(maxMemory: limits.maxMemoryBytes, maxDepth: limits.maxCallDepth)
  result.pool.budget = addr result.budget
  # Account for both backing storage and allocation records before allocating.
  (addr result.budget).acquire(fixedRuntimeBytes(program.plan, limits))
  result.globals = newSeq[byte](program.plan.globalBytes + 16)
  result.arena = newSeq[byte](program.plan.threads[0].arenaBytes + 16)
  result.pool.allocations = newSeq[Allocation](limits.maxAllocations)
  result.prefix.globals = alignedAddress(result.globals)
  result.loadConstants()
  result.inputStrings = newSeq[string](program.stringInputs.len)
  for data in host.data:
    let slot = program.inputSlots[program.inputId(data.name)]
    if slot.stringSlot >= 0:
      result.inputStrings[slot.stringSlot] = data.value.asString()
    else:
      let g = slot.storage
      result.writeValue(at(result.prefix.globals, g.offset), program.plan.layouts[g.layout], data.value)
  result.bindProgram()
  result.reset()

proc initRuntime*(program: Program): Runtime =
  if program == nil: fail("nil scripting program")
  initRuntimeWithHost(program, program.host)

proc sameValues(a, b: NativePlan, x, y: int, seen: var HashSet[(int, int)]): bool =
  ## Old values are only valid in new code when every nested range and enum
  ## still means the same thing.
  if x < 0 or y < 0: return x < 0 and y < 0
  if seen.containsOrIncl((x, y)): return true
  let
    la = a.layouts[x]
    lb = b.layouts[y]
  if la.kind != lb.kind or la.bytes != lb.bytes or la.lower != lb.lower or
      la.upper != lb.upper or la.display != lb.display or
      la.fields.len != lb.fields.len or la.members.len != lb.members.len:
    return false
  for (p, q) in [(la.elem, lb.elem), (la.key, lb.key), (la.val, lb.val)]:
    if not sameValues(a, b, p, q, seen): return false
  for i, field in la.fields:
    if field.offset != lb.fields[i].offset or
        not sameValues(a, b, field.typ, lb.fields[i].typ, seen): return false
  for i, member in la.members:
    if not sameValues(a, b, member, lb.members[i], seen): return false
  true

proc layoutsCompatible(a, b: Program): bool =
  if a.plan.constantOffset != b.plan.constantOffset: return false
  if a.globals.len != b.globals.len or a.inputs.len != b.inputs.len: return false
  for name, ga in a.globals:
    if name notin b.globals: return false
    let gb = b.globals[name]
    if ga.offset != gb.offset or ga.readonly != gb.readonly: return false
    let la = a.plan.layouts[ga.layout]
    let lb = b.plan.layouts[gb.layout]
    if la.kind != lb.kind or la.bytes != lb.bytes or la.dynamic != lb.dynamic or
        la.capacity != lb.capacity or la.optional != lb.optional or
        la.lower != lb.lower or la.upper != lb.upper:
      return false
    var seen: HashSet[(int, int)]
    if not sameValues(a.plan, b.plan, ga.layout, gb.layout, seen): return false
  for name, idxA in a.inputs:
    if name notin b.inputs: return false
    let idxB = b.inputs[name]
    let sa = a.inputSlots[idxA].storage
    let sb = b.inputSlots[idxB].storage
    if sa.offset != sb.offset: return false
  true

proc canPreserveGlobals*(runtime: Runtime, program: Program): bool =
  ## Check before swapping when incompatible state needs an isolated restart.
  program != nil and not runtime.failed and layoutsCompatible(runtime.program, program)

proc swapProgram*(runtime: Runtime, program: Program): bool =
  ## Hot-swaps the compiled Program on a live Runtime.
  ## Returns true when global storage layouts match and live global state was preserved;
  ## returns false when globals/layouts changed and the runtime was cleanly reinitialized.
  runtime.idle()
  if program == nil: fail("nil scripting program")
  let old = runtime.program
  if old == program: return true
  let preserve = runtime.canPreserveGlobals(program)
  runtime.program = program
  let limits = program.limits
  let oldFixed = fixedRuntimeBytes(old.plan, old.limits)
  let newFixed = fixedRuntimeBytes(program.plan, limits)
  if newFixed > oldFixed:
    (addr runtime.budget).acquire(newFixed - oldFixed)
  elif oldFixed > newFixed:
    (addr runtime.budget).release(oldFixed - newFixed)
  if program.plan.threads[0].arenaBytes + 16 > runtime.arena.len:
    runtime.arena = newSeq[byte](program.plan.threads[0].arenaBytes + 16)
  if not preserve or program.plan.globalBytes != old.plan.globalBytes:
    var globals = newSeq[byte](program.plan.globalBytes + 16)
    let base = alignedAddress(globals)
    if preserve and old.plan.constantOffset > 0:
      copyMem(base, runtime.prefix.globals, old.plan.constantOffset)
    runtime.globals = move globals
    runtime.prefix.globals = base
  runtime.loadConstants()
  runtime.bindProgram()
  if preserve:
    runtime.budget.peakMemory = runtime.budget.memory
    runtime.outputBytes = 0
    runtime.finished = false
    return true
  else:
    runtime.inputStrings = newSeq[string](program.stringInputs.len)
    for data in runtime.host.data:
      if data.name in program.inputs:
        let slot = program.inputSlots[program.inputId(data.name)]
        if slot.stringSlot >= 0:
          runtime.inputStrings[slot.stringSlot] = data.value.asString()
        else:
          let g = slot.storage
          runtime.writeValue(at(runtime.prefix.globals, g.offset),
            program.plan.layouts[g.layout], data.value)
    runtime.reset()
    return false

proc initRuntime*(program: Program, host: Host): Runtime =
  ## A compiled program may be shared by independent, schema-compatible hosts.
  if program == nil: fail("nil scripting program")
  if host.functions.len != program.host.functions.len or
      host.data.len != program.host.data.len:
    fail("host schema does not match the compiled program")
  var ordered = host
  ordered.functions = newSeq[HostFunction](host.functions.len)
  for index, expected in program.host.functions:
    var found = false
    for actual in host.functions:
      if actual.name == expected.name and actual.parameters == expected.parameters and
          actual.returns == expected.returns and actual.query == expected.query:
        ordered.functions[index] = actual
        found = true
        break
    if not found: fail("host function schema mismatch: " & expected.name)
  for expected in program.host.data:
    var found = false
    for actual in host.data:
      if actual.name == expected.name and actual.value.kind == expected.value.kind: found = true
    if not found: fail("host data schema mismatch: " & expected.name)
  initRuntimeWithHost(program, ordered)

proc newContext*(source: string, host: Host = initHost(),
    limits = defaultLimits(), backend = InterpretScript): Runtime =
  ## Convenience form for applications that do not need to share a Program.
  initRuntime(compile(source, host, limits, backend = backend))

proc setData*(host: var Host, name: string, v: Value) =
  for data in host.data.mitems:
    if data.name == name:
      if data.value.kind != v.kind: fail("host data type cannot change")
      data.value = v
      return
  fail("unknown host data: " & name)

proc setData*[T: SomeInteger | SomeFloat | bool | string](runtime: Runtime, name: string, v: T) =
  runtime.setData(name, value(v))
proc setData*[T: SomeInteger | SomeFloat | bool | string](runtime: Runtime, id: int, v: T) =
  runtime.setData(id, value(v))
proc setGlobal*[T: SomeInteger | SomeFloat | bool | string](runtime: Runtime, name: string, v: T) =
  runtime.setGlobal(name, value(v))
proc setData*[T: SomeInteger | SomeFloat | bool | string](host: var Host, name: string, v: T) =
  host.setData(name, value(v))

proc emit(runtime: Runtime, text: string) =
  if int64(text.len) > runtime.program.limits.maxOutputBytes - runtime.outputBytes:
    raise newException(ExecutionLimitError, "script output limit exceeded")
  runtime.outputBytes += int64(text.len)
  if runtime.print != nil: runtime.print(text)

proc chargeWork*(runtime: Runtime, amount: int64) =
  ## Compatibility no-op. Scripts have no work budget.
  if runtime == nil or not runtime.running:
    fail("work can only be charged during a script invocation")
  if amount < 0: fail("work charges must be nonnegative")

proc workUsed*(runtime: Runtime): int64 =
  ## Compatibility statistic; scripts no longer count execution work.
  if runtime == nil: fail("nil scripting runtime")
  0'i64

proc callInteger(runtime: Runtime, host: ptr NativeHost, callback: ptr HostFunction,
    args, output: pointer) =
  ## Integer callbacks' synthetic declarations use only by-value Nifty ints.
  ## Keep a private copy of arguments so no VM address reaches the callback.
  let count = host.paramOffsets.len
  let answer = if callback.integer32 != nil:
    var values {.noInit.}: array[MaxHostArguments, int32]
    for i, offset in host.paramOffsets:
      let number = cast[ptr int64](at(args, offset))[]
      if number notin int32.low.int64 .. int32.high.int64:
        fail(callback.name & " argument is outside the 32-bit integer range")
      values[i] = number.int32
    callback.integer32(values.toOpenArray(0, count - 1)).int64
  else:
    var values {.noInit.}: array[MaxHostArguments, int64]
    for i, offset in host.paramOffsets:
      values[i] = cast[ptr int64](at(args, offset))[]
    callback.integer(values.toOpenArray(0, count - 1))
  cast[ptr int64](output)[] = answer

proc callScalars(runtime: Runtime, host: ptr NativeHost, callback: ptr HostFunction,
    args, output: pointer, values: var openArray[Value]) =
  ## The host prelude fixes these types to int64, float64 and one-byte bools.
  ## Copy values out of VM storage without consulting general storage layouts.
  for i, kind in callback.parameters:
    let address = at(args, host.paramOffsets[i])
    case kind
    of IntValue: values[i] = value(cast[ptr int64](address)[])
    of FloatValue: values[i] = value(cast[ptr float64](address)[])
    of BoolValue: values[i] = value(cast[ptr uint8](address)[] != 0)
    else: fail("invalid scalar callback parameter")
  let returned = callback.callback(values)
  if returned.kind != callback.returns:
    fail("host callback returned the wrong type: " & callback.name)
  case returned.kind
  of IntValue: cast[ptr int64](output)[] = returned.integer
  of FloatValue: cast[ptr float64](output)[] = canonicalFloat(returned.number)
  of BoolValue: cast[ptr uint8](output)[] = uint8(returned.boolean)
  of VoidValue: discard
  of StringValue: fail("invalid scalar callback result")

proc callValues(runtime: Runtime, host: ptr NativeHost, callback: ptr HostFunction,
    args, output: pointer, values: var openArray[Value]) =
  var bridgeBytes = 0'i64
  defer: (addr runtime.budget).release(bridgeBytes)
  for i, typ in host.paramTypes:
    var address = at(args, host.paramOffsets[i])
    if host.paramVars[i]: address = cast[ptr pointer](address)[]
    let layout = addr runtime.program.plan.layouts[typ]
    if layout.kind == StringType:
      let length = cast[ptr int64](address)[]
      (addr runtime.budget).acquire(length)
      bridgeBytes += length
    values[i] = runtime.readValue(address, layout[])
  if callback == nil:
    case host.operation
    of "$echoStart": discard
    of "$echoFinish": runtime.emit("\n")
    of "$echoText": runtime.emit(values[0].asString())
    of "$echoInt": runtime.emit($values[0].asInt())
    of "$echoFloat": runtime.emit(echoFloat(values[0].asFloat()))
    of "$echoBool": runtime.emit(if values[0].asBool(): "true" else: "false")
    of "$echoChar": runtime.emit($char(values[0].asInt()))
    else: fail("invalid internal script callback")
  else:
    let returned = callback.callback(values)
    if returned.kind != callback.returns:
      fail("host callback returned the wrong type: " & callback.name)
    if host.resultType >= 0:
      runtime.writeValue(output, runtime.program.plan.layouts[host.resultType], returned)

proc callEmbedded(runtime: Runtime, host: ptr NativeHost, binding: int,
    args, output: pointer) =
  let index = runtime.program.hostCallbacks[binding]
  let callback = if index < 0: nil else: addr runtime.host.functions[index]
  let count = host.paramTypes.len
  template invoke(values: untyped) =
    if callback != nil and callback.scalars:
      runtime.callScalars(host, callback, args, output, values)
    else:
      runtime.callValues(host, callback, args, output, values)
  if callback != nil and (callback.integer != nil or callback.integer32 != nil):
    runtime.callInteger(host, callback, args, output)
  elif count <= 8:
    var values: array[8, Value]
    invoke(values.toOpenArray(0, count - 1))
  else:
    var values = newSeq[Value](count)
    invoke(values)

proc callService(runtime: Runtime, binding: int,
    receiver, args, output: pointer) =
  ## Runs one container or callback service for every scripting backend.
  let program = runtime.program
  let host = addr program.plan.hosts[binding]
  case host.kind
  of ContainerHost:
    let operation = program.hostOperations[binding]
    executeContainer(host[], program.plan.layouts, receiver, args, output,
      scriptMemory, operation)
    runtime.checkAllocation()
  of EmbeddedHost:
    runtime.callEmbedded(host, binding, args, output)
  of ExternHost, ReservedHost, LockHost:
    fail("unsupported service in a script")

proc executeHost(context: pointer, hostIndex: int, arguments: openArray[uint64],
    returns: var openArray[uint64]) {.nimcall, gcsafe.} =
  {.cast(gcsafe).}:
    when defined(niftyPerCallbackRuntimeRef):
      let runtime = cast[Runtime](context)
    else:
      let runtime {.cursor.} = cast[Runtime](context)
    let binding = int(runtime.program.plan.module.hosts[hostIndex].binding)
    if runtime.program.plan.hosts[binding].kind == ExternHost:
      callForeign(addr runtime.foreign[hostIndex], arguments, returns)
    else:
      runtime.callService(binding, cast[pointer](arguments[2]),
        cast[pointer](arguments[3]), cast[pointer](arguments[4]))

when NativeSupported:
  proc scriptIntegerHost(context: ptr ScriptNativeContext, binding: int64,
      receiver, args, output: pointer) {.cdecl, raises: [].} =
    ## Binding already established the callback kind; keep checked copies and
    ## the same exception boundary as the general service bridge.
    when defined(niftyPerCallbackRuntimeRef):
      let runtime = cast[Runtime](context.user)
    else:
      let runtime {.cursor.} = cast[Runtime](context.user)
    try:
      let host = addr runtime.program.plan.hosts[binding.int]
      let index = runtime.program.hostCallbacks[binding.int]
      runtime.callInteger(host, addr runtime.host.functions[index], args, output)
    except Exception as error:
      runtime.nativeError = error
      context.failure = 2

  proc scriptHost(context: ptr ScriptNativeContext, binding: int64,
      receiver, args, output: pointer) {.cdecl, raises: [].} =
    ## Returns normally through generated code when the host raises.
    when defined(niftyPerCallbackRuntimeRef):
      let runtime = cast[Runtime](context.user)
    else:
      # run() owns the runtime for this entire invocation, including callbacks.
      let runtime {.cursor.} = cast[Runtime](context.user)
    try:
      runtime.callService(binding.int, receiver, args, output)
    except Exception as error:
      runtime.nativeError = error
      context.failure = 2

  proc runNativeScript(runtime: Runtime) =
    let program = runtime.program
    # Guarded routines charge their own frames, like the interpreter does.
    let frames = if program.nativeGuarded: 0'i64 else: program.nativeFrameBytes
    (addr runtime.budget).acquire(frames)
    defer: (addr runtime.budget).release(frames)
    runtime.nativeContext.failure = 0
    runtime.nativeContext.depth = 0
    program.nativeEntry(addr runtime.nativeContext, nil, nil, alignedAddress(runtime.arena))
    if runtime.nativeError != nil:
      let error = move(runtime.nativeError)
      raise error
    case runtime.nativeContext.failure
    of 0: discard
    of 3: raise newException(ExecutionLimitError, "script call depth limit exceeded")
    of 4: raise newException(ExecutionLimitError, "script memory limit exceeded")
    else: fail("invalid native script failure status")

  proc nativeStackFits(program: Program): bool =
    ## Small programs fit any thread. Others depend on the calling thread.
    if program.nativeStackBytes <= SmallScriptStack: return true
    let remaining = remainingStack()
    if program.nativeStackBytes + HostStackReserve <= remaining: return true
    if program.requiresNative:
      raise newException(ExecutionLimitError, "native script needs " &
        $((program.nativeStackBytes + HostStackReserve) div 1024) &
        " KB of stack but this thread has " & $(remaining div 1024) & " KB left")

proc runInterpreter(runtime: Runtime) =
  if runtime.foreign.len == 0: runtime.bindForeign()
  discard interpret(addr runtime.program.interpreter,
    runtime.program.plan.threads[0].functionIndex,
    [cast[uint64](addr runtime.prefix), 0'u64, 0'u64,
      cast[uint64](alignedAddress(runtime.arena))], executeHost,
    cast[pointer](runtime), addr runtime.budget)

proc run*(runtime: Runtime, print: PrintProc = nil): RunStats =
  ## Runs one invocation. Callback exceptions return to the Nim caller.
  scopeFloats()
  runtime.idle()
  if runtime.failed: fail("reset the runtime after a failed invocation")
  if runtime.finished: fail("restart the runtime before another invocation")
  # Keep one explicit owner even if a callback releases the caller's reference.
  # The C/interpreter callback bridges can then borrow it without retaining and
  # releasing the runtime's cyclic object graph for every host operation.
  GC_ref(runtime)
  defer: GC_unref(runtime)
  runtime.running = true
  runtime.print = print
  let previousPool = activePool
  activePool = addr runtime.pool
  defer:
    activePool = previousPool
    runtime.running = false
    runtime.print = nil
  try:
    when NativeSupported:
      if runtime.program.nativeEntry != nil and runtime.program.nativeStackFits():
        runtime.runNativeScript()
      else: runtime.runInterpreter()
    else:
      runtime.runInterpreter()
    runtime.checkAllocation()
    runtime.finished = true
  except CatchableError:
    runtime.failed = true
    raise
  RunStats(peakMemoryBytes: runtime.budget.peakMemory,
    outputBytes: runtime.outputBytes)

