## Shared repository check used by Nifty and its embedding projects.
import std/[os, osproc, streams, strutils]
import sourceformat

proc git(args: openArray[string]): string =
  let process = startProcess("git", args = @["-c",
    "safe.directory=" & getCurrentDir()] & @args,
    options = {poUsePath, poStdErrToStdOut})
  defer: process.close()
  result = process.outputStream.readAll()
  if process.waitForExit() != 0:
    raise newException(IOError, result)

proc isSourceText(path: string): bool =
  # This fixture intentionally stores binary runtime data, not source text.
  if path.replace('\\', '/') == "tests/native/memory_binary.txt": return false
  let name = path.extractFilename
  if name in ["Dockerfile", "Makefile", "LICENSE", ".gitattributes",
      ".gitignore", ".editorconfig", ".dockerignore", "pre-commit"]:
    return true
  path.splitFile.ext.toLowerAscii in [
    ".nim", ".nims", ".nimble", ".nimmy", ".nifty", ".bas",
    ".c", ".h", ".cpp", ".hpp", ".cc", ".cxx", ".inl", ".m", ".mm",
    ".cs", ".java", ".kt", ".go", ".rs", ".py", ".rb", ".php", ".lua",
    ".sql", ".sh", ".bash", ".bat", ".cmd", ".ps1", ".psm1", ".js",
    ".mjs", ".cjs", ".ts", ".tsx", ".jsx", ".html", ".htm", ".css",
    ".scss", ".frag", ".vert", ".glsl", ".hlsl", ".metal", ".comp",
    ".geom", ".tese", ".tesc", ".wgsl", ".asm", ".s", ".cfg", ".json",
    ".yaml", ".yml", ".toml", ".ini", ".md", ".txt", ".rst", ".csv",
    ".tsv", ".xml", ".cmake", ".conf", ".properties", ".lock"]

proc runSourceFormatCheck*() =
  let args = commandLineParams()
  if args.len > 0 and args != @["--staged"]:
    quit("usage: check_source_format [--staged]", 2)
  let staged = args.len > 0
  let paths = if staged:
    git(["diff", "--cached", "--name-only", "--diff-filter=ACMR", "-z"])
  else:
    git(["ls-files", "--cached", "--others", "--exclude-standard", "-z"])
  var checked, failures: int
  proc check(path, source, location: string) =
    let problem = sourceFormatProblem(source)
    if problem.offset >= 0:
      inc failures
      stderr.writeLine(path & " (" & location & ", byte " &
        $(problem.offset + 1) & "): " & problem.message)
  for path in paths.split('\0'):
    if path.len == 0 or not isSourceText(path): continue
    inc checked
    if staged: check(path, git(["cat-file", "blob", ":" & path]), "staged")
    if fileExists(path): check(path, readFile(path), "working file")
  if failures > 0:
    quit("Source format check failed: use UTF-8 without a BOM and LF endings.", 1)
  echo checked, " source/text files use UTF-8 without a BOM and LF endings"
