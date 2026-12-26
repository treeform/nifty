## Checks literal delimiters, escapes, comments, and lexical diagnostics.
import ../src/nifty/[common, lexer]

proc columns(tokens: seq[Token]): seq[int] =
  for token in tokens: result.add token.line.columnNumber

proc lines(tokens: seq[Token]): seq[Token] =
  ## The same tokens with positions that hold only the line.
  result = tokens
  for token in result.mitems: token.line = token.line.withoutColumn

const LiteralSource = """'#' '"' '\'' '\\' "#\"#" "\\#" # ' " \
"""

block:
  let tokens = tokenize(LiteralSource)
  doAssert tokens.columns == @[1, 5, 9, 14, 19, 26, 32, 0]
  doAssert tokens.lines == @[
    Token(kind: IntToken, text: "35", line: 1),
    Token(kind: IntToken, text: "34", line: 1),
    Token(kind: IntToken, text: "39", line: 1),
    Token(kind: IntToken, text: "92", line: 1),
    Token(kind: StrToken, text: "#\"#", line: 1),
    Token(kind: StrToken, text: "\\#", line: 1),
    Token(kind: NewlineToken, line: 1),
    Token(kind: EofToken, line: 2)
  ]

block:
  let tokens = tokenize("""# ' " \
item
  # ' " \
  '#'
# ' " \
next
""")
  doAssert tokens.columns == @[1, 5, 3, 3, 6, 1, 1, 5, 0]
  doAssert tokens.lines == @[
    Token(kind: IdentToken, text: "item", line: 2),
    Token(kind: NewlineToken, line: 2),
    Token(kind: IndentToken, line: 4),
    Token(kind: IntToken, text: "35", line: 4),
    Token(kind: NewlineToken, line: 4),
    Token(kind: DedentToken, line: 6),
    Token(kind: IdentToken, text: "next", line: 6),
    Token(kind: NewlineToken, line: 6),
    Token(kind: EofToken, line: 7)
  ]

proc rejects(source: string, column: int, message: string) =
  ## Requires the exact diagnostic at the encoded source location.
  try:
    discard tokenize(source, fileLineBase)
  except NiftyError as error:
    doAssert error.msg == "lexer.nifty:1:" & $column & ": " & message, error.msg
    return
  doAssert false, "Expected a lexer error for: " & source

srcFiles = @["unused.nifty", "lexer.nifty"]
rejects("'", 1, "unterminated char literal")
rejects("'\\", 1, "unterminated char escape")
rejects("'ab#'", 1, "a char literal holds exactly one byte ('A', '\\n')")
rejects("'#", 1, "a char literal holds exactly one byte ('A', '\\n')")
rejects("'\\#'", 2, "unknown escape: \\#")
rejects("\"#", 1, "unterminated string")
rejects("\"#\\", 1, "unterminated string escape")
rejects("\"\\#\"", 2, "unknown escape: \\#")

echo "Lexer literal and comment tests passed"
