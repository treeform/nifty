## Shows source errors to a person.
import std/[strutils, tables, unicode]
import common

const
  MaxExcerpt = 160
    ## Longest source line shown under an error, in characters.

proc newError*(problems: seq[Diagnostic]): ref NiftyError =
  ## One exception for several problems, the first one first.
  var lines: seq[string]
  for problem in problems: lines.add $problem
  result = newException(NiftyError, lines.join("\n"))
  result.diagnostics = problems

proc addNote*(error: ref NiftyError, note: string) =
  ## Adds a line to an error on its way up, such as where it was instantiated.
  for problem in error.diagnostics.mitems: problem.message.add "\n" & note
  if error.diagnostics.len > 0: error.msg = newError(error.diagnostics).msg
  else: error.msg.add "\n" & note

proc excerpt(problem: Diagnostic): string =
  ## The source line of a problem with a caret under its column.
  if problem.file notin srcTexts or problem.line < 1: return
  var row = 0
  for line in srcTexts[problem.file].splitLines:
    inc row
    if row < problem.line: continue
    var
      shown = line.toRunes()
      start = max(0, problem.column - 1)
      first = 0
    if start > shown.len: return
    if shown.len > MaxExcerpt:
      first = max(0, min(start - MaxExcerpt div 2, shown.len - MaxExcerpt))
      shown = shown[first ..< min(shown.len, first + MaxExcerpt)]
    result = "\n  " & $shown
    if problem.column > 0:
      # A tab keeps its own width, so that the caret stays under its token.
      result.add "\n  "
      for i in 0 ..< start - first:
        result.add(if i < shown.len and shown[i] == Rune('\t'): '\t' else: ' ')
      result.add '^'
    return

proc describe*(error: ref Exception): string =
  ## The errors for a person: each with its source line and a caret.
  ## Call it before the next compilation, which replaces the source texts.
  if not (error of NiftyError) or (ref NiftyError)(error).diagnostics.len == 0:
    return error.msg
  let problems = (ref NiftyError)(error).diagnostics
  for i, problem in problems:
    if i > 0: result.add "\n"
    let message = $problem
    let stop = message.find('\n')
    if stop < 0: result.add message & problem.excerpt
    else: result.add message[0 ..< stop] & problem.excerpt & message[stop .. ^1]
