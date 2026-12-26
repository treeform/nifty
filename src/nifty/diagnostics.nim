## Collects several source errors in one compilation and shows them.
import std/[algorithm, strutils, tables, unicode]
import common

const
  MaxErrors* = 20
    ## Different errors shown by one compilation.
  MaxPlaces* = 20
    ## Other places shown for one error.
  MaxFailures = 1000
    ## Failures collected before stopping.
  MaxExcerpt = 160
    ## Longest source line shown under an error, in characters.

type
  ErrorList* = ref object
    ## Errors found so far. The same error at several places counts once.
    items: seq[Diagnostic]
    known: Table[string, int]     # Cause -> its item.
    places: Table[string, bool] # Place -> whether its error is only style.
    failures: int
    blocking: int # Failures that leave part of the program not understood.

proc newErrorList*(): ErrorList = ErrorList()

proc len*(errors: ErrorList): int = errors.items.len

proc blocked*(errors: ErrorList): int = errors.blocking
  ## Counts errors other than style, repeated ones included.

proc headline*(problem: Diagnostic): string =
  ## The message without its notes, such as the instantiation that failed.
  let stop = problem.message.find('\n')
  if stop < 0: problem.message else: problem.message[0 ..< stop]

proc cause(problem: Diagnostic): string =
  ## Equal for errors that one change repairs. A name that nothing declares is
  ## the same mistake in a type, a constant and a call.
  result = problem.headline
  if result.startsWith("unknown "):
    let start = result.find("'")
    let stop = result.find("'", start + 1)
    if start >= 0 and stop > start: result = "unknown " & result[start .. stop]

proc newError*(problems: seq[Diagnostic], hidden = 0): ref NiftyError =
  ## One exception for several problems, the first one first.
  var lines: seq[string]
  for problem in problems: lines.add $problem
  if hidden > 0:
    lines.add "fix these first; " & $hidden & " more errors are not shown"
  result = newException(NiftyError, lines.join("\n"))
  result.diagnostics = problems
  result.hidden = hidden

proc failure(errors: ErrorList): ref NiftyError =
  ## Shows style errors last. Otherwise orders problems by file and place.
  ## Files keep the order in which their first problem was found, so an
  ## imported module precedes its importer.
  var files: Table[string, int]
  for item in errors.items: discard files.hasKeyOrPut(item.file, files.len)
  proc order(a, b: SourcePlace): int =
    result = cmp(files.getOrDefault(a.file, files.len),
      files.getOrDefault(b.file, files.len))
    if result == 0: result = cmp(a.file, b.file)
    if result == 0: result = cmp(a.line, b.line)
    if result == 0: result = cmp(a.column, b.column)
  proc place(item: Diagnostic): SourcePlace =
    SourcePlace(file: item.file, line: item.line, column: item.column)
  var items = errors.items
  for item in items.mitems: item.also.sort(order)
  items.sort(proc(a, b: Diagnostic): int =
    result = cmp(a.style, b.style)
    if result == 0: result = order(a.place, b.place))
  let shown = min(items.len, MaxErrors)
  newError(items[0 ..< shown], items.len - shown)

proc finish*(errors: ErrorList) =
  ## Raises every collected error, or returns when there are none.
  if errors.items.len > 0: raise errors.failure()
  if errors.blocking > 0:
    raise newException(NiftyError, "internal: an error was found but not reported")

proc add*(errors: ErrorList, error: ref NiftyError) =
  ## Keeps one failure. Raises at once when it has no place in the source or
  ## when enough errors are known.
  if error of KnownProblem:
    inc errors.blocking
    return
  if error.diagnostics.len == 0: raise error
  inc errors.failures
  for problem in error.diagnostics:
    if not problem.style: inc errors.blocking
    let
      cause = problem.cause
      place = SourcePlace(file: problem.file, line: problem.line, column: problem.column)
      key = place.file & ":" & $place.line & ":" & $place.column
    # Checking on may reach the same place again and fail in another way.
    if key in errors.places and place.column > 0 and
        not (errors.places[key] and not problem.style): continue
    errors.places[key] = problem.style
    if cause in errors.known:
      let at = errors.known[cause]
      if errors.items[at].file == problem.file and
          errors.items[at].line == problem.line and
          errors.items[at].column == problem.column: continue
      if errors.items[at].also.len < MaxPlaces: errors.items[at].also.add place
      else: inc errors.items[at].more
    else:
      errors.known[cause] = errors.items.len
      errors.items.add problem
  if errors.failures >= MaxFailures: errors.finish()

proc note*(errors: ErrorList, line: int, message: string) =
  ## Reports a problem that does not stop the check of its routine.
  errors.add diagnose(line, message)

proc noteStyle*(errors: ErrorList, line: int, message: string) =
  ## Reports a broken style rule in a program that is otherwise clear.
  let error = diagnose(line, message)
  error.diagnostics[0].style = true
  errors.add error

proc addNote*(error: ref NiftyError, note: string) =
  ## Adds a line to an error on its way up, such as where it was instantiated.
  for problem in error.diagnostics.mitems: problem.message.add "\n" & note
  if error of KnownProblem: return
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
  let hidden = (ref NiftyError)(error).hidden
  var places = 0
  for problem in problems: places += 1 + problem.also.len + problem.more
  if hidden > 0:
    result.add "\n" & $problems.len & " of " & $(problems.len + hidden) &
      " errors shown; fix these first"
  elif places > problems.len:
    result.add "\n" & $problems.len & (if problems.len == 1: " error" else: " errors") &
      " in " & $places & " places"
