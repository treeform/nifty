## The standard library for sandboxed scripts, embedded in the host program so
## that imports never touch the disk.
##
## Nothing here decides what is safe. A module that reaches foreign code is
## rejected where its extern block is found, exactly like an extern block that
## the script wrote itself; see prepareScriptModule.
import std/[os, strutils, tables]

const
  LibraryRoot = "nifty/"
    ## Library paths live under one root, apart from the modules of a host.
  Libraries = block:
    var found: Table[string, string]
    let root = currentSourcePath().parentDir.parentDir.parentDir
    for folder in ["core", "lib"]:
      for kind, path in walkDir(root / folder):
        if kind == pcFile and path.endsWith(".nifty"):
          found[LibraryRoot & folder & "/" & path.extractFilename] =
            staticRead(path).replace("\r\n", "\n")
    found

proc isLibraryPath*(path: string): bool =
  ## Reports whether a resolved module path belongs to the script library.
  path in Libraries

proc librarySource*(path: string): string =
  ## Returns the source of a path accepted by isLibraryPath.
  Libraries[path]

proc libraryPath*(request: string): string =
  ## Resolves `import math`, `import core/math` or `import lib/snappy`, or
  ## returns an empty string when the library has no such module.
  let name = if request != "_io_platform": request
    elif defined(windows): "_io_windows"
    else: "_io_posix"
  let folders = if '/' in name: @[""] else: @["core/", "lib/"]
  for folder in folders:
    let path = LibraryRoot & folder & name & ".nifty"
    if path in Libraries: return path

proc libraryImport*(path, request: string, bare: bool): string =
  ## Resolves an import made by a library module. Only the library itself can
  ## answer, so a module supplied by a game never replaces its internals.
  if path.isLibraryPath: path
  elif bare: libraryPath(request)
  else: ""

iterator libraryModules*(): tuple[path, source: string] =
  ## Lists every module for the sandbox audit.
  for path, source in Libraries: yield (path, source)
