## Finds locals, parameters and routines that nothing mentions.
##
## This reads the parsed tree before checking rewrites it, so a name counts as
## used exactly when the source mentions it after its declaration.
import std/[sets, strutils, tables]
import types, parser, common, diagnostics, mathbuiltins

type
  UnusedKind* = enum UnusedLocal, UnusedParameter, UnusedRoutine
  UnusedName* = tuple[kind: UnusedKind, name, owner: string, line: int]

proc mention(e: Expr, names: var HashSet[string]) =
  ## Collects every name that an expression may refer to.
  if e == nil: return
  if e.kind in {IdentExpr, CallExpr, MethodExpr}: names.incl e.sval
  if e.dotHooks != nil:
    for hook in [e.dotHooks.getter, e.dotHooks.setter, e.dotHooks.routine,
        e.dotHooks.negate]:
      if hook != "": names.incl hook
  for kid in e.kids: mention(kid, names)

proc mention(body: openArray[Stmt], names: var HashSet[string]) =
  for s in body:
    for e in [s.init, s.lhs, s.rhs, s.cond, s.lo, s.hi, s.value]:
      mention(e, names)
    for e in s.args: mention(e, names)
    if s.kind == WithStmt: names.incl s.name
    for name in s.skipped: names.incl name
    for hook in s.hooks: names.incl hook
    for hook in s.resourceHooks: names.incl hook
    mention(s.body, names)
    for branch in s.elifs:
      mention(branch.cond, names)
      mention(branch.body, names)
    mention(s.elseBody, names)

proc unusedLocals(body: seq[Stmt], owner: string, found: var seq[UnusedName]) =
  ## A local covers the statements after it in its own block. Reading a block
  ## backwards collects what follows each statement in a single pass.
  var later: HashSet[string]
  for i in countdown(body.high, 0):
    let s = body[i]
    watchCompile()
    if s.kind in {VarStmt, LetStmt} and not s.localConst:
      let name = if s.borrow != nil: s.borrow.name else: s.name
      if name notin later: found.add (UnusedLocal, name, owner, s.line)
    mention(body.toOpenArray(i, i), later)
    # A loop variable may stay unused: counting is the only way to repeat.
    unusedLocals(s.body, owner, found)
    for branch in s.elifs: unusedLocals(branch.body, owner, found)
    unusedLocals(s.elseBody, owner, found)

proc findUnused*(m: Module, skipped: HashSet[string],
    overloads: Table[string, seq[string]],
    errors: ErrorList = nil): seq[UnusedName] =
  ## Lists the names to report. Skipped routines were reported before.
  var
    bodies: Table[string, seq[Stmt]]
    groups: CountTable[string] # Declarations that share one source name.
    mentioned: Table[string, HashSet[string]]
    used, routines: HashSet[string]
  proc group(r: Routine): string =
    if r.instanceKey != "": r.instanceKey[0 ..< max(0, r.instanceKey.find('|'))]
    elif r.groupName != "": r.groupName
    else: r.name
  for r in m.routines:
    routines.incl r.name
    routines.incl r.group
    if r.instanceKey == "": groups.inc r.group
  for r in m.routines:
    if r.externLib != "" or r.hostBinding: continue
    watchCompile()
    let body = if r.generic: parseTemplateBody(r, errors) else: r.body
    bodies[r.name] = body
    var names: HashSet[string]
    mention(body, names)
    mentioned[r.name] = names
    for name in names:
      if name != r.name and name != r.group: used.incl name
  # A use of one overload or instance is a use of its declaration.
  var overloaded: HashSet[string]
  for name, members in overloads:
    for member in members:
      if name in used: used.incl member
      if members.len > 1: overloaded.incl member # Also across modules.
  for r in m.routines:
    if r.name in used: used.incl r.group
  proc passed(e: Expr, into: var HashSet[string]) =
    ## Routines given as arguments: another routine fixes their signature.
    if e == nil: return
    if e.kind in {CallExpr, MethodExpr}:
      for kid in e.kids:
        if kid.kind == IdentExpr and kid.sval in routines: into.incl kid.sval
    for kid in e.kids: passed(kid, into)
  var given: HashSet[string]
  proc passed(body: seq[Stmt]) =
    for s in body:
      for e in [s.init, s.lhs, s.rhs, s.cond, s.lo, s.hi, s.value]: passed(e, given)
      for e in s.args: passed(e, given)
      passed(s.body)
      for branch in s.elifs:
        passed(branch.cond, given)
        passed(branch.body)
      passed(s.elseBody)
  # Reused callers have lost those arguments, but their instances keep them.
  for r in m.routines:
    for name in r.given: given.incl name
  var scannedPassed = false
  for r in m.routines:
    if r.name notin bodies or r.observer or r.unionDispatcher or
        r.instanceKey != "" or r.name.startsWith(MathPrefix) or
        r.name.startsWith("__"): continue # Made by the compiler.
    if r.kind != ThreadRoutine and r.group notin used and r.name notin used:
      # Only the entry file has no importers. Another program or a test may
      # use what this one leaves out of a module.
      if r.line.fileIndex == 0 and not m.library:
        result.add (UnusedRoutine, r.name, "", r.line)
    if r.name in skipped: continue
    if groups[r.group] == 1 and r.name notin overloaded and
        r.name notin ["start", "end"] and r.sourceName notin ["start", "end"]:
      for parameter in r.params:
        # `items: array[$N, $T]` binds names even when its value is not needed.
        if parameter.name notin mentioned[r.name] and
            not hasTypeVar(parameter.typ):
          # Only an otherwise-unused parameter needs the callback exemption.
          # Scan all callers once, including callers declared after this routine.
          if r.name notin given and r.group notin given:
            if not scannedPassed:
              for body in bodies.values: passed(body)
              scannedPassed = true
            if r.name notin given and r.group notin given:
              result.add (UnusedParameter, parameter.name, r.name,
                if parameter.line > 0: parameter.line else: r.line)
    unusedLocals(bodies[r.name], r.name, result)

proc message*(item: UnusedName): string =
  case item.kind
  of UnusedLocal: "'" & item.name & "' is never used; remove it"
  of UnusedParameter:
    "parameter '" & item.name & "' of '" & item.owner & "' is never used; " &
      "remove it, or write 'discard " & item.name & "' if callers must pass it"
  of UnusedRoutine: "'" & item.name & "' is never used; remove it"
