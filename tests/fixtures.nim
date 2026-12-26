## Explicit operating system requirements for binary FFI golden fixtures.
import std/[os, osproc, streams, strutils]

proc runFixture*(path: string): tuple[output: string, exitCode: int] =
  ## Captures binary output without treating embedded zero bytes as lines.
  let process = startProcess(absolutePath(path), options = {poStdErrToStdOut})
  defer: process.close()
  result.exitCode = process.waitForExit(30_000)
  if result.exitCode == -1:
    process.kill()
    discard process.waitForExit()
  result.output = process.outputStream.readAll()

proc withoutExcerpts*(output: string): string =
  ## Compile errors without the source line and caret that the command line adds.
  ## Notes such as "while instantiating" stay.
  var kept: seq[string]
  for line in output.strip().splitLines():
    if line.strip() == "^":
      if kept.len > 0: kept.setLen(kept.len - 1) # The source line above it.
    else: kept.add line
  # The final line counts the errors and their places.
  if kept.len > 0 and (kept[^1].endsWith(" places") and
      " in " in kept[^1] and not kept[^1].startsWith(" ") or
      kept[^1].endsWith("errors shown; fix these first")):
    kept.setLen(kept.len - 1)
  kept.join("\n").strip()

proc supportsFixture*(path: string): bool =
  ## Checks an optional platform marker without changing language semantics.
  for line in readFile(path).splitLines():
    if line.startsWith("# platforms:"):
      let platforms = line[12 .. ^1].splitWhitespace()
      when defined(windows):
        return "windows" in platforms
      elif defined(macosx):
        return "macosx" in platforms or "posix" in platforms
      else:
        return "linux" in platforms or "posix" in platforms
    if not line.startsWith("#") and line.strip().len > 0:
      break
  true
