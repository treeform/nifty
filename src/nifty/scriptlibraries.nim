## Standard library modules that sandboxed scripts may import.
## Each one is plain checked Nifty: no extern, file, network, clock or process
## access. Embedding the sources keeps imports away from the disk.
import std/[strutils, tables]

const
  LibraryRoot = "nifty/"
  ## Library paths live under one root, apart from the modules of a host.

template library(path: string): (string, string) =
  (LibraryRoot & path, staticRead("../../" & path).replace("\r\n", "\n"))

const Libraries = [
  # Add a module here only if it and its imports have no extern block.
  # tests/test_scriptlibraries.nim checks that rule for every entry.
  library("core/algo.nifty"), library("core/bits.nifty"),
  library("core/bytes.nifty"), library("core/hash.nifty"),
  library("core/json.nifty"), library("core/math.nifty"),
  library("core/parse.nifty"), library("core/paths.nifty"),
  library("core/random.nifty"), library("core/strings.nifty"),
  library("core/unicode.nifty"),
  library("lib/json.nifty"), library("lib/jsoncommon.nifty"),
  library("lib/jsondoc.nifty"), library("lib/jsonnumbers.nifty"),
  library("lib/jsonstrings.nifty"), library("lib/jsontypes.nifty"),
  library("lib/snappy.nifty"), library("lib/snappycompress.nifty"),
  library("lib/snappydecompress.nifty"), library("lib/snappytypes.nifty")
].toTable()

proc isLibraryPath*(path: string): bool =
  ## Reports whether a resolved module path belongs to the script library.
  path in Libraries

proc librarySource*(path: string): string =
  ## Returns the source of a path accepted by isLibraryPath.
  Libraries[path]

proc libraryPath*(request: string): string =
  ## Resolves `import math`, `import core/math` or `import lib/snappy`.
  ## Returns an empty string for anything scripts must not reach.
  let folders = if '/' in request: @[""] else: @["core/", "lib/"]
  for folder in folders:
    let path = LibraryRoot & folder & request & ".nifty"
    if path in Libraries: return path

iterator libraryModules*(): tuple[path, source: string] =
  ## Lists every module for the sandbox audit.
  for path, source in Libraries: yield (path, source)
