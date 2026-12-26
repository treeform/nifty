## Shared error handling for all nifty compiler stages.
##
## Every token `line` is one source position packed into an int:
## column * columnBase + file index * fileLineBase + 1-based line.
## err decodes it back to name:line:column. A position without a column keeps
## the plain file and line, and `position mod fileLineBase` is always the line.
## Never compare, sort or divide positions directly: use lineNumber,
## columnNumber, fileIndex, sameLine and sourceBefore.

when defined(windows) and defined(gcc) and defined(amd64) and
    not defined(niftyNoFastTls):
  # MinGW's emulated thread-local lookup is slow enough to dominate calls into
  # the native runtime; see the replacement for details.
  {.compile: "fastemutls.c".}

import std/[tables, strutils]

type
  Diagnostic* = object
    ## One problem in the source. Line and column are 1-based; a zero column
    ## means that only the line is known.
    file*, message*: string
    line*, column*: int
  NiftyError* = object of CatchableError
    ## `msg` holds every problem, one after another, the first one first.
    ## `diagnostics` holds the same problems as data. It is empty for a
    ## failure without a place in the source, such as an exceeded limit.
    diagnostics*: seq[Diagnostic]
  CompileStopped* = object of NiftyError ## The host ended the compilation.
  StaleCheckError* = object of NiftyError
    ## An edit changed facts that routines kept from an earlier check used.

const
  fileLineBase* = 1_000_000 ## Lines per file in a source position.
  columnBase = when sizeof(int) >= 8: 1_000_000_000_000 else: 0
    ## A multiple of fileLineBase, so that a column never disturbs the line.
    ## Compilers built for 32-bit hosts report lines only.
  maxColumn = when sizeof(int) >= 8: high(int) div columnBase - 1 else: 0

var
  stopCompiling* {.threadvar.}: proc(): bool {.closure.}
    ## Set by a host that wants to end long compilations. Called every few
    ## milliseconds on the compiling thread. Return true to stop.
  watchCount {.threadvar.}: uint32

proc watchCompile*() {.raises: [NiftyError].} =
  ## Every compiler stage passes here once per statement or routine.
  if stopCompiling == nil: return
  inc watchCount
  if (watchCount and 15) != 0: return
  var stop = false
  {.cast(raises: []), cast(gcsafe).}: stop = stopCompiling()
  if stop: raise newException(CompileStopped, "compilation was stopped by the host")

var srcFiles*: seq[string] ## display names, indexed by file id
var srcTexts*: Table[string, string] ## source text of the last load, by display name
var symbolNames*: Table[string, string] ## Internal module bindings -> source spelling.

proc withoutColumn*(position: int): int =
  ## The file and line of a source position.
  when columnBase > 0: position mod columnBase else: position

proc withColumn*(position, column: int): int =
  ## Sets the 1-based column of a source position; zero means unknown.
  result = position.withoutColumn
  when columnBase > 0:
    if column in 1 .. maxColumn: result += column * columnBase

proc columnNumber*(position: int): int =
  ## The 1-based column, or zero when it is unknown.
  when columnBase > 0: position div columnBase else: 0

proc lineNumber*(position: int): int =
  ## The 1-based line inside its file.
  position.withoutColumn mod fileLineBase

proc fileIndex*(position: int): int =
  ## The index into srcFiles.
  position.withoutColumn div fileLineBase

proc sameLine*(a, b: int): bool =
  a.withoutColumn == b.withoutColumn

proc sourceBefore*(a, b: int): bool =
  ## Orders two positions by file, line and column.
  if a.sameLine(b): a.columnNumber < b.columnNumber
  else: a.withoutColumn < b.withoutColumn

proc locOf*(line: int): string =
  if srcFiles.len > 0:
    let f = line.fileIndex
    let name = if f in 0 .. srcFiles.high: srcFiles[f] else: "?"
    result = name & ":" & $line.lineNumber
  else:
    result = "line " & $line.withoutColumn
  if line.columnNumber > 0: result.add ":" & $line.columnNumber

proc `$`*(problem: Diagnostic): string =
  ## Formats one problem as `file:line:column: message`.
  result = if problem.file.len > 0: problem.file & ":" & $problem.line
    else: "line " & $problem.line
  if problem.column > 0: result.add ":" & $problem.column
  result.add ": " & problem.message

proc diagnose*(line: int, msg: string): ref NiftyError =
  ## Builds the error that err raises, for callers that collect several.
  var display = ""
  var index = 0
  while index < msg.len:
    if msg[index].isAlphaAscii or msg[index] == '_':
      let start = index
      while index < msg.len and (msg[index].isAlphaNumeric or msg[index] == '_'):
        inc index
      let word = msg[start ..< index]
      display.add symbolNames.getOrDefault(word, word)
    else:
      display.add msg[index]
      inc index
  result = newException(NiftyError, locOf(line) & ": " & display)
  let f = line.fileIndex
  result.diagnostics = @[Diagnostic(message: display,
    file: (if srcFiles.len == 0: "" elif f in 0 .. srcFiles.high: srcFiles[f] else: "?"),
    line: line.lineNumber, column: line.columnNumber)]

proc err*(line: int, msg: string) {.noreturn.} =
  raise diagnose(line, msg)
