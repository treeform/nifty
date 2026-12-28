## Storage paths: which facts, borrows, and calls one write can reach.
##
## A write reaches everything at or below its place. Two indexes may be equal
## unless both are constants, and a var parameter also stands for each global
## place some caller passes to it (Routine.aliases).

type Writes = Table[Place, bool] # Place -> can it change a container's length?

const AnyStep = "*" # Matches every remaining step.

proc placeType(c: Ctx, e: Expr): Typ =
  ## A path's type, from checking when done, otherwise from declarations.
  if e.typ != nil:
    return e.typ
  case e.kind
  of FieldExpr:
    deOpt(c.placeType(e.kids[0])).storedField(e.sval)
  of IndexExpr:
    let base = deOpt(c.placeType(e.kids[0]))
    if base == nil: nil
    elif base.kind in {ArrayType, SeqType}: base.elem
    elif base.kind in {DenseMapType, SparseMapType}: base.val
    else: nil
  else:
    c.declTypeOf(e)

proc placeOf(c: Ctx, e: Expr, general = false): Place =
  ## Names storage; empty for temporaries. General paths outlive this point,
  ## so their variable indexes become unknown.
  case e.kind
  of IdentExpr:
    result = @[e.sval]
  of UnionProjectExpr:
    result = c.placeOf(e.kids[0], general)
  of FieldExpr:
    result = c.placeOf(e.kids[0], general)
    if result.len > 0:
      result.add e.sval
  of IndexExpr:
    result = c.placeOf(e.kids[0], general)
    if result.len > 0:
      let base = c.placeType(e.kids[0])
      let known = c.tryConstEval(e.kids[1])
      result.add(
        if base == nil or base.kind notin {ArrayType, SeqType, StringType}:
          AnyStep # A map write can also add the key.
        elif known.known: "[" & $known.val & "]"
        elif not general and e.kids[1].kind == IdentExpr:
          "[@" & e.kids[1].sval & "]"
        else: "[?]")
  else:
    discard

proc placeText(place: Place): string =
  ## Spells a path for a message, hiding generated index names.
  for i, step in place:
    if step == AnyStep: result.add "[...]"
    elif step[0] != '[': result.add (if i > 0: "." else: "") & step
    elif step.startsWith("[@") and not step.startsWith("[@__"):
      result.add "[" & step[2 .. ^1]
    elif step[1] in {'0' .. '9'}: result.add step
    else: result.add "[...]"

proc reaches(written, place: Place): bool =
  ## Whether a write to one path can change the storage named by another.
  for i, step in written:
    if step == AnyStep:
      return true
    if i >= place.len:
      return false
    let other = place[i]
    if other == AnyStep:
      return true
    if step != other and not (step[0] == '[' and other[0] == '[' and
        (step[1] in {'?', '@'} or other[1] in {'?', '@'})):
      return false
  true

proc views(c: Ctx, place: Place): seq[Place] =
  ## Every name of the same storage: the path itself, and through a var
  ## parameter the global places it may stand for.
  result.add place
  if place.len > 0 and c.cur != nil and place[0] in c.cur.aliases:
    for source in c.cur.aliases[place[0]]:
      result.add source & place[1 .. ^1]

proc otherNames(c: Ctx, name: string): HashSet[string] =
  ## Roots that may name part of the same storage: the globals behind a var
  ## parameter, the parameters behind a global, and parameters that share one.
  if c.cur == nil or c.cur.aliases.len == 0:
    return
  var globals = [name].toHashSet
  for source in c.cur.aliases.getOrDefault(name):
    globals.incl source[0]
  for parameter, sources in c.cur.aliases:
    for source in sources:
      if source[0] in globals: result.incl parameter
  result.incl globals
  result.excl name

proc withOtherNames(c: Ctx, names: HashSet[string]): HashSet[string] =
  ## Adds every other name of the storage that these roots may write.
  result = names
  if c.cur != nil and c.cur.aliases.len > 0:
    for name in names: result.incl c.otherNames(name)

proc mayReach(c: Ctx, written, place: Place): bool =
  if c.cur == nil or c.cur.aliases.len == 0:
    return reaches(written, place)
  for a in c.views(written):
    for b in c.views(place):
      if reaches(a, b):
        return true

proc mayOverlap(c: Ctx, a, b: Place): bool =
  c.mayReach(a, b) or c.mayReach(b, a)

iterator factPlaces(key: string): tuple[place: Place, first: bool] =
  ## The storage a fact talks about: each path, and each index variable
  ## inside a path. Words of the key itself only add harmless extra names.
  var
    current = ""
    i = 0
    first = true
  while i < key.len:
    if key[i] == '[' and i + 1 < key.len and key[i + 1] == '@':
      let close = key.find(']', i)
      if close > 0:
        yield (@[key[i + 2 ..< close]], false)
        current.add key[i .. close]
        i = close + 1
        continue
    if key[i] in {'@', '|'}:
      if current.len > 0:
        yield (current.split('.'), first)
      first = false
      current.setLen(0)
    else:
      current.add key[i]
    inc i
  if current.len > 0:
    yield (current.split('.'), first)

proc keepsIndexes(c: Ctx, written: Place, path: string): bool =
  ## Whether a path still names the same storage after a write. A parameter
  ## used as an index may itself name the element being written.
  for item in factPlaces(path):
    if not item.first and c.mayReach(written, item.place):
      return false
  true

proc mayWriteFactRoot(key: string, writes: openArray[Place]): bool =
  ## A plain path has just one root. Rule out unrelated writes before
  ## allocating its path steps. Tagged facts and variable indexes can name
  ## other roots, so leave those to the complete search below.
  if key.find({'@', '|'}) >= 0: return true
  if key.len == 0: return false
  let dot = key.find('.')
  let size = if dot < 0: key.len else: dot
  if key[0] == '[' or (size == 1 and key[0] == '*'): return true
  for written in writes:
    if written.len == 0: return true
    let root = written[0]
    if root.len == 0 or root == AnyStep or root[0] == '[': return true
    if root.len == size and key.startsWith(root): return true

proc dropFacts(c: var Ctx, writes: openArray[Place],
    keep: openArray[string] = [], prefix = "") =
  ## Forgets every fact that a write to one of these places can change,
  ## except the listed keys and those that start with the prefix.
  if writes.len == 0: return
  let plainRoots = c.cur == nil or c.cur.aliases.len == 0
  var stale: seq[string]
  for key in c.facts.keys:
    if key in keep or (prefix != "" and key.startsWith(prefix)):
      continue
    if plainRoots and not mayWriteFactRoot(key, writes):
      continue
    # The key's paths never change when its range or aliases change. Decode
    # once per routine, but check every write against the current aliases.
    if key notin c.factPaths:
      var paths: seq[Place]
      for item in factPlaces(key): paths.add item.place
      c.factPaths[key] = move(paths)
    block search:
      for path in c.factPaths[key]:
        for written in writes:
          if c.mayReach(written, path):
            stale.add key
            break search
  for key in stale:
    c.facts.del key

proc dropGrown(c: var Ctx, container: Place, keep: openArray[string]) =
  ## Growing a container keeps its elements and every "index < len" fact.
  ## Only its exact length, and anything keyed by its value, are stale.
  let length = container & "len"
  var stale: seq[string]
  for key in c.facts.keys:
    if key in keep:
      continue
    for item in factPlaces(key):
      if c.mayReach(length, item.place) or
          (not item.first and c.mayReach(container, item.place)):
        stale.add key
        break
  for key in stale:
    c.facts.del key

proc hasSequence(t: Typ): bool =
  ## Whether storage of this type includes a length that guards an index.
  var seen: HashSet[pointer]
  # Pass traversal state explicitly so even leaf queries need no closure.
  proc visit(t: Typ, seen: var HashSet[pointer]): bool {.nimcall.} =
    if t == nil:
      return false
    if t.kind in {SeqType, StringType}:
      return true
    # Leaves cannot contain a sequence or participate in a type cycle.
    # Only allocate the visited set when there are children to inspect.
    if t.elem == nil and t.val == nil and t.fields.len == 0 and t.members.len == 0:
      return false
    if cast[pointer](t) in seen:
      return false
    seen.incl cast[pointer](t)
    if visit(t.elem, seen) or visit(t.val, seen):
      return true
    for field in t.fields:
      if visit(field.typ, seen):
        return true
    for member in t.members:
      if visit(member, seen):
        return true
  visit(t, seen)

proc callees(c: Ctx, name: string, resolved: bool): seq[Routine] =
  ## Concrete candidates of a call, before or after overload resolution.
  let names = if resolved: @[name] else: c.overloads.getOrDefault(name, @[name])
  for name in names:
    if name in c.routineTab: result.add c.routineTab[name]
    elif name in c.generics: result.add c.generics[name]

proc add(writes: var Writes, place: Place, resizes: bool) =
  if place.len > 0:
    writes[place] = resizes or writes.getOrDefault(place)

proc addCallee(c: Ctx, writes: var Writes, name: string) =
  ## Adds a routine's effects on globals; unchecked ones count as anything.
  if name in c.routineEffects:
    for place, resizes in c.routineEffects[name]:
      writes.add(place, resizes)
  else:
    for global in c.routineWrites.getOrDefault(name):
      writes.add(@[global], true)

proc collectWrites(c: Ctx, e: Expr, writes: var Writes, resolved = false) =
  ## Places an expression may write, usable before its types are known.
  if e == nil:
    return
  if e.kind == MethodExpr and e.sval in mutMethods:
    writes.add(c.placeOf(e.kids[0], true), true)
  if e.kind == CallExpr and e.sval == "swap":
    for place in e.kids:
      let t = c.placeType(place)
      writes.add(c.placeOf(place, true), t == nil or t.hasSequence)
  for target in c.packTargets(e):
    writes.add(c.placeOf(target, true), true)
  for call in e.possibleCalls:
    for r in c.callees(call, resolved):
      for i, arg in e.kids:
        let at = r.parameterIndex(e, i)
        if at >= 0 and r.params[at].isVar:
          writes.add(c.placeOf(arg, true), r.params[at].typ.hasSequence)
        if r.generic:
          # A generic may run the routines that it is given.
          for name in c.routineCandidates(arg): c.addCallee(writes, name)
      c.addCallee(writes, r.name)
  for child in e.kids:
    c.collectWrites(child, writes, resolved)

proc collectWrites(c: Ctx, body: seq[Stmt], writes: var Writes,
    resolved = false) =
  for s in body:
    for e in [s.init, s.lhs, s.rhs, s.cond, s.lo, s.hi, s.value]:
      c.collectWrites(e, writes, resolved)
    for e in s.args:
      c.collectWrites(e, writes, resolved)
    if s.kind == AssignStmt:
      let t = c.placeType(s.lhs)
      let place = c.placeOf(s.lhs, true)
      writes.add(place, t == nil or t.hasSequence or AnyStep in place)
    if s.kind == WithStmt:
      writes.add(@[s.name], true)
      if s.name notin c.globals or c.globals[s.name].kind != LockType:
        for hook in s.resourceHooks:
          for r in c.callees(hook, resolved):
            c.addCallee(writes, r.name)
    c.collectWrites(s.body, writes, resolved)
    for branch in s.elifs:
      c.collectWrites(branch.cond, writes, resolved)
      c.collectWrites(branch.body, writes, resolved)
    c.collectWrites(s.elseBody, writes, resolved)

proc places(writes: Writes): seq[Place] =
  for place in writes.keys:
    result.add place

proc pathWritten(c: Ctx, writes: Writes, path: string): bool =
  ## Whether a loop body can change a named value or its index variables.
  for item in factPlaces(path):
    for written in writes.keys:
      if c.mayReach(written, item.place):
        return true

proc recordEffects(c: var Ctx, r: Routine) =
  ## Publishes what a checked routine may do to globals, for its callers.
  const MaxPlaces = 256
  var writes, kept: Writes
  c.collectWrites(r.body, writes, resolved = true)
  for place, resizes in writes:
    if place[0] in c.globals:
      kept[place] = resizes
  if kept.len > MaxPlaces:
    var roots: Writes
    for place, resizes in kept:
      roots.add(@[place[0]], resizes)
    kept = roots
  c.routineEffects[r.name] = kept

iterator liveBorrows(c: Ctx): Borrow =
  if c.borrows.len > 0:
    for scope in c.scopes:
      for symbol in scope.values:
        if symbol.borrow != nil:
          yield symbol.borrow

proc guardBorrows(c: Ctx, written: Place, line: int, callee = "") =
  ## A borrowed element stays the same element: nothing may resize or
  ## replace a sequence on the way to it.
  for borrow in c.liveBorrows:
    for container in borrow.containers:
      if c.mayReach(written, container):
        let subject = if callee == "": "cannot change the length of '"
          else: "'" & callee & "' may change the length of '"
        err(line, subject & placeText(container) & "' while '" & borrow.name &
          "' names one of its elements")

proc markPlace(c: var Ctx, place: Expr) =
  ## Records a write for the var-or-let rule of the root and each borrow.
  var e = place
  while true:
    if e.borrow != nil:
      if not e.borrow.mutable:
        err(place.line, "cannot change '" & e.borrow.name & "'; " &
          (if e.borrow.loop: "write 'for ..., var " & e.borrow.name & " in'"
           else: "borrow it with var instead of let"))
      e.borrow.written = true
    if e.kind notin {IndexExpr, FieldExpr, UnionProjectExpr}:
      break
    e = e.kids[0]
  if e.kind == IdentExpr:
    c.markModified(e.sval)

proc rejectNamedPlace(c: Ctx, e: Expr) =
  ## A borrowed element is reached only through its new name.
  if e.inPlace or c.borrows.len == 0:
    return
  let path = c.stablePathName(e)
  if path != "":
    for borrow in c.liveBorrows:
      if path & "@borrow@" & borrow.name in c.facts:
        err(e.line, "'" & placeText(path.split('.')) & "' is named '" &
          borrow.name & "' here; use '" & borrow.name & "'")

proc sequencesOf(c: Ctx, e: Expr): seq[Place] =
  ## Every sequence whose length a path to an element depends on.
  var current = e
  while current.kind in {IndexExpr, FieldExpr, UnionProjectExpr}:
    let base = current.kids[0]
    if current.kind == IndexExpr and base.typ != nil and
        base.typ.kind in {SeqType, StringType}:
      result.add c.placeOf(base, true)
    current = base

proc checkBorrow(c: var Ctx, s: Stmt) =
  ## Proves a borrowed place once and declares its name for this scope.
  let
    borrow = s.borrow
    subject = "cannot borrow '" & borrow.name & "': "
  if borrow.failed: knownProblem()
  if c.isDeclared(borrow.name) or borrow.name in c.namedTypes:
    err(s.line, "'" & borrow.name & "' is already declared (shadowing is not allowed)")
  if borrow.loop:
    s.value.borrow = borrow
  let t = c.expectVal(s.value)
  let root = s.value.rootIdent
  if s.value.pathHasMapIndex:
    err(s.line, subject & "a map element has no fixed place; copy it out, " &
      "change it, and put it back")
  if root.kind != IdentExpr or s.value.pathHasProperty:
    err(s.line, subject & "a computed property is not a stored field")
  if borrow.mutable and not root.mut:
    err(s.line, subject & "'" & root.sval & "' is immutable")
  borrow.containers = c.sequencesOf(s.value)
  c.borrows.add borrow
  c.scopes[^1][borrow.name] = Sym(kind: LocalSym, typ: t,
    mutable: borrow.mutable, borrow: borrow)
  var path = c.stablePathName(s.value)
  if path != "":
    for item in borrow.captures:
      path = path.replace("[@" & item.name & "]", "[@" & item.source & "]")
    c.facts[path & "@borrow@" & borrow.name] = Fact(lo: 1, hi: 1)

proc explainAliases(r: Routine, error: ref NiftyError)
proc excused(c: Ctx, name: string): bool

proc checkBorrowsWritten(c: Ctx) =
  ## var means it changes, for borrowed names as for variables.
  for borrow in c.borrows:
    if borrow.mutable and not borrow.written and
        (borrow.name, borrow.line) notin c.unusedNames and
        not c.excused(borrow.name):
      c.errors.noteStyle(borrow.line, "'" & borrow.name & "' is never modified; " &
        (if borrow.loop: "remove var from the loop"
         else: "borrow it with let instead of var"))

proc expandIndexedLoop(c: var Ctx, s: Stmt) =
  ## for i, x in xs: x names each element read-only, i is its index.
  let borrow = Borrow(name: s.name2, line: s.line, loop: true)
  let scopes = c.scopes
  var serial = c.propertySerial
  var x = Expander(
    immutable: proc(name: string): bool =
      for scope in scopes:
        if name in scope:
          return not scope[name].mutable,
    fresh: proc(): string =
      inc serial
      "__property_" & $serial)
  s[] = x.walkBody(@[x.expandLoop(s, borrow)])[0][]
  c.propertySerial = serial

proc checkIterated(c: Ctx, s: Stmt, t: Typ, writes: Writes) =
  ## Iteration needs a fixed length, and elements it borrows need to stay
  ## unchanged. A copied element may change through a parameter that names it.
  let
    container = c.placeOf(s.value)
    copied = t.kind in {ArrayType, SeqType} and not hasOwned(t.elem) and
      t.elem.kind != ArrayType
  for written in writes.keys:
    let resized = c.mayReach(written, container)
    if resized or reaches(container, written) or
        (not copied and c.mayOverlap(written, container)):
      err(s.line, "cannot modify '" & container[0] & "' while iterating it" &
        (if resized or not copied: ""
         else: "; 'for i, " & s.name & " in' names elements instead of copying them"))

proc containsUnion(t: Typ): bool =
  var seen: HashSet[pointer]
  proc visit(t: Typ): bool =
    if t == nil or cast[pointer](t) in seen:
      return false
    seen.incl cast[pointer](t)
    if t.kind == UnionType or visit(t.elem) or visit(t.val):
      return true
    for field in t.fields:
      if visit(field.typ):
        return true
  visit(t)

proc covers(source, place: Place): bool =
  ## Whether a recorded alias describes this argument.
  for i, step in source:
    if step == AnyStep:
      return true
    if i >= place.len or (step != place[i] and
        not (step == "[?]" and place[i][0] == '[')):
      return false
  source.len == place.len

proc shareable(t: Typ): bool =
  ## Types a var parameter may share with a global its routine also uses.
  not hasOwned(t) and not t.containsUnion

proc sharesGlobal(c: Ctx, arg: Expr, r: Routine, index: int,
    global: string): bool =
  ## Allows a var argument inside a global that the callee also uses.
  ##
  ## Both names reach plain storage that never moves during the call. The
  ## callee was checked knowing this alias, so a write through either name
  ## drops the facts of the other, and its native code assumes the overlap.
  let parameter = r.params[index]
  if r.externLib != "" or r.hostBinding or not parameter.typ.shareable:
    return false
  for place in c.views(c.placeOf(arg, true)):
    if place[0] != global:
      continue
    if place.len == 1:
      return false # The whole global under two names is never needed.
    var known = false
    for source in r.aliases.getOrDefault(parameter.name):
      known = known or covers(source, place)
    if not known:
      return false
  for container in c.sequencesOf(arg):
    for place, resizes in c.routineEffects.getOrDefault(r.name):
      if resizes and c.mayReach(place, container):
        err(arg.line, "cannot pass '" & placeText(c.placeOf(arg)) & "' to '" &
          r.name & "', which may change the length of '" &
          placeText(container) & "'")
  true

proc recordAliases(c: var Ctx, m: Module) =
  ## Finds the globals each var parameter may name, through every call.
  ## This runs before checking, so a routine is checked with its real aliases.
  const MaxSources = 8
  var
    found: Table[string, Table[string, seq[Place]]]
    changed = false
  # Value parameters cannot receive storage aliases. Skip the AST walk when
  # no concrete callee takes var, but still clear old aliases at the end.
  block needsScan:
    for routine in c.routineTab.values:
      if routine.generic: continue
      for parameter in routine.params:
        if parameter.isVar:
          changed = true
          break needsScan
  proc note(c: Ctx, owner: Routine, callee: Routine, call: Expr) =
    # An instance of a generic never records an alias, so sharesGlobal keeps
    # rejecting an element of a global that the instance also uses. Calls that
    # would share an unshareable type are rejected too.
    for written, arg in call.kids:
      let i = callee.parameterIndex(call, written)
      if i < 0 or not callee.params[i].isVar or callee.generic or
          not callee.params[i].typ.shareable:
        continue
      let place = c.placeOf(arg, true)
      if place.len == 0 or (place.len == 1 and place[0] in c.globals):
        continue # A whole global never reaches a routine that uses it.
      var sources: seq[Place]
      if place[0] in c.globals:
        sources.add place
      elif owner.name in found:
        for source in found[owner.name].getOrDefault(place[0]):
          sources.add source & place[1 .. ^1]
      for source in sources:
        if c.globals[source[0]].kind in {LockType, ChannelType} or
            not containsType(c.globals[source[0]], callee.params[i].typ):
          continue
        let table = addr found.mgetOrPut(callee.name,
          initTable[string, seq[Place]]())
        let known = addr table[].mgetOrPut(callee.params[i].name, @[])
        var present = false
        for old in known[]:
          present = present or covers(old, source)
        if not present:
          if known[].len >= MaxSources:
            known[].add @[source[0], AnyStep]
          else:
            known[].add source
          changed = true
  proc scan(c: Ctx, owner: Routine, e: Expr) =
    if e == nil:
      return
    for call in e.possibleCalls:
      for callee in c.callees(call, false):
        c.note(owner, callee, e)
    for child in e.kids:
      scan(c, owner, child)
  proc scan(c: Ctx, owner: Routine, body: seq[Stmt]) =
    for s in body:
      for e in [s.init, s.lhs, s.rhs, s.cond, s.lo, s.hi, s.value]:
        scan(c, owner, e)
      for e in s.args:
        scan(c, owner, e)
      if s.kind == WithStmt and s.lhs != nil:
        for hook in s.resourceHooks:
          for callee in c.callees(hook, false):
            c.note(owner, callee, Expr(kind: CallExpr, kids: @[s.lhs]))
      scan(c, owner, s.body)
      for branch in s.elifs:
        scan(c, owner, branch.cond)
        scan(c, owner, branch.body)
      scan(c, owner, s.elseBody)
  # Callers follow callees, so one reverse pass usually settles everything.
  while changed:
    changed = false
    for i in countdown(m.routines.high, 0):
      scan(c, m.routines[i], m.routines[i].body)
  for r in m.routines:
    var aliases: Table[string, seq[Place]]
    for parameter, sources in found.getOrDefault(r.name):
      for source in sources:
        if source[0] in c.routineAccess.getOrDefault(r.name):
          aliases.mgetOrPut(parameter, @[]).add source
    if r.name in c.checked:
      for parameter, sources in aliases:
        for source in sources:
          var known = false
          for old in r.aliases.getOrDefault(parameter):
            known = known or covers(old, source)
          if not known:
            raise newException(StaleCheckError, "new alias of '" & r.name & "'")
    else:
      r.aliases = aliases

proc explainAliases(r: Routine, error: ref NiftyError) =
  ## A failed proof may only make sense once the reader knows the alias.
  if "cannot prove" in error.msg:
    for parameter, sources in r.aliases:
      error.addNote "  '" & parameter & "' may name '" &
        placeText(sources[0]) & "' (a caller passes it), so a write through " &
        "either name drops proofs about the other"

proc footprint(c: Ctx, name: string): HashSet[string] =
  ## Lists the global effects that callers of a routine depend on.
  for global in c.routineAccess.getOrDefault(name): result.incl "access " & global
  for global in c.routineWrites.getOrDefault(name): result.incl "write " & global
  for lock in c.routineLocks.getOrDefault(name): result.incl "lock " & lock
  for place, resizes in c.routineEffects.getOrDefault(name):
    result.incl "change " & place.join(".")
    if resizes: result.incl "resize " & place.join(".")
