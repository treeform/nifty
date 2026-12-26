## Names and source of the builtin float maths, shared by loader and checker.
## Internal names carry a prefix, so they never meet a user's declarations.
import std/strutils
import lexer

const
  MathPrefix* = "niftyMath_"
  MathOperations* = ["sqrt", "floor", "round"]
    ## Exact IEEE operations that every backend emits directly.
  MathFunctions* = ["sin", "cos", "tan", "asin", "acos", "atan", "atan2",
    "exp", "log", "log2", "log10", "pow", "ceil", "trunc", "fract", "hypot"]
    ## Written in Nifty in maths.nifty, on top of the operations.
  MathConstants* = ["pi", "tau"]
  MathSource = staticRead("maths.nifty")
  MathWords = ["object", "func", "var", "let", "return", "if", "elif", "else",
    "for", "in", "countdown", "and", "or", "not", "bitand", "bitor", "shl", "shr",
    "true", "false", "int", "bool", "float64", "array", "toInt"]

proc mathName*(name: string): string =
  ## The source spelling of a builtin.
  if name.startsWith(MathPrefix): name[MathPrefix.len .. ^1] else: name

proc mathConstant*(name: string): float64 =
  ## The nearest float64 to pi or tau.
  if name == "pi": cast[float64](0x400921FB54442D18'u64)
  else: cast[float64](0x401921FB54442D18'u64)

proc isMathName*(name: string): bool =
  ## Whether an otherwise unknown name means a builtin.
  name in MathOperations or name in MathFunctions or name in MathConstants

proc mathOperation*(name: string): string =
  ## The backend operation behind a checked call, or "" for ordinary calls.
  if name.startsWith(MathPrefix):
    let operation = name[MathPrefix.len .. ^1]
    if operation in MathOperations or operation in ["bits", "fromBits"]:
      return operation

proc mathTokens*(line: int): seq[Token] =
  ## The maths module under internal names, located at its first use.
  result = tokenize(MathSource)
  for token in result.mitems:
    token.line = line
    if token.kind == IdentToken and token.text notin MathWords:
      token.sourceName = token.text
      token.text = MathPrefix & token.text
