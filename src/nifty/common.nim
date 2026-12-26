## Shared error handling for all nifty compiler stages.
##
## Every token line number encodes its source file: file index times
## fileLineBase plus the 1-based line. err decodes it back to name:line.

when defined(windows) and defined(gcc) and defined(amd64) and
    not defined(niftyNoFastTls):
  # MinGW's emulated thread-local lookup is slow enough to dominate calls into
  # the native runtime; see the replacement for details.
  {.compile: "fastemutls.c".}

import std/[tables, strutils]

type
  NiftyError* = object of CatchableError
  CompileStopped* = object of NiftyError ## The host ended the compilation.
  StaleCheckError* = object of NiftyError
    ## An edit changed facts that routines kept from an earlier check used.

const fileLineBase* = 1_000_000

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
var symbolNames*: Table[string, string] ## Internal module bindings -> source spelling.

proc locOf*(line: int): string =
  if srcFiles.len > 0:
    let f = line div fileLineBase
    let l = line mod fileLineBase
    let name = if f < srcFiles.len: srcFiles[f] else: "?"
    return name & ":" & $l
  "line " & $line

proc err*(line: int, msg: string) {.noreturn.} =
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
  raise newException(NiftyError, locOf(line) & ": " & display)
