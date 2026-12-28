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
rejects("# comment\r\n", 10,
  "source must use LF line endings; replace CRLF or CR with LF")
rejects("\r", 1,
  "source must use LF line endings; replace CRLF or CR with LF")
rejects("\xEF\xBB\xBF# comment\n", 1, "source must be UTF-8 without a BOM")
rejects("#\0", 2, "source must not contain NUL bytes; save it as UTF-8")
for invalid in ["\x80", "\xFF\xFE", "\xC0\xAF", "\xC2", "\xC2x",
    "\xE0\x80\x80", "\xED\xA0\x80", "\xE2\x82", "\xF0\x80\x80\x80",
    "\xF4\x90\x80\x80", "\xF5\x80\x80\x80", "\xF0\x9F\x98"]:
  rejects("# " & invalid, 3, "source is not valid UTF-8")
for valid in ["\xC2\x80", "\xDF\xBF", "\xE0\xA0\x80", "\xED\x9F\xBF",
    "\xEE\x80\x80", "\xEF\xBF\xBF", "\xF0\x90\x80\x80", "\xF4\x8F\xBF\xBF"]:
  discard tokenize("# " & valid & "\n")

block:
  # UTF-8 remains valid in comments and strings; escaped runtime bytes are
  # independent of the physical source encoding and line endings.
  let tokens = tokenize("# café 😀\n\"café 😀\\r\\n\"\n", fileLineBase)
  doAssert tokens[0].text == "café 😀\r\n"
  try:
    discard tokenize("# café\n# 😀\r\n", fileLineBase)
    doAssert false
  except NiftyError as error:
    doAssert error.diagnostics[0].line == 2
    doAssert error.diagnostics[0].column == 4

block:
  let tokens = tokenize("1_234 12_3.4_5 6_7e+8 9_0f 1234 123.45 67e+8 90f")
  for i, expected in ["1234", "123.45", "67e+8", "90f"]:
    doAssert tokens[i].text == expected
    doAssert tokens[i+4].text == expected
    doAssert tokens[i].kind == tokens[i+4].kind
  doAssert tokens[0].kind == IntToken
  for i in 1 .. 3: doAssert tokens[i].kind == FloatToken

echo "Lexer literal and comment tests passed"
