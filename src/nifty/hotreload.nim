## Incremental compilation and hot-code reload for embedded Nifty scripts.
## Supports filesystem directories, zip archives, and in-memory virtual filesystems.
import std/[monotimes, times, os, sequtils, sets, strutils, tables]
import common, lexer, loader, parser, types, scripting, scriptlibraries
import backend/[irs, ircache]

type
  FileStamp* = object
    mtimeNs*: int64
    size*: int64
    revision*: int64
    hash*: string

  ScriptFileProvider* = object
    statFile*: proc(path: string): tuple[exists: bool, stamp: FileStamp] {.closure.}
    readFile*: proc(path: string): string {.closure.}

  MemoryFileEntry = object
    content: string
    revision: int64

  MemoryFileStore* = ref object
    files: Table[string, MemoryFileEntry]
    nextRevision: int64

  DefKind = enum
    DefConst, DefType, DefGlobal, DefRoutine, DefExtern

  DefUnit = object
    kind: DefKind
    name: string
    internalName: string
    sigHash: uint64
    bodyHash: uint64
    tokens: seq[Token]
    isGeneric: bool

  FileSnapshot = object
    path: string
    stamp: FileStamp
    source: string
    importsHash: uint64
    defs: seq[DefUnit]
    defByName: Table[string, int]

  ReloadStats* = object
    checkedFiles*: int
    changedFiles*: int
    unchangedDefs*: int
    recompiledDefs*: int
    nativeCacheHits*: int
    nativeCacheMisses*: int
    fullRecompile*: bool
    elapsedMs*: float64

  HotProgram* = ref object
    entryPath: string
    provider: ScriptFileProvider
    host: Host
    limits: Limits
    backend: ScriptBackend
    program*: Program
    loaded: LoadedProject
    module: Module
    templates: seq[Routine]
    dataNames: Table[string, string]
    files: OrderedTable[string, FileSnapshot]
    defFile: Table[string, tuple[path: string, sourceName: string]]
    deps: Table[string, HashSet[string]]
    revDeps: Table[string, HashSet[string]]
    overloadedNames: HashSet[string]
    meterCache: Table[uint64, IrFunction]
    codeCache: NativeCodeCache

proc customFileProvider*(
    statFile: proc(path: string): tuple[exists: bool, stamp: FileStamp] {.closure.},
    readFile: proc(path: string): string {.closure.}): ScriptFileProvider =
  ScriptFileProvider(statFile: statFile, readFile: readFile)

proc normalizeVirtualPath(path: string): string =
  var p = path.replace('\\', '/')
  while p.startsWith("./"): p = p[2 .. ^1]
  while p.startsWith("/"): p = p[1 .. ^1]
  var parts: seq[string]
  for part in p.split('/'):
    if part in ["", "."]: continue
    if part == "..":
      if parts.len == 0: return ""
      parts.setLen(parts.len - 1)
    else:
      parts.add part
  parts.join("/")

proc fsFileProvider*(rootDir: string): ScriptFileProvider =
  ## Creates a file provider backed by a local directory on disk.
  let root = absolutePath(rootDir).normalizedPath()
  proc resolveFs(path: string): string =
    let norm = normalizeVirtualPath(path)
    if norm.len == 0: return ""
    let full = (root / norm).normalizedPath()
    if full != root and not full.startsWith(root & $DirSep):
      return ""
    full
  result.statFile = proc(path: string): tuple[exists: bool, stamp: FileStamp] =
    let full = resolveFs(path)
    if full.len == 0 or not fileExists(full):
      return (false, FileStamp())
    let info = getFileInfo(full)
    let t = info.lastWriteTime
    let ns = t.toUnix * 1_000_000_000'i64 + t.nanosecond
    (true, FileStamp(mtimeNs: ns, size: info.size))
  result.readFile = proc(path: string): string =
    let full = resolveFs(path)
    if full.len == 0 or not fileExists(full):
      raise newException(ScriptError, "script file not found: " & path)
    readFile(full)

proc newMemoryFileStore*(): MemoryFileStore =
  MemoryFileStore(files: initTable[string, MemoryFileEntry](), nextRevision: 1)

proc setFile*(store: MemoryFileStore, path, content: string) =
  let norm = normalizeVirtualPath(path)
  if norm.len == 0:
    raise newException(ScriptError, "invalid virtual script path: " & path)
  inc store.nextRevision
  store.files[norm] = MemoryFileEntry(content: content, revision: store.nextRevision)

proc removeFile*(store: MemoryFileStore, path: string) =
  let norm = normalizeVirtualPath(path)
  store.files.del(norm)

proc provider*(store: MemoryFileStore): ScriptFileProvider =
  result.statFile = proc(path: string): tuple[exists: bool, stamp: FileStamp] =
    let norm = normalizeVirtualPath(path)
    if norm notin store.files:
      return (false, FileStamp())
    let e = store.files[norm]
    (true, FileStamp(revision: e.revision, size: int64(e.content.len)))
  result.readFile = proc(path: string): string =
    let norm = normalizeVirtualPath(path)
    if norm notin store.files:
      raise newException(ScriptError, "virtual script file not found: " & path)
    store.files[norm].content

template mixHash(h: var uint64, v: uint64) =
  h = (h xor v) * 0x100000001b3'u64

proc hashTokens(toks: openArray[Token]): uint64 =
  ## Canonical token hash ignoring source line numbers and blank newlines.
  result = 0xcbf29ce484222325'u64
  var prevNewline = true
  for t in toks:
    if t.kind == EofToken: continue
    if t.kind == NewlineToken:
      if prevNewline: continue
      prevNewline = true
    else:
      prevNewline = false
    result.mixHash(uint64(ord(t.kind)))
    result.mixHash(uint64(t.text.len))
    for c in t.text:
      result.mixHash(uint64(ord(c)))

proc splitTopDefs(toks: openArray[Token]): tuple[importsHash: uint64, defs: seq[DefUnit],
    defByName: Table[string, int], hasDuplicateNames: bool] =
  ## Splits a file's token stream into top-level directives and definitions.
  var importToks: seq[Token]
  var i = 0
  let n = toks.len
  while i < n and toks[i].kind != EofToken:
    while i < n and toks[i].kind == NewlineToken: inc i
    if i >= n or toks[i].kind == EofToken: break
    let start = i
    var depth = 0
    var hadIndent = false
    var firstLineEnd = -1
    while i < n and toks[i].kind != EofToken:
      if toks[i].kind == IndentToken:
        inc depth
        hadIndent = true
      elif toks[i].kind == DedentToken:
        dec depth
        if depth == 0 and hadIndent:
          inc i
          break
      elif toks[i].kind == NewlineToken and depth == 0:
        if firstLineEnd < 0: firstLineEnd = i
        # Check if next non-newline token indents (continuing this top-level block).
        var peek = i + 1
        while peek < n and toks[peek].kind == NewlineToken: inc peek
        if peek < n and toks[peek].kind == IndentToken:
          i = peek
          continue
        inc i
        break
      inc i
    if firstLineEnd < 0: firstLineEnd = i
    let kw = toks[start].text
    if kw in ["import", "export", "when"]:
      for k in start ..< i: importToks.add toks[k]
      continue
    var unit: DefUnit
    var valid = true
    if kw == "const" and start + 1 < firstLineEnd and toks[start + 1].kind == IdentToken:
      unit.kind = DefConst
      unit.name = toks[start + 1].text
    elif kw in ["type", "object", "enum"] and start + 1 < firstLineEnd and toks[start + 1].kind == IdentToken:
      unit.kind = DefType
      unit.name = toks[start + 1].text
    elif kw == "var" and start + 1 < firstLineEnd and toks[start + 1].kind == IdentToken:
      unit.kind = DefGlobal
      unit.name = toks[start + 1].text
    elif kw == "extern":
      unit.kind = DefExtern
      unit.name = "__extern_" & $result.defs.len
    elif kw in ["func", "proc", "thread"]:
      unit.kind = DefRoutine
      var namePos = start + 1
      if kw == "thread" and namePos < firstLineEnd and toks[namePos].kind == IntToken:
        inc namePos
      if namePos < firstLineEnd and toks[namePos].kind == IdentToken:
        unit.name = toks[namePos].text
        if namePos + 1 < firstLineEnd and toks[namePos + 1].text == "[":
          unit.isGeneric = true
        for j in namePos + 1 ..< firstLineEnd:
          if toks[j].text == "$" or (toks[j].kind == IdentToken and
              toks[j].text in ["proc", "func"]): unit.isGeneric = true
      else:
        valid = false
    else:
      valid = false
    if not valid:
      for k in start ..< i: importToks.add toks[k]
      continue
    unit.tokens = toks[start ..< i]
    unit.bodyHash = hashTokens(unit.tokens)
    if unit.kind == DefRoutine:
      unit.sigHash = hashTokens(toks[start ..< firstLineEnd])
    else:
      unit.sigHash = unit.bodyHash
    if unit.name in result.defByName:
      result.hasDuplicateNames = true
    result.defByName[unit.name] = result.defs.len
    result.defs.add unit
  result.importsHash = hashTokens(importToks)

proc scalarConst(hot: HotProgram, path, name, internal: string,
    unit: DefUnit): bool =
  ## Whether a const was and still is a scalar. Tables live in global storage.
  if not hot.module.consts.anyIt(it.name == internal): return false
  let mainName = if hot.entryPath == "host.nifty": "script.nifty" else: hot.entryPath
  let lookupPath = if path == hot.entryPath: mainName else: path
  let tokens = hot.loaded.rewriteDefTokens(lookupPath, name, unit.tokens)
  try:
    parseWithBase(tokens, hot.module, excludeName = internal).consts.len == 1
  except NiftyError:
    false # Another edited const may explain it; a full compile decides.

proc collectTypeDeps(t: Typ, known: HashSet[string], dst: var HashSet[string],
    visited: var HashSet[pointer]) =
  if t == nil: return
  let p = cast[pointer](t)
  if p in visited: return
  visited.incl p
  if t.name.len > 0 and t.name in known:
    dst.incl t.name
  collectTypeDeps(t.elem, known, dst, visited)
  collectTypeDeps(t.val, known, dst, visited)
  collectTypeDeps(t.index, known, dst, visited)
  for f in t.fields:
    collectTypeDeps(f.typ, known, dst, visited)
  for m in t.members:
    collectTypeDeps(m, known, dst, visited)

proc collectExprDeps(e: Expr, known: HashSet[string], dst: var HashSet[string],
    visited: var HashSet[pointer]) =
  if e == nil: return
  collectTypeDeps(e.typ, known, dst, visited)
  if e.kind in {IdentExpr, CallExpr, MethodExpr} and e.sval in known:
    dst.incl e.sval
  for k in e.kids:
    collectExprDeps(k, known, dst, visited)

proc collectStmtDeps(stmts: seq[Stmt], known: HashSet[string], dst: var HashSet[string],
    visited: var HashSet[pointer]) =
  for s in stmts:
    collectTypeDeps(s.typ, known, dst, visited)
    collectTypeDeps(s.typ2, known, dst, visited)
    for e in [s.init, s.lhs, s.rhs, s.value, s.cond, s.lo, s.hi]:
      collectExprDeps(e, known, dst, visited)
    for a in s.args:
      collectExprDeps(a, known, dst, visited)
    for h in s.resourceHooks:
      if h in known: dst.incl h
    collectStmtDeps(s.body, known, dst, visited)
    for br in s.elifs:
      collectExprDeps(br.cond, known, dst, visited)
      collectStmtDeps(br.body, known, dst, visited)
    collectStmtDeps(s.elseBody, known, dst, visited)

proc buildDepGraph(m: Module): tuple[deps, revDeps: Table[string, HashSet[string]]] =
  var known: HashSet[string]
  for c in m.consts: known.incl c.name
  for t in m.types: known.incl t.name
  for g in m.globals: known.incl g.name
  for r in m.routines: known.incl r.name

  for t in m.types:
    var d: HashSet[string]
    var visited: HashSet[pointer]
    collectTypeDeps(t.typ, known, d, visited)
    d.excl t.name
    result.deps[t.name] = d
  for g in m.globals:
    var d: HashSet[string]
    var visited: HashSet[pointer]
    collectTypeDeps(g.typ, known, d, visited)
    d.excl g.name
    result.deps[g.name] = d
  for r in m.routines:
    var d: HashSet[string]
    var visited: HashSet[pointer]
    for p in r.params:
      collectTypeDeps(p.typ, known, d, visited)
    collectTypeDeps(r.ret, known, d, visited)
    collectStmtDeps(r.body, known, d, visited)
    d.excl r.name
    result.deps[r.name] = d

  for src, targets in result.deps:
    for tgt in targets:
      result.revDeps.mgetOrPut(tgt, initHashSet[string]()).incl src

proc transitiveDependents(revDeps: Table[string, HashSet[string]],
    roots: HashSet[string]): HashSet[string] =
  var queue: seq[string]
  for r in roots:
    result.incl r
    queue.add r
  var head = 0
  while head < queue.len:
    let cur = queue[head]
    inc head
    if cur in revDeps:
      for dep in revDeps[cur]:
        if dep notin result:
          result.incl dep
          queue.add dep

proc addRawTokenDeps(hot: HotProgram, filePath: string, unit: DefUnit) =
  ## Also records const/type/routine references from raw tokens (e.g. consts folded
  ## into integer range bounds by the parser, which no longer appear as IdentExpr).
  if unit.internalName.len == 0: return
  let mainName = if hot.entryPath == "host.nifty": "script.nifty" else: hot.entryPath
  let lookupPath = if filePath == hot.entryPath: mainName else: filePath
  let rewritten = hot.loaded.rewriteDefTokens(lookupPath, unit.name, unit.tokens)
  for tok in rewritten:
    if tok.kind == IdentToken and tok.text != unit.internalName:
      if tok.text in hot.defFile:
        hot.deps.mgetOrPut(unit.internalName, initHashSet[string]()).incl tok.text
        hot.revDeps.mgetOrPut(tok.text, initHashSet[string]()).incl unit.internalName

proc updateDepsFor(hot: HotProgram, routineNames: HashSet[string]) =
  ## Incrementally refreshes deps/revDeps for only the recompiled routines.
  var known: HashSet[string]
  for c in hot.module.consts: known.incl c.name
  for t in hot.module.types: known.incl t.name
  for g in hot.module.globals: known.incl g.name
  for r in hot.module.routines: known.incl r.name
  var rByName: Table[string, Routine]
  for r in hot.module.routines: rByName[r.name] = r
  for rname in routineNames:
    if rname in hot.deps:
      for oldTgt in hot.deps[rname]:
        if oldTgt in hot.revDeps:
          hot.revDeps[oldTgt].excl rname
    var d: HashSet[string]
    if rname in rByName:
      let r = rByName[rname]
      var visited: HashSet[pointer]
      for p in r.params:
        collectTypeDeps(p.typ, known, d, visited)
      collectTypeDeps(r.ret, known, d, visited)
      collectStmtDeps(r.body, known, d, visited)
      d.excl r.name
    hot.deps[rname] = d
    for tgt in d:
      hot.revDeps.mgetOrPut(tgt, initHashSet[string]()).incl rname
    if rname in hot.defFile:
      let (fpath, sname) = hot.defFile[rname]
      let snap = hot.files[fpath]
      if sname in snap.defByName:
        hot.addRawTokenDeps(fpath, snap.defs[snap.defByName[sname]])

proc rebuildGraphs(hot: HotProgram) =
  let (d, rd) = buildDepGraph(hot.module)
  hot.deps = d
  hot.revDeps = rd
  hot.overloadedNames.clear()
  var groupCounts: Table[string, int]
  for r in hot.module.routines:
    let grp = if r.groupName.len > 0: r.groupName else: r.name
    groupCounts[grp] = groupCounts.getOrDefault(grp, 0) + 1
  for grp, cnt in groupCounts:
    if cnt > 1: hot.overloadedNames.incl grp
  # Add raw-token references so consts folded during parsing still trigger dependent recompiles.
  for path, snap in hot.files:
    for unit in snap.defs:
      hot.addRawTokenDeps(path, unit)

proc fullCompile(hot: HotProgram, existingSources: Table[string, string]): int =
  ## Runs a full load+parse+check+lower+emit using `existingSources` for unchanged files
  ## and reading newly discovered files from `hot.provider`. Returns total def count.
  validateLimits(hot.limits)
  let entryNorm = hot.entryPath
  let entryStat = hot.provider.statFile(entryNorm)
  if not entryStat.exists:
    raise newException(ScriptError, "script entry file not found: " & entryNorm)
  let entrySource =
    if entryNorm in existingSources: existingSources[entryNorm]
    else: hot.provider.readFile(entryNorm)
  var entryTokens = validateScriptTokens(entrySource, hot.limits, entryNorm)
  var totalTokens = entryTokens.len
  let entrySplit = splitTopDefs(entryTokens)
  var totalSource = int64(entrySource.len)
  let hostSource = scriptPrelude(hot.host)
  var hostTokens = validateScriptTokens(hostSource, hot.limits, "host.nifty")
  totalSource += int64(hostSource.len)
  if totalSource > hot.limits.maxSourceBytes:
    raise newException(ScriptError, "script source limit exceeded")

  var newFiles = initOrderedTable[string, FileSnapshot]()
  newFiles[entryNorm] = FileSnapshot(
    path: entryNorm, stamp: entryStat.stamp, source: entrySource,
    importsHash: entrySplit.importsHash, defs: entrySplit.defs,
    defByName: entrySplit.defByName)

  let hostMods = hostModules(hot.host)
  var seen = initHashSet[string]()
  let resolver: ImportResolver = proc(parent, request: string, bare: bool): ImportSource =
    var path = scriptModulePath(parent, request, bare)
    if path == "host.nifty":
      return ImportSource(identity: path, source: hostSource, tokens: move(hostTokens))
    if not hostAllowImports(hot.host):
      raise newException(ScriptError, "imports are disabled for scripts: " & request)
    if parent.isLibraryPath:
      path = libraryImport(path, request, bare)
      if path.len == 0: return
      return ImportSource(identity: path, source: librarySource(path))
    var src = ""
    var fromProvider = false
    var st: tuple[exists: bool, stamp: FileStamp]
    st = hot.provider.statFile(path)
    if not st.exists and bare:
      let rootPath = scriptModulePath("", request, true)
      let st2 = hot.provider.statFile(rootPath)
      if st2.exists:
        path = rootPath
        st = st2
    if st.exists:
      fromProvider = true
      src = if path in existingSources: existingSources[path]
            else: hot.provider.readFile(path)
    else:
      if bare and path notin hostMods: path = scriptModulePath("", request, true)
      if path notin hostMods:
        if bare: path = libraryPath(request)
        if bare and path.len > 0:
          return ImportSource(identity: path, source: librarySource(path))
        return
      src = hostMods[path]
    var tokens: seq[Token]
    if path notin seen:
      seen.incl path
      totalSource += int64(src.len)
      if totalSource > hot.limits.maxSourceBytes:
        raise newException(ScriptError, "script source limit exceeded")
      tokens = validateScriptTokens(src, hot.limits, path)
      totalTokens += tokens.len
      if totalTokens > hot.limits.maxTokens:
        raise newException(ScriptError, "script token limit exceeded")
      if seen.len > 128:
        raise newException(ScriptError, "script module limit exceeded")
      if fromProvider:
        let sp = splitTopDefs(tokens)
        newFiles[path] = FileSnapshot(
          path: path, stamp: st.stamp, source: src,
          importsHash: sp.importsHash, defs: sp.defs, defByName: sp.defByName)
    ImportSource(identity: path, source: src, tokens: move(tokens))

  let mainName = if entryNorm == "host.nifty": "script.nifty" else: entryNorm
  let (tokens, loaded) = loadProject("import host\n" & entrySource, mainName, "",
    resolver = resolver, mainLineOffset = -1, defines = hot.host.hostDefines,
    mainTokens = scriptEntryTokens(move(entryTokens)))
  let m = parse(tokens, keepGoing = true)
  # Checking replaces generic declarations with their concrete instances.
  # Keep the templates so an edited caller can resolve them again.
  var templates: seq[Routine]
  for r in m.routines:
    if r.generic: templates.add r
  let dataNames = prepareScriptModule(m, hot.host, hot.limits)
  let prog = finishScriptProgram(m, dataNames, hot.host, hot.limits, mainName,
    hot.backend, addr hot.meterCache, addr hot.codeCache)
  prog.shaders = loaded.shaders

  # Commit state atomically only after full compilation succeeds.
  hot.loaded = loaded
  hot.module = m
  hot.templates = templates
  hot.dataNames = dataNames
  hot.program = prog
  hot.files = newFiles
  hot.defFile.clear()
  var totalDefs = 0
  for path, snap in hot.files.mpairs:
    let lookupPath = if path == entryNorm: mainName else: path
    for i in 0 ..< snap.defs.len:
      let iname = loaded.internalName(lookupPath, snap.defs[i].name)
      snap.defs[i].internalName = iname
      if iname.len > 0:
        hot.defFile[iname] = (path, snap.defs[i].name)
      inc totalDefs
  hot.rebuildGraphs()
  totalDefs

proc initHotProgram*(entryPath: string, provider: ScriptFileProvider,
    host: Host = initHost(allowImports = true),
    limits = defaultLimits(),
    backend = AutoScript): HotProgram =
  ## Compiles a multi-file script project and enables fast incremental hot-code reloads.
  let norm = normalizeVirtualPath(entryPath)
  if norm.len == 0:
    raise newException(ScriptError, "invalid entry script path: " & entryPath)
  new(result)
  result.entryPath = norm
  result.provider = provider
  result.host = host
  result.limits = limits
  result.backend = backend
  try:
    discard result.fullCompile(initTable[string, string]())
  except ScriptError:
    raise
  except NiftyError as error:
    raise scriptError(error)

proc incrementalRecompile(hot: HotProgram,
    newSnaps: Table[string, FileSnapshot],
    changedConsts: HashSet[string],
    dirtyRoutines: HashSet[string]): int =
  ## Re-parses, re-checks, re-lowers, and re-emits only the affected defs.
  let mainName = if hot.entryPath == "host.nifty": "script.nifty" else: hot.entryPath
  let backupConsts = hot.module.consts
  let backupGlobals = hot.module.globals
  let backupRoutines = hot.module.routines
  let backupLookups = hot.module.moduleLookups
  let backupFiles = hot.files
  try:
    # 1. Update changed constants first so dependent routine signatures/ranges see new values.
    var constIdx: Table[string, int]
    for i, c in hot.module.consts: constIdx[c.name] = i
    for original in backupConsts:
      # Declaration order, since a const may use the ones before it.
      let cname = original.name
      if cname notin changedConsts: continue
      let (fpath, sname) = hot.defFile[cname]
      let snap = if fpath in newSnaps: newSnaps[fpath] else: hot.files[fpath]
      let unit = snap.defs[snap.defByName[sname]]
      let lookupPath = if fpath == hot.entryPath: mainName else: fpath
      let lineOff = if fpath == hot.entryPath: 0 else: 0
      let toks = hot.loaded.rewriteDefTokens(lookupPath, sname, unit.tokens, lineOff)
      let parsed = parseWithBase(toks, hot.module, excludeName = cname)
      if parsed.consts.len != 1 or cname notin constIdx:
        raise newException(ScriptError, "incremental const update failed for " & sname)
      hot.module.consts[constIdx[cname]] = parsed.consts[0]

    # 2. Re-parse ONLY the dirty routines (changed + transitive dependents).
    var routineIdx: Table[string, int]
    for i, r in hot.module.routines: routineIdx[r.name] = i
    for rname in dirtyRoutines:
      if rname notin hot.defFile or rname notin routineIdx: continue
      let (fpath, sname) = hot.defFile[rname]
      let snap = if fpath in newSnaps: newSnaps[fpath] else: hot.files[fpath]
      if sname notin snap.defByName: continue
      let unit = snap.defs[snap.defByName[sname]]
      let lookupPath = if fpath == hot.entryPath: mainName else: fpath
      let toks = hot.loaded.rewriteDefTokens(lookupPath, sname, unit.tokens)
      let parsed = parseWithBase(toks, hot.module)
      if parsed.routines.len != 1:
        raise newException(ScriptError, "incremental routine parse failed for " & sname)
      hot.module.routines[routineIdx[rname]] = parsed.routines[0]
      # check() consumes scoped overload views after resolving calls. A
      # re-parsed caller needs the loader's lookup table on every edit.
      hot.module.moduleLookups = parsed.moduleLookups

    # 3. Run checker skipping every clean routine!
    hot.module.routines = hot.templates & hot.module.routines
    var skipChecked: HashSet[string]
    for r in hot.module.routines:
      if not r.hostBinding and not r.observer and not r.generic and r.name notin dirtyRoutines:
        skipChecked.incl r.name
    let dataNames = prepareScriptModule(hot.module, hot.host, hot.limits, skipChecked)
    let prog = finishScriptProgram(hot.module, dataNames, hot.host, hot.limits,
      mainName, hot.backend, addr hot.meterCache, addr hot.codeCache)
    prog.shaders = hot.loaded.shaders

    # 4. Commit snapshots & update dependency graph.
    hot.dataNames = dataNames
    hot.program = prog
    for path, snap in newSnaps:
      var committed = snap
      let lookupPath = if path == hot.entryPath: mainName else: path
      for i in 0 ..< committed.defs.len:
        committed.defs[i].internalName = hot.loaded.internalName(lookupPath, committed.defs[i].name)
      hot.files[path] = committed
    var updated = dirtyRoutines
    for r in hot.module.routines:
      if r.instanceKey.len > 0 and r.name notin hot.deps: updated.incl r.name
    hot.updateDepsFor(updated)
    result = changedConsts.len + dirtyRoutines.len
  except CatchableError:
    hot.module.consts = backupConsts
    hot.module.globals = backupGlobals
    hot.module.routines = backupRoutines
    hot.module.moduleLookups = backupLookups
    hot.files = backupFiles
    raise

proc checkForChanges*(hot: HotProgram): ReloadStats =
  ## Checks all tracked files for modifications and incrementally recompiles
  ## only changed definitions and their transitive dependents.
  let t0 = getMonoTime()
  let hitsBefore = hot.codeCache.hits
  let missesBefore = hot.codeCache.misses
  defer:
    result.nativeCacheHits = hot.codeCache.hits - hitsBefore
    result.nativeCacheMisses = hot.codeCache.misses - missesBefore
    result.elapsedMs = float64((getMonoTime() - t0).inNanoseconds) / 1_000_000.0

  var changedPaths: seq[string]
  var newSources: Table[string, string]
  var newStamps: Table[string, FileStamp]
  var missingFile = false

  for path, snap in hot.files:
    inc result.checkedFiles
    let st = hot.provider.statFile(path)
    if not st.exists:
      missingFile = true
      changedPaths.add path
      continue
    if st.stamp != snap.stamp:
      let src = hot.provider.readFile(path)
      if src != snap.source:
        changedPaths.add path
        newSources[path] = src
        newStamps[path] = st.stamp
      else:
        # Stamp changed (e.g. file touched) but content is byte-identical.
        hot.files[path].stamp = st.stamp

  if changedPaths.len == 0:
    return

  result.changedFiles = changedPaths.len
  try:
    if missingFile:
      result.fullRecompile = true
      var cacheSources = initTable[string, string]()
      for path, snap in hot.files:
        if path in newSources: cacheSources[path] = newSources[path]
        elif path notin changedPaths: cacheSources[path] = snap.source
      result.recompiledDefs = hot.fullCompile(cacheSources)
      return

    var needsFull = false
    var newSnaps: Table[string, FileSnapshot]
    var dirtyBodyRoutines: HashSet[string]
    var dirtySigRoutines: HashSet[string]
    var dirtyConsts: HashSet[string]
    var dirtyStructural: HashSet[string]

    for path in changedPaths:
      let src = newSources[path]
      let tokens = validateScriptTokens(src, hot.limits, path)
      let sp = splitTopDefs(tokens)
      let old = hot.files[path]
      var snap = FileSnapshot(
        path: path, stamp: newStamps[path], source: src,
        importsHash: sp.importsHash, defs: sp.defs, defByName: sp.defByName)
      newSnaps[path] = snap

      if sp.importsHash != old.importsHash or sp.hasDuplicateNames or
          sp.defs.len != old.defs.len:
        needsFull = true
        continue

      for i, d in sp.defs:
        if d.name notin old.defByName:
          needsFull = true
          break
        let oldDef = old.defs[old.defByName[d.name]]
        if d.kind != oldDef.kind or d.isGeneric != oldDef.isGeneric:
          needsFull = true
          break
        if d.bodyHash == oldDef.bodyHash:
          inc result.unchangedDefs
          continue
        let iname = oldDef.internalName
        if iname.len == 0:
          needsFull = true
          break
        case d.kind
        of DefRoutine:
          if d.isGeneric or iname in hot.overloadedNames:
            needsFull = true
            dirtyStructural.incl iname
          elif d.sigHash == oldDef.sigHash:
            dirtyBodyRoutines.incl iname
          else:
            dirtySigRoutines.incl iname
        of DefConst:
          if hot.scalarConst(path, d.name, iname, d):
            dirtyConsts.incl iname
          else:
            needsFull = true
            dirtyStructural.incl iname
        of DefType, DefGlobal, DefExtern:
          needsFull = true
          dirtyStructural.incl iname

    if not needsFull and dirtyBodyRoutines.len == 0 and
        dirtySigRoutines.len == 0 and dirtyConsts.len == 0:
      # Only comments or whitespace changed in the edited files — zero recompilation!
      for path, snap in newSnaps:
        hot.files[path].stamp = snap.stamp
        hot.files[path].source = snap.source
      return

    if not needsFull:
      var affectedRoutines = dirtyBodyRoutines
      # Signature changes invalidate the routine itself and its direct callers
      # (early-cutoff: callers' own signatures did not change, so callers-of-callers stay clean).
      for rname in dirtySigRoutines:
        affectedRoutines.incl rname
        if rname in hot.revDeps:
          for caller in hot.revDeps[rname]:
            if caller in hot.defFile:
              let (fpath, sname) = hot.defFile[caller]
              let snap = if fpath in newSnaps: newSnaps[fpath] else: hot.files[fpath]
              let def = snap.defs[snap.defByName[sname]]
              if def.kind == DefRoutine and not def.isGeneric and caller notin hot.overloadedNames:
                affectedRoutines.incl caller
              else:
                needsFull = true
                break
            else:
              # An instance or a union dispatcher keeps the old signature.
              needsFull = true
              break
      # Const changes invalidate direct dependents; only propagate past a dependent
      # routine if the const appears in that routine's signature (header tokens).
      if not needsFull and dirtyConsts.len > 0:
        var queue: seq[string]
        var visited = dirtyConsts
        for c in dirtyConsts: queue.add c
        var head = 0
        while head < queue.len and not needsFull:
          let cur = queue[head]
          inc head
          if cur notin hot.revDeps: continue
          for dep in hot.revDeps[cur]:
            if dep in visited: continue
            visited.incl dep
            if dep notin hot.defFile:
              needsFull = true
              break
            let (fpath, sname) = hot.defFile[dep]
            let snap = if fpath in newSnaps: newSnaps[fpath] else: hot.files[fpath]
            let def = snap.defs[snap.defByName[sname]]
            if def.kind == DefRoutine and not def.isGeneric and dep notin hot.overloadedNames:
              affectedRoutines.incl dep
              # Check if `cur` appears in this routine's signature header (up to first newline).
              let mainName = if hot.entryPath == "host.nifty": "script.nifty" else: hot.entryPath
              let lookupPath = if fpath == hot.entryPath: mainName else: fpath
              var headerLen = def.tokens.len
              for idx, t in def.tokens:
                if t.kind == NewlineToken:
                  headerLen = idx
                  break
              let hdrToks = hot.loaded.rewriteDefTokens(lookupPath, sname, def.tokens[0 ..< headerLen])
              var inHeader = false
              for t in hdrToks:
                if t.kind == IdentToken and t.text == cur:
                  inHeader = true
                  break
              if inHeader:
                queue.add dep
            elif def.kind == DefConst and hot.module.consts.anyIt(it.name == dep):
              dirtyConsts.incl dep
              queue.add dep
            else:
              needsFull = true
              break

      if not needsFull:
        try:
          result.recompiledDefs = hot.incrementalRecompile(newSnaps, dirtyConsts, affectedRoutines)
          return
        except StaleCheckError:
          discard # Untouched callers relied on the old effects: check them all.

    # Structural fallback (imports/types/globals/added or removed defs):
    # still reuses cached sources for untouched files AND native codegen cache for untouched IR!
    result.fullRecompile = true
    var cacheSources = initTable[string, string]()
    for path, snap in hot.files:
      if path in newSources: cacheSources[path] = newSources[path]
      else: cacheSources[path] = snap.source
    let totalDefs = hot.fullCompile(cacheSources)
    if dirtyStructural.len > 0:
      let affected = transitiveDependents(hot.revDeps, dirtyStructural)
      result.recompiledDefs = max(affected.len, 1)
    else:
      result.recompiledDefs = totalDefs
  except ScriptError:
    raise
  except NiftyError as error:
    # Only a full compilation loads every text that describe() shows.
    srcTexts.clear()
    let mainName = if hot.entryPath == "host.nifty": "script.nifty" else: hot.entryPath
    for path, snap in hot.files:
      srcTexts[if path == hot.entryPath: mainName else: path] =
        newSources.getOrDefault(path, snap.source)
    raise scriptError(error)

proc syncRuntime*(hot: HotProgram, runtime: Runtime): bool =
  ## Syncs a live Runtime to the latest compiled Program, preserving globals when compatible.
  runtime.swapProgram(hot.program)
