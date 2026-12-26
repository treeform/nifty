## Parses enum declarations and both forms of case.

const MaxCaseValues = 64
  ## Arms in one case expression, which nests like an if expression.

proc atEnumType(p: Parser): bool =
  ## Reports a bare enum name used as a whole type argument.
  p.peek.kind == IdentToken and p.pos + 1 < p.toks.len and
    p.toks[p.pos + 1].text == "," and
    p.types.getOrDefault(p.peek.text).isEnum

proc enumAt(p: Parser, start: int): Typ =
  ## Reads the whole declaration whose `enum` keyword is at `start`.
  var i = start + 1
  let
    line = p.toks[start].line
    name = p.toks[i].text
    members = EnumDef()
  inc i
  if p.toks[i].text != "=":
    err(line, "expected '='")
  inc i
  if p.toks[i].kind != NewlineToken or p.toks[i + 1].kind != IndentToken:
    err(line, "enum '" & name & "' needs an indented list of members")
  i += 2
  while p.toks[i].kind != DedentToken:
    let member = p.toks[i]
    if member.kind != IdentToken:
      err(member.line, "an enum member must be a name")
    if p.toks[i + 1].kind != NewlineToken:
      err(member.line, "enum members are bare names, one per line")
    let written = if member.sourceName.len > 0: member.sourceName else: member.text
    if written in members.names:
      err(member.line, "duplicate enum member: '" & written & "'")
    members.names.add written
    members.keys.add member.text
    i += 2
  if members.names.len > 65536:
    err(line, "enum '" & name & "' has too many members (limit 65536)")
  enumType(name, members)

proc parseEnum(p: var Parser): TypeDef =
  ## Records a declaration that predeclare has already read.
  let line = p.next.line
  result = TypeDef(name: p.expectIdent(), line: line)
  result.typ = p.types[result.name]
  while p.next.kind != DedentToken:
    discard

proc parseCaseLabels(p: var Parser): Expr =
  ## Labels are constants, or constant ranges written like loop ranges.
  result = Expr(kind: ArrayExpr, line: p.peek.line)
  while true:
    var label = p.parseExpr()
    if p.atOp("..") or p.atOp("..<"):
      let op = p.next.text
      label = Expr(kind: BinExpr, line: label.line, sval: op,
        kids: @[label, p.parseExpr()])
    result.kids.add label
    if not p.atOp(","):
      break
    discard p.next
  p.expectOp(":")

proc parseCaseExpr(p: var Parser, line: int): Expr =
  ## case subject of label: value of label: value [else: value]
  result = Expr(kind: IfExpr, line: line, isCase: true, kids: @[p.parseExpr()])
  while p.atIdent("of"):
    discard p.next
    result.kids.add p.parseCaseLabels()
    result.kids.add p.parseExpr()
  if result.kids.len == 1:
    err(line, "case needs at least one 'of' arm")
  if result.kids.len div 2 > MaxCaseValues:
    err(line, "a case expression can have at most " & $MaxCaseValues &
      " arms; use a case statement")
  if p.atIdent("else"):
    discard p.next
    p.expectOp(":")
    result.bval = true
    result.kids.add p.parseExpr()

proc parseCaseStmt(p: var Parser, line: int): Stmt =
  ## The arms line up with `case`, like the branches of an if.
  result = Stmt(kind: IfStmt, line: line, isCase: true, value: p.parseExpr())
  p.expectNewline()
  if p.peek.kind == IndentToken:
    err(p.toks[p.pos + 1].line, "'of' must line up with 'case'")
  while p.atIdent("of"):
    discard p.next
    let labels = p.parseCaseLabels()
    result.elifs.add Elif(cond: labels, body: p.parseBody())
  if result.elifs.len == 0:
    err(line, "case needs at least one 'of' arm")
  if p.atIdent("else"):
    discard p.next
    p.expectOp(":")
    result.elseBody = p.parseBody()
