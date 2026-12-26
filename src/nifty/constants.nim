## Literal values behind `const` names, shared by the parser, checker, and GLSL.
import std/math
import common, types

proc literalCopy*(value: Expr, line: int): Expr =
  ## Spells a scalar constant as the literal a program would have written.
  new(result)
  result[] = value[]
  result.line = line
  if value.kind == FloatExpr and value.fval.signbit:
    # Literals have no sign, so backends always see an explicit negation.
    result.fval = -value.fval
    result = Expr(kind: NegExpr, line: line, kids: @[result])

proc apply[T](op: string, line: int, a, b: T): float64 =
  case op
  of "+": float64(a + b)
  of "-": float64(a - b)
  of "*": float64(a * b)
  of "/": float64(a / b)
  else: err(line, "operator not allowed in const expression: " & op)

proc foldFloats*(op: string, left, right: Expr): Expr =
  ## Applies IEEE arithmetic exactly as the running program would.
  # Only float32 values carry a type; a plain literal adapts to them.
  let typ = if left.typ != nil: left.typ else: right.typ
  Expr(kind: FloatExpr, line: left.line, typ: typ,
    fval: if typ.isNil: apply(op, left.line, left.fval, right.fval)
      else: apply(op, left.line, float32(left.fval), float32(right.fval)))

iterator storedGlobals*(m: Module): GlobalDef =
  ## Constant tables follow the variables, so editing a table never moves
  ## live state. Unused tables take no storage.
  for global in m.globals:
    if not global.constant: yield global
  for global in m.globals:
    if global.constant and not global.unused: yield global
