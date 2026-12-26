## Compound assignments retain ordinary arithmetic for the proof engine.
import types, common, lexer

const updateOperators* = ["+", "-", "*", "/", "%"]

proc updateExample(e: Expr): string =
  if e.borrow != nil: return e.borrow.name
  case e.kind
  of IdentExpr: e.sval
  of IntExpr: $e.ival
  of FloatExpr: $e.fval
  of FieldExpr: updateExample(e.kids[0]) & "." & e.sval
  of IndexExpr: updateExample(e.kids[0]) & "[" & updateExample(e.kids[1]) & "]"
  else: "..."

proc checkNumericUpdate*(e: Expr, numeric: bool) =
  if e.numericUpdate and not numeric:
    err(e.line, "'" & e.sval & "=' requires numeric operands")
  if e.expandedUpdate and numeric:
    err(e.line, "numeric self-update must use '" & e.sval &
      "='; write '" & updateExample(e.kids[0]) & " " & e.sval & "= " &
      updateExample(e.kids[1]) & "'")

proc copyUpdateExpr*(e: Expr): Expr =
  if e == nil: return nil
  new(result)
  result[] = e[]
  result.propertyUse = ReadProperty
  result.kids = @[]
  for child in e.kids:
    result.kids.add copyUpdateExpr(child)

proc stableUpdateExpr*(e: Expr): bool =
  ## Repeating a call or a property getter can change the selected location.
  if e == nil: return false
  case e.kind
  of IdentExpr, IntExpr, FloatExpr, StrExpr, BoolExpr: true
  of FieldExpr:
    e.dotHooks == nil and stableUpdateExpr(e.kids[0])
  of IndexExpr, BinExpr, NegExpr, NotExpr:
    for child in e.kids:
      if not stableUpdateExpr(child): return false
    true
  else: false

proc sameUpdateExpr(a, b: Expr): bool =
  if a.kind != b.kind or a.sval != b.sval or a.ival != b.ival or
      a.fval != b.fval or a.bval != b.bval or a.kids.len != b.kids.len:
    return false
  for i in 0..<a.kids.len:
    if not sameUpdateExpr(a.kids[i], b.kids[i]): return false
  true

proc isExpandedUpdate*(lhs, rhs: Expr): bool =
  if rhs.kind != BinExpr or rhs.sval notin updateOperators: return false
  # A property itself may be read then written. Its receiver must be stable.
  let stable = if lhs.kind == FieldExpr: stableUpdateExpr(lhs.kids[0])
    else: stableUpdateExpr(lhs)
  stable and sameUpdateExpr(lhs, rhs.kids[0])

proc updateStmt*(lhs, operand: Expr, op: string, line: int,
    hooks: DotHooks = nil): Stmt =
  let read = copyUpdateExpr(lhs)
  var target = lhs
  while target.kind in {FieldExpr, IndexExpr}:
    if target.kind == FieldExpr: target.propertyUse = UpdateProperty
    target = target.kids[0]
  Stmt(kind: AssignStmt, line: line, lhs: lhs, updateOp: op,
    rhs: Expr(kind: BinExpr, line: line, sval: op, numericUpdate: true,
      dotHooks: hooks, kids: @[read, operand]))
