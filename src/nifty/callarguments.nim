## Places the arguments of a call into parameter order.
## Named arguments may be written in any order and trailing parameters may
## have defaults. Later passes always see one value per parameter.

import common, types, assignmentupdates

proc parameterIndex*(r: Routine, e: Expr, argument: int): int =
  ## The parameter that receives an argument as written, or -1.
  if argument < e.argNames.len and e.argNames[argument] != "":
    for i, parameter in r.params:
      if parameter.label == e.argNames[argument]: return i
    return -1
  if argument < r.params.len: argument else: -1

proc moveTo(e: Expr, line: int) =
  ## Errors about a default value used by a call belong to the call.
  e.line = line
  for child in e.kids: moveTo(child, line)

proc arrangeArguments*(e: Expr, r: Routine, name: string): seq[int] =
  ## Reorders the arguments and copies in the defaults. Returns the written
  ## position of each parameter's value, -1 for a default, or nothing when
  ## the call already had this shape. Evaluation keeps the written order.
  if e.argNames.len == 0 and e.kids.len == r.params.len: return
  var required = 0
  for parameter in r.params:
    if parameter.default.isNil: inc required
  if e.kids.len > r.params.len and e.argNames.len == 0 or
      e.argNames.len == 0 and e.kids.len < required:
    let count = if required == r.params.len: $required
      else: $required & " to " & $r.params.len
    err(e.line, "'" & name & "' expects " & count &
      " argument(s), got " & $e.kids.len)
  result = newSeq[int](r.params.len)
  for position in result.mitems: position = -1
  var
    named, reordered = false
    order: seq[int]
  for i, value in e.kids:
    let label = if i < e.argNames.len: e.argNames[i] else: ""
    if label != "": named = true
    elif named: err(value.line, "a positional argument cannot follow a named one")
    let at = r.parameterIndex(e, i)
    if at < 0:
      if label == "":
        err(value.line, "'" & name & "' expects " & $r.params.len &
          " argument(s), got " & $e.kids.len)
      err(value.line, "'" & name & "' has no parameter named '" & label & "'")
    if result[at] >= 0:
      err(value.line, "argument '" & label & "' of '" & name & "' is given twice")
    result[at] = i
    if order.len > 0 and at < order[^1]: reordered = true
    order.add at
  var values: seq[Expr]
  for i, parameter in r.params:
    if result[i] >= 0:
      values.add e.kids[result[i]]
    elif parameter.default.isNil:
      err(e.line, "'" & name & "' needs a value for '" & parameter.label & "'")
    else:
      let value = copyUpdateExpr(parameter.default)
      value.moveTo(e.line)
      values.add value
      order.add i
  e.kids = values
  e.argNames = @[]
  e.evalOrder = if reordered: order else: @[]
