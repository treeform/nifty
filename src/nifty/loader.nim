## Resolve per-file namespaces, then flatten bound symbols for whole-program checks.
import std/[os, sets, tables, strutils, uri, hashes, sequtils]
import common, diagnostics, lexer, importcache, parser, glsl, mathbuiltins
from types import builtinMethods
from packing import PackNames
export ShaderSource, ShaderStage

type
  ImportSource* = object
    ## A host-supplied module. Identity determines import-once behavior.
    identity*, source*: string
    tokens*: seq[Token] ## Optional file-local tokens of source, before rewriting.
  ImportResolver* = proc(parent, request: string, bare: bool): ImportSource
    {.closure.}
  SymbolKind = enum
    ConstantSymbol, TypeSymbol, GlobalSymbol, RoutineSymbol, NamespaceSymbol,
    AliasSymbol, ViewSymbol, AmbiguousSymbol, ShaderSymbol, MemberSymbol
  ShaderBinding = ref object
    id: int64
    stages: array[ShaderStage, string]
  Symbol = ref object
    kind: SymbolKind
    name, internal: string
    owner, namespace: SourceModule
    target: seq[string]
    candidates: seq[Symbol]
    line: int
    resolving: bool
    shader: ShaderBinding
  SourceModule = ref object
    path, directory, prefix: string
    index: int
    remote, main: bool
    namesReady, hasExplicitExports: bool
    tokens: seq[Token]
    locals, direct, visible: Table[string, Symbol]
    dependencies: seq[SourceModule]
    exportedModules: seq[SourceModule]
    exportedSymbols: Table[string, tuple[target: seq[string], line: int]]
    names: HashSet[string]
    aliases, exportLines: HashSet[int]
    declarations: Table[int, Symbol]
    shaderLibraries: Table[string, seq[Token]]
  Loader = ref object
    resolver: ImportResolver
    supplied: Table[string, ImportSource]
    mainTokens: seq[Token]
    mainLineOffset: int
    standardDirs: seq[string]
    modules: Table[string, SourceModule]
    order, stack: seq[SourceModule]
    portableIo: bool
    extraDefines: seq[string]
    shaders: seq[ShaderSource]
    shaderIds: HashSet[int64]
    root: string
    cache: ImportCache
    lookups: Table[string, ModuleLookup]
    prefix: string
    problems: ErrorList # Where rewriting reports; nil raises instead.

const keywords = ["const", "var", "let", "type", "opaque", "object",
  "enum", "case", "of", "extern", "export", "func", "proc", "thread", "return", "break", "continue", "echo",
  "discard", "if", "elif", "else", "when", "while", "max", "for", "in", "notin",
  "downto", "countdown", "loop", "block", "with", "and", "or", "not", "is",
  "bitand", "bitor", "bitxor", "bitnot", "shl", "shr", "swap", "true", "false", "none",
  "boundedBy"]
const builtins = ["type", "int", "bool", "Lock", "array", "seq", "string", "cstring",
  "set", "queue", "channel", "table", "int8", "uint8", "char", "int16",
  "uint16", "int32", "uint32", "int64", "uint64", "float32", "float64",
  "abs", "min", "max", "swap"]

proc standardLibraryDirs(): seq[string] =
  let override = getEnv("NIFTY_STDLIB")
  if override.len > 0: result.add override
  let directory = getAppDir()
  result.add directory / "core"
  result.add directory / "lib" / "nifty"
  result.add directory.parentDir / "lib" / "nifty"
  result.add directory.parentDir / "core"
  result.add currentSourcePath().parentDir.parentDir.parentDir / "core"

proc isUrl(value: string): bool =
  value.startsWith("https://") or value.startsWith("http://")

proc identity(path: string): string =
  if path.isUrl: return path
  result = absolutePath(path).normalizedPath()
  when defined(windows): result = result.toLowerAscii()

proc at(tokens: seq[Token], index: int, value: string): bool =
  index < tokens.len and tokens[index].text == value

proc lineEnd(tokens: seq[Token], index: int): int =
  result = index
  while result < tokens.len and tokens[result].kind notin {NewlineToken, EofToken}:
    inc result

proc moduleName(path: string): string =
  let source = if path.isUrl: parseUri(path).path else: path
  result = source.replace('\\', '/').split('/')[^1].changeFileExt("")
  if result.len == 0 or not (result[0].isAlphaAscii or result[0] == '_'): return ""
  for c in result:
    if not (c.isAlphaNumeric or c == '_'): return ""

proc importPath(ld: Loader, parent: SourceModule, name: string, bare: bool,
    line: int): string =
  if ld.resolver != nil:
    var supplied = ld.resolver(parent.path, name, bare)
    if supplied.identity.len == 0:
      err(line, "import is not provided by the host: '" & name & "'")
    result = supplied.identity
    ld.supplied[result] = move(supplied)
    return
  var source = name
  let corePrefixed = bare and source.startsWith("core/")
  if corePrefixed:
    source = source[5 .. ^1]
  if bare:
    if not corePrefixed:
      let rawDirectory = if parent.remote: ld.root else: parent.directory
      let rawLocal = rawDirectory / name & ".nifty"
      if fileExists(rawLocal): return rawLocal
    if source == "_io_platform":
      if ld.portableIo: source = "_io_posix"
      else:
        when defined(windows): source = "_io_windows"
        else: source = "_io_posix"
    source.add ".nifty"
  if source.isUrl: return source
  if source.contains("://"): err(line, "URL imports support only http:// and https://")
  let directory = if parent.remote: ld.root else: parent.directory
  let local = if source.isAbsolute: source else: directory / source
  if not corePrefixed and fileExists(local): return local
  if not bare and not source.isUrl and fileExists(local & ".nifty"):
    return local & ".nifty"
  if bare:
    for directory in ld.standardDirs:
      let candidate = directory / source
      if fileExists(candidate): return candidate
  let first = source.replace('\\', '/').split('/')[0]
  if not bare and not source.startsWith(".") and
      first.contains('.') and source.contains('/') and
      not first.endsWith(".nifty") and not source.isAbsolute:
    return "https://" & source
  if parent.remote and not source.isAbsolute:
    return $combine(parseUri(parent.path), parseUri(source.replace('\\', '/')))
  err(line, "cannot find import '" & name & "' (" & local & " does not exist)")

proc buildDefines(portableIo: bool, extra: seq[string] = @[]): HashSet[string] =
  if portableIo:
    result.incl "wasm"
    result.incl "wasm64"
  else:
    when defined(macosx):
      result.incl "macosx"
      result.incl "macos"
      result.incl "posix"
    elif defined(linux):
      result.incl "linux"
      result.incl "posix"
    elif defined(windows):
      result.incl "windows"
  for name in extra:
    if name.len > 0:
      result.incl name

proc evalWhenExpr(tokens: seq[Token], pos: var int,
    defines: HashSet[string]): bool

proc evalWhenAtom(tokens: seq[Token], pos: var int,
    defines: HashSet[string]): bool =
  if pos >= tokens.len:
    err(1, "expected compile-time condition in 'when'")
  let t = tokens[pos]
  if t.kind == IdentToken and t.text == "defined":
    inc pos
    if pos >= tokens.len or tokens[pos].text != "(":
      err(t.line, "expected '(' after 'defined'")
    inc pos
    if pos >= tokens.len or tokens[pos].kind != IdentToken:
      err(t.line, "expected symbol name inside defined(...)")
    let sym = tokens[pos].text
    inc pos
    if pos >= tokens.len or tokens[pos].text != ")":
      err(t.line, "expected ')' after defined(" & sym)
    inc pos
    return sym in defines
  elif t.kind == IdentToken and t.text == "true":
    inc pos
    return true
  elif t.kind == IdentToken and t.text == "false":
    inc pos
    return false
  elif t.kind == OpToken and t.text == "(":
    inc pos
    result = evalWhenExpr(tokens, pos, defines)
    if pos >= tokens.len or tokens[pos].text != ")":
      err(t.line, "expected ')' in 'when' condition")
    inc pos
  else:
    err(t.line, "unsupported 'when' condition token: '" & t.text & "'")

proc evalWhenNot(tokens: seq[Token], pos: var int,
    defines: HashSet[string]): bool =
  if pos < tokens.len and tokens[pos].kind == IdentToken and tokens[pos].text == "not":
    inc pos
    return not evalWhenNot(tokens, pos, defines)
  evalWhenAtom(tokens, pos, defines)

proc evalWhenAnd(tokens: seq[Token], pos: var int,
    defines: HashSet[string]): bool =
  result = evalWhenNot(tokens, pos, defines)
  while pos < tokens.len and tokens[pos].kind == IdentToken and tokens[pos].text == "and":
    inc pos
    let rhs = evalWhenNot(tokens, pos, defines)
    result = result and rhs

proc evalWhenExpr(tokens: seq[Token], pos: var int,
    defines: HashSet[string]): bool =
  result = evalWhenAnd(tokens, pos, defines)
  while pos < tokens.len and tokens[pos].kind == IdentToken and tokens[pos].text == "or":
    inc pos
    let rhs = evalWhenAnd(tokens, pos, defines)
    result = result or rhs

proc collectWhenBody(tokens: seq[Token], pos: var int, line: int): seq[Token] =
  if pos < tokens.len and tokens[pos].kind == NewlineToken:
    inc pos
    if pos >= tokens.len or tokens[pos].kind != IndentToken:
      err(line, "expected indented block after 'when:'")
    inc pos
    var depth = 1
    while pos < tokens.len and depth > 0:
      if tokens[pos].kind == IndentToken:
        inc depth
        result.add tokens[pos]
      elif tokens[pos].kind == DedentToken:
        dec depth
        if depth > 0:
          result.add tokens[pos]
      else:
        result.add tokens[pos]
      inc pos
  else:
    while pos < tokens.len and tokens[pos].kind notin {NewlineToken, EofToken}:
      result.add tokens[pos]
      inc pos
    if pos < tokens.len and tokens[pos].kind == NewlineToken:
      result.add tokens[pos]
      inc pos

proc shaderBody(owner: SourceModule, body: seq[Token]): seq[Token] =
  ## Only named, earlier declarations in this same source module can be included.
  var i, depth = 0
  var included: HashSet[string]
  while i < body.len:
    let t = body[i]
    if depth == 0 and t.kind == IdentToken and t.text == "include" and
        (i == 0 or body[i-1].kind in {NewlineToken, DedentToken}):
      if i + 2 >= body.len or body[i+1].kind != IdentToken or body[i+2].kind != NewlineToken:
        err(t.line, "expected include followed by a shader library name")
      let name = body[i+1].text
      if name notin owner.shaderLibraries: err(t.line, "unknown shader library " & name)
      if name in included: err(t.line, "duplicate shader library " & name)
      included.incl name
      result.add owner.shaderLibraries[name]
      i += 3
    else:
      if t.kind == IndentToken: inc depth
      elif t.kind == DedentToken: dec depth
      result.add t
      inc i

proc expandWhen(tokens: sink seq[Token], defines: HashSet[string], ld: Loader = nil,
    owner: SourceModule = nil, nesting = 0): seq[Token] =
  # Most modules have no compile-time branches or shader declarations.
  # Transfer their stream instead of rebuilding every unchanged token.
  var needsExpansion = false
  for token in tokens:
    if token.kind == IdentToken and token.text in ["when", "shader", "shaderlib"]:
      needsExpansion = true
      break
  if not needsExpansion: return tokens
  var i = 0
  var depth = nesting
  var atStmtStart = true
  while i < tokens.len:
    let tok = tokens[i]
    if atStmtStart and tok.kind == IdentToken and tok.text in ["shader", "shaderlib"] and
        i + 2 < tokens.len and tokens[i + 1].kind == IdentToken and tokens.at(i + 2, ":"):
      if owner == nil or depth != 0: err(tok.line, "shaders must be declared at module scope")
      let name = tokens[i + 1].text
      if name in keywords or name in builtins or name in owner.locals or name in owner.shaderLibraries:
        err(tok.line, "duplicate or reserved shader name '" & name & "'")
      i += 3
      if i >= tokens.len or tokens[i].kind != NewlineToken:
        err(tok.line, "expected an indented shader block")
      let body = collectWhenBody(tokens, i, tok.line)
      if tok.text == "shaderlib":
        owner.shaderLibraries[name] = body
        continue
      # A material keeps its identity when edited or reordered during a reload.
      let id = max(1'i64, int64(hash(owner.path & "\0" & name)) and high(int32).int64)
      if id in ld.shaderIds: err(tok.line, "shader ID collision for '" & name & "'")
      ld.shaderIds.incl id
      let binding = ShaderBinding(id: id)
      owner.locals[name] = Symbol(kind: ShaderSymbol, name: name, line: tok.line,
        owner: owner, shader: binding)
      let stages = compileShaderBlock(name, owner.path,
        tok.line, owner.shaderBody(body), ld.extraDefines,
        proc(body: seq[Token], flags: HashSet[string]): seq[Token] =
          expandWhen(body, flags))
      for stage in stages:
        ld.shaders.add stage
        ld.shaders[^1].id = id
        binding.stages[stage.stage] = stage.source
    elif atStmtStart and tok.kind == IdentToken and tok.text == "when":
      var taken = false
      var chosen: seq[Token]
      var first = true
      while i < tokens.len:
        let kw = tokens[i]
        if first and kw.kind == IdentToken and kw.text == "when":
          first = false
          inc i
          let cond = evalWhenExpr(tokens, i, defines)
          if i >= tokens.len or tokens[i].text != ":":
            err(kw.line, "expected ':' after 'when' condition")
          inc i
          let body = collectWhenBody(tokens, i, kw.line)
          if cond and not taken:
            taken = true
            chosen = body
        elif not first and kw.kind == IdentToken and kw.text == "elif":
          inc i
          let cond = evalWhenExpr(tokens, i, defines)
          if i >= tokens.len or tokens[i].text != ":":
            err(kw.line, "expected ':' after 'elif' condition")
          inc i
          let body = collectWhenBody(tokens, i, kw.line)
          if cond and not taken:
            taken = true
            chosen = body
        elif not first and kw.kind == IdentToken and kw.text == "else":
          inc i
          if i >= tokens.len or tokens[i].text != ":":
            err(kw.line, "expected ':' after 'else'")
          inc i
          let body = collectWhenBody(tokens, i, kw.line)
          if not taken:
            taken = true
            chosen = body
          break
        else:
          break
      if taken:
        result.add expandWhen(chosen, defines, ld, owner, depth)
      atStmtStart = true
    else:
      result.add tok
      if tok.kind == IndentToken: inc depth
      elif tok.kind == DedentToken: dec depth
      atStmtStart = tok.kind in {NewlineToken, IndentToken, DedentToken}
      inc i

proc load(ld: Loader, source, path: string, main: bool,
    line: int): SourceModule =
  let key = if ld.resolver != nil: path else: identity(path)
  for cycleStart, active in ld.stack:
    if (if ld.resolver != nil: active.path else: identity(active.path)) == key:
      var chain: seq[string]
      for i in cycleStart ..< ld.stack.len: chain.add ld.stack[i].path
      chain.add path
      err(line, "import cycle: " & chain.join(" -> "))
  if key in ld.modules: return ld.modules[key]
  result = SourceModule(path: path, remote: path.isUrl, main: main,
    directory: (if main: ld.root elif path.isUrl: "" else: path.parentDir),
    index: srcFiles.len)
  srcFiles.add path
  ld.modules[key] = result
  ld.stack.add result
  let text = if main: source
    elif ld.resolver != nil: ld.supplied[path].source
    elif result.remote: ld.cache.readRemote(path, line)
    else: readFile(path)
  # Errors never point into the lines that an embedding host puts in front.
  var shown = 0
  if main:
    for _ in ld.mainLineOffset ..< 0: shown = text.find('\n', shown) + 1
  srcTexts[path] = text[shown .. ^1]
  let base = result.index * fileLineBase + (if main: ld.mainLineOffset else: 0)
  var rawTokens: seq[Token]
  if main:
    rawTokens = move(ld.mainTokens)
  elif ld.resolver != nil:
    rawTokens = move(ld.supplied[path].tokens)
  if rawTokens.len == 0:
    rawTokens = tokenize(text, base)
  else:
    # Validation used file-local positions. Bind them to this import's file
    # index without changing columns or the snapshots retained for reloads.
    for token in rawTokens.mitems:
      token.line += base
  var tokens = expandWhen(rawTokens, buildDefines(ld.portableIo, ld.extraDefines), ld, result)
  var index = 0
  while index < tokens.len and tokens[index].kind == IdentToken and tokens[index].text == "import":
    let start = index
    inc index
    if index >= tokens.len or tokens[index].kind notin {IdentToken, StrToken}:
      err(tokens[start].line, "import needs a module name or quoted path")
    var request = tokens[index].text
    let bare = tokens[index].kind == IdentToken
    inc index
    while bare and tokens.at(index, "/") and index + 1 < tokens.len and
        tokens[index + 1].kind == IdentToken:
      request.add "/"
      request.add tokens[index + 1].text
      index += 2
    var alias = ""
    if tokens.at(index, "as"):
      inc index
      if index >= tokens.len or tokens[index].kind != IdentToken:
        err(tokens[start + 1].line, "import alias needs an identifier")
      alias = tokens[index].text
      inc index
    if index >= tokens.len or tokens[index].kind notin {NewlineToken, EofToken}:
      err(tokens[index].line, "one import is allowed per line")
    if tokens[index].kind == NewlineToken: inc index
    let path = ld.importPath(result, request, bare, tokens[start + 1].line)
    let child = ld.load("", path, false, tokens[start + 1].line)
    if alias.len == 0:
      alias = if bare and not request.contains('/'): request else: moduleName(path)
    if alias.len == 0:
      err(tokens[start + 1].line, "module filename needs an explicit 'as name' alias")
    if alias in keywords or alias in builtins or alias in ["import", "as"]:
      err(tokens[start + 1].line, "module name '" & alias & "' is reserved; use 'as' to rename the import")
    if alias in result.locals or (alias in result.direct and result.direct[alias].namespace != child):
      err(tokens[start + 1].line, "module name '" & alias & "' is already bound; use 'as' to rename an import")
    result.direct[alias] = Symbol(kind: NamespaceSymbol, name: alias,
      namespace: child, owner: result, line: tokens[start + 1].line)
    if child notin result.dependencies: result.dependencies.add child
  # Keep the owned stream after removing its imports, without copying its body.
  if index > 0: tokens.delete(0 ..< index)
  result.tokens = move(tokens)
  var depth = 0
  var external = false
  var members = false
  var position = 0
  while position < result.tokens.len:
    let token = result.tokens[position]
    if token.kind == IndentToken: inc depth
    elif token.kind == DedentToken:
      dec depth
      if depth == 0:
        external = false
        members = false
    elif members and depth == 1 and token.kind == IdentToken:
      # Two enums may share a member name; the checker then asks for Side.name.
      let previous = result.locals.getOrDefault(token.text)
      if token.text in result.direct:
        err(token.line, "module name '" & token.text & "' is reserved by an import; rename the import with 'as'")
      if previous != nil and previous.kind != MemberSymbol:
        err(token.line, "duplicate name: '" & token.text & "'")
      if previous == nil:
        result.locals[token.text] = Symbol(kind: MemberSymbol, name: token.text,
          owner: result, line: token.line)
      result.declarations[position] = result.locals[token.text]
    elif token.kind == IdentToken and
        (depth == 0 or (external and depth == 1 and token.text == "proc")):
      let finish = result.tokens.lineEnd(position)
      var nameIndex = position + 1
      var kind = GlobalSymbol
      var declaration = true
      var alias = false
      case token.text
      of "extern":
        external = true
        declaration = false
      of "export":
        declaration = false
        result.hasExplicitExports = true
        result.exportLines.incl position
        var ep = position + 1
        if ep >= finish:
          err(token.line, "export needs at least one module or symbol name")
        while ep < finish:
          if result.tokens[ep].kind != IdentToken:
            err(result.tokens[ep].line, "export expects an identifier")
          var parts = @[result.tokens[ep].text]
          let itemLine = result.tokens[ep].line
          inc ep
          while ep + 1 < finish and result.tokens.at(ep, ".") and
              result.tokens[ep + 1].kind == IdentToken:
            parts.add result.tokens[ep + 1].text
            ep += 2
          if parts.len == 1 and parts[0] in result.direct:
            let dep = result.direct[parts[0]].namespace
            if dep notin result.exportedModules:
              result.exportedModules.add dep
          else:
            let expName = parts[^1]
            result.exportedSymbols[expName] = (target: parts, line: itemLine)
          if ep < finish:
            if result.tokens.at(ep, ","):
              inc ep
              if ep >= finish:
                err(itemLine, "trailing ',' in export")
            else:
              err(result.tokens[ep].line, "expected ',' or newline in export")
      of "const": kind = ConstantSymbol
      of "var": kind = GlobalSymbol
      of "type":
        kind = TypeSymbol
      of "object": kind = TypeSymbol
      of "enum":
        kind = TypeSymbol
        members = true
      of "func", "proc", "thread":
        kind = RoutineSymbol
        if token.text == "thread":
          while nameIndex < finish and not result.tokens.at(nameIndex + 1, "("): inc nameIndex
      else:
        if result.tokens.at(position + 1, "="):
          kind = AliasSymbol
          alias = true
          nameIndex = position
        else: declaration = false
      if declaration and nameIndex < finish and result.tokens[nameIndex].kind == IdentToken:
        let name = result.tokens[nameIndex].text
        if name in result.direct:
          err(result.tokens[nameIndex].line, "module name '" & name & "' is reserved by an import; rename the import with 'as'")
        if name in result.locals and
            not (kind == RoutineSymbol and result.locals[name].kind == RoutineSymbol and
              name notin ["start", "end"]):
          err(result.tokens[nameIndex].line, "duplicate name: '" & name & "'")
        let symbol = if name in result.locals: result.locals[name]
          else: Symbol(kind: kind, name: name, owner: result, line: result.tokens[nameIndex].line)
        result.locals[name] = symbol
        result.declarations[nameIndex] = symbol
        if alias:
          symbol.kind = AliasSymbol
          var next = nameIndex + 2
          var expectName = true
          while next < finish:
            let part = result.tokens[next]
            if (expectName and part.kind != IdentToken) or
                (not expectName and part.text != "."):
              err(part.line, "an alias must name a symbol, such as name = module.name")
            if expectName: symbol.target.add part.text
            expectName = not expectName
            inc next
          if expectName or symbol.target.len == 0: err(token.line, "an alias must name a symbol")
          if token.text == "type": symbol.internal = "type"
          for removed in position ..< min(finish + 1, result.tokens.len): result.aliases.incl removed
      position = finish
    inc position
  discard ld.stack.pop()
  ld.order.add result

proc prepareExportNames(module: SourceModule) =
  # Callers iterate the cached field directly, without copying the set.
  if module.namesReady: return
  if module.hasExplicitExports:
    for name in module.exportedSymbols.keys:
      module.names.incl name
    for dependency in module.exportedModules:
      dependency.prepareExportNames()
      for name in dependency.names:
        module.names.incl name
  else:
    for name in module.locals.keys: module.names.incl name
    for name in module.direct.keys: module.names.incl name
    for dependency in module.dependencies:
      dependency.prepareExportNames()
      for name in dependency.names: module.names.incl name
  module.namesReady = true

proc lookup(ld: Loader, module: SourceModule, name: string): Symbol
proc lookupExported(ld: Loader, module: SourceModule, name: string): Symbol

proc qualifiedSymbol(symbol: Symbol): Symbol =
  ## A unique module binding remains usable as the left side of qualification,
  ## even when a cascaded value happens to share its basename.
  var modules: seq[Symbol]
  proc collect(value: Symbol) =
    if value == nil: return
    if value.kind == NamespaceSymbol:
      for previous in modules:
        if previous.namespace == value.namespace: return
      modules.add value
    elif value.kind == AmbiguousSymbol:
      for candidate in value.candidates: collect(candidate)
  if symbol != nil and symbol.kind == AmbiguousSymbol:
    collect(symbol)
    if modules.len == 1: return modules[0]
  symbol

proc pathLookup(ld: Loader, module: SourceModule, parts: seq[string],
    line: int): Symbol =
  var current = module
  for i, part in parts:
    result = if i == 0: ld.lookup(current, part) else: ld.lookupExported(current, part)
    if i < parts.high: result = qualifiedSymbol(result)
    if result == nil: err(line, "unknown module symbol: '" & parts.join(".") & "'")
    if result.kind == AmbiguousSymbol:
      err(line, "ambiguous imported name '" & part & "'; qualify it with a module name or add an alias")
    if i < parts.high:
      if result.kind != NamespaceSymbol: err(line, "'" & part & "' is not a module")
      current = result.namespace

proc lookupExported(ld: Loader, module: SourceModule, name: string): Symbol =
  if not module.hasExplicitExports:
    return ld.lookup(module, name)
  if name in module.exportedSymbols:
    let entry = module.exportedSymbols[name]
    return ld.pathLookup(module, entry.target, entry.line)
  var imported: seq[Symbol]
  for dependency in module.exportedModules:
    let symbol = ld.lookupExported(dependency, name)
    if symbol != nil:
      var duplicate = false
      for previous in imported:
        if previous == symbol or
            (previous.kind == NamespaceSymbol and symbol.kind == NamespaceSymbol and
              previous.namespace == symbol.namespace):
          duplicate = true
      if not duplicate: imported.add symbol
  if imported.len == 0: return nil
  if imported.len == 1: return imported[0]
  return Symbol(kind: AmbiguousSymbol, name: name, owner: module, candidates: imported)

proc lookup(ld: Loader, module: SourceModule, name: string): Symbol =
  module.visible.withValue(name, found):
    return found[]
  module.direct.withValue(name, found):
    return found[]
  let local = module.locals.getOrDefault(name)
  if local != nil and local.kind == AliasSymbol:
    if local.resolving: err(local.line, "alias cycle involving '" & name & "'")
    local.resolving = true
    if local.target.len == 1 and local.target[0] in builtins:
      result = Symbol(kind: TypeSymbol, internal: local.target[0],
        name: local.target[0], owner: module)
    else: result = ld.pathLookup(module, local.target, local.line)
    local.resolving = false
    if local.internal == "type" and result.kind != TypeSymbol:
      err(local.line, "type alias '" & name & "' must name a type")
    module.visible[name] = result
    return
  if local != nil and local.kind != RoutineSymbol:
    module.visible[name] = local
    return local
  var imported: seq[Symbol]
  for dependency in module.dependencies:
    let symbol = ld.lookupExported(dependency, name)
    if symbol != nil:
      var duplicate = false
      for previous in imported:
        if previous == symbol or
            (previous.kind == NamespaceSymbol and symbol.kind == NamespaceSymbol and
              previous.namespace == symbol.namespace):
          duplicate = true
      if not duplicate: imported.add symbol
  if imported.len == 0:
    module.visible[name] = local
    return local
  if local == nil and imported.len == 1:
    module.visible[name] = imported[0]
    return imported[0]
  var routineOnly = true
  for symbol in imported:
    if symbol.kind notin {RoutineSymbol, ViewSymbol}: routineOnly = false
  if local != nil or routineOnly:
    let internal = module.prefix & "v_" & name
    var definition = ModuleLookup(name: internal, display: name)
    if local != nil: definition.local.add local.internal
    for symbol in imported:
      if symbol.kind in {RoutineSymbol, ViewSymbol} and symbol.internal notin definition.imports:
        definition.imports.add symbol.internal
    ld.lookups[internal] = definition
    result = Symbol(kind: ViewSymbol, name: name, internal: internal, owner: module)
  else:
    result = Symbol(kind: AmbiguousSymbol, name: name, owner: module, candidates: imported)
  module.visible[name] = result

proc operatorHooks(ld: Loader, module: SourceModule, text: string): DotHooks =
  ## The routines that an arithmetic operator names when an operand is an object.
  proc visible(name: string): string =
    let symbol = ld.lookup(module, name)
    if symbol != nil and symbol.kind in {RoutineSymbol, ViewSymbol}:
      symbol.internal
    else: ""
  let name = case text
    of "+", "+=": "add"
    of "-", "-=": "sub"
    of "*", "*=": "mul"
    of "/", "/=": "div"
    else: return nil
  result = DotHooks(routine: visible(name))
  if text == "-": result.negate = visible("neg")
  if result.routine == "" and result.negate == "": return nil
proc isCaseLabel(tokens: seq[Token], position: int): bool =
  ## Tells `of A, B:` from the named value in `Point(x: 1, B: 2)`.
  var depth = 0
  for i in countdown(position - 1, 0):
    let token = tokens[i]
    if token.kind == NewlineToken: return false
    case token.text
    of ")", "]": inc depth
    of "(", "[":
      if depth == 0: return false
      dec depth
    of ":":
      if depth == 0: return false
    of "of":
      if depth == 0: return true
    else: discard

proc note(ld: Loader, line: int, message: string) =
  ## Reports a name that cannot be resolved; the others still can.
  if ld.problems == nil: err(line, message)
  ld.problems.note(line, message)

proc rewrite(ld: Loader, module: SourceModule, tokens: seq[Token],
    declarations: Table[int, Symbol],
    aliases, exportLines: HashSet[int] = default(HashSet[int])): seq[Token] =
  # The namespace is retained; each stream supplies its own token positions.
  var scopes: seq[HashSet[string]]
  var pending: HashSet[string]
  var depth = 0
  var bodyDepth = -1
  var inObject = false
  var index = 0
  proc localName(name: string): string =
    if module.main: name else: module.prefix & "s_" & name
  var operators: array[8, tuple[ready: bool, hooks: DotHooks]]
  proc operator(text: string): DotHooks =
    let slot = case text
      of "+": 0
      of "-": 1
      of "*": 2
      of "/": 3
      of "+=": 4
      of "-=": 5
      of "*=": 6
      of "/=": 7
      else: return nil
    # A missing hook is cached too; '-' and '-=' differ in unary negation.
    if not operators[slot].ready:
      operators[slot] = (true, ld.operatorHooks(module, text))
    operators[slot].hooks
  proc isLocal(name: string): bool =
    for scope in scopes:
      if name in scope: return true
  proc checkLocal(name: string, line: int) =
    let symbol = ld.lookup(module, name)
    if symbol != nil and symbol.kind == NamespaceSymbol:
      err(line, "module name '" & name & "' is reserved by an import; rename the import with 'as'")
  while index < tokens.len:
    if index in aliases:
      inc index
      continue
    if tokens[index].kind in {IndentToken, DedentToken}:
      if tokens[index].kind == IndentToken:
        inc depth
        if bodyDepth >= 0:
          scopes.add pending
          pending = initHashSet[string]()
      else:
        dec depth
        if scopes.len > 0: discard scopes.pop()
        if bodyDepth >= 0 and depth < bodyDepth:
          bodyDepth = -1
          scopes.setLen(0)
        if depth == 0: inObject = false
      result.add tokens[index]
      inc index
      continue
    if tokens[index].kind in {NewlineToken, EofToken}:
      result.add tokens[index]
      inc index
      continue
    if index in exportLines:
      index = tokens.lineEnd(index)
      if index < tokens.len and tokens[index].kind == NewlineToken: inc index
      continue
    let finish = tokens.lineEnd(index)
    var forced: Table[int, string]
    var typePositions, labels: HashSet[int]
    var grammar: HashSet[int]
    var after: HashSet[string]
    # A body on the same line sees the names of its header, and each statement
    # after a ';' sees the names declared before it.
    var inlineBody = high(int)
    var inlineNames: Table[string, int]
    var routineHeader = false
    let word = tokens[index].text
    if (bodyDepth >= 0 and word in ["const", "var", "let", "if", "elif", "else",
        "while", "for", "loop", "block", "with", "return", "break", "echo", "discard"]) or
        (depth == 0 and word in ["const", "var", "type", "object", "enum", "func",
          "proc", "thread", "extern"]):
      grammar.incl index
    if bodyDepth >= 0 and word == "while":
      let clause = expressionEnd(tokens, index + 1)
      if tokens.at(clause, "max"): grammar.incl clause
    if depth == 0 and word == "object": inObject = true
    if word in ["func", "proc", "thread"] and (depth == 0 or bodyDepth < 0):
      routineHeader = true
      grammar.incl index
      var opening = index + 1
      while opening < finish and tokens[opening].text != "(": inc opening
      var p = opening + 1
      var inType = false
      var brackets = 0
      while p < finish and not (brackets == 0 and tokens[p].kind == OpToken and
          tokens[p].text == ")"):
        let token = tokens[p]
        # A type or default value may hold its own parentheses.
        let mark = if token.kind == OpToken: token.text else: ""
        if mark == "[" or (inType and mark == "("): inc brackets
        elif mark in ["]", ")"]: dec brackets
        elif mark == ":" and brackets == 0: inType = true
        elif mark == "," and brackets == 0 and inType: inType = false
        elif not inType and token.kind == IdentToken:
          checkLocal(token.text, token.line)
          pending.incl token.text
          forced[p] = localName(token.text)
        elif inType: typePositions.incl p
        inc p
      inc p
      if tokens.at(p, ":"):
        inc p
        while p < finish and tokens[p].text != "=":
          typePositions.incl p
          inc p
      if depth == 0 and tokens.at(p, "="): bodyDepth = depth + 1
      if tokens.at(p, "="): inlineBody = p
    elif bodyDepth >= 0 and word in ["const", "var", "let"]:
      if index + 1 < finish:
        let name = tokens[index + 1].text
        checkLocal(name, tokens[index + 1].line)
        forced[index + 1] = localName(name)
        after.incl name
        if tokens.at(index + 2, ":"):
          var p = index + 3
          while p < finish and tokens[p].text != "=":
            typePositions.incl p
            inc p
        var mark = index + 2
        while mark < finish and tokens[mark].text != "=": inc mark
        if tokens.at(mark + 1, "var") or tokens.at(mark + 1, "let"):
          grammar.incl mark + 1
    elif bodyDepth >= 0 and word == "for":
      var p = index + 1
      while p < finish and tokens[p].text != "in":
        if tokens[p].text == "var":
          grammar.incl p
        elif tokens[p].kind == IdentToken:
          checkLocal(tokens[p].text, tokens[p].line)
          forced[p] = localName(tokens[p].text)
          pending.incl tokens[p].text
        inc p
      grammar.incl p
      var brackets = 0
      while p < finish and not (brackets == 0 and tokens.at(p, ":")):
        if tokens[p].kind == OpToken:
          if tokens[p].text in ["(", "["]: inc brackets
          elif tokens[p].text in [")", "]"]: dec brackets
        inc p
      inlineBody = p
    elif (depth == 0 and word == "var") or (inObject and depth == 1):
      var p = index + 1
      if inObject and depth == 1: p = index
      while p < finish and tokens[p].text != ":":
        if inObject and depth == 1: labels.incl p
        inc p
      inc p
      while p < finish:
        typePositions.incl p
        inc p
    if bodyDepth >= 0:
      # let slot = 2; echo slot
      var brackets = 0
      for p in index ..< finish:
        if tokens[p].kind != OpToken: continue
        case tokens[p].text
        of "(", "[": inc brackets
        of ")", "]": dec brackets
        of ";", ":", "=":
          if brackets == 0 and p + 2 < finish and
              tokens[p + 1].text in ["let", "var", "const"] and
              tokens[p + 2].kind == IdentToken and
              (tokens[p].text != "=" or p == inlineBody):
            let name = tokens[p + 2].text
            checkLocal(name, tokens[p + 2].line)
            grammar.incl p + 1
            forced[p + 2] = localName(name)
            var last = p + 3
            var typed = tokens.at(last, ":")
            while last < finish and not tokens.at(last, ";"):
              if tokens.at(last, "="): typed = false
              if typed and last > p + 3: typePositions.incl last
              inc last
            inlineNames[name] = last
            if inlineBody >= finish and word notin ["if", "elif", "else", "while",
                "with", "block", "loop", "of", "case"]:
              after.incl name
        else: discard
      if word in ["let", "var", "const"] and index + 1 < finish:
        var last = index
        while last < finish and not tokens.at(last, ";"): inc last
        inlineNames[tokens[index + 1].text] = last
    var position = index
    while position < finish:
      var token = tokens[position]
      if position == index and word == "with":
        for name in ["start", "end"]:
          let hook = ld.lookup(module, name)
          token.resourceHooks.add(if hook != nil: hook.internal else: localName(name))
      if position in declarations:
        let symbol = declarations[position]
        token.text = symbol.internal
        token.sourceName = symbol.name
        result.add token
        if routineHeader and word == "proc" and depth > 0 and
            tokens[position + 1].kind != StrToken and token.text != symbol.name:
          result.add Token(kind: StrToken, text: symbol.name, line: token.line)
      elif position in forced:
        token.sourceName = token.text
        token.text = forced[position]
        result.add token
      elif token.kind != IdentToken or position in labels or
          (tokens.at(position + 1, ":") and position > index and
            tokens[position - 1].text in ["(", ","] and
            not tokens.isCaseLabel(position)) or
          position in grammar or
          (position > 0 and tokens[position - 1].text == "$") or
          token.text in ["and", "or", "not", "is", "in", "notin", "downto",
            "countdown", "bitand", "bitor", "bitxor", "bitnot", "shl", "shr",
            "if", "elif", "else", "case", "of", "continue", "break", "return", "discard",
            "true", "false", "none"] or
          (position in typePositions and token.text in
            ["var", "boundedBy", "proc", "func"]) or
          (depth == 0 and word == "type" and token.text == "opaque"):
        if token.kind == OpToken: token.dotHooks = operator(token.text)
        result.add token
      else:
        let name = token.text
        let afterDot = position > index and tokens[position - 1].text == "."
        let methodCall = afterDot and tokens.at(position + 1, "(") and name notin builtinMethods
        let parameterCount = position > index and tokens[position - 1].text == "boundedBy"
        if name in rangeBuiltins and tokens.at(position + 1, "(") and
            position notin typePositions and ld.lookup(module, name) == nil:
          token.text = "@" & name
          token.sourceName = name
          result.add token
        elif (not afterDot and position notin typePositions and (isLocal(name) or
              (position > inlineBody and name in pending) or
              position > inlineNames.getOrDefault(name, high(int)))) or
            (parameterCount and name in pending):
          token.text = localName(name)
          token.sourceName = name
          result.add token
        elif afterDot and not methodCall:
          # Keep the original spelling for fields and builtins. Only the
          # checker knows whether the receiver needs the visible routine.
          if tokens.at(position + 1, "("):
            let hook = ld.lookup(module, name)
            if hook != nil and hook.kind in {RoutineSymbol, ViewSymbol}:
              token.dotHooks = DotHooks(routine: hook.internal)
          else:
            let suffix = name.capitalizeAscii()
            for prefix in ["get", "set"]:
              let hook = ld.lookup(module, prefix & suffix)
              if hook != nil and hook.kind in {RoutineSymbol, ViewSymbol}:
                if token.dotHooks == nil: token.dotHooks = DotHooks()
                if prefix == "get": token.dotHooks.getter = hook.internal
                else: token.dotHooks.setter = hook.internal
          result.add token
        elif name in builtins and name notin rangeBuiltins: result.add token
        else:
          var symbol = ld.lookup(module, name)
          var next = position + 1
          if tokens.at(next, "."): symbol = qualifiedSymbol(symbol)
          var qualified, unresolved = false
          while symbol != nil and symbol.kind == NamespaceSymbol and
              tokens.at(next, ".") and next + 1 < finish and tokens[next + 1].kind == IdentToken:
            qualified = true
            let member = tokens[next + 1]
            symbol = ld.lookupExported(symbol.namespace, member.text)
            if symbol == nil:
              ld.note(member.line, "unknown module member: '" & member.text & "'")
              unresolved = true
              next += 2
              break
            next += 2
            if tokens.at(next, "."): symbol = qualifiedSymbol(symbol)
          if depth == 0 and word == "type" and
              position == index + 3 and next == finish and
              symbol != nil and symbol.kind != TypeSymbol:
            err(token.line, "type alias '" & tokens[index + 1].text &
              "' must name a type")
          if symbol != nil and symbol.kind == AmbiguousSymbol:
            ld.note(token.line, "ambiguous imported name '" & name &
              "'; qualify it with a module name or add an alias")
            unresolved = true
          if unresolved:
            token.text = UnknownName
            token.sourceName = name
            result.add token
            position = next - 1
          elif symbol != nil and symbol.kind == ShaderSymbol and not methodCall:
            # Shader properties are compile-time literals. They need no
            # runtime lookup, generated getter or special native ABI.
            if not tokens.at(next, ".") or next + 1 >= finish or
                tokens[next + 1].text notin ["vertex", "fragment", "compute", "id"]:
              err(token.line, "select .id, .vertex, .fragment or .compute on shader '" & symbol.name & "'")
            if tokens[next + 1].text == "id":
              result.add Token(kind: IntToken, line: token.line, text: $symbol.shader.id)
            else:
              let stage = parseEnum[ShaderStage](tokens[next + 1].text)
              let source = symbol.shader.stages[stage]
              if source.len == 0: err(token.line, "shader '" & symbol.name & "' has no " & $stage & " stage")
              result.add Token(kind: StrToken, line: token.line, text: source)
            position = next + 1
          elif symbol != nil and symbol.kind != NamespaceSymbol and
              (not methodCall or symbol.kind in {RoutineSymbol, ViewSymbol}):
            token.text = symbol.internal
            token.sourceName = symbol.name
            result.add token
            if qualified: position = next - 1
          else:
            if symbol == nil and name.isMathName:
              token.text = MathPrefix & name
              token.sourceName = name
            elif not module.main and symbol == nil and name notin PackNames:
              token.text = localName(name)
              token.sourceName = name
            result.add token
      inc position
    if scopes.len > 0:
      for name in after: scopes[^1].incl name
    if inlineBody < finish - 1:
      if depth == 0: bodyDepth = -1
      pending = initHashSet[string]()
    if routineHeader and bodyDepth < 0: pending = initHashSet[string]()
    index = finish

proc finish(ld: Loader): seq[Token] =
  ld.prefix = "niftyModule"
  var occupied: HashSet[string]
  # Numbered candidates all start with this stem; other names cannot collide.
  for module in ld.order:
    for token in module.tokens:
      if token.kind == IdentToken and token.text.startsWith(ld.prefix):
        occupied.incl token.text
  var serial = 0
  while true:
    var collision = false
    for name in occupied:
      if name.startsWith(ld.prefix): collision = true
    if not collision: break
    inc serial
    ld.prefix = "niftyModule" & $serial & "_"
  for module in ld.order:
    module.prefix = ld.prefix & $module.index & "_"
    for name, symbol in module.locals:
      if symbol.kind != AliasSymbol:
        symbol.internal = if module.main: name else: module.prefix & "s_" & name
  for module in ld.order:
    for name, entry in module.exportedSymbols:
      discard ld.pathLookup(module, entry.target, entry.line)
    module.prepareExportNames()
    for name in module.names: discard ld.lookup(module, name)
  let errors = newErrorList()
  ld.problems = errors
  var complete = true
  for module in ld.order:
    var rewritten: seq[Token]
    var readable = false
    errors.attempt:
      rewritten = ld.rewrite(module, module.tokens, module.declarations,
        module.aliases, module.exportLines)
      readable = true
    complete = complete and readable
    if rewritten.len > 0 and rewritten[^1].kind == EofToken: rewritten.setLen(rewritten.len - 1)
    result.add rewritten
  if not complete: errors.finish()
  var definitions: seq[ModuleLookup]
  for definition in ld.lookups.values: definitions.add definition
  let problems = ld.problems
  ld.problems = nil # A later edit reports its own.
  result.add Token(kind: EofToken, line: 1, moduleLookups: definitions,
    problems: if problems.len > 0: problems else: nil)
  if ld.resolver == nil: ld.cache.saveImportLock()

type
  LoadedProject* = ref object
    ld: Loader
    files*: seq[string]

proc shaders*(project: LoadedProject): seq[ShaderSource] =
  project.ld.shaders

proc loadProject*(mainSrc, mainName, dir: string, portableIo = false,
    resolver: ImportResolver = nil, mainLineOffset = 0,
    defines: seq[string] = @[], mainTokens: sink seq[Token] = @[]):
    tuple[tokens: seq[Token], project: LoadedProject] =
  ## mainTokens optionally supplies file-local tokens for all of mainSrc,
  ## including any host prefix; mainLineOffset is applied during loading.
  srcFiles = @[]
  srcTexts.clear()
  symbolNames.clear()
  let root = if resolver != nil: ""
    elif dir.len > 0: dir else: getCurrentDir()
  let ld = Loader(portableIo: portableIo, extraDefines: defines, root: root,
    resolver: resolver, mainLineOffset: mainLineOffset, mainTokens: mainTokens)
  if resolver == nil:
    ld.standardDirs = standardLibraryDirs()
    ld.cache = initImportCache(root)
  discard ld.load(mainSrc, mainName, true, 1)
  let tokens = ld.finish()
  result = (tokens, LoadedProject(ld: ld, files: srcFiles))

proc compileShaders*(src: string, moduleName = "input", dir = "",
    defines: seq[string] = @[], resolver: ImportResolver = nil): seq[ShaderSource] =
  ## Extract GLSL for tooling without compiling the CPU side of the program.
  let loaded = loadProject(src, moduleName, dir, resolver = resolver, defines = defines)
  if loaded.tokens[^1].problems != nil: loaded.tokens[^1].problems.finish()
  loaded.project.shaders

proc internalName*(lp: LoadedProject, filePath, defName: string): string =
  ## Returns the loader's mangled internal name for a top-level symbol in `filePath`.
  if lp == nil or lp.ld == nil or filePath notin lp.ld.modules: return ""
  let m = lp.ld.modules[filePath]
  if defName in m.locals:
    return m.locals[defName].internal
  ""

proc rewriteDefTokens*(lp: LoadedProject, filePath, defName: string,
    rawTokens: seq[Token], lineOffset = 0): seq[Token] =
  ## Rewrites a single top-level definition's raw tokens using the cached module
  ## namespace, producing parser-ready tokens with identical mangling and line numbers.
  if lp == nil or lp.ld == nil or filePath notin lp.ld.modules:
    err(1, "unknown module in loaded project: " & filePath)
  let orig = lp.ld.modules[filePath]
  var toks = rawTokens
  let base = orig.index * fileLineBase
  for t in toks.mitems:
    t.line = withColumn(base + max(1, t.line.lineNumber + lineOffset),
      t.line.columnNumber)
  if toks.len == 0 or toks[^1].kind != EofToken:
    toks.add Token(kind: EofToken, line: base + 1)
  # Replay the original feature selection for edited routines too.
  for t in toks:
    if t.kind == IdentToken and t.text == "when":
      toks = expandWhen(toks, buildDefines(lp.ld.portableIo, lp.ld.extraDefines))
      break
  var decls: Table[int, Symbol]
  if defName in orig.locals:
    let sym = orig.locals[defName]
    # Locate the declaration's name token on the first non-newline line.
    var i = 0
    while i < toks.len and toks[i].kind in {NewlineToken, IndentToken, DedentToken}:
      inc i
    if i < toks.len:
      let kw = toks[i].text
      if kw in ["const", "var", "type", "object", "enum", "func", "proc"]:
        if i + 1 < toks.len and toks[i + 1].kind == IdentToken and toks[i + 1].text == defName:
          decls[i + 1] = sym
      elif kw == "thread":
        var p = i + 1
        if p < toks.len and toks[p].kind == IntToken: inc p
        if p < toks.len and toks[p].kind == IdentToken and toks[p].text == defName:
          decls[p] = sym
  srcFiles = lp.files
  # Edits retain this namespace; only declaration and directive positions differ.
  result = lp.ld.rewrite(orig, toks, decls)
  if result.len > 0 and result[^1].kind == EofToken:
    result.setLen(result.len - 1)
  var definitions: seq[ModuleLookup]
  for definition in lp.ld.lookups.values: definitions.add definition
  result.add Token(kind: EofToken, line: base + 1, moduleLookups: definitions)

proc loadTokens*(mainSrc, mainName, dir: string, portableIo = false,
    resolver: ImportResolver = nil, mainLineOffset = 0,
    defines: seq[string] = @[], mainTokens: sink seq[Token] = @[]): seq[Token] =
  loadProject(mainSrc, mainName, dir, portableIo, resolver,
    mainLineOffset, defines, mainTokens).tokens

proc loadStandardTokens*(name: string, portableIo = false): seq[Token] =
  let directories = standardLibraryDirs()
  for directory in directories:
    let path = directory / name & ".nifty"
    if fileExists(path):
      let ld = Loader(standardDirs: directories, portableIo: portableIo,
        root: directory, cache: initImportCache(directory))
      discard ld.load(readFile(path), path, true, 1)
      return ld.finish()
  err(1, "cannot find standard library support module '" & name & "'")
