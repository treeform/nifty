## Cooperative machine-wide lock and process harness for Nifty benchmarks.
import std/[algorithm, json, monotimes, os, osproc, random, strtabs,
  strutils, times]

when defined(windows):
  import std/[widestrs, winlean]
  proc createDirectoryW(lpPathName: WideCString,
    lpSecurityAttributes: pointer): WINBOOL
    {.stdcall, dynlib: "kernel32", importc: "CreateDirectoryW".}
  proc removeDirectoryW(lpPathName: WideCString): WINBOOL
    {.stdcall, dynlib: "kernel32", importc: "RemoveDirectoryW".}
  proc createFileExclusiveW(lpFileName: WideCString, dwDesiredAccess: int32,
    dwShareMode: int32, lpSecurityAttributes: pointer,
    dwCreationDisposition: int32, dwFlagsAndAttributes: int32,
    hTemplateFile: Handle): Handle
    {.stdcall, dynlib: "kernel32", importc: "CreateFileW".}
  proc getComputerNameA(lpBuffer: cstring, nSize: ptr int32): WINBOOL
    {.stdcall, dynlib: "kernel32", importc: "GetComputerNameA".}
  const
    ErrorFileExists = 80'i32
    ErrorAlreadyExists = 183'i32
    CreateNewDisposition = 1'i32
    GenericWriteAccess = 0x40000000'i32
    FileAttributeNormal = 0x00000080'i32
else:
  import std/posix
  proc gethostname(name: cstring, len: csize_t): cint
    {.importc, header: "<unistd.h>".}

type
  LockError* = object of CatchableError
  BenchmarkError* = object of CatchableError

  CommandResult* = object
    exitCode*: int
    stdout*: string
    stderr*: string
    wallNs*: int64

  SummaryStats* = object
    min*: float64
    median*: float64
    max*: float64
    samples*: seq[float64]

  HostInfo* = object
    system*: string
    physicalArch*: string
    processArch*: string
    runnerTranslated*: bool
    rosettaAvailable*: bool

const
  StraightCFlags* = @["-O2", "-pthread", "-fno-strict-aliasing", "-ffp-contract=off"]

  WindowsClock* = """extern "kernel32":
  proc QueryPerformanceCounter(value: var int64): int32
  proc QueryPerformanceFrequency(value: var int64): int32

proc benchmarkClock(value: var Timespec): int32 =
  var frequency: int64
  var counter: int64
  if QueryPerformanceFrequency(frequency) == 0:
    return -1
  if QueryPerformanceCounter(counter) == 0:
    return -1
  if frequency <= 0 or counter < 0:
    return -1
  let remainder = counter % frequency
  if remainder < 0 or remainder > 9223372036:
    return -1
  value.sec = counter / frequency
  value.nsec = (remainder * 1000000000) / frequency
  return 0
"""

proc repoRoot*(): string =
  currentSourcePath().parentDir.parentDir.normalizedPath

proc sha256Hex*(data: openArray[char]): string =
  ## Pure Nim SHA-256 digest without external OpenSSL/DLL dependencies.
  const K: array[64, uint32] = [
    0x428a2f98'u32, 0x71374491'u32, 0xb5c0fbcf'u32, 0xe9b5dba5'u32,
    0x3956c25b'u32, 0x59f111f1'u32, 0x923f82a4'u32, 0xab1c5ed5'u32,
    0xd807aa98'u32, 0x12835b01'u32, 0x243185be'u32, 0x550c7dc3'u32,
    0x72be5d74'u32, 0x80deb1fe'u32, 0x9bdc06a7'u32, 0xc19bf174'u32,
    0xe49b69c1'u32, 0xefbe4786'u32, 0x0fc19dc6'u32, 0x240ca1cc'u32,
    0x2de92c6f'u32, 0x4a7484aa'u32, 0x5cb0a9dc'u32, 0x76f988da'u32,
    0x983e5152'u32, 0xa831c66d'u32, 0xb00327c8'u32, 0xbf597fc7'u32,
    0xc6e00bf3'u32, 0xd5a79147'u32, 0x06ca6351'u32, 0x14292967'u32,
    0x27b70a85'u32, 0x2e1b2138'u32, 0x4d2c6dfc'u32, 0x53380d13'u32,
    0x650a7354'u32, 0x766a0abb'u32, 0x81c2c92e'u32, 0x92722c85'u32,
    0xa2bfe8a1'u32, 0xa81a664b'u32, 0xc24b8b70'u32, 0xc76c51a3'u32,
    0xd192e819'u32, 0xd6990624'u32, 0xf40e3585'u32, 0x106aa070'u32,
    0x19a4c116'u32, 0x1e376c08'u32, 0x2748774c'u32, 0x34b0bcb5'u32,
    0x391c0cb3'u32, 0x4ed8aa4a'u32, 0x5b9cca4f'u32, 0x682e6ff3'u32,
    0x748f82ee'u32, 0x78a5636f'u32, 0x84c87814'u32, 0x8cc70208'u32,
    0x90befffa'u32, 0xa4506ceb'u32, 0xbef9a3f7'u32, 0xc67178f2'u32
  ]
  template rotr(x: uint32, n: int): uint32 =
    (x shr n) or (x shl (32 - n))
  var
    h0 = 0x6a09e667'u32
    h1 = 0xbb67ae85'u32
    h2 = 0x3c6ef372'u32
    h3 = 0xa54ff53a'u32
    h4 = 0x510e527f'u32
    h5 = 0x9b05688c'u32
    h6 = 0x1f83d9ab'u32
    h7 = 0x5be0cd19'u32
  let bitLen = uint64(data.len) * 8'u64
  var msg = newSeq[uint8](((data.len + 9 + 63) div 64) * 64)
  for i in 0 ..< data.len:
    msg[i] = uint8(ord(data[i]))
  msg[data.len] = 0x80'u8
  for i in 0 ..< 8:
    msg[msg.len - 1 - i] = uint8((bitLen shr (i * 8)) and 0xff'u64)
  var w: array[64, uint32]
  var offset = 0
  while offset < msg.len:
    for i in 0 ..< 16:
      let b = offset + i * 4
      w[i] = (uint32(msg[b]) shl 24) or (uint32(msg[b + 1]) shl 16) or
        (uint32(msg[b + 2]) shl 8) or uint32(msg[b + 3])
    for i in 16 ..< 64:
      let s0 = rotr(w[i - 15], 7) xor rotr(w[i - 15], 18) xor (w[i - 15] shr 3)
      let s1 = rotr(w[i - 2], 17) xor rotr(w[i - 2], 19) xor (w[i - 2] shr 10)
      w[i] = w[i - 16] + s0 + w[i - 7] + s1
    var
      a = h0
      b = h1
      c = h2
      d = h3
      e = h4
      f = h5
      g = h6
      h = h7
    for i in 0 ..< 64:
      let s1 = rotr(e, 6) xor rotr(e, 11) xor rotr(e, 25)
      let ch = (e and f) xor ((not e) and g)
      let temp1 = h + s1 + ch + K[i] + w[i]
      let s0 = rotr(a, 2) xor rotr(a, 13) xor rotr(a, 22)
      let maj = (a and b) xor (a and c) xor (b and c)
      let temp2 = s0 + maj
      h = g
      g = f
      f = e
      e = d + temp1
      d = c
      c = b
      b = a
      a = temp1 + temp2
    h0 = h0 + a
    h1 = h1 + b
    h2 = h2 + c
    h3 = h3 + d
    h4 = h4 + e
    h5 = h5 + f
    h6 = h6 + g
    h7 = h7 + h
    offset += 64
  result = newStringOfCap(64)
  for word in [h0, h1, h2, h3, h4, h5, h6, h7]:
    result.add(toHex(BiggestInt(word), 8).toLowerAscii())

proc fileSha256*(path: string): string =
  sha256Hex(readFile(path))

proc hostNameStr(): string =
  when defined(windows):
    var buf = newString(256)
    var n = int32(255)
    if getComputerNameA(cstring(buf), addr n) != 0 and n > 0:
      buf.setLen(int(n))
      return buf
    return getEnv("COMPUTERNAME", "windows")
  else:
    var buf = newString(256)
    if gethostname(cstring(buf), csize_t(255)) == 0:
      let nul = buf.find('\0')
      if nul >= 0:
        buf.setLen(nul)
      return buf
    return "posix"

proc randomTokenHex(): string =
  var r = initRand(getMonoTime().ticks xor int64(getCurrentProcessId()))
  result = newStringOfCap(32)
  for _ in 0 ..< 4:
    result.add(toHex(BiggestInt(r.next() and 0xffffffff'u64), 8).toLowerAscii())

proc lockPath*(overridePath = ""): string =
  if overridePath.len > 0:
    return expandFilename(overridePath.parentDir) / overridePath.extractFilename
  let configured = getEnv("NIFTY_BENCHMARK_LOCK")
  if configured.len > 0:
    return absolutePath(configured)
  when defined(windows):
    if dirExists("C:\\p"):
      return "C:\\p\\benchmark"
  return absolutePath(repoRoot().parentDir / "benchmark")

proc tryAtomicMkdir(dir: string): bool =
  when defined(windows):
    let w = newWideCString(dir)
    if createDirectoryW(w, nil) != 0:
      return true
    let err = int32(osLastError())
    if err in [ErrorAlreadyExists, ErrorFileExists]:
      return false
    raise newException(LockError,
      "Cannot create benchmark lock " & dir & ": OS error " & $err)
  else:
    if posix.mkdir(cstring(dir), 0o755) == 0:
      return true
    let err = osLastError()
    if int32(err) == EEXIST:
      return false
    raise newException(LockError,
      "Cannot create benchmark lock " & dir & ": OS error " & $int32(err))

proc atomicRmdir(dir: string) =
  when defined(windows):
    let w = newWideCString(dir)
    if removeDirectoryW(w) == 0:
      raise newException(LockError,
        "Cannot remove benchmark lock directory " & dir & ": OS error " &
        $int32(osLastError()))
  else:
    if posix.rmdir(cstring(dir)) != 0:
      raise newException(LockError,
        "Cannot remove benchmark lock directory " & dir & ": OS error " &
        $int32(osLastError()))

proc writeExclusiveFile(path, content: string) =
  when defined(windows):
    let w = newWideCString(path)
    let h = createFileExclusiveW(w, GenericWriteAccess, 0, nil,
      CreateNewDisposition, FileAttributeNormal, Handle(0))
    if h == INVALID_HANDLE_VALUE:
      raise newException(LockError,
        "Cannot create exclusive owner metadata " & path & ": OS error " &
        $int32(osLastError()))
    defer:
      discard closeHandle(h)
    var written = 0'i32
    if content.len > 0:
      if writeFile(h, unsafeAddr content[0], int32(content.len),
          addr written, nil) == 0 or int(written) != content.len:
        raise newException(LockError, "Short write on lock owner metadata")
  else:
    let fd = posix.open(cstring(path), O_WRONLY or O_CREAT or O_EXCL, 0o644)
    if fd < 0:
      raise newException(LockError,
        "Cannot create exclusive owner metadata " & path)
    defer:
      discard posix.close(fd)
    if content.len > 0:
      let n = posix.write(fd, unsafeAddr content[0], content.len)
      if n != content.len:
        raise newException(LockError, "Short write on lock owner metadata")

proc acquireBenchmarkLock*(commandName: string, overridePath = "",
    waitTimeoutSec = -1.0): tuple[dir, token: string] =
  let directory = lockPath(overridePath)
  let token = randomTokenHex()
  let ownerFile = directory / "owner.json"
  let began = getMonoTime()
  var announced = false
  while not tryAtomicMkdir(directory):
    if not announced:
      stderr.writeLine("Waiting for benchmark lock: " & directory)
      stderr.flushFile()
      announced = true
    if waitTimeoutSec >= 0.0:
      let waited = float64((getMonoTime() - began).inNanoseconds) / 1e9
      if waited >= waitTimeoutSec:
        raise newException(LockError,
          "Timed out waiting for " & directory & "; lock left untouched")
    sleep(25)
  let owner = %*{
    "token": token,
    "pid": getCurrentProcessId(),
    "host": hostNameStr(),
    "started_utc": now().utc.format("yyyy-MM-dd'T'HH:mm:ss'.'fff'+00:00'"),
    "cwd": getCurrentDir(),
    "command": commandName
  }
  try:
    writeExclusiveFile(ownerFile, owner.pretty() & "\n")
  except CatchableError as e:
    try:
      if fileExists(ownerFile):
        let saved = parseJson(readFile(ownerFile))
        if saved{"token"}.getStr() == token:
          removeFile(ownerFile)
      atomicRmdir(directory)
    except CatchableError:
      discard
    raise newException(LockError, e.msg)
  (directory, token)

proc releaseBenchmarkLock*(directory, token: string) =
  let ownerFile = directory / "owner.json"
  try:
    let saved = parseJson(readFile(ownerFile))
    if saved{"token"}.getStr() != token:
      raise newException(LockError,
        "Benchmark lock ownership changed: " & directory & "; left untouched")
    removeFile(ownerFile)
    atomicRmdir(directory)
  except LockError as e:
    raise e
  except CatchableError as e:
    raise newException(LockError,
      "Cannot safely release benchmark lock " & directory & ": " & e.msg)
  sleep(30)

proc readHandleToEnd(handle: FileHandle): string =
  var buffer: array[8192, char]
  while true:
    var count = 0
    when defined(windows):
      var received = 0'i32
      let ok = winlean.readFile(Handle(handle), addr buffer[0],
        int32(buffer.len), addr received, nil)
      if ok == 0:
        let err = osLastError()
        if err notin [OSErrorCode(109), OSErrorCode(ERROR_HANDLE_EOF)]:
          raiseOSError(err)
        received = 0
      count = int(received)
    else:
      count = posix.read(cint(handle), addr buffer[0], buffer.len)
      if count < 0:
        if osLastError() == OSErrorCode(EINTR):
          continue
        raiseOSError(osLastError())
    if count == 0:
      break
    let prev = result.len
    result.setLen(prev + count)
    copyMem(addr result[prev], addr buffer[0], count)

proc drainPipe(arg: tuple[handle: FileHandle, dst: ptr string]) {.thread.} =
  try:
    arg.dst[] = readHandleToEnd(arg.handle)
  except CatchableError:
    discard

proc killProcessTree(p: Process) =
  let pid = p.processID()
  when defined(windows):
    try:
      let killer = startProcess("taskkill",
        args = @["/PID", $pid, "/T", "/F"],
        options = {poUsePath, poStdErrToStdOut})
      discard killer.waitForExit(10_000)
      killer.close()
    except CatchableError:
      discard
  if p.running():
    try:
      p.kill()
    except CatchableError:
      discard
  discard p.waitForExit(2_000)

proc runProcessUnlocked*(command: seq[string], timeoutSec = 300.0,
    extraEnv: seq[(string, string)] = @[], workingDir = ""): CommandResult =
  if command.len == 0:
    raise newException(BenchmarkError, "Empty command")
  var envTab = newStringTable(
    when defined(windows): modeCaseInsensitive else: modeCaseSensitive)
  for k, v in envPairs():
    envTab[k] = v
  for (k, v) in extraEnv:
    envTab[k] = v
  let started = getMonoTime()
  let p = startProcess(command[0], workingDir = workingDir,
    args = command[1 .. ^1], env = envTab, options = {poUsePath})
  var
    outText = ""
    errText = ""
    outThread: Thread[tuple[handle: FileHandle, dst: ptr string]]
    errThread: Thread[tuple[handle: FileHandle, dst: ptr string]]
  createThread(outThread, drainPipe, (p.outputHandle, addr outText))
  createThread(errThread, drainPipe, (p.errorHandle, addr errText))
  let timeoutMs =
    if timeoutSec <= 0.0: -1
    else: max(1, int(timeoutSec * 1000.0))
  var code = -1
  try:
    code = p.waitForExit(timeoutMs)
    if code == -1 and timeoutMs > 0 and p.running():
      killProcessTree(p)
      joinThread(outThread)
      joinThread(errThread)
      p.close()
      raise newException(BenchmarkError,
        "Command timed out: " & command.join(" "))
  except CatchableError as e:
    killProcessTree(p)
    joinThread(outThread)
    joinThread(errThread)
    p.close()
    raise e
  let wallNs = (getMonoTime() - started).inNanoseconds
  joinThread(outThread)
  joinThread(errThread)
  p.close()
  CommandResult(exitCode: code, stdout: outText, stderr: errText, wallNs: wallNs)

proc runLockedCommand*(command: seq[string], timeoutSec = 300.0,
    extraEnv: seq[(string, string)] = @[], workingDir = "",
    lockOverride = "", waitTimeoutSec = -1.0): CommandResult =
  if command.len == 0:
    raise newException(BenchmarkError, "Empty command")
  let (dir, token) = acquireBenchmarkLock(command[0].extractFilename,
    overridePath = lockOverride, waitTimeoutSec = waitTimeoutSec)
  var res: CommandResult
  try:
    res = runProcessUnlocked(command, timeoutSec = timeoutSec,
      extraEnv = extraEnv, workingDir = workingDir)
  finally:
    releaseBenchmarkLock(dir, token)
  if res.exitCode != 0:
    let combined = (res.stderr & res.stdout).strip()
    let tail = if combined.len > 8000: combined[^8000 .. ^1] else: combined
    raise newException(BenchmarkError,
      "Command failed (" & $res.exitCode & "): " & command.join(" ") &
      (if tail.len > 0: "\n" & tail else: ""))
  res

proc optionalLockedCommand*(command: seq[string], timeoutSec = 10.0): string =
  try:
    runLockedCommand(command, timeoutSec = timeoutSec).stdout.strip()
  except CatchableError:
    ""

proc detectHostInfo*(): HostInfo =
  let sysName =
    when defined(windows): "Windows"
    elif defined(macosx): "Darwin"
    elif defined(linux): "Linux"
    else: hostOS
  let arch =
    when defined(arm64): "arm64"
    elif defined(amd64): "amd64"
    else: hostCPU
  HostInfo(
    system: sysName,
    physicalArch: arch,
    processArch: arch,
    runnerTranslated: false,
    rosettaAvailable: false
  )

proc defaultCompilerPath*(): string =
  repoRoot() / (when defined(windows): "nifty.exe" else: "nifty")

proc resolveCc*(requested = ""): string =
  let candidate =
    if requested.len > 0: requested
    elif getEnv("CC").len > 0: getEnv("CC")
    else: (when defined(windows): "gcc" else: "cc")
  result = findExe(candidate)
  if result.len == 0 and fileExists(candidate):
    result = absolutePath(candidate)

proc handAsmSupported*(host: HostInfo): bool =
  ((host.system == "Darwin" and host.physicalArch == "arm64") or
   (host.system == "Windows" and host.physicalArch == "amd64")) and
  host.processArch == host.physicalArch and not host.runnerTranslated

proc handAsmFlags*(host: HostInfo): seq[string] =
  if not handAsmSupported(host):
    raise newException(BenchmarkError,
      "Assembly references require native macOS ARM64 or Windows AMD64")
  if host.system == "Darwin": @["-arch", "arm64"] else: @[]

proc defaultHandAsmSource*(name: string, host: HostInfo): string =
  let dir = if host.system == "Windows" and host.physicalArch == "amd64": "amd64"
    else: "arm64"
  repoRoot() / "benchmarks" / dir / (name & "_hand.S")

proc backendLabel*(backend: string, host: HostInfo, arch: string): string =
  case backend
  of "interp": "Interpreter (IR)"
  of "wasm64": "WASM64 (Wasmtime WASI)"
  of "hand-asm":
    if arch == "amd64": "ASM reference (AMD64, GCC -O3)"
    else: "Hand ASM (ARM64)"
  of "c", "c-straight", "hand-c":
    let name = if backend in ["c-straight", "hand-c"]: "Hand C"
      else: "Nifty C backend"
    name & " (-O2, " & arch & ")"
  else:
    backend.toUpperAscii() & " (native)"

proc binaryArchitecture*(path: string): string =
  if not fileExists(path):
    return ""
  let data = readFile(path)
  if data.len >= 64 and data[0 ..< 2] == "MZ":
    let peOff = int(uint32(ord(data[60])) or (uint32(ord(data[61])) shl 8) or
      (uint32(ord(data[62])) shl 16) or (uint32(ord(data[63])) shl 24))
    if peOff >= 0 and peOff + 26 <= data.len and
        data[peOff ..< peOff + 4] == "PE\0\0" and
        data[peOff + 24 ..< peOff + 26] == "\x0b\x02":
      let machine = uint16(ord(data[peOff + 4])) or
        (uint16(ord(data[peOff + 5])) shl 8)
      if machine == 0x8664'u16: return "amd64"
      if machine == 0xaa64'u16: return "arm64"
  elif data.len >= 20 and data[0 ..< 4] == "\x7fELF":
    let machine = uint16(ord(data[18])) or (uint16(ord(data[19])) shl 8)
    if machine == 62'u16: return "amd64"
    if machine == 183'u16: return "arm64"
  elif data.len >= 8 and data[0 ..< 4] == "\xcf\xfa\xed\xfe":
    let cpu = uint32(ord(data[4])) or (uint32(ord(data[5])) shl 8) or
      (uint32(ord(data[6])) shl 16) or (uint32(ord(data[7])) shl 24)
    if cpu == 0x01000007'u32: return "amd64"
    if cpu == 0x0100000c'u32: return "arm64"
  ""

proc summarize*(values: seq[float64]): SummaryStats =
  if values.len == 0:
    raise newException(BenchmarkError, "Cannot summarize empty sample list")
  var sorted = values
  sorted.sort()
  let mid = sorted.len div 2
  let med =
    if (sorted.len and 1) == 1: sorted[mid]
    else: 0.5 * (sorted[mid - 1] + sorted[mid])
  SummaryStats(
    min: sorted[0],
    median: med,
    max: sorted[^1],
    samples: values
  )

proc summaryJson*(s: SummaryStats): JsonNode =
  var arr = newJArray()
  for v in s.samples:
    arr.add(%v)
  %*{
    "min": s.min,
    "median": s.median,
    "max": s.max,
    "samples": arr
  }

proc replaceUniqueConst*(text, name: string, value: int64): string =
  let normalized = text.replace("\r\n", "\n")
  var lines = normalized.split('\n')
  let prefix = "const " & name & " = "
  var count = 0
  for i in 0 ..< lines.len:
    if lines[i].startsWith(prefix):
      let rest = lines[i][prefix.len .. ^1]
      if rest.len > 0 and rest.allCharsInSet(Digits):
        lines[i] = prefix & $value
        inc count
  if count != 1:
    raise newException(BenchmarkError,
      "Expected unique integer constant " & name & ", found " & $count)
  lines.join("\n")

proc replaceUniqueLine*(text, oldLine, newLine: string): string =
  let normalized = text.replace("\r\n", "\n")
  var lines = normalized.split('\n')
  var count = 0
  for i in 0 ..< lines.len:
    if lines[i] == oldLine:
      lines[i] = newLine
      inc count
  if count != 1:
    raise newException(BenchmarkError,
      "Expected unique line `" & oldLine & "`, found " & $count)
  lines.join("\n")

proc formatFixed*(value: float64, decimals: int): string =
  formatFloat(value, ffDecimal, decimals)

proc formatCommas*(value: float64, decimals: int): string =
  let raw = formatFloat(value, ffDecimal, decimals)
  let dot = raw.find('.')
  let intPart = if dot >= 0: raw[0 ..< dot] else: raw
  let fracPart = if dot >= 0: raw[dot .. ^1] else: ""
  let neg = intPart.startsWith("-")
  let digits = if neg: intPart[1 .. ^1] else: intPart
  var grouped = ""
  for i, ch in digits:
    if i > 0 and ((digits.len - i) mod 3) == 0:
      grouped.add(',')
    grouped.add(ch)
  (if neg: "-" else: "") & grouped & fracPart

proc parseHeaderField*(line, expectedName: string): int64 =
  let prefix = expectedName & " "
  if not line.startsWith(prefix):
    raise newException(BenchmarkError,
      "Invalid or missing protocol field `" & expectedName & "` in `" & line & "`")
  let numStr = line[prefix.len .. ^1]
  if numStr.len == 0 or numStr.len > 19 or not numStr.allCharsInSet(Digits) or
      (numStr.len > 1 and numStr[0] == '0'):
    raise newException(BenchmarkError,
      "Invalid integer value for `" & expectedName & "`: " & numStr)
  parseBiggestInt(numStr)

when isMainModule:
  var
    lockOverride = ""
    timeoutSec = -1.0
    waitTimeoutSec = -1.0
    cmd: seq[string]
  let args = commandLineParams()
  var i = 0
  while i < args.len:
    let a = args[i]
    if a == "--":
      cmd = args[i + 1 .. ^1]
      break
    elif a == "--lock-path" and i + 1 < args.len:
      lockOverride = args[i + 1]
      inc i
    elif a.startsWith("--lock-path="):
      lockOverride = a["--lock-path=".len .. ^1]
    elif a == "--timeout" and i + 1 < args.len:
      timeoutSec = parseFloat(args[i + 1])
      inc i
    elif a.startsWith("--timeout="):
      timeoutSec = parseFloat(a["--timeout=".len .. ^1])
    elif a == "--wait-timeout" and i + 1 < args.len:
      waitTimeoutSec = parseFloat(args[i + 1])
      inc i
    elif a.startsWith("--wait-timeout="):
      waitTimeoutSec = parseFloat(a["--wait-timeout=".len .. ^1])
    elif a.startsWith("-"):
      stderr.writeLine("benchmark_lock: unknown option " & a)
      quit(2)
    else:
      cmd = args[i .. ^1]
      break
    inc i
  if cmd.len == 0:
    stderr.writeLine("Usage: nim r benchmarks/benchmark_lock.nim [options] -- COMMAND [ARG ...]")
    quit(2)
  try:
    let (dir, token) = acquireBenchmarkLock(cmd[0].extractFilename,
      overridePath = lockOverride, waitTimeoutSec = waitTimeoutSec)
    var res: CommandResult
    try:
      res = runProcessUnlocked(cmd, timeoutSec = timeoutSec)
    finally:
      releaseBenchmarkLock(dir, token)
    if res.stdout.len > 0:
      stdout.write(res.stdout)
      stdout.flushFile()
    if res.stderr.len > 0:
      stderr.write(res.stderr)
      stderr.flushFile()
    quit(res.exitCode)
  except CatchableError as e:
    stderr.writeLine("benchmark_lock: " & e.msg)
    quit(1)
