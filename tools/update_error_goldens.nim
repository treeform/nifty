## Rewrites the expected compile errors in tests/errors and tests/syntax, and
## summarizes what changed:
##   nim r tools/update_error_goldens.nim             write the changes
##   nim r tools/update_error_goldens.nim --check     only report them
##   nim r tools/update_error_goldens.nim --all       also list column changes
##
## Review everything outside the "columns only" group: those messages, lines or
## error counts are different, not just their format.
import std/[algorithm, os, strutils]
import ../src/nifty, ../tests/fixtures

type Change = enum
  ColumnsOnly = "columns only"
  MoreErrors = "same first errors, more reported"
  Different = "DIFFERENT message, line or order"
  New = "new golden"
  Accepted = "FAILS TO FAIL: the program compiles now"

proc withoutColumns(text: string): string =
  ## Turns every `.nifty:12:9` into `.nifty:12`.
  var i = 0
  while i < text.len:
    if text.continuesWith(".nifty:", i):
      var stop = i + len(".nifty:")
      while stop < text.len and text[stop].isDigit: inc stop
      result.add text[i ..< stop]
      i = stop
      if i + 1 < text.len and text[i] == ':' and text[i + 1].isDigit:
        inc i
        while i < text.len and text[i].isDigit: inc i
    else:
      result.add text[i]
      inc i

proc compileError(path: string): string =
  ## The message the gold master test compares, without the directory.
  try: discard compileToC(readFile(path), path, path.parentDir)
  except NiftyError as error:
    return error.msg.replace(path.parentDir & DirSep, "").strip()

proc classify(before, after: string): Change =
  let (old, new) = (before.withoutColumns, after.withoutColumns)
  if before.len == 0: return New
  if old == new: return ColumnsOnly
  # Compare whole messages, wherever the new errors were sorted in.
  let lines = new.splitLines
  for line in old.splitLines:
    if line notin lines: return Different
  MoreErrors

var check, all = false
for argument in commandLineParams():
  case argument
  of "--check": check = true
  of "--all": all = true
  else: quit("usage: update_error_goldens [--check] [--all]", 1)

let root = currentSourcePath().parentDir.parentDir / "tests"
var
  counts: array[Change, int]
  unchanged, skipped: int
for group in ["errors", "syntax"]:
  var paths: seq[string]
  for kind, path in walkDir(root / group):
    if kind == pcFile and path.endsWith(".nifty") and
        not path.extractFilename.startsWith("_"):
      paths.add path
  paths.sort()
  for path in paths:
    if not supportsFixture(path):
      inc skipped
      continue
    let golden = path.changeFileExt(".txt")
    let before = if fileExists(golden): readFile(golden).replace("\r\n", "\n").strip()
      else: ""
    let after = path.compileError
    if after == before and after.len > 0:
      inc unchanged
      continue
    let change = if after.len == 0: Accepted else: classify(before, after)
    inc counts[change]
    if change != ColumnsOnly or all:
      echo group, "/", path.extractFilename, ": ", change
      if before.len > 0: echo "  - ", before.replace("\n", "\n    ")
      if after.len > 0: echo "  + ", after.replace("\n", "\n    ")
    if not check and after.len > 0: writeFile(golden, after & "\n")

echo ""
for change in Change: echo align($counts[change], 5), "  ", change
echo align($unchanged, 5), "  unchanged"
if skipped > 0: echo align($skipped, 5), "  skipped on this platform"
if counts[Accepted] > 0: quit(1)
