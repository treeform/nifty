## Expands borrowed names into the places they stand for.
##
## `var unit = var units[i]` saves the index once and then reads every later
## `unit` as `units[saved]`. No pointer exists at any stage: the checker, the
## lock and alias analyses, and every backend see an ordinary indexed place, so
## a borrow needs no lifetime rules and can never dangle.

import std/[sets, tables]
import types, common, assignmentupdates

const MaxPlaceSteps = 64
  ## Longest borrowed path; it bounds how far a chain of borrows can grow.

type
  Expander* = object
    immutable*: proc(name: string): bool ## Names declared outside the body.
    fresh*: proc(): string
    fixed: seq[HashSet[string]] # Immutable names of each open scope.
    named: seq[Table[string, tuple[borrow: Borrow, place: Expr]]]

proc rebuildPlace(e: Expr, line: int): Expr =
  ## Copies a place for one use, reporting problems at that use.
  result = copyUpdateExpr(e)
  proc mark(node: Expr) =
    node.line = line
    node.inPlace = true
    for child in node.kids:
      mark(child)
  mark(result)

proc isFixed(x: Expander, name: string): bool =
  for scope in x.fixed:
    if name in scope:
      return true
  x.immutable(name)

proc freeze(x: var Expander, e: Expr, borrow: Borrow,
    saved: var seq[Stmt], steps = 0): Expr =
  ## Saves each changeable index in source order and returns the stable place.
  if steps > MaxPlaceSteps:
    err(e.line, "borrowed path is too long (limit " & $MaxPlaceSteps & " steps)")
  case e.kind
  of IdentExpr:
    result = e
  of FieldExpr:
    e.kids[0] = x.freeze(e.kids[0], borrow, saved, steps + 1)
    result = e
  of IndexExpr:
    e.kids[0] = x.freeze(e.kids[0], borrow, saved, steps + 1)
    let index = e.kids[1]
    if index.kind notin {IntExpr, StrExpr, BoolExpr} and
        not (index.kind == IdentExpr and x.isFixed(index.sval)):
      let name = x.fresh()
      if index.kind == IdentExpr:
        borrow.captures.add((name, index.sval))
      if x.fixed.len > 0:
        x.fixed[^1].incl name
      saved.add Stmt(kind: LetStmt, line: index.line, name: name, init: index,
        capturedIndex: true)
      e.kids[1] = Expr(kind: IdentExpr, line: index.line, sval: name)
    result = e
  else:
    err(e.line, "a borrow names a field or element of a variable")

proc marker(borrow: Borrow, place: Expr, line: int): Stmt =
  ## An empty block that carries the place for checking and scans.
  Stmt(kind: BlockStmt, line: line, borrow: borrow, value: place,
    syntheticBlock: true)

proc expandLoop*(x: var Expander, s: Stmt, borrow: Borrow): Stmt =
  ## Turns iteration by name into a counted loop over the same container.
  var saved: seq[Stmt]
  let
    base = x.freeze(s.value, borrow, saved)
    index = if s.name2 != "": s.name else: x.fresh()
    place = Expr(kind: IndexExpr, line: s.line, kids: @[
      copyUpdateExpr(base), Expr(kind: IdentExpr, line: s.line, sval: index)])
  let loop = Stmt(kind: ForStmt, line: s.line, name: index,
    lo: Expr(kind: IntExpr, line: s.line),
    hi: Expr(kind: FieldExpr, line: s.line, sval: "len", loopLen: true,
      kids: @[base]),
    body: marker(borrow, place, s.line) & s.body)
  if saved.len == 0:
    return loop
  Stmt(kind: BlockStmt, line: s.line, body: saved & loop, syntheticBlock: true)

proc substitute(x: Expander, e: Expr): Expr =
  ## Replaces borrowed names below an expression.
  if e == nil or x.named.len == 0:
    return e
  if e.kind == IdentExpr:
    for i in countdown(x.named.high, 0):
      if e.sval in x.named[i]:
        let use = x.named[i][e.sval]
        result = rebuildPlace(use.place, e.line)
        result.borrow = use.borrow
        return
    return e
  for child in e.kids.mitems:
    child = x.substitute(child)
  e

proc walkBody*(x: var Expander, body: seq[Stmt]): seq[Stmt] =
  ## Expands one scope; a borrow covers the statements after it.
  x.fixed.add initHashSet[string]()
  x.named.add initTable[string, tuple[borrow: Borrow, place: Expr]]()
  var active = false
  for names in x.named:
    active = active or names.len > 0
  proc declare(x: var Expander, s: Stmt) =
    x.named[^1][s.borrow.name] = (s.borrow, s.value)
  for original in body:
    var s = original
    if s.kind == ForEachStmt and s.borrow != nil:
      if active:
        s.value = x.substitute(s.value)
      s = x.expandLoop(s, s.borrow)
    if active or s.kind == BlockStmt:
      for e in [addr s.init, addr s.lhs, addr s.rhs, addr s.cond, addr s.lo,
          addr s.hi, addr s.value]:
        e[] = x.substitute(e[])
      for e in s.args.mitems:
        e = x.substitute(e)
      if s.kind == AssignStmt:
        # Early passes read possible property writes from the target path.
        var target = s.lhs
        while target.kind in {FieldExpr, IndexExpr}:
          if target.kind == FieldExpr:
            target.propertyUse =
              if target == s.lhs and s.updateOp == "": WriteProperty
              else: UpdateProperty
          target = target.kids[0]
    case s.kind
    of VarStmt, LetStmt:
      if s.borrow != nil:
        if s.init.kind == IdentExpr:
          err(s.line, "'" & s.init.sval &
            "' already has a name; borrow one of its fields or elements")
        let place = x.freeze(s.init, s.borrow, result)
        s = marker(s.borrow, place, s.line)
        x.declare(s)
        active = true
      elif s.kind == LetStmt:
        x.fixed[^1].incl s.name
    of BlockStmt:
      if s.borrow != nil:
        x.declare(s)
        active = true
      else:
        s.body = x.walkBody(s.body)
    of ForStmt, ForEachStmt:
      x.fixed.add [s.name, s.name2].toHashSet
      s.body = x.walkBody(s.body)
      discard x.fixed.pop()
    of IfStmt:
      for branch in s.elifs.mitems:
        if active:
          branch.cond = x.substitute(branch.cond)
        branch.body = x.walkBody(branch.body)
      s.elseBody = x.walkBody(s.elseBody)
    of WithStmt:
      for names in x.named:
        if s.name in names:
          err(s.line, "'" & s.name & "' names an element; with needs a variable")
      s.body = x.walkBody(s.body)
    of WhileStmt, LoopStmt:
      s.body = x.walkBody(s.body)
      s.elseBody = x.walkBody(s.elseBody)
    else:
      discard
    result.add s
  discard x.named.pop()
  discard x.fixed.pop()

proc constantLookup*(names: sink HashSet[string]): proc(name: string): bool =
  ## Capture only the names. A closure created inside the checker shares its
  ## much larger environment, including the AST, with every borrow expander.
  result = proc(name: string): bool = name in names

proc expandBorrows*(r: Routine, immutable: proc(name: string): bool) =
  ## Expands every borrow of a routine before any analysis reads its body.
  var serial = 0
  var x = Expander(
    immutable: immutable,
    fresh: proc(): string =
      inc serial
      "__at_" & $serial)
  # Share the module's constant lookup. Only parameters belong to this routine;
  # copying all constants for every body is costly in games with large tables.
  x.fixed.add initHashSet[string]()
  for p in r.params:
    if not p.isVar:
      x.fixed[^1].incl p.name
  r.body = x.walkBody(r.body)
