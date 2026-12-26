## Collects several source errors in one compilation and shows them.
import std/[algorithm, strutils, tables, unicode]
import common

const
  MaxErrors* = 20
    ## Distinct errors reported by one compilation.
  MaxFailures = 5 * MaxErrors
    ## Failures collected before stopping, so that repeats of one error
    ## cannot keep the compiler busy.
  MaxExcerpt = 160
    ## Longest source line shown under an error, in characters.

type
  ErrorList* = ref object
    ## Errors found so far. An error repeated at the same place counts once.
    items: seq[Diagnostic]
    failures: int

proc newErrorList*(): ErrorList = ErrorList()

proc len*(errors: ErrorList): int = errors.items.len

proc headline(problem: Diagnostic): string =
  ## The message without its notes, such as the instantiation that failed.
  let stop = problem.message.find('\n')
  if stop < 0: problem.message else: problem.message[0 ..< stop]

proc newError*(problems: seq[Diagnostic]): ref NiftyError =
  ## One exception for several problems, the first one first.
  var lines: seq[string]
  for problem in problems: lines.add $problem
  result = newException(NiftyError, lines.join("\n"))
  result.diagnostics = problems

proc failure(errors: ErrorList): ref NiftyError =
  ## Orders problems by file and place. Files keep the order in which their
  ## first problem was found, so an imported module precedes its importer.
  var files: Table[string, int]
  for item in errors.items: discard files.hasKeyOrPut(item.file, files.len)
  newError(errors.items.sorted(proc(a, b: Diagnostic): int =
    result = cmp(files[a.file], files[b.file])
    if result == 0: result = cmp(a.line, b.line)
    if result == 0: result = cmp(a.column, b.column)))

proc finish*(errors: ErrorList) =
  ## Raises every collected error, or returns when there are none.
  if errors.items.len > 0: raise errors.failure()

proc add*(errors: ErrorList, error: ref NiftyError) =
  ## Keeps one failure. Raises at once when it has no place in the source or
  ## when enough errors are known.
  if error.diagnostics.len == 0: raise error
  inc errors.failures
  for problem in error.diagnostics:
    var known = false
    for item in errors.items:
      if item.file == problem.file and item.line == problem.line and
          item.column == problem.column and item.headline == problem.headline:
        known = true
    if not known and errors.items.len < MaxErrors: errors.items.add problem
  if errors.items.len >= MaxErrors or errors.failures >= MaxFailures:
    errors.finish()

proc note*(errors: ErrorList, line: int, message: string) =
  ## Reports a problem that does not stop the check of its routine.
  errors.add diagnose(line, message)

proc addNote*(error: ref NiftyError, note: string) =
  ## Adds a line to an error on its way up, such as where it was instantiated.
  for problem in error.diagnostics.mitems: problem.message.add "\n" & note
  if error.diagnostics.len > 0: error.msg = newError(error.diagnostics).msg
  else: error.msg.add "\n" & note

proc addNote*(errors: ErrorList, first: int, note: string) =
  ## Adds a line to every error collected since `first`.
  for i in first ..< errors.items.len:
    errors.items[i].message.add "\n" & note

template attempt*(errors: ErrorList, body: untyped) =
  ## Runs `body` and keeps its error, so that independent declarations can
  ## still be checked. A stopped compilation always ends at once.
  try: body
  except CompileStopped: raise
  except NiftyError as error: errors.add error

proc excerpt(problem: Diagnostic): string =
  ## The source line of a problem with a caret under its column. A problem
  ## without a column concerns the whole file, so no line would explain it.
  if problem.file notin srcTexts or problem.line < 1 or problem.column < 1:
    return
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
  if problems.len >= MaxErrors:
    result.add "\nstopped after " & $problems.len & " errors"
