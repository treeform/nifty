## Pure Nim Windows AMD64 assembly conformance, guard-page, and Win64 ABI test suite.
## Replaces test_amd64_asm.py and test_kernels.py native checks without Python.
import std/[os, random, strutils]
import benchmark_lock
import run_snappy

const
  JsonRecordText =
    "{\"name\":\"Nifty\\nJSON\",\"unicode\":\"\\u00e9\\uD83D\\uDE03\"," &
    "\"nul\":\"a\\u0000b\",\"integer\":9007199254740993," &
    "\"fraction\":-12.50e+2,\"enabled\":true,\"disabled\":false," &
    "\"nothing\":null,\"nested\":[1,\"x\",{\"k\":false},[]],\"empty\":{}}"

  GuardsHeader = """
#pragma once
#include <windows.h>
#include <stddef.h>
#define PROT_NONE 0
#define PROT_READ 1
#define PROT_WRITE 2
#define MAP_PRIVATE 1
#define MAP_ANON 2
#define MAP_ANONYMOUS MAP_ANON
#define MAP_FAILED ((void *)-1)
#define _SC_PAGESIZE 1
static long sysconf(int name) {
  (void)name; SYSTEM_INFO info; GetSystemInfo(&info); return info.dwPageSize;
}
static DWORD protection(int p) {
  return p & PROT_WRITE ? PAGE_READWRITE : p & PROT_READ ? PAGE_READONLY : PAGE_NOACCESS;
}
static void *mmap(void *address, size_t n, int p, int flags, int fd, int offset) {
  (void)flags; (void)fd; (void)offset;
  void *v = VirtualAlloc(address, n, MEM_RESERVE | MEM_COMMIT, protection(p));
  return v ? v : MAP_FAILED;
}
static int mprotect(void *v, size_t n, int p) {
  DWORD old; return VirtualProtect(v, n, protection(p), &old) ? 0 : -1;
}
static int munmap(void *v, size_t n) {
  (void)n; return VirtualFree(v, 0, MEM_RELEASE) ? 0 : -1;
}
"""

proc abiProbeAsm(symbol: string, target = ""): string =
  ## Win64 ABI trampoline verifying rbx, rbp, rdi, rsi, r12..r15, all 128 bits of xmm6..xmm15, and rsp.
  const regs = ["rbx", "rbp", "rdi", "rsi", "r12", "r13", "r14", "r15"]
  var lines = @[
    ".intel_syntax noprefix",
    ".text",
    ".globl " & symbol,
    ".seh_proc " & symbol,
    symbol & ":"
  ]
  if target.len > 0:
    lines.add("lea rax, " & target & "[rip]")
  else:
    lines.add([
      "mov rax, rcx",
      "mov rcx, rdx",
      "mov rdx, r8",
      "mov r8, r9",
      "mov r9, QWORD PTR 40[rsp]"
    ])
  for reg in regs:
    lines.add("push " & reg)
    lines.add(".seh_pushreg " & reg)
  lines.add("sub rsp, 216")
  lines.add(".seh_stackalloc 216")
  for i in 0 ..< 10:
    let off = 32 + i * 16
    lines.add("movdqa XMMWORD PTR " & $off & "[rsp], xmm" & $(6 + i))
    lines.add(".seh_savexmm xmm" & $(6 + i) & ", " & $off)
  lines.add(".seh_endprologue")
  lines.add("mov QWORD PTR 200[rsp], rsp")
  for i, reg in regs:
    lines.add("mov " & reg & ", " & $(0x123456 + i))
  for i in 6 .. 15:
    lines.add("mov r10d, " & $(0x456789 + i))
    lines.add("movd xmm" & $i & ", r10d")
    lines.add("pshufd xmm" & $i & ", xmm" & $i & ", 0")
  lines.add("call rax")
  lines.add("mov QWORD PTR 192[rsp], rax")
  lines.add("cmp rsp, QWORD PTR 200[rsp]")
  lines.add("jne .L" & symbol & "_bad")
  for i, reg in regs:
    lines.add("cmp " & reg & ", " & $(0x123456 + i))
    lines.add("jne .L" & symbol & "_bad")
  for i in 6 .. 15:
    lines.add("mov eax, " & $(0x456789 + i))
    lines.add("movd xmm0, eax")
    lines.add("pshufd xmm0, xmm0, 0")
    lines.add("pcmpeqb xmm0, xmm" & $i)
    lines.add("pmovmskb eax, xmm0")
    lines.add("cmp eax, 65535")
    lines.add("jne .L" & symbol & "_bad")
  for i in 0 ..< 10:
    let off = 32 + i * 16
    lines.add("movdqa xmm" & $(6 + i) & ", XMMWORD PTR " & $off & "[rsp]")
  if target.len > 0:
    lines.add("mov rax, QWORD PTR 192[rsp]")
  else:
    lines.add("xor eax, eax")
  lines.add("add rsp, 216")
  for i in countdown(regs.high, 0):
    lines.add("pop " & regs[i])
  lines.add("ret")
  lines.add(".L" & symbol & "_bad:")
  lines.add("ud2")
  lines.add(".seh_endproc")
  lines.join("\n") & "\n"

proc instrumentAllocatorCalls(assembly, prefix: string): string =
  ## Rewrite external call/jmp malloc|realloc|free operands in temporary .S copies.
  var outLines: seq[string]
  for rawLine in assembly.replace("\r\n", "\n").split('\n'):
    var line = rawLine
    let stripped = line.strip()
    for fn in ["malloc", "realloc", "free"]:
      let cap = fn[0].toUpperAscii() & fn[1 .. ^1]
      for op in ["call", "jmp"]:
        if stripped.startsWith(op & " ") or stripped.startsWith(op & "\t"):
          let rest = stripped[op.len .. ^1].strip()
          if rest == fn:
            let idx = line.rfind(fn)
            if idx >= 0:
              line = line[0 ..< idx] & prefix & cap
    outLines.add(line)
  outLines.join("\n")

proc appendUtf8(dst: var string, cp: uint32) =
  if cp <= 0x7f'u32:
    dst.add(char(cp))
  elif cp <= 0x7ff'u32:
    dst.add(char(0xc0'u32 or (cp shr 6)))
    dst.add(char(0x80'u32 or (cp and 0x3f'u32)))
  elif cp <= 0xffff'u32:
    dst.add(char(0xe0'u32 or (cp shr 12)))
    dst.add(char(0x80'u32 or ((cp shr 6) and 0x3f'u32)))
    dst.add(char(0x80'u32 or (cp and 0x3f'u32)))
  else:
    dst.add(char(0xf0'u32 or (cp shr 18)))
    dst.add(char(0x80'u32 or ((cp shr 12) and 0x3f'u32)))
    dst.add(char(0x80'u32 or ((cp shr 6) and 0x3f'u32)))
    dst.add(char(0x80'u32 or (cp and 0x3f'u32)))

proc jsonChecksumOracle(data: string): uint64 =
  var
    pos = 0
    checksum = 0'u64
  proc feed(b: uint64) =
    checksum = (checksum * 257'u64 + b) mod 1000000007'u64
  proc feedText(s: string) =
    for ch in s:
      feed(uint64(ord(ch)))
    feed(0'u64)
  proc skipWs() =
    while pos < data.len and data[pos] in {' ', '\t', '\n', '\r'}:
      inc pos
  proc parseHex4(): uint32 =
    if pos + 4 > data.len:
      raise newException(ValueError, "truncated hex")
    for _ in 0 ..< 4:
      let c = data[pos]
      inc pos
      let nib =
        if c >= '0' and c <= '9': uint32(ord(c) - ord('0'))
        elif c >= 'a' and c <= 'f': uint32(ord(c) - ord('a') + 10)
        elif c >= 'A' and c <= 'F': uint32(ord(c) - ord('A') + 10)
        else: raise newException(ValueError, "bad hex")
      result = (result shl 4) or nib
  proc parseStringRaw(): string =
    if pos >= data.len or data[pos] != '"':
      raise newException(ValueError, "expected quote")
    inc pos
    while pos < data.len:
      let c = data[pos]
      inc pos
      if c == '"':
        return
      elif c == '\\':
        if pos >= data.len:
          raise newException(ValueError, "truncated escape")
        let esc = data[pos]
        inc pos
        case esc
        of '"', '\\', '/': result.add(esc)
        of 'b': result.add('\b')
        of 'f': result.add('\f')
        of 'n': result.add('\n')
        of 'r': result.add('\r')
        of 't': result.add('\t')
        of 'u':
          let u1 = parseHex4()
          if u1 >= 0xd800'u32 and u1 <= 0xdbff'u32:
            if pos + 2 > data.len or data[pos] != '\\' or data[pos + 1] != 'u':
              raise newException(ValueError, "missing low surrogate")
            pos += 2
            let u2 = parseHex4()
            if u2 < 0xdc00'u32 or u2 > 0xdfff'u32:
              raise newException(ValueError, "bad low surrogate")
            let cp = 0x10000'u32 + ((u1 - 0xd800'u32) shl 10) + (u2 - 0xdc00'u32)
            appendUtf8(result, cp)
          elif u1 >= 0xdc00'u32 and u1 <= 0xdfff'u32:
            raise newException(ValueError, "lone low surrogate")
          else:
            appendUtf8(result, u1)
        else:
          raise newException(ValueError, "bad escape")
      else:
        if ord(c) < 0x20:
          raise newException(ValueError, "control char")
        result.add(c)
    raise newException(ValueError, "unterminated string")
  proc visit() =
    skipWs()
    if pos >= data.len:
      raise newException(ValueError, "eof")
    case data[pos]
    of 'n':
      if pos + 4 <= data.len and data[pos ..< pos + 4] == "null":
        pos += 4
        feed(1)
      else:
        raise newException(ValueError, "bad null")
    of 't':
      if pos + 4 <= data.len and data[pos ..< pos + 4] == "true":
        pos += 4
        feed(2)
        feed(1)
      else:
        raise newException(ValueError, "bad true")
    of 'f':
      if pos + 5 <= data.len and data[pos ..< pos + 5] == "false":
        pos += 5
        feed(2)
        feed(0)
      else:
        raise newException(ValueError, "bad false")
    of '"':
      let s = parseStringRaw()
      feed(4)
      feedText(s)
    of '[':
      inc pos
      feed(5)
      skipWs()
      if pos < data.len and data[pos] == ']':
        inc pos
        feed(255)
        return
      while true:
        visit()
        skipWs()
        if pos < data.len and data[pos] == ',':
          inc pos
        elif pos < data.len and data[pos] == ']':
          inc pos
          break
        else:
          raise newException(ValueError, "bad array")
      feed(255)
    of '{':
      inc pos
      feed(6)
      skipWs()
      if pos < data.len and data[pos] == '}':
        inc pos
        feed(255)
        return
      while true:
        skipWs()
        let k = parseStringRaw()
        skipWs()
        if pos >= data.len or data[pos] != ':':
          raise newException(ValueError, "expected colon")
        inc pos
        feedText(k)
        visit()
        skipWs()
        if pos < data.len and data[pos] == ',':
          inc pos
        elif pos < data.len and data[pos] == '}':
          inc pos
          break
        else:
          raise newException(ValueError, "bad object")
      feed(255)
    else:
      let start = pos
      while pos < data.len and data[pos] in {'0' .. '9', '-', '+', '.', 'e', 'E'}:
        inc pos
      if pos == start:
        raise newException(ValueError, "bad number")
      feed(3)
      feedText(data[start ..< pos])
  visit()
  skipWs()
  if pos != data.len:
    raise newException(ValueError, "trailing")
  checksum

type
  JsonCase = object
    name: string
    data: string
    valid: bool
    digest: uint64

proc buildJsonStraightCases(): seq[JsonCase] =
  var utf8Sample = ""
  for cp in [0x7f'u32, 0x80'u32, 0x7ff'u32, 0x800'u32, 0xffff'u32, 0x10000'u32, 0x10ffff'u32]:
    appendUtf8(utf8Sample, cp)
  var arr200 = "["
  for i in 0 ..< 200:
    if i > 0: arr200.add(',')
    arr200.add('0')
  arr200.add(']')
  var obj80 = "{"
  for i in 0 ..< 80:
    if i > 0: obj80.add(',')
    obj80.add("\"k" & $i & "\":[]")
  obj80.add('}')

  var valid = @[
    "null", "true", "false", "0", "-0", "1.00e+999999",
    "900719925474099312345678901234567890", "-1E-999999",
    "\"\"", "[]", "{}", " \r\n\t [null,true,false] \n",
    "\"\\\"\\\\\\/\\b\\f\\n\\r\\t\"", "\"a\\u0000b\"",
    "\"\\uD800\\uDC00\\uDBFF\\uDFFF\"",
    "{\"a\":1,\"a\":2,\"\\u0000\":\"\\u0000\"}",
    "\"" & utf8Sample & "\"",
    JsonRecordText,
    arr200,
    obj80,
    repeat('[', 64) & "0" & repeat(']', 64),
    repeat('[', 512) & "0" & repeat(']', 512),
    "1" & repeat('0', 4096)
  ]
  var rng = initRand(3927)
  proc genJson(depth: int): string =
    if depth > 0 and rng.rand(2) == 0:
      let n = rng.rand(5)
      result = "["
      for i in 0 ..< n:
        if i > 0: result.add(',')
        result.add(genJson(depth - 1))
      result.add(']')
      return
    if depth > 0 and rng.rand(2) == 0:
      let n = rng.rand(5)
      result = "{"
      for i in 0 ..< n:
        if i > 0: result.add(',')
        result.add("\"" & $i & "\":" & genJson(depth - 1))
      result.add('}')
      return
    case rng.rand(6)
    of 0: "null"
    of 1: "true"
    of 2: "false"
    of 3: $(rng.rand(2_000_000_000) - 1_000_000_000)
    of 4: "\"\""
    of 5:
      var s = "\"a\\u0000"
      appendUtf8(s, 0xe9'u32)
      appendUtf8(s, 0x1f603'u32)
      s.add("\\\\\\n\"")
      s
    else: "1.25"

  for _ in 0 ..< 100:
    valid.add(genJson(4))

  var invalid = @[
    "", " ", "NULL", "True", "undefined", "NaN", "Infinity",
    "+1", "01", "-01", "1.", ".1", "1e", "1e+", "--1",
    "0x1", "null null", "true0", "[]x", "\xef\xbb\xbfnull",
    "[", "{", "[1,]", "[,1]", "[1 2]", "{\"x\"}",
    "{x:1}", "{\"x\":}", "{\"x\":1,}", "{\"x\":1 \"y\":2}",
    "/*x*/null", "null\x00", "\x0bnull", "\x0cnull",
    "\"", "\"a\x00b\"", "\"\n\"", "\"\\x20\"", "\"\\u123\"",
    "\"\\uGGGG\"", "\"\\uD800\"", "\"\\uDC00\"",
    "\"\\uD800\\u0041\"", "\"\\uD800\\uD800\"",
    "\"\x80\"", "\"\xc0\x80\"", "\"\xc1\xbf\"", "\"\xc2\"",
    "\"\xe0\x80\x80\"", "\"\xed\xa0\x80\"",
    "\"\xf0\x80\x80\x80\"", "\"\xf4\x90\x80\x80\"",
    "\"\xf5\x80\x80\x80\"", "\"\xff\"",
    repeat('[', 513) & "0" & repeat(']', 513),
    repeat('[', 2048) & "0" & repeat(']', 2048)
  ]
  for b in 0 ..< 32:
    invalid.add("\"" & char(b) & "\"")
  for length in 1 ..< JsonRecordText.len:
    invalid.add(JsonRecordText[0 ..< length])

  for i, d in valid:
    result.add(JsonCase(name: "valid-" & $i, data: d, valid: true,
      digest: jsonChecksumOracle(d)))
  for i, d in invalid:
    result.add(JsonCase(name: "invalid-" & $i, data: d, valid: false, digest: 0))

proc buildJsonDocumentCases(): seq[JsonCase] =
  result = buildJsonStraightCases()
  var sizes: seq[int]
  for s in 0 .. 40: sizes.add(s)
  for s in [63, 64, 65, 127, 128, 129, 255, 256, 257, 511, 512, 513, 4095, 4096, 4097]:
    sizes.add(s)
  var utf8Tail = ""
  appendUtf8(utf8Tail, 0xe9'u32)
  appendUtf8(utf8Tail, 0x1f603'u32)
  let suffixes = ["", "\\n", "\\u0000", utf8Tail]
  for sz in sizes:
    let text = repeat('a', sz)
    for si, suf in suffixes:
      let d = "{\"" & text & "\":\"" & text & suf & "\"}"
      result.add(JsonCase(name: "boundary-" & $sz & "-" & $si, data: d,
        valid: true, digest: jsonChecksumOracle(d)))
  var benchParts = newSeq[string](128)
  for i in 0 ..< 128: benchParts[i] = JsonRecordText
  let benchData = "[" & benchParts.join(",") & "]"
  result.add(JsonCase(name: "benchmark-fixture", data: benchData, valid: true,
    digest: jsonChecksumOracle(benchData)))
  for depth in [1, 2, 5, 16, 128]:
    let d1 = "[" & repeat('[', depth) & "\"tail\"" & repeat(']', depth) &
      ",true,[],{},[false]]"
    let d2 = "{\"chain\":" & repeat("{\"k\":", depth) & "[]" & repeat('}', depth) &
      ",\"after\":[{},[],null]}"
    result.add(JsonCase(name: "closing1-" & $depth, data: d1, valid: true,
      digest: jsonChecksumOracle(d1)))
    result.add(JsonCase(name: "closing2-" & $depth, data: d2, valid: true,
      digest: jsonChecksumOracle(d2)))

proc encodeJsonCasesC(cases: seq[JsonCase]): string =
  result = "static struct Case cases[] = {\n"
  for c in cases:
    var bytesStr = ""
    if c.data.len == 0:
      bytesStr = "0"
    else:
      for i, ch in c.data:
        if i > 0: bytesStr.add(',')
        bytesStr.add($ord(ch))
    result.add("  {(const unsigned char[]){" & bytesStr & "}, " &
      $c.data.len & ", " & (if c.valid: "1" else: "0") & ", UINT64_C(" &
      $c.digest & ")},\n")
  result.add("};\n")

proc testKernels(cc, folder, benchDir: string) =
  const harness = """
#include <assert.h>
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#define kernel_dot ref_kernel_dot
#define kernel_histogram ref_kernel_histogram
#define kernel_chase ref_kernel_chase
#include "kernels_hand.c"
#undef kernel_dot
#undef kernel_histogram
#undef kernel_chase

extern int64_t kernel_dot(const int16_t *a, const int16_t *b, size_t n);
extern void kernel_histogram(const uint8_t *values, int64_t *bins, size_t n);
extern int64_t kernel_chase(const uint32_t *links, size_t start, size_t n);
extern int kernelsAbiProbe(void (*)(void), uintptr_t, uintptr_t, uintptr_t, uintptr_t);

static uint32_t rngState = 42;
static uint32_t nextWord(void) {
  rngState = rngState * 1664525u + 1013904223u;
  return rngState;
}

static void *allocGuarded(size_t bytes, int side, void **mapOut, size_t *mapSizeOut) {
  size_t page = (size_t)sysconf(_SC_PAGESIZE);
  size_t actual = bytes ? bytes : 1;
  size_t span = ((actual + page - 1) / page) * page;
  *mapSizeOut = span + 2 * page;
  uint8_t *m = mmap(NULL, *mapSizeOut, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
  assert(m != MAP_FAILED);
  assert(!mprotect(m, page, PROT_NONE));
  assert(!mprotect(m + page + span, page, PROT_NONE));
  memset(m + page, 0xa5, span);
  *mapOut = m;
  return side ? (m + page + span - bytes) : (m + page);
}

static void checkCanariesAndFree(void *map, size_t mapSize, void *ptr, size_t bytes) {
  size_t page = (size_t)sysconf(_SC_PAGESIZE);
  uint8_t *start = (uint8_t *)map + page;
  uint8_t *end = (uint8_t *)map + mapSize - page;
  for (uint8_t *p = start; p < (uint8_t *)ptr; ++p) assert(*p == 0xa5);
  for (uint8_t *p = (uint8_t *)ptr + bytes; p < end; ++p) assert(*p == 0xa5);
  assert(!munmap(map, mapSize));
}

int main(void) {
  const size_t sizes[] = {
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16,
    17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32,
    33, 34, 35, 63, 64, 65, 127, 128, 129, 255, 256, 257, 511, 512, 513, 4097
  };
  for (size_t si = 0; si < sizeof(sizes) / sizeof(sizes[0]); ++si) {
    size_t n = sizes[si];
    for (int side = 0; side < 2; ++side) {
      void *mapA, *mapB;
      size_t szA, szB;
      int16_t *a = allocGuarded(n * sizeof(int16_t), side, &mapA, &szA);
      int16_t *b = allocGuarded(n * sizeof(int16_t), side, &mapB, &szB);
      for (size_t i = 0; i < n; ++i) {
        a[i] = (int16_t)((int)(nextWord() % 63) - 31);
        b[i] = (int16_t)((int)(nextWord() % 63) - 31);
      }
      int64_t wantDot = ref_kernel_dot(a, b, n);
      int64_t gotDot = kernel_dot(a, b, n);
      assert(gotDot == wantDot);
      assert(!kernelsAbiProbe((void (*)(void))kernel_dot, (uintptr_t)a, (uintptr_t)b, n, 0));
      checkCanariesAndFree(mapA, szA, a, n * sizeof(int16_t));
      checkCanariesAndFree(mapB, szB, b, n * sizeof(int16_t));

      for (int pat = 0; pat < 4; ++pat) {
        void *mapV, *mapBins;
        size_t szV, szBins;
        uint8_t *vals = allocGuarded(n, side, &mapV, &szV);
        int64_t *bins = allocGuarded(256 * sizeof(int64_t), side, &mapBins, &szBins);
        int64_t refBins[256];
        for (size_t i = 0; i < n; ++i) {
          vals[i] = pat == 0 ? 0 : pat == 1 ? 255 : pat == 2 ? (uint8_t)(i * 73u + 19u) : (uint8_t)(nextWord() & 255);
        }
        memset(bins, 0x5a, 256 * sizeof(int64_t));
        memset(refBins, 0x5a, sizeof(refBins));
        ref_kernel_histogram(vals, refBins, n);
        kernel_histogram(vals, bins, n);
        assert(!memcmp(bins, refBins, sizeof(refBins)));
        assert(!kernelsAbiProbe((void (*)(void))kernel_histogram, (uintptr_t)vals, (uintptr_t)bins, n, 0));
        assert(!memcmp(bins, refBins, sizeof(refBins)));
        checkCanariesAndFree(mapV, szV, vals, n);
        checkCanariesAndFree(mapBins, szBins, bins, 256 * sizeof(int64_t));
      }

      if (n > 0) {
        void *mapL;
        size_t szL;
        uint32_t *links = allocGuarded(n * sizeof(uint32_t), side, &mapL, &szL);
        uint32_t *order = malloc(n * sizeof(uint32_t));
        assert(order);
        for (size_t i = 0; i < n; ++i) order[i] = (uint32_t)i;
        for (size_t i = n - 1; i > 0; --i) {
          size_t j = nextWord() % (i + 1);
          uint32_t t = order[i]; order[i] = order[j]; order[j] = t;
        }
        for (size_t i = 0; i < n; ++i) links[order[i]] = order[(i + 1) % n];
        for (size_t st = 0; st < (n < 8 ? n : 8); ++st) {
          assert(kernel_chase(links, st, n) == ref_kernel_chase(links, st, n));
        }
        assert(!kernelsAbiProbe((void (*)(void))kernel_chase, (uintptr_t)links, 0, n, 0));
        links[0] = (uint32_t)n;
        assert(kernel_chase(links, 0, n) == -1);
        assert(kernel_chase(links, n, n) == -1);
        free(order);
        checkCanariesAndFree(mapL, szL, links, n * sizeof(uint32_t));
      } else {
        assert(kernel_chase(NULL, 0, 0) == -1);
      }
    }
  }

  const size_t largeSizes[] = {1048575, 1048576, 1048577, 8388609};
  for (size_t li = 0; li < sizeof(largeSizes) / sizeof(largeSizes[0]); ++li) {
    size_t n = largeSizes[li];
    int16_t *a = malloc(n * sizeof(int16_t));
    int16_t *b = malloc(n * sizeof(int16_t));
    assert(a && b);
    for (size_t i = 0; i < n; ++i) a[i] = 31;
    for (int sign = -1; sign <= 1; sign += 2) {
      for (size_t i = 0; i < n; ++i) b[i] = (int16_t)(31 * sign);
      assert(kernel_dot(a, b, n) == (int64_t)n * 961 * sign);
    }
    free(a);
    free(b);
  }
  puts("Kernels Hand ASM: differential dot/histogram/chase, chunk overflow, guards and Win64 ABI passed");
  return 0;
}
"""
  let src = folder / "kernels_test.c"
  let abi = folder / "kernels_abi.S"
  let exe = folder / "kernels_test.exe"
  writeFile(src, harness)
  writeFile(abi, abiProbeAsm("kernelsAbiProbe"))
  discard runLockedCommand(@[
    cc, "-std=c11", "-O2", "-fno-strict-aliasing", "-ffp-contract=off",
    "-static", "-I", folder, "-I", benchDir,
    src, benchDir / "amd64" / "kernels_hand.S", abi, "-o", exe
  ], timeoutSec = 120.0)
  let res = runLockedCommand(@[exe], timeoutSec = 120.0)
  stdout.write(res.stdout)
  stdout.flushFile()

proc testPathFill(cc, folder, benchDir: string) =
  const harness = """
#define PATH_FILL_NO_MAIN
#define pathFill ref_pathFill
#define pathDigest ref_pathDigest
#include "path_fill_hand.c"
#undef pathFill
#undef pathDigest

#include <assert.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
extern int pathFill(uint8_t *, const Edge *, int, int);
extern int64_t pathDigest(const uint8_t *, int);
extern int pathAbiProbe(void (*)(void), uintptr_t, uintptr_t, uintptr_t,
  uintptr_t, uint64_t);
static uint32_t state = 2181;
static uint32_t randomWord(void) {
  state = state * 1664525u + 1013904223u;
  return state;
}
static void makeGlyph(Edge *edges, int size) {
  const int points[11][4] = {
    {25,4,4,60}, {25,4,39,4}, {39,4,60,60}, {60,60,47,60},
    {42,46,47,60}, {42,46,22,46}, {22,46,17,60}, {17,60,4,60},
    {32,17,26,35}, {32,17,38,35}, {38,35,26,35}
  };
  for (int i = 0; i < 11; ++i) {
    const int *p = points[i];
    edges[i] = (Edge){p[0]*size, p[1]*size,
      (p[2]-p[0])*size, (p[3]-p[1])*size};
  }
}
static void compareFill(uint8_t *actual, uint8_t *expected, const Edge *edges,
  int phase, int size) {
  size_t count = (size_t)size * size;
  memset(actual, 0xa5, count);
  memset(expected, 0xa5, count);
  int want = ref_pathFill(expected, edges, phase, size);
  int got = pathFill(actual, edges, phase, size);
  assert(got == want);
  assert(!memcmp(actual, expected, count));
  assert(pathDigest(actual, size) == ref_pathDigest(expected, size));
}
int main(void) {
  const int sizes[] = {1,2,3,4,5,7,15,16,17,31,63,64,65,127,128,129,255,256,511,512};
  size_t page = (size_t)sysconf(_SC_PAGESIZE);
  size_t edgeSpan = page;
  uint8_t *edgeMap = mmap(NULL, 3*page, PROT_READ|PROT_WRITE,
    MAP_PRIVATE|MAP_ANON, -1, 0);
  assert(edgeMap != MAP_FAILED);
  assert(!mprotect(edgeMap, page, PROT_NONE));
  assert(!mprotect(edgeMap+2*page, page, PROT_NONE));
  Edge *edges = (Edge *)(edgeMap+page+edgeSpan-sizeof(Edge)*11);
  for (size_t trial = 0; trial < sizeof sizes / sizeof *sizes; ++trial) {
    int size = sizes[trial];
    size_t count = (size_t)size * size;
    size_t span = (count+page-1)/page*page;
    uint8_t *map = mmap(NULL, span+2*page, PROT_READ|PROT_WRITE,
      MAP_PRIVATE|MAP_ANON, -1, 0);
    assert(map != MAP_FAILED);
    assert(!mprotect(map, page, PROT_NONE));
    assert(!mprotect(map+page+span, page, PROT_NONE));
    uint8_t *expected = malloc(count);
    assert(expected);
    makeGlyph(edges, size);
    for (int side = 0; side < 2; ++side) {
      memset(map+page, 0xa5, span);
      uint8_t *actual = side ? map+page+span-count : map+page;
      for (int phase = 0; phase < 16; ++phase)
        compareFill(actual, expected, edges, phase, size);
      for (uint8_t *p = map+page; p < actual; ++p) assert(*p == 0xa5);
      for (uint8_t *p = actual+count; p < map+page+span; ++p) assert(*p == 0xa5);
      for (int pattern = 0; pattern < 4; ++pattern) {
        for (size_t i = 0; i < count; ++i)
          actual[i] = pattern == 0 ? 16 : pattern == 1 ? 255 :
            pattern == 2 ? (uint8_t)randomWord() : (uint8_t)(randomWord()%17);
        assert(pathDigest(actual, size) == ref_pathDigest(actual, size));
        if (pattern == 0)
          assert(pathDigest(actual, size) == 8*(int64_t)count*(count+1));
      }
    }
    free(expected);
    munmap(map, span+2*page);
  }
  uint8_t actual[64*64], expected[64*64];
  for (int trial = 0; trial < 2400; ++trial) {
    int size = (int)(randomWord()%64)+1;
    int range = size*128;
    for (int i = 0; i < 11; ++i) {
      edges[i].x = (int)(randomWord()%(range*2+1))-range;
      edges[i].y = (int)(randomWord()%(range*2+1))-range;
      edges[i].dx = (int)(randomWord()%(range*2+1))-range;
      edges[i].dy = (int)(randomWord()%(range*2+1))-range;
    }
    compareFill(actual, expected, edges, trial%16, size);
  }
  for (int trial = 0; trial < 1200; ++trial) {
    int size = (int)(randomWord()%64)+1;
    memset(edges, 0, sizeof(Edge)*11);
    int pairs = trial%5+1;
    for (int i = 0; i < pairs; ++i) {
      int range = size*96;
      int64_t y = (int)(randomWord()%(range+1))-range/2;
      int64_t dy = (int)(randomWord()%(range+1))+1;
      int64_t dx = (int)(randomWord()%(range+1))-range/2;
      edges[i*2] = (Edge){(int)(randomWord()%(range+1))-range/2,y,dx,dy};
      edges[i*2+1] = (Edge){(int)(randomWord()%(range+1))-range/2,y,dx,dy};
    }
    compareFill(actual, expected, edges, trial%16, size);
  }
  /* Also test huge 64-bit coordinates exceeding 32-bit numerator/denominator. */
  memset(edges, 0, sizeof(Edge)*11);
  edges[0] = (Edge){10, -5000000000LL, 200, 10000000000LL};
  edges[1] = (Edge){40, -5000000000LL, 200, 10000000000LL};
  compareFill(actual, expected, edges, 3, 32);

  assert(!pathFill(NULL, NULL, 0, 0));
  assert(!pathFill(NULL, NULL, 0, -1));
  assert(!pathFill(NULL, NULL, 0, 513));
  assert(!pathFill(NULL, NULL, 0, INT32_MIN));
  assert(!pathFill(NULL, NULL, -1, 16));
  assert(!pathFill(NULL, NULL, 16, 16));
  assert(!pathDigest(NULL, 0));
  assert(!pathDigest(NULL, -1));
  assert(!pathDigest(NULL, 513));
  makeGlyph(edges, 16);
  assert(!pathAbiProbe((void (*)(void))pathFill, (uintptr_t)actual,
    (uintptr_t)edges, 7, 16, 0));
  assert(!pathAbiProbe((void (*)(void))pathDigest, (uintptr_t)actual, 16, 0, 0, 0));
  munmap(edgeMap, 3*page);
  puts("Path Hand ASM: differential coverage, digest, guards and Win64 ABI passed");
  return 0;
}
"""
  let src = folder / "path_fill_test.c"
  let abi = folder / "path_fill_abi.S"
  let exe = folder / "path_fill_test.exe"
  writeFile(src, harness)
  writeFile(abi, abiProbeAsm("pathAbiProbe"))
  discard runLockedCommand(@[
    cc, "-std=c11", "-O2", "-fno-strict-aliasing", "-ffp-contract=off",
    "-static", "-I", folder, "-I", benchDir,
    src, benchDir / "amd64" / "path_fill_hand.S", abi, "-o", exe
  ], timeoutSec = 120.0)
  let res = runLockedCommand(@[exe], timeoutSec = 120.0)
  stdout.write(res.stdout)
  stdout.flushFile()

proc testRaytracer(cc, folder, benchDir: string) =
  const symbols = [
    "vector", "add", "subtract", "scale", "multiply", "dot", "cross",
    "magnitude", "normalize", "newCamera", "getNormal", "objectIntersect",
    "getProperties", "intersections", "traceRay", "getNaturalColor",
    "shade", "getPoint", "channel", "render"
  ]
  var prefix = "#define RAY_STRAIGHT_NO_MAIN\n"
  for s in symbols: prefix.add("#define " & s & " ref_" & s & "\n")
  prefix.add("#include \"raytracer_straight.c\"\n")
  for s in symbols: prefix.add("#undef " & s & "\n")

  const harness = """
#include <assert.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
extern Camera newCamera(Vec3, Vec3);
extern Vec3 getPoint(int64_t, int64_t, Camera, int64_t);
extern Intersection objectIntersect(int64_t, Ray);
extern Intersection intersections(Ray);
extern Vec3 traceRay(Ray, int64_t);
extern Vec3 shade(Ray, Intersection, int64_t);
extern void render(uint8_t *, Camera, int64_t);
extern int rayAbiProbe(void (*)(void), uintptr_t, uintptr_t, uintptr_t,
  uintptr_t, uint64_t);
static uint32_t state = 17;
static double sample(void) {
  state = state * 1664525u + 1013904223u;
  return ((double)(state >> 8) / 16777216.0 - 0.5) * 12.0;
}
static void same(const void *a, const void *b, size_t n) {
  assert(memcmp(a, b, n) == 0);
}
int main(int argc, char **argv) {
  assert(argc == 2);
  Camera camera = ref_newCamera((Vec3){3,2,4}, (Vec3){-1,.5,0});
  Camera actual = newCamera((Vec3){3,2,4}, (Vec3){-1,.5,0});
  same(&camera, &actual, sizeof camera);
  for (int trial = 0; trial < 10000; ++trial) {
    Vec3 pos = {sample(), sample(), sample()};
    Vec3 look = {sample(), sample(), sample()};
    Camera a = ref_newCamera(pos, look), b = newCamera(pos, look);
    same(&a, &b, sizeof a);
    int64_t n = trial % 127 + 1, x = trial % n, y = trial * 7 % n;
    Vec3 p = ref_getPoint(x,y,a,n), q = getPoint(x,y,a,n);
    same(&p, &q, sizeof p);
    Ray ray = {pos, ref_normalize(look)};
    for (int i = 0; i < 3; ++i) {
      Intersection u = ref_objectIntersect(i,ray), v = objectIntersect(i,ray);
      same(&u, &v, sizeof u);
    }
    Intersection u = ref_intersections(ray), v = intersections(ray);
    same(&u, &v, sizeof u);
    if (trial < 1000) {
      Vec3 c = ref_traceRay(ray,trial % 7), d = traceRay(ray,trial % 7);
      same(&c, &d, sizeof c);
    }
    if (u.thing >= 0 && trial < 1000) {
      Vec3 c = ref_shade(ray,u,0), d = shade(ray,u,0);
      same(&c, &d, sizeof c);
    }
  }
  int sizes[] = {1,2,3,4,7,15,16,17,31,63,64,65,127,256,512};
  size_t page = (size_t)sysconf(_SC_PAGESIZE);
  for (size_t j = 0; j < sizeof sizes/sizeof *sizes; ++j) {
    int n = sizes[j]; size_t count = (size_t)n*n*3;
    uint8_t *expected = malloc(count); assert(expected);
    ref_render(expected,camera,n);
    size_t span = (count + page - 1)/page*page;
    uint8_t *map = mmap(NULL,span+2*page,PROT_READ|PROT_WRITE,
      MAP_PRIVATE|MAP_ANON,-1,0); assert(map != MAP_FAILED);
    assert(!mprotect(map,page,PROT_NONE));
    assert(!mprotect(map+page+span,page,PROT_NONE));
    for (int side = 0; side < 2; ++side) {
      memset(map+page,0xa5,span);
      uint8_t *pixels = side ? map+page+span-count : map+page;
      render(pixels,camera,n); same(pixels,expected,count);
      for (uint8_t *p = map+page; p < pixels; ++p) assert(*p == 0xa5);
      for (uint8_t *p = pixels+count; p < map+page+span; ++p)
        assert(*p == 0xa5);
    }
    if (n == 4 || n == 16 || n == 64) {
      char path[4096]; snprintf(path,sizeof path,"%s/%d.rgb",argv[1],n);
      FILE *f = fopen(path,"rb"); assert(f);
      for (size_t k = 0; k < count; ++k) assert(fgetc(f) == expected[k]);
      assert(fgetc(f) == EOF); fclose(f);
    }
    munmap(map,span+2*page); free(expected);
  }
  render(NULL,camera,0); render(NULL,camera,-1); render(NULL,camera,INT64_MIN);
  uint8_t pixels[4*4*3];
  assert(!rayAbiProbe((void (*)(void))render,(uintptr_t)pixels,
    (uintptr_t)&camera,4,0,0));
  Ray ray = {{0,3,0},{0,-1,0}};
  Intersection hit;
  Vec3 color;
  assert(!rayAbiProbe((void (*)(void))intersections,(uintptr_t)&hit,(uintptr_t)&ray,0,0,0));
  assert(!rayAbiProbe((void (*)(void))traceRay,(uintptr_t)&color,(uintptr_t)&ray,0,0,0));
  assert(hit.thing >= 0);
  assert(!rayAbiProbe((void (*)(void))shade,(uintptr_t)&color,(uintptr_t)&ray,(uintptr_t)&hit,0,0));
  puts("Raytracer Hand ASM: RGB goldens, differential, guards and Win64 ABI passed");
  return 0;
}
"""
  let src = folder / "raytracer_test.c"
  let abi = folder / "raytracer_abi.S"
  let exe = folder / "raytracer_test.exe"
  writeFile(src, prefix & harness)
  writeFile(abi, abiProbeAsm("rayAbiProbe"))
  discard runLockedCommand(@[
    cc, "-std=c11", "-O2", "-fno-strict-aliasing", "-ffp-contract=off",
    "-static", "-I", folder, "-I", benchDir,
    src, benchDir / "amd64" / "raytracer_hand.S", abi, "-o", exe
  ], timeoutSec = 120.0)
  let res = runLockedCommand(@[exe, benchDir / "reference"], timeoutSec = 180.0)
  stdout.write(res.stdout)
  stdout.flushFile()

const JsonTrackedAllocators = """
#include <assert.h>
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef JSON_HAND_ASM
#include <sys/mman.h>
#include <unistd.h>
#endif
static size_t attempts, failAt, live;
#ifdef JSON_HAND_ASM
typedef union {
  max_align_t alignment;
  struct { size_t size; unsigned char guard[32]; } value;
} Allocation;
static void verifyAllocation(Allocation *header) {
  unsigned char *tail = (unsigned char *)(header + 1) + header->value.size;
  for (size_t i = 0; i < 32; ++i) {
    assert(header->value.guard[i] == 0x6d && tail[i] == 0xb7);
  }
}
#endif
static void *trackedMalloc(size_t size) {
  if (++attempts == failAt) return NULL;
#ifdef JSON_HAND_ASM
  Allocation *header = malloc(sizeof(*header) + size + 32);
  if (!header) return NULL;
  header->value.size = size;
  memset(header->value.guard, 0x6d, 32);
  void *result = header + 1;
  memset((unsigned char *)result + size, 0xb7, 32);
#else
  void *result = malloc(size);
#endif
  if (result) ++live;
  return result;
}
static void *trackedRealloc(void *old, size_t size) {
  if (++attempts == failAt) return NULL;
#ifdef JSON_HAND_ASM
  Allocation *header = old ? (Allocation *)old - 1 : NULL;
  if (header) verifyAllocation(header);
  size_t savedAttempts = attempts;
  size_t savedFailure = failAt;
  failAt = 0;
  void *result = trackedMalloc(size);
  failAt = savedFailure;
  attempts = savedAttempts;
  if (result && header) {
    memcpy(result, old, header->value.size < size ? header->value.size : size);
    memset(old, 0xdd, header->value.size);
    free(header);
    --live;
  }
  if (result && !old) --live;
#else
  void *result = realloc(old, size);
#endif
  assert(size != 0);
  if (result && !old) ++live;
  return result;
}
static void trackedFree(void *value) {
  if (value) {
    assert(live);
    --live;
#ifdef JSON_HAND_ASM
    Allocation *header = (Allocation *)value - 1;
    verifyAllocation(header);
    memset(value, 0xdd, header->value.size);
    free(header);
#else
    free(value);
#endif
  }
}
#ifdef JSON_HAND_ASM
void *jsonAsmTestMalloc(size_t size) { return trackedMalloc(size); }
void *jsonAsmTestRealloc(void *old, size_t size) {
  return trackedRealloc(old, size);
}
void jsonAsmTestFree(void *value) { trackedFree(value); }
#endif
"""

proc testJsonParser(cc, folder, benchDir: string) =
  let casesC = encodeJsonCasesC(buildJsonStraightCases())
  let body = JsonTrackedAllocators & """
#define JSON_MALLOC trackedMalloc
#define JSON_REALLOC trackedRealloc
#define JSON_FREE trackedFree
#define JSON_STRAIGHT_NO_MAIN
#undef JSON_HAND_ASM
#define jsonParse referenceParse
#define jsonDigest referenceDigest
#define jsonDrop referenceDrop
#include "json_parser_straight.c"
#undef jsonParse
#undef jsonDigest
#undef jsonDrop
#define JSON_HAND_ASM
extern bool jsonParse(const unsigned char *, size_t, JsonNode *, JsonError *);
extern uint64_t jsonDigest(const JsonNode *);
extern void jsonDrop(JsonNode *);
extern int jsonAbiProbe(void (*)(void), uintptr_t, uintptr_t, uintptr_t, uintptr_t);

struct Case { const unsigned char *data; size_t size; int valid; uint64_t digest; };
""" & casesC & """
static size_t failureChecks;
static void check(struct Case test, size_t index) {
  JsonNode node = {0};
  JsonError error = {0};
  unsigned char *input = malloc(test.size ? test.size : 1);
  assert(input);
  memcpy(input, test.data, test.size);
  attempts = 0;
  failAt = 0;
  int result = jsonParse(input, test.size, &node, &error);
  size_t allocations = attempts;
  if (result != test.valid) {
    fprintf(stderr, "case %zu: expected %d, got %d at %zu: %s\n",
      index, test.valid, result, error.offset, error.message ? error.message : "");
    abort();
  }
  memset(input, 0xa5, test.size);
  free(input);
  if (result) assert(jsonDigest(&node) == test.digest);
  else { assert(node.kind == JsonNull); assert(error.message); assert(error.offset <= test.size); }
  size_t page = (size_t)sysconf(_SC_PAGESIZE);
  size_t span = ((test.size + page - 1) / page + 1) * page;
  unsigned char *mapping = mmap(NULL, span + 2 * page,
    PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
  assert(mapping != MAP_FAILED);
  assert(!mprotect(mapping, page, PROT_NONE));
  assert(!mprotect(mapping + page + span, page, PROT_NONE));
  for (int side = 0; side < 2; ++side) {
    unsigned char *bounded = side ? mapping + page + span - test.size
                                  : mapping + page;
    memcpy(bounded, test.data, test.size);
    JsonNode guarded = {0};
    JsonError guardedError = {0};
    assert(jsonParse(bounded, test.size, &guarded, &guardedError) == test.valid);
    if (test.valid) assert(jsonDigest(&guarded) == test.digest);
    jsonDrop(&guarded);
  }
  assert(!munmap(mapping, span + 2 * page));
  jsonDrop(&node);
  jsonDrop(&node);
  assert(node.kind == JsonNull && live == 0);
  for (size_t failure = 1; failure <= allocations; ++failure) {
    attempts = 0;
    failAt = failure;
    assert(!jsonParse(test.data, test.size, &node, &error));
    assert(node.kind == JsonNull && error.message);
    assert(error.offset <= test.size);
    jsonDrop(&node);
    assert(live == 0);
    ++failureChecks;
  }
  failAt = 0;
}
int main(void) {
  JsonNode abiNode = {0};
  JsonError abiError = {0};
  const unsigned char abiText[] = "{\"key\":[true,123,\"escaped\\n\"]}";
  assert(!jsonAbiProbe((void (*)(void))jsonParse, (uintptr_t)abiText,
    sizeof(abiText) - 1, (uintptr_t)&abiNode, (uintptr_t)&abiError));
  assert(abiNode.kind == JsonObject);
  assert(!jsonAbiProbe((void (*)(void))jsonDigest, (uintptr_t)&abiNode, 0, 0, 0));
  assert(!jsonAbiProbe((void (*)(void))jsonDrop, (uintptr_t)&abiNode, 0, 0, 0));
  assert(!jsonAbiProbe((void (*)(void))jsonParse, (uintptr_t)"[",
    1, (uintptr_t)&abiNode, (uintptr_t)&abiError));
  assert(abiNode.kind == JsonNull && abiError.message);
  assert(!jsonAbiProbe((void (*)(void))jsonDigest, (uintptr_t)&abiNode, 0, 0, 0));
  assert(!jsonAbiProbe((void (*)(void))jsonDrop, (uintptr_t)&abiNode, 0, 0, 0));
  assert(live == 0);

  unsigned state = 17;
  size_t page = (size_t)sysconf(_SC_PAGESIZE);
  unsigned char *mapping = mmap(NULL, 3 * page, PROT_READ | PROT_WRITE,
    MAP_PRIVATE | MAP_ANON, -1, 0);
  assert(mapping != MAP_FAILED);
  assert(!mprotect(mapping, page, PROT_NONE));
  assert(!mprotect(mapping + 2 * page, page, PROT_NONE));
  for (size_t trial = 0; trial < 100000; ++trial) {
    state = state * 1664525u + 1013904223u;
    size_t size = state % 1024;
    unsigned char *data = trial & 1 ? mapping + page : mapping + 2 * page - size;
    for (size_t i = 0; i < size; ++i) {
      state = state * 1664525u + 1013904223u;
      data[i] = trial % 3 == 0 ? 32 + state % 96 : state >> 24;
    }
    if (size && trial % 4) {
      data[0] = '"';
      if (trial % 2) data[size - 1] = '"';
    }
    JsonNode reference = {0}, candidate = {0};
    JsonError expected = {0}, actual = {0};
    int valid = referenceParse(data, size, &reference, &expected);
    assert(jsonParse(data, size, &candidate, &actual) == valid);
    if (valid) {
      assert(referenceDigest(&reference) == referenceDigest(&candidate));
      assert(jsonDigest(&candidate) == referenceDigest(&reference));
    } else {
      assert(expected.offset == actual.offset);
      assert(!strcmp(expected.message, actual.message));
    }
    referenceDrop(&reference);
    jsonDrop(&candidate);
    assert(live == 0);
  }
  assert(!munmap(mapping, 3 * page));
  for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); ++i) check(cases[i], i);
  JsonNode node = {0};
  JsonError error = {0};
  const unsigned char owned[] = "{\"a\":[\"owned\",1,{}]}";
  assert(jsonParse(owned, sizeof(owned)-1, &node, &error));
  assert(jsonParse((const unsigned char *)"true", 4, &node, &error));
  assert(node.kind == JsonBool && node.as.boolean);
  assert(jsonParse(owned, sizeof(owned)-1, &node, &error));
  assert(!jsonParse((const unsigned char *)"[", 1, &node, &error));
  assert(node.kind == JsonNull && live == 0);
  for (size_t failure = 1; failure <= 3; ++failure) {
    failAt = 0;
    assert(jsonParse(owned, sizeof(owned)-1, &node, &error));
    attempts = 0;
    failAt = failure;
    assert(!jsonParse(owned, sizeof(owned)-1, &node, &error));
    assert(node.kind == JsonNull && live == 0);
  }
  failAt = 0;
  jsonDrop(&node);
  assert(live == 0);
  printf("JSON Parser Hand ASM: %zu cases, 100000 differential guarded parses, %zu alloc failures and Win64 ABI passed\n",
    sizeof(cases) / sizeof(cases[0]), failureChecks);
  return 0;
}
"""
  let src = folder / "json_parser_test.c"
  let asmPath = folder / "json_parser_hooked.S"
  let abi = folder / "json_parser_abi.S"
  let exe = folder / "json_parser_test.exe"
  writeFile(src, body)
  writeFile(asmPath, instrumentAllocatorCalls(
    readFile(benchDir / "amd64" / "json_parser_hand.S"), "jsonAsmTest"))
  writeFile(abi, abiProbeAsm("jsonAbiProbe"))
  discard runLockedCommand(@[
    cc, "-std=c11", "-O2", "-fno-strict-aliasing", "-ffp-contract=off",
    "-static", "-DJSON_HAND_ASM", "-I", folder, "-I", benchDir,
    src, asmPath, abi, "-o", exe
  ], timeoutSec = 120.0)
  let res = runLockedCommand(@[exe], timeoutSec = 180.0)
  stdout.write(res.stdout)
  stdout.flushFile()

proc testJsonDocument(cc, folder, benchDir: string) =
  let casesC = encodeJsonCasesC(buildJsonDocumentCases())
  let refObj = folder / "document_reference.o"
  discard runLockedCommand(@[
    cc, "-std=c11", "-O2", "-fno-strict-aliasing", "-ffp-contract=off",
    "-I", folder, "-I", benchDir,
    "-DjsonDocumentParse=referenceParse",
    "-DjsonDocumentDigest=referenceDigest",
    "-DjsonDocumentDrop=referenceDrop",
    "-Dmalloc=jsonAsmTestMalloc",
    "-Drealloc=jsonAsmTestRealloc",
    "-Dfree=jsonAsmTestFree",
    "-c", benchDir / "arm64" / "json_document_nifty_adapter.c",
    "-o", refObj
  ], timeoutSec = 120.0)

  let body = JsonTrackedAllocators & """
#define JSON_MALLOC trackedMalloc
#define JSON_REALLOC trackedRealloc
#define JSON_FREE trackedFree
#define JSON_DOCUMENT_NO_MAIN
#undef JSON_HAND_ASM
#define jsonParse referenceTreeParse
#define jsonDigest referenceTreeDigest
#define jsonDrop referenceTreeDrop
#define jsonDocumentParse oracleParse
#define jsonDocumentDigest oracleDigest
#define jsonDocumentDrop oracleDrop
#include "json_document_hand.c"
#undef jsonParse
#undef jsonDigest
#undef jsonDrop
#undef jsonDocumentParse
#undef jsonDocumentDigest
#undef jsonDocumentDrop
#define JSON_HAND_ASM
extern bool jsonDocumentParse(const unsigned char *, size_t,
                              JsonDocument *, JsonError *);
extern uint64_t jsonDocumentDigest(const JsonDocument *);
extern void jsonDocumentDrop(JsonDocument *);
extern bool referenceParse(const unsigned char *, size_t,
                           JsonDocument *, JsonError *);
extern uint64_t referenceDigest(const JsonDocument *);
extern void referenceDrop(JsonDocument *);
extern int jsonAbiProbe(void (*)(void), uintptr_t, uintptr_t, uintptr_t, uintptr_t);

struct Case {
  const unsigned char *data;
  size_t size;
  int valid;
  uint64_t digest;
};
""" & casesC & """
static size_t failureChecks, digestFailureChecks, differentialChecks, guardChecks;

static void sameDocument(const JsonDocument *expected,
                         const JsonDocument *actual) {
  assert(expected->length == actual->length);
  assert(expected->capacity == actual->capacity);
  assert(expected->byteLength == actual->byteLength);
  assert(expected->byteCapacity == actual->byteCapacity);
  assert(!expected->byteLength ||
         !memcmp(expected->bytes, actual->bytes, expected->byteLength));
  for (size_t i = 0; i < expected->length; ++i) {
    const JsonDocumentNode *a = &expected->nodes[i], *b = &actual->nodes[i];
    assert(a->kind == b->kind && a->boolean == b->boolean);
    assert(a->offset == b->offset && a->limit == b->limit);
    assert(a->nameOffset == b->nameOffset && a->nameLimit == b->nameLimit);
    assert(a->after == b->after);
  }
}

static void sameError(const JsonError *expected, const JsonError *actual) {
  assert(expected->offset == actual->offset);
  assert(!!expected->message == !!actual->message);
  if (expected->message) assert(!strcmp(expected->message, actual->message));
}

static void emptyDocument(const JsonDocument *doc) {
  assert(!doc->nodes && !doc->length && !doc->capacity);
  assert(!doc->bytes && !doc->byteLength && !doc->byteCapacity);
}

static int differential(const unsigned char *data, size_t size) {
  JsonDocument expected = {0}, actual = {0}, oracle = {0};
  JsonError expectedError = {0}, actualError = {0}, oracleError = {0};
  failAt = 0;
  attempts = 0;
  int valid = referenceParse(data, size, &expected, &expectedError);
  size_t parseAllocations = attempts;
  attempts = 0;
  assert(jsonDocumentParse(data, size, &actual, &actualError) == valid);
  assert(attempts == parseAllocations);
  sameError(&expectedError, &actualError);
  assert(oracleParse(data, size, &oracle, &oracleError) == valid);
  if (valid) {
    sameDocument(&expected, &actual);
    attempts = 0;
    uint64_t digest = referenceDigest(&expected);
    size_t digestAllocations = attempts;
    attempts = 0;
    assert(jsonDocumentDigest(&actual) == digest);
    assert(attempts == digestAllocations);
    assert(oracleDigest(&oracle) == digest);
    assert(oracleDigest(&actual) == digest);
  } else {
    emptyDocument(&expected);
    emptyDocument(&actual);
    assert(expectedError.message && actualError.message);
  }
  referenceDrop(&expected);
  jsonDocumentDrop(&actual);
  oracleDrop(&oracle);
  emptyDocument(&actual);
  assert(live == 0);
  ++differentialChecks;
  return valid;
}

static void digestFailures(JsonDocument *doc, uint64_t digest) {
  JsonDocument before = *doc;
  size_t owned = live;
  attempts = 0;
  failAt = 0;
  assert(jsonDocumentDigest(doc) == digest);
  size_t allocations = attempts;
  attempts = 0;
  assert(referenceDigest(doc) == digest);
  assert(attempts == allocations && live == owned);
  for (size_t failure = 1; failure <= allocations; ++failure) {
    attempts = 0;
    failAt = failure;
    assert(jsonDocumentDigest(doc) == UINT64_MAX);
    size_t failedAttempts = attempts;
    assert(live == owned && !memcmp(&before, doc, sizeof(before)));
    attempts = 0;
    assert(referenceDigest(doc) == UINT64_MAX);
    assert(attempts == failedAttempts && live == owned);
    assert(!memcmp(&before, doc, sizeof(before)));
    failAt = 0;
    assert(oracleDigest(doc) == digest);
    assert(jsonDocumentDigest(doc) == digest);
    assert(live == owned);
    ++digestFailureChecks;
  }
  failAt = 0;
}

static void check(struct Case test, size_t index) {
  JsonDocument doc = {0};
  JsonError error = {0};
  unsigned char *input = malloc(test.size ? test.size : 1);
  assert(input);
  memcpy(input, test.data, test.size);
  attempts = 0;
  failAt = 0;
  int result = jsonDocumentParse(input, test.size, &doc, &error);
  size_t allocations = attempts;
  if (result != test.valid) {
    fprintf(stderr, "case %zu: expected %d, got %d at %zu: %s\n",
      index, test.valid, result, error.offset,
      error.message ? error.message : "");
    abort();
  }
  memset(input, 0xa5, test.size);
  free(input);
  if (result) digestFailures(&doc, test.digest);
  else {
    emptyDocument(&doc);
    assert(error.message && error.offset <= test.size);
  }
  jsonDocumentDrop(&doc);
  jsonDocumentDrop(&doc);
  emptyDocument(&doc);
  assert(live == 0);
  assert(differential(test.data, test.size) == test.valid);

  size_t page = (size_t)sysconf(_SC_PAGESIZE);
  size_t span = ((test.size + page - 1) / page + 1) * page;
  unsigned char *mapping = mmap(NULL, span + 2 * page,
    PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
  assert(mapping != MAP_FAILED);
  assert(!mprotect(mapping, page, PROT_NONE));
  assert(!mprotect(mapping + page + span, page, PROT_NONE));
  for (int side = 0; side < 2; ++side) {
    unsigned char *bounded = side ? mapping + page + span - test.size
                                  : mapping + page;
    memcpy(bounded, test.data, test.size);
    assert(differential(bounded, test.size) == test.valid);
    ++guardChecks;
  }
  assert(!munmap(mapping, span + 2 * page));

  for (size_t failure = 1; failure <= allocations; ++failure) {
    attempts = 0;
    failAt = failure;
    assert(!jsonDocumentParse(test.data, test.size, &doc, &error));
    size_t failedAttempts = attempts;
    emptyDocument(&doc);
    assert(error.message && error.offset <= test.size);
    jsonDocumentDrop(&doc);
    assert(live == 0);
    JsonDocument reference = {0};
    JsonError expected = {0};
    attempts = 0;
    assert(!referenceParse(test.data, test.size, &reference, &expected));
    assert(attempts == failedAttempts);
    emptyDocument(&reference);
    sameError(&expected, &error);
    referenceDrop(&reference);
    assert(live == 0);
    ++failureChecks;
  }
  failAt = 0;
}

static void randomCases(void) {
  unsigned state = 17;
  size_t page = (size_t)sysconf(_SC_PAGESIZE);
  unsigned char *mapping = mmap(NULL, 3 * page, PROT_READ | PROT_WRITE,
    MAP_PRIVATE | MAP_ANON, -1, 0);
  assert(mapping != MAP_FAILED);
  assert(!mprotect(mapping, page, PROT_NONE));
  assert(!mprotect(mapping + 2 * page, page, PROT_NONE));
  static const unsigned char seed[] =
    "{\"s\":\"ASCII string \\u00e9 \\n \\uD83D\\uDE03\","
    "\"a\":[1.20e-3,true,false,null,{\"x\":\"a\\u0000b\"}]}";
  for (size_t trial = 0; trial < 20000; ++trial) {
    state = state * 1664525u + 1013904223u;
    size_t size = trial % 4 == 0 ? sizeof(seed) - 1 : state % 2048;
    unsigned char *data = trial & 1 ? mapping + page
                                    : mapping + 2 * page - size;
    if (trial % 4 == 0) {
      memcpy(data, seed, size);
      size_t edits = 1 + (state >> 16) % 4;
      for (size_t i = 0; i < edits; ++i) {
        state = state * 1664525u + 1013904223u;
        data[state % size] = state >> 24;
      }
    } else {
      for (size_t i = 0; i < size; ++i) {
        state = state * 1664525u + 1013904223u;
        data[i] = trial % 3 == 0 ? 32 + state % 96 : state >> 24;
      }
      if (size && trial % 3 != 0) {
        data[0] = '"';
        if (trial % 2) data[size - 1] = '"';
      }
    }
    differential(data, size);
    ++guardChecks;
  }
  assert(!munmap(mapping, 3 * page));
}

static void lifecycle(void) {
  JsonDocument doc = {0}, reference = {0};
  JsonError error = {0}, expected = {0};
  const unsigned char input[] = "{\"a\":[\"owned\",1,{}]}";
  assert(jsonDocumentParse(input, sizeof(input) - 1, &doc, NULL));
  assert(referenceParse(input, sizeof(input) - 1, &reference, NULL));
  sameDocument(&reference, &doc);
  assert(jsonDocumentParse((const unsigned char *)"true", 4, &doc, &error));
  assert(referenceParse((const unsigned char *)"true", 4, &reference, &expected));
  sameDocument(&reference, &doc);
  sameError(&expected, &error);
  assert(doc.length == 1 && doc.nodes[0].kind == JsonBool);
  assert(jsonDocumentParse(input, sizeof(input) - 1, &doc, &error));
  assert(referenceParse(input, sizeof(input) - 1, &reference, &expected));
  sameDocument(&reference, &doc);
  assert(!jsonDocumentParse((const unsigned char *)"[", 1, &doc, NULL));
  assert(!referenceParse((const unsigned char *)"[", 1, &reference, NULL));
  emptyDocument(&reference);
  emptyDocument(&doc);
  assert(live == 0);
  assert(!jsonDocumentParse(NULL, 1, &doc, &error));
  assert(!referenceParse(NULL, 1, &reference, &expected));
  sameError(&expected, &error);
  assert(error.message && !strcmp(error.message, "Null input"));
  assert(!jsonDocumentParse(NULL, 0, &doc, &error));
  assert(!referenceParse(NULL, 0, &reference, &expected));
  sameError(&expected, &error);
  assert(!jsonDocumentParse(input, SIZE_MAX, &doc, &error));
  assert(!referenceParse(input, SIZE_MAX, &reference, &expected));
  sameError(&expected, &error);
  assert(error.offset == 0 && error.message);
  emptyDocument(&reference);
  emptyDocument(&doc);
  referenceDrop(&reference);
  assert(live == 0);
  assert(!jsonAbiProbe((void (*)(void))jsonDocumentParse,
    (uintptr_t)input, sizeof(input) - 1, (uintptr_t)&doc, (uintptr_t)&error));
  assert(doc.length);
  assert(!jsonAbiProbe((void (*)(void))jsonDocumentDigest,
    (uintptr_t)&doc, 0, 0, 0));
  assert(!jsonAbiProbe((void (*)(void))jsonDocumentDrop,
    (uintptr_t)&doc, 0, 0, 0));
  assert(!jsonAbiProbe((void (*)(void))jsonDocumentParse,
    (uintptr_t)"[", 1, (uintptr_t)&doc, (uintptr_t)&error));
  emptyDocument(&doc);
  assert(live == 0);
  assert(!jsonAbiProbe((void (*)(void))jsonDocumentDrop,
    (uintptr_t)&doc, 0, 0, 0));
}

int main(void) {
  for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); ++i)
    check(cases[i], i);
  randomCases();
  lifecycle();
  assert(live == 0);
  printf("JSON Document Hand ASM: %zu Nim-oracle cases, %zu dual-C differential, "
         "%zu guarded inputs, %zu parse/%zu digest alloc failures and Win64 ABI passed\n",
         sizeof(cases) / sizeof(cases[0]), differentialChecks,
         guardChecks, failureChecks, digestFailureChecks);
  return 0;
}
"""
  let src = folder / "json_document_test.c"
  let asmPath = folder / "json_document_hooked.S"
  let abi = folder / "json_document_abi.S"
  let exe = folder / "json_document_test.exe"
  writeFile(src, body)
  writeFile(asmPath, instrumentAllocatorCalls(
    readFile(benchDir / "amd64" / "json_document_hand.S"), "jsonAsmTest"))
  writeFile(abi, abiProbeAsm("jsonAbiProbe"))
  discard runLockedCommand(@[
    cc, "-std=c11", "-O2", "-fno-strict-aliasing", "-ffp-contract=off",
    "-static", "-DJSON_HAND_ASM", "-I", folder, "-I", benchDir,
    src, asmPath, abi, refObj, "-o", exe
  ], timeoutSec = 120.0)
  let res = runLockedCommand(@[exe], timeoutSec = 180.0)
  stdout.write(res.stdout)
  stdout.flushFile()

type
  SnappyVector = object
    op: uint32
    data: string
    limit: uint32
    fail: uint32
    side: uint32
    hasExpected: bool
    expected: string
    label: string

proc snappyVarint(v: int): string =
  var x = v
  while x >= 128:
    result.add(char((x and 127) or 128))
    x = x shr 7
  result.add(char(x))

proc snappyLiteralTag(payload: string): string =
  let n = payload.len
  doAssert n >= 1
  if n <= 60:
    result.add(char((n - 1) shl 2))
  else:
    var rem = n - 1
    var ext = ""
    while rem > 0:
      ext.add(char(rem and 0xff))
      rem = rem shr 8
    result.add(char((59 + ext.len) shl 2))
    result.add(ext)
  result.add(payload)

proc snappyLiteralBlock(payload: string): string =
  if payload.len == 0: "\0"
  else: snappyVarint(payload.len) & snappyLiteralTag(payload)

proc appendLe32(dst: var string, v: uint32) =
  dst.add(char(v and 0xff'u32))
  dst.add(char((v shr 8) and 0xff'u32))
  dst.add(char((v shr 16) and 0xff'u32))
  dst.add(char((v shr 24) and 0xff'u32))

proc readLe32(src: string, cursor: var int): uint32 =
  doAssert cursor + 4 <= src.len
  result = uint32(ord(src[cursor])) or
    (uint32(ord(src[cursor + 1])) shl 8) or
    (uint32(ord(src[cursor + 2])) shl 16) or
    (uint32(ord(src[cursor + 3])) shl 24)
  cursor += 4

proc buildSnappyVectors(): seq[SnappyVector] =
  var decodeCases: seq[tuple[label, data: string, limit: uint32, hasExp: bool, exp: string]]
  decodeCases.add(("empty", "\0", 1000'u32, true, ""))
  decodeCases.add(("limit-zero-empty", "\0", 0'u32, true, ""))
  decodeCases.add(("limit-zero-nonempty", snappyLiteralBlock("a"), 0'u32, false, ""))
  decodeCases.add(("huge-header-limit", "\xff\xff\xff\xff\x0f", 1024'u32, false, ""))
  decodeCases.add(("truncated-empty", "", 1000'u32, false, ""))
  decodeCases.add(("truncated-varint", "\x80\x80", 1000'u32, false, ""))
  decodeCases.add(("overflow-varint-6", "\x80\x80\x80\x80\x80\x01", 1000'u32, false, ""))
  decodeCases.add(("overflow-varint-5th", "\x80\x80\x80\x80\x10", 1000'u32, false, ""))
  decodeCases.add(("short-output", "\x05\x08abc", 1000'u32, false, ""))
  decodeCases.add(("overlong-literal", "\x02\x08abc", 1000'u32, false, ""))
  decodeCases.add(("zero-offset-copy1", "\x05\x00a\x01\x00", 1000'u32, false, ""))
  decodeCases.add(("zero-offset-copy2", "\x05\x00a\x02\x00\x00", 1000'u32, false, ""))
  decodeCases.add(("zero-offset-copy4", "\x05\x00a\x03\x00\x00\x00\x00", 1000'u32, false, ""))
  decodeCases.add(("oob-offset-copy1", "\x05\x00a\x01\x02", 1000'u32, false, ""))
  decodeCases.add(("oob-offset-copy2", "\x05\x00a\x02\x02\x00", 1000'u32, false, ""))
  decodeCases.add(("oob-offset-copy4", "\x05\x00a\x03\x02\x00\x00\x00", 1000'u32, false, ""))
  decodeCases.add(("truncated-copy2", "\x05\x00a\x02\x01", 1000'u32, false, ""))
  decodeCases.add(("truncated-copy4", "\x05\x00a\x03\x01\x00\x00", 1000'u32, false, ""))

  for n in 1 .. 70:
    var raw = newString(n)
    for i in 0 ..< n: raw[i] = char((i * 37 + 11) and 0xff)
    decodeCases.add(("literal-" & $n, snappyLiteralBlock(raw), uint32(n), true, raw))
  for n in [255, 256, 257, 4096, 65536]:
    var raw = newString(n)
    for i in 0 ..< n: raw[i] = char((i * 17 + 3) and 0xff)
    decodeCases.add(("literal-wide-" & $n, snappyLiteralBlock(raw), uint32(n), true, raw))

  # Exercise every short repeating distance 1..8 across all copy lengths 1..64 and tag kinds 2 & 3,
  # plus copy-1 lengths 4..11 across distances 1..16 and 2047.
  for distance in 1 .. 8:
    var seed = newString(distance)
    for i in 0 ..< distance: seed[i] = char(101 + i)
    for count in 1 .. 64:
      var exp = newString(distance + count)
      for i in 0 ..< exp.len: exp[i] = seed[i mod distance]
      for kind in [2, 3]:
        var enc = snappyVarint(exp.len) & snappyLiteralTag(seed)
        enc.add(char(kind or ((count - 1) shl 2)))
        enc.add(char(distance and 0xff))
        enc.add(char((distance shr 8) and 0xff))
        if kind == 3:
          enc.add('\0')
          enc.add('\0')
        decodeCases.add(("pattern-" & $distance & "-" & $count & "-" & $kind,
          enc, uint32(exp.len), true, exp))

  for distance in [1, 2, 3, 4, 7, 8, 15, 16, 31, 32, 63, 64, 255, 1024, 2047]:
    var seed = newString(distance)
    for i in 0 ..< distance: seed[i] = char((i * 29 + 7) and 0xff)
    for count in 4 .. 11:
      var exp = newString(distance + count)
      for i in 0 ..< exp.len: exp[i] = seed[i mod distance]
      var enc = snappyVarint(exp.len) & snappyLiteralTag(seed)
      let hi = (distance shr 8) and 0x7
      enc.add(char(1 or ((count - 4) shl 2) or (hi shl 5)))
      enc.add(char(distance and 0xff))
      decodeCases.add(("copy1-" & $distance & "-" & $count,
        enc, uint32(exp.len), true, exp))

  for side in [0'u32, 1'u32]:
    for c in decodeCases:
      result.add(SnappyVector(op: 0, data: c.data, limit: c.limit, fail: 0,
        side: side, hasExpected: c.hasExp, expected: c.exp, label: c.label))

  var rng = initRand(1729)
  for idx in 0 ..< 600:
    let sz = rng.rand(95)
    var raw = newString(sz)
    for i in 0 ..< sz: raw[i] = char(rng.rand(255))
    var hasExp = false
    var exp = ""
    try:
      exp = snappyDecodeOracle(raw, 1000000)
      hasExp = true
    except CatchableError:
      hasExp = false
    result.add(SnappyVector(op: 0, data: raw, limit: 1000000, fail: 0,
      side: uint32(rng.rand(1)), hasExpected: hasExp, expected: exp,
      label: "random-" & $idx))

  var compInputs: seq[string] = @[""]
  for n in [1, 2, 3, 4, 5, 7, 8, 15, 16, 17, 31, 32, 33, 60, 61, 63, 64, 65, 257]:
    var s = newString(n)
    for i in 0 ..< n: s[i] = char((i * 41 + 5) and 0xff)
    compInputs.add(s)
  compInputs.add(repeat('A', 4096))
  compInputs.add(repeat("abcd1234xyz", 600))
  compInputs.add(repeat(JsonRecordText, 120))
  # 70 KiB uncompressible pseudo-random input crossing 64 KiB block boundary
  var uncomp = newString(70000)
  var sState = 0x12345678'u32
  for i in 0 ..< uncomp.len:
    sState = sState * 1664525'u32 + 1013904223'u32
    uncomp[i] = char((sState shr 24) and 0xff'u32)
  compInputs.add(uncomp)
  # 132 KiB mixed multi-block input
  var multi = newString(135000)
  for i in 0 ..< multi.len:
    if (i and 63) < 40:
      multi[i] = char(ord('a') + (i mod 7))
    else:
      sState = sState * 1664525'u32 + 1013904223'u32
      multi[i] = char((sState shr 24) and 0xff'u32)
  compInputs.add(multi)

  for side in [0'u32, 1'u32]:
    for i, inp in compInputs:
      result.add(SnappyVector(op: 1, data: inp, limit: 0, fail: 0,
        side: side, hasExpected: true, expected: inp, label: "compress-" & $i))
    result.add(SnappyVector(op: 0, data: snappyLiteralBlock("abc"),
      limit: 1000000, fail: 1, side: side, hasExpected: false, expected: "",
      label: "allocation-dec"))
    result.add(SnappyVector(op: 1, data: repeat("abc", 100),
      limit: 1000000, fail: 1, side: side, hasExpected: false, expected: "",
      label: "allocation-enc"))

proc runSnappyBinary(exe, folder: string, vectors: seq[SnappyVector]): seq[string] =
  var payload = newStringOfCap(vectors.len * 32)
  appendLe32(payload, uint32(vectors.len))
  for v in vectors:
    appendLe32(payload, v.op)
    appendLe32(payload, uint32(v.data.len))
    appendLe32(payload, v.limit)
    appendLe32(payload, v.fail)
    appendLe32(payload, v.side)
    payload.add(v.data)
  let inPath = folder / "snappy_in.bin"
  let outPath = folder / "snappy_out.bin"
  writeFile(inPath, payload)
  discard runLockedCommand(@[exe, inPath, outPath], timeoutSec = 180.0)
  let resp = readFile(outPath)
  var cursor = 0
  for v in vectors:
    let status = readLe32(resp, cursor)
    let length = int(readLe32(resp, cursor))
    doAssert cursor + length <= resp.len, v.label
    let val = if length > 0: resp[cursor ..< cursor + length] else: ""
    cursor += length
    doAssert status <= 3'u32, v.label
    if v.fail != 0:
      doAssert status == 2'u32 and val.len == 0, v.label
    elif not v.hasExpected:
      doAssert status != 0'u32 and val.len == 0, v.label
      if v.label.startsWith("random-"):
        doAssert status in [1'u32, 3'u32], v.label
      elif v.label.startsWith("limit") or v.label.startsWith("huge-header-limit"):
        doAssert status == 3'u32, v.label
      else:
        doAssert status == 1'u32, v.label
    elif v.op == 1'u32:
      doAssert status == 0'u32, v.label
      let decoded = snappyDecodeOracle(val, v.data.len)
      doAssert decoded == v.data, v.label
      result.add(val)
    else:
      doAssert status == 0'u32 and val == v.expected, v.label
  doAssert cursor == resp.len, "Trailing Snappy response bytes"

proc testSnappy(cc, folder, benchDir: string) =
  const harness = """
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#if defined(GUARDS)
#include <sys/mman.h>
#include <unistd.h>
#ifndef MAP_ANONYMOUS
#define MAP_ANONYMOUS MAP_ANON
#endif
static void *outputMap;
static size_t outputMapSize, outputSize;
static unsigned char *outputPointer;
static int edge;
static void *guarded(size_t n, void **map, size_t *mapSize) {
  size_t page = (size_t)sysconf(_SC_PAGESIZE);
  size_t usable = ((n ? n : 1) + page - 1) / page * page;
  *mapSize = usable + 2 * page;
  *map = mmap(NULL, *mapSize, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  if (*map == MAP_FAILED) abort();
  unsigned char *start = (unsigned char *)*map + page;
  if (mprotect(start, usable, PROT_READ | PROT_WRITE)) abort();
  memset(start, 0xa5, usable);
  return edge ? start + usable - n : start;
}
#endif
static int failAllocation;
static void *testRealloc(void *p, size_t n) {
  if (failAllocation) return NULL;
#if defined(GUARDS)
  void *map; size_t mapSize;
  unsigned char *q = guarded(n, &map, &mapSize);
  if (p) {
    if (p != outputPointer) abort();
    memcpy(q, p, outputSize < n ? outputSize : n);
    munmap(outputMap, outputMapSize);
  }
  outputPointer = q; outputSize = n;
  outputMap = map; outputMapSize = mapSize;
  return q;
#else
  return realloc(p, n);
#endif
}
#if defined(GUARDS)
void *snappyTestRealloc(void *p, size_t n) { return testRealloc(p, n); }
#endif
#define SNAPPY_REALLOC testRealloc
#define SNAPPY_NO_MAIN
#include "snappy_straight.c"
#if defined(GUARDS)
_Static_assert(sizeof(SnappyBuffer) == 24, "Buffer ABI size");
_Static_assert(offsetof(SnappyBuffer, len) == 8, "Buffer ABI len");
_Static_assert(offsetof(SnappyBuffer, cap) == 16, "Buffer ABI cap");
extern int checkedCompress(const uint8_t *, size_t, SnappyBuffer *);
extern int checkedUncompress(const uint8_t *, size_t, SnappyBuffer *, size_t);
#define snappyCompress checkedCompress
#define snappyUncompress checkedUncompress
#endif
static uint32_t read32(FILE *f) {
  unsigned char b[4];
  if (fread(b, 1, 4, f) != 4) abort();
  return (uint32_t)b[0] | (uint32_t)b[1]<<8 |
    (uint32_t)b[2]<<16 | (uint32_t)b[3]<<24;
}
static void write32(FILE *f, uint32_t n) {
  unsigned char b[4] = {n, n>>8, n>>16, n>>24};
  if (fwrite(b, 1, 4, f) != 4) abort();
}
int main(int argc, char **argv) {
  if (argc != 3) return 90;
  FILE *in = fopen(argv[1], "rb"), *out = fopen(argv[2], "wb");
  if (!in || !out) return 91;
  uint32_t count = read32(in);
  for (uint32_t i = 0; i < count; ++i) {
    uint32_t op = read32(in), n = read32(in), limit = read32(in);
    uint32_t fail = read32(in), side = read32(in);
    unsigned char *source;
#if defined(GUARDS)
    edge = side;
    void *sourceMap; size_t sourceMapSize;
    source = guarded(n, &sourceMap, &sourceMapSize);
#else
    (void)side;
    source = malloc(n ? n : 1);
#endif
    if (!source || fread(source, 1, n, in) != n) abort();
    unsigned char *original = malloc(n ? n : 1);
    if (!original) abort();
    memcpy(original, source, n);
#if defined(GUARDS)
    size_t sourcePage = (size_t)sysconf(_SC_PAGESIZE);
    if (mprotect((unsigned char *)sourceMap + sourcePage,
                 sourceMapSize - 2 * sourcePage, PROT_READ)) abort();
#endif
    SnappyBuffer b = {0};
    b.len = 123;
    failAllocation = fail;
    int status = op ? snappyCompress(source, n, &b) :
      snappyUncompress(source, n, &b, limit);
    failAllocation = 0;
    if (memcmp(original, source, n)) abort();
    free(original);
    if (b.len > b.cap || (status && b.len)) abort();
    write32(out, status); write32(out, (uint32_t)b.len);
    if (b.len && fwrite(b.data, 1, b.len, out) != b.len) abort();
#if defined(GUARDS)
    size_t page = (size_t)sysconf(_SC_PAGESIZE);
    if (outputMap) {
      unsigned char *start = (unsigned char *)outputMap + page;
      unsigned char *end = (unsigned char *)outputMap + outputMapSize - page;
      for (unsigned char *p = start; p < outputPointer; ++p)
        if (*p != 0xa5) abort();
      for (unsigned char *p = outputPointer + outputSize; p < end; ++p)
        if (*p != 0xa5) abort();
      munmap(outputMap, outputMapSize);
      outputMap = NULL; outputPointer = NULL; outputSize = 0;
    }
    munmap(sourceMap, sourceMapSize);
#else
    free(source); free(b.data);
#endif
  }
  unsigned char small[] = {1, 2, 3}, large[4096];
  memset(large, 42, sizeof(large));
  SnappyBuffer reuse = {0};
  if (snappyCompress(small, sizeof(small), &reuse)) abort();
  unsigned char *retained = reuse.data;
  size_t capacity = reuse.cap;
  failAllocation = 1;
  if (snappyCompress(small, sizeof(small), &reuse)) abort();
  if (reuse.data != retained || reuse.cap != capacity) abort();
  if (snappyCompress(large, sizeof(large), &reuse) != 2) abort();
  if (reuse.data != retained || reuse.cap != capacity || reuse.len) abort();
  unsigned char encoded[] = {3, 8, 1, 2, 3};
  if (snappyUncompress(encoded, sizeof(encoded), &reuse, 3)) abort();
  if (reuse.len != 3 || memcmp(reuse.data, small, 3)) abort();
  failAllocation = 0;
#if defined(GUARDS)
  munmap(outputMap, outputMapSize);
#else
  free(reuse.data);
#endif
  if (fgetc(in) != EOF || fclose(out)) abort();
  fclose(in);
  return 0;
}
"""
  let vectors = buildSnappyVectors()
  let srcC = folder / "snappy_c.c"
  let exeC = folder / "snappy_c.exe"
  writeFile(srcC, harness)
  discard runLockedCommand(@[
    cc, "-std=c11", "-O2", "-fno-strict-aliasing", "-ffp-contract=off",
    "-static", "-I", folder, "-I", benchDir, srcC, "-o", exeC
  ], timeoutSec = 120.0)
  let expectedCompressed = runSnappyBinary(exeC, folder, vectors)

  let srcAsm = folder / "snappy_asm.c"
  let abi = folder / "snappy_abi.S"
  let exeAsm = folder / "snappy_asm.exe"
  writeFile(srcAsm, harness)
  writeFile(abi, abiProbeAsm("checkedCompress", "snappyCompress") &
    abiProbeAsm("checkedUncompress", "snappyUncompress"))
  discard runLockedCommand(@[
    cc, "-std=c11", "-O2", "-fno-strict-aliasing", "-ffp-contract=off",
    "-static", "-DGUARDS", "-DSNAPPY_HAND_ASM", "-Drealloc=snappyTestRealloc",
    "-I", folder, "-I", benchDir,
    srcAsm, benchDir / "amd64" / "snappy_hand.S", abi, "-o", exeAsm
  ], timeoutSec = 120.0)
  let actualCompressed = runSnappyBinary(exeAsm, folder, vectors)
  doAssert actualCompressed == expectedCompressed,
    "Snappy Hand ASM compressed bytes differ from snappy_straight.c"
  echo "Snappy Hand ASM: ", vectors.len,
    " cases, exact C compressed bytes, Nim decoding, guards, alloc failures and Win64 ABI passed"

proc main() =
  let host = detectHostInfo()
  if host.system != "Windows" or host.physicalArch != "amd64":
    echo "SKIP: test_amd64_asm requires native Windows AMD64"
    quit(0)
  var
    ccArg = ""
    only = ""
  let params = commandLineParams()
  var idx = 0
  while idx < params.len:
    let a = params[idx]
    if a == "--cc" and idx + 1 < params.len:
      ccArg = params[idx + 1]
      inc idx
    elif a.startsWith("--cc="):
      ccArg = a["--cc=".len .. ^1]
    elif a == "--only" and idx + 1 < params.len:
      only = params[idx + 1]
      inc idx
    elif a.startsWith("--only="):
      only = a["--only=".len .. ^1]
    else:
      stderr.writeLine("Unknown option: " & a)
      quit(2)
    inc idx

  let cc = resolveCc(ccArg)
  if cc.len == 0:
    raise newException(BenchmarkError, "A GCC-compatible C compiler is required")
  let benchDir = repoRoot() / "benchmarks"
  let tempDir = getTempDir() / ("nifty-amd64-nim-tests-" & $getCurrentProcessId())
  if dirExists(tempDir):
    removeDir(tempDir)
  createDir(tempDir / "sys")
  defer:
    try:
      removeDir(tempDir)
    except CatchableError:
      discard
  writeFile(tempDir / "sys" / "mman.h", GuardsHeader)
  writeFile(tempDir / "unistd.h", "#include \"sys/mman.h\"\n")

  if only in ["", "kernels"]:
    testKernels(cc, tempDir, benchDir)
  if only in ["", "path_fill"]:
    testPathFill(cc, tempDir, benchDir)
  if only in ["", "snappy"]:
    testSnappy(cc, tempDir, benchDir)
  if only in ["", "json_parser"]:
    testJsonParser(cc, tempDir, benchDir)
  if only in ["", "json_document"]:
    testJsonDocument(cc, tempDir, benchDir)
  if only in ["", "raytracer"]:
    testRaytracer(cc, tempDir, benchDir)
  echo "Pure Nim Windows AMD64 assembly conformance suite passed."

when isMainModule:
  main()
