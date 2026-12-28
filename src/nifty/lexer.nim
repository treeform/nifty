## Tokenizer: source text -> tokens, including indent/dedent tokens.

import std/strutils
import common, diagnostics, sourceformat

type
  ModuleLookup* = object
    name*, display*: string
    local*, imports*: seq[string]
  DotHooks* = ref object
    # Lexically visible routines when the receiver decides between a field,
    # a builtin operation and a user routine.
    getter*, setter*, routine*: string
    negate*: string # For '-': the routine behind a unary minus.
  TokKind* = enum
    IdentToken, IntToken, FloatToken, StrToken, OpToken, NewlineToken, IndentToken, DedentToken, EofToken
  Token* = object
    kind*: TokKind
    text*: string
    line*: int
    sourceName*: string
    moduleLookups*: seq[ModuleLookup] # Carried on the final EOF token.
    resourceHooks*: seq[string]
    dotHooks*: DotHooks
    problems*: ErrorList # Reported before parsing; on the final EOF token.

const UnknownName* = "niftyUnknownName"
  ## Stands for a name that the loader could not resolve and reported.

const multiOps = ["..<", "..", "==", "!=", "<=", ">=", "+=", "-=", "*=", "/=", "%="]
const singleOps = {'+', '-', '*', '/', '%', '(', ')', '[', ']', ':', ',', '=', '<', '>', '.', '?', '$', ';'}
const contOps = [",", "+", "-", "*", "/", "%", "==", "!=", "<=", ">=", "<", ">",
  "+=", "-=", "*=", "/=", "%="]
const contIdents = ["and", "or", "shl", "shr", "bitand", "bitor", "bitxor"]

proc numberText(line: string, first, last: int): string {.inline.} =
  result = line[first ..< last]
  if '_' in result:
    result = result.replace("_", "")

proc scan(src: string, baseLine: int, unclosed: seq[int],
    opened: var int): seq[Token] =
  ## Reads all tokens. Stops early with the row of a bracket that is never
  ## closed in `opened`, unless that row is in `unclosed` already.
  var indents = @[0]
  var rowNo = baseLine
  # Every token and error built below starts at `start` on the current row.
  var start, counted, column = 0
  var parenDepth = 0
  var openRow, openIndent, rowIndent, lastEnd = 0
  var continuing = false
  for rawLine in src.splitLines:
    inc rowNo
    start = 0
    counted = 0
    column = 0
    let
      line = rawLine
      content = line.strip
    template lineNo(): int =
      # Columns count characters: UTF-8 continuation bytes take no column.
      while counted <= start:
        if counted >= line.len or (ord(line[counted]) and 0xC0) != 0x80:
          inc column
        inc counted
      rowNo.withColumn(column)
    if content.len == 0 or content[0] == '#':
      continue
    # Indentation (skipped on continuation lines).
    var ind = 0
    while ind < line.len and line[ind] == ' ':
      inc ind
    start = ind
    if line[ind] == '\t':
      err(lineNo, "tabs are not allowed; indent with spaces")
    if continuing and ind == 0:
      # A declaration cannot stand inside brackets or behind an operator.
      for word in ["func ", "proc ", "thread ", "object ", "enum ", "extern "]:
        if not line.startsWith(word): continue
        if parenDepth > 0 and openRow notin unclosed:
          opened = openRow
          return
        if parenDepth == 0:
          continuing = false
          result.add Token(kind: NewlineToken, line: lastEnd)
          break
    if parenDepth > 0:
      # Behind a bracket that is never closed, indentation ends the statement.
      if openRow in unclosed and ind <= openIndent and line[ind] notin {')', ']'}:
        parenDepth = 0
        continuing = false
        result.add Token(kind: NewlineToken, line: lastEnd)
    if not continuing:
      rowIndent = ind
      if ind > indents[^1]:
        indents.add ind
        result.add Token(kind: IndentToken, line: lineNo)
      else:
        while ind < indents[^1]:
          discard indents.pop
          result.add Token(kind: DedentToken, line: lineNo)
        if ind != indents[^1]:
          err(lineNo, "inconsistent indentation")
    # Tokens on the line.
    let lineStartLen = result.len
    var p = ind
    while p < line.len:
      let c = line[p]
      start = p
      if c == ' ':
        inc p
      elif c == '#':
        # Literal scanners consume hashes inside strings and chars.
        break
      elif c.isDigit:
        if c == '0' and p + 1 < line.len and line[p + 1] in {'x', 'X'}:
          p += 2
          var val: uint64 = 0
          var digits = 0
          while p < line.len and (line[p].isAlphaNumeric or line[p] == '_'):
            let ch = line[p]
            inc p
            if ch == '_': continue
            var d: uint64
            if ch in '0'..'9': d = uint64(ord(ch) - ord('0'))
            elif ch in 'a'..'f': d = uint64(ord(ch) - ord('a') + 10)
            elif ch in 'A'..'F': d = uint64(ord(ch) - ord('A') + 10)
            else:
              start = p - 1
              err(lineNo, "invalid hex digit: '" & $ch & "'")
            if val > (uint64(high(int64)) - d) div 16'u64:
              err(lineNo, "hex literal overflows int64")
            val = val * 16'u64 + d
            inc digits
          if digits == 0:
            err(lineNo, "hex literal needs at least one digit")
          result.add Token(kind: IntToken, text: $int64(val), line: lineNo)
        elif c == '0' and p + 1 < line.len and line[p + 1] in {'b', 'B'}:
          p += 2
          var val: uint64 = 0
          var digits = 0
          while p < line.len and (line[p].isAlphaNumeric or line[p] == '_'):
            let ch = line[p]
            inc p
            if ch == '_': continue
            if ch notin {'0', '1'}:
              start = p - 1
              err(lineNo, "invalid binary digit: '" & $ch & "'")
            let d = uint64(ord(ch) - ord('0'))
            if val > (uint64(high(int64)) - d) div 2'u64:
              err(lineNo, "binary literal overflows int64")
            val = val * 2'u64 + d
            inc digits
          if digits == 0:
            err(lineNo, "binary literal needs at least one digit")
          result.add Token(kind: IntToken, text: $int64(val), line: lineNo)
        else:
          let s = p
          while p < line.len and (line[p].isDigit or line[p] == '_'):
            inc p
          # A float literal: digits '.' digits [e[+-]digits], or digits e[+-]digits.
          # ("0 .. 9" survives: '.' must be followed by a digit.)
          if p + 1 < line.len and line[p] == '.' and line[p + 1].isDigit:
            inc p
            while p < line.len and (line[p].isDigit or line[p] == '_'):
              inc p
            if p + 1 < line.len and line[p] in {'e', 'E'} and
                (line[p + 1].isDigit or (p + 2 < line.len and
                  line[p + 1] in {'+', '-'} and line[p + 2].isDigit)):
              inc p
              if line[p] in {'+', '-'}:
                inc p
              while p < line.len and line[p].isDigit:
                inc p
            if p < line.len and line[p] in {'f', 'F'} and
                (p + 1 >= line.len or not (line[p + 1].isAlphaNumeric or line[p + 1] == '_')):
              inc p
            result.add Token(kind: FloatToken,
              text: numberText(line, s, p), line: lineNo)
          elif p + 1 < line.len and line[p] in {'e', 'E'} and
              (line[p + 1].isDigit or (p + 2 < line.len and
                line[p + 1] in {'+', '-'} and line[p + 2].isDigit)):
            inc p
            if line[p] in {'+', '-'}:
              inc p
            while p < line.len and line[p].isDigit:
              inc p
            if p < line.len and line[p] in {'f', 'F'} and
                (p + 1 >= line.len or not (line[p + 1].isAlphaNumeric or line[p + 1] == '_')):
              inc p
            result.add Token(kind: FloatToken,
              text: numberText(line, s, p), line: lineNo)
          elif p < line.len and line[p] in {'f', 'F'} and
              (p + 1 >= line.len or not (line[p + 1].isAlphaNumeric or line[p + 1] == '_')):
            inc p
            result.add Token(kind: FloatToken,
              text: numberText(line, s, p), line: lineNo)
          else:
            result.add Token(kind: IntToken, text: numberText(line, s, p), line: lineNo)
      elif c.isAlphaAscii or c == '_':
        let s = p
        while p < line.len and (line[p].isAlphaNumeric or line[p] == '_'):
          inc p
        result.add Token(kind: IdentToken, text: line[s ..< p], line: lineNo)
      elif c == '\'':
        # A char literal is a byte: 'A', '\n'. char is a ranged int, so
        # this is just an int token with a friendlier spelling.
        inc p
        if p >= line.len:
          err(lineNo, "unterminated char literal")
        var v = 0
        if line[p] == '\\':
          inc p
          if p >= line.len:
            err(lineNo, "unterminated char escape")
          case line[p]
          of 'n': v = 10
          of 'r': v = 13
          of 't': v = 9
          of '0': v = 0
          of '\'': v = 39
          of '\\': v = 92
          else:
            start = p - 1
            err(lineNo, "unknown escape: \\" & line[p])
        else:
          v = ord(line[p])
        inc p
        if p >= line.len or line[p] != '\'':
          err(lineNo, "a char literal holds exactly one byte ('A', '\\n')")
        inc p
        result.add Token(kind: IntToken, text: $v, line: lineNo)
      elif c == '"':
        inc p
        var s = ""
        while p < line.len and line[p] != '"':
          if line[p] == '\\':
            inc p
            if p >= line.len:
              err(lineNo, "unterminated string escape")
            case line[p]
            of 'n': s.add '\n'
            of 'r': s.add '\r'
            of 't': s.add '\t'
            of '0': s.add '\0'
            of '"': s.add '"'
            of '\\': s.add '\\'
            else:
              start = p - 1
              err(lineNo, "unknown escape: \\" & line[p])
          else:
            s.add line[p]
          inc p
        if p >= line.len:
          err(lineNo, "unterminated string")
        inc p
        result.add Token(kind: StrToken, text: s, line: lineNo)
      else:
        var op = ""
        for m in multiOps:
          if line.continuesWith(m, p):
            op = m
            break
        if op == "":
          if c in singleOps:
            op = $c
          else:
            err(lineNo, "unexpected character: '" & $c & "'")
        if op in ["(", "["]:
          if parenDepth == 0:
            openRow = rowNo
            openIndent = rowIndent
          inc parenDepth
        elif op in [")", "]"] and parenDepth > 0:
          dec parenDepth
        result.add Token(kind: OpToken, text: op, line: lineNo)
        p += op.len
    let lastTok = if result.len > lineStartLen: result[^1] else: Token(kind: NewlineToken)
    let endsWithCont =
      (lastTok.kind == OpToken and lastTok.text in contOps) or
      (lastTok.kind == IdentToken and lastTok.text in contIdents)
    start = p
    continuing = parenDepth > 0 or endsWithCont
    if continuing: lastEnd = lineNo # The next row decides what this ends.
    if not continuing:
      result.add Token(kind: NewlineToken, line: lineNo)
  if parenDepth > 0 and openRow notin unclosed:
    opened = openRow
    return
  if parenDepth > 0: result.add Token(kind: NewlineToken, line: lastEnd)
  while indents.len > 1:
    discard indents.pop
    result.add Token(kind: DedentToken, line: rowNo)
  result.add Token(kind: EofToken, line: rowNo)

proc tokenize*(src: string, baseLine = 0): seq[Token] =
  ## Turn source text into tokens, including indent/dedent tokens.
  ## baseLine is the file-id encoding offset (see common.fileLineBase).
  let problem = sourceFormatProblem(src)
  if problem.offset >= 0:
    var row = baseLine + 1
    var column = 1
    for i in 0 ..< problem.offset:
      if src[i] == '\n':
        inc row
        column = 1
      elif (ord(src[i]) and 0xC0) != 0x80:
        inc column
    err(row.withColumn(column), problem.message)
  const MaxUnclosed = 20 # Each one reads the source again.
  var unclosed: seq[int]
  while true:
    var opened = 0
    result = scan(src, baseLine, unclosed, opened)
    if opened == 0: return
    if unclosed.len == MaxUnclosed: err(opened, "this bracket is never closed")
    unclosed.add opened
