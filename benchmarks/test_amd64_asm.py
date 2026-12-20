#!/usr/bin/env python3
"""Run the existing assembly conformance corpora on native Windows AMD64.

Only guard-page APIs and ABI probes are adapted. The independent oracles,
random inputs, allocation failures, canaries and exact output checks are reused.
"""
import argparse
from pathlib import Path
import platform
import random
import re
import subprocess
import tempfile

import test_ray_hand_asm as ray
import test_path_fill_hand_asm as path
import test_json_straight as straight
import test_json_hand_asm as tree
import test_json_document_hand_asm as document
import test_snappy_hand as snappy

Root = Path(__file__).resolve().parent

# This implements only the anonymous, whole-mapping operations used by tests.
Guards = r'''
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
'''


def abi_probe(symbol, target=None):
    """Check all Win64 preserved GPRs and all 128 bits of XMM6..15."""
    registers = ("rbx", "rbp", "rdi", "rsi", "r12", "r13", "r14", "r15")
    lines = [".intel_syntax noprefix", ".text", f".globl {symbol}",
             f".seh_proc {symbol}", symbol + ":"]
    if target:
        lines += [f"lea rax, {target}[rip]"]
    else:
        lines += ["mov rax, rcx", "mov rcx, rdx", "mov rdx, r8",
                  "mov r8, r9", "mov r9, QWORD PTR 40[rsp]"]
    for reg in registers:
        lines += [f"push {reg}", f".seh_pushreg {reg}"]
    lines += ["sub rsp, 216", ".seh_stackalloc 216"]
    for i in range(10):
        lines += [f"movdqa XMMWORD PTR {32+i*16}[rsp], xmm{6+i}",
                  f".seh_savexmm xmm{6+i}, {32+i*16}"]
    lines += [".seh_endprologue", "mov QWORD PTR 200[rsp], rsp"]
    for i, reg in enumerate(registers):
        lines += [f"mov {reg}, {0x123456+i}"]
    for i in range(6, 16):
        lines += [f"mov r10d, {0x456789+i}", f"movd xmm{i}, r10d",
                  f"pshufd xmm{i}, xmm{i}, 0"]
    lines += ["call rax", "mov QWORD PTR 192[rsp], rax",
              "cmp rsp, QWORD PTR 200[rsp]", f"jne .L{symbol}_bad"]
    for i, reg in enumerate(registers):
        lines += [f"cmp {reg}, {0x123456+i}", f"jne .L{symbol}_bad"]
    for i in range(6, 16):
        lines += [f"mov eax, {0x456789+i}", "movd xmm0, eax",
                  "pshufd xmm0, xmm0, 0", f"pcmpeqb xmm0, xmm{i}",
                  "pmovmskb eax, xmm0", "cmp eax, 65535", f"jne .L{symbol}_bad"]
    for i in range(10):
        lines += [f"movdqa xmm{6+i}, XMMWORD PTR {32+i*16}[rsp]"]
    lines += ["mov rax, QWORD PTR 192[rsp]" if target else "xor eax, eax",
              "add rsp, 216"]
    lines += [f"pop {reg}" for reg in reversed(registers)]
    lines += ["ret", f".L{symbol}_bad:", "ud2", ".seh_endproc"]
    return "\n".join(lines) + "\n"


def corpus(harness, cases):
    rows = []
    for name, data, expected in cases:
        encoded = ",".join(str(x) for x in data) or "0"
        rows.append(f"{{(const unsigned char[]){{{encoded}}}, {len(data)}, "
                    f"{int(expected is not None)}, {expected or 0}}},")
    return harness.replace("CASES", "static struct Case cases[] = {\n" + "\n".join(rows) + "\n};")


def instrument(assembly, prefix):
    for name in ("malloc", "realloc", "free"):
        replacement = prefix + name.capitalize()
        assembly = re.sub(r"(?m)(\b(?:call|jmp)\s+)" + name + r"\b",
                          r"\1" + replacement, assembly)
    return assembly


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cc", default="gcc")
    parser.add_argument("--only", choices=("raytracer", "path_fill", "json_parser", "json_document", "snappy"))
    options = parser.parse_args()
    if platform.system() != "Windows" or platform.machine().lower() not in ("amd64", "x86_64"):
        print("SKIP: requires native Windows AMD64")
        return
    with tempfile.TemporaryDirectory(prefix="nifty-amd64-tests-") as temporary:
        folder = Path(temporary)
        (folder / "sys").mkdir()
        (folder / "sys/mman.h").write_text(Guards)
        (folder / "unistd.h").write_text('#include "sys/mman.h"\n')
        flags = [options.cc, "-std=c11", "-O2", "-fno-strict-aliasing", "-ffp-contract=off",
                 "-static", "-I", str(folder), "-I", str(Root)]

        def build(name, text, probe, extra=(), hooks=False):
            source = folder / (name + ".c")
            source.write_text(text, encoding="utf-8")
            assembly = folder / (name + ".S")
            listing = (Root / "amd64" / (name + "_hand.S")).read_text()
            if hooks:
                listing = instrument(listing, "jsonAsmTest")
            assembly.write_text(listing)
            abi = folder / (name + "_abi.S")
            abi.write_text(probe)
            exe = folder / (name + ".exe")
            subprocess.run(flags + [str(source), str(assembly), str(abi), *map(str, extra), "-o", str(exe)],
                           check=True, timeout=120)
            return exe

        def execute(exe, *args):
            subprocess.run([str(exe), *map(str, args)], check=True, timeout=180)

        if options.only in (None, "raytracer"):
            prefix = "#define RAY_STRAIGHT_NO_MAIN\n"
            prefix += "".join(f"#define {s} ref_{s}\n" for s in ray.Symbols)
            prefix += '#include "raytracer_straight.c"\n'
            prefix += "".join(f"#undef {s}\n" for s in ray.Symbols)
            # Win64 large structure results use an explicit first result pointer.
            text = ray.Harness
            start = text.index("  assert(!rayAbiProbe((void (*)(void))intersections")
            end = text.index('  puts("Hand ASM raytracer:', start)
            text = text[:start] + r'''
  Intersection hit;
  Vec3 color;
  assert(!rayAbiProbe((void (*)(void))intersections,(uintptr_t)&hit,(uintptr_t)&ray,0,0,0));
  assert(!rayAbiProbe((void (*)(void))traceRay,(uintptr_t)&color,(uintptr_t)&ray,0,0,0));
  assert(hit.thing >= 0);
  assert(!rayAbiProbe((void (*)(void))shade,(uintptr_t)&color,(uintptr_t)&ray,(uintptr_t)&hit,0,0));
''' + text[end:]
            execute(build("raytracer", prefix + text, abi_probe("rayAbiProbe")), Root / "reference")

        if options.only in (None, "path_fill"):
            prefix = ('#define PATH_FILL_NO_MAIN\n#define pathFill ref_pathFill\n'
                      '#define pathDigest ref_pathDigest\n#include "path_fill_hand.c"\n'
                      '#undef pathFill\n#undef pathDigest\n')
            execute(build("path_fill", prefix + path.Harness, abi_probe("pathAbiProbe")))

        declaration = "extern int jsonAbiProbe(void (*)(void), uintptr_t, uintptr_t, uintptr_t, uintptr_t);\n"
        if options.only in (None, "json_parser"):
            text = straight.Harness.replace('#include "json_parser_straight.c"', tree.Reference + declaration)
            differential = tree.Differential.replace("ARM64 callee-saved", "Win64 callee-saved")
            text = text.replace("int main(void) {", "int main(void) {\n" + differential)
            execute(build("json_parser", corpus(text, straight.cases()), abi_probe("jsonAbiProbe"),
                          ["-DJSON_HAND_ASM"], hooks=True))

        if options.only in (None, "json_document"):
            reference = folder / "document_reference.o"
            subprocess.run(flags + ["-DjsonDocumentParse=referenceParse", "-DjsonDocumentDigest=referenceDigest",
                           "-DjsonDocumentDrop=referenceDrop", "-Dmalloc=jsonAsmTestMalloc",
                           "-Drealloc=jsonAsmTestRealloc", "-Dfree=jsonAsmTestFree", "-c",
                           str(Root / "arm64/json_document_nifty_adapter.c"), "-o", str(reference)],
                           check=True, timeout=120)
            text = document.Allocators + document.Reference + declaration + corpus(document.Harness, document.cases())
            text = text.replace("and ARM64 ABI passed", "and Win64 ABI passed")
            execute(build("json_document", text, abi_probe("jsonAbiProbe"),
                          ["-DJSON_HAND_ASM", reference], hooks=True))

        if options.only in (None, "snappy"):
            vectors = [(0, data, limit, 0, side, expected, label)
                       for side in (0, 1) for label, data, limit, expected in snappy.cases()
                       if label != "negative-limit"]
            rng = random.Random(1729)
            for _ in range(500):
                data = rng.randbytes(rng.randrange(80))
                try:
                    expected = snappy.decode(data, 1000000)
                except ValueError:
                    expected = None
                vectors.append((0, data, 1000000, 0, rng.randrange(2), expected, "random-block"))
            vectors += [(1, data, 0, 0, side, data, f"compress-{i}")
                        for side in (0, 1) for i, data in enumerate(snappy.inputs())]
            vectors += [(op, data, 1000000, 1, side, None, "allocation")
                        for side in (0, 1) for op, data in ((0, snappy.literalBlock(b"abc")), (1, b"abc" * 100))]
            source = folder / "snappy_c.c"
            source.write_text(snappy.Harness)
            baseline = folder / "snappy_c.exe"
            subprocess.run(flags + [str(source), "-o", str(baseline)], check=True, timeout=120)
            expected = snappy.execute(baseline, folder, vectors)
            probe = abi_probe("checkedCompress", "snappyCompress") + abi_probe("checkedUncompress", "snappyUncompress")
            exe = build("snappy", snappy.Harness, probe,
                        ["-DGUARDS", "-DSNAPPY_HAND_ASM", "-Drealloc=snappyTestRealloc"])
            assert snappy.execute(exe, folder, vectors) == expected, "Compressed bytes differ from C"
            print(f"Snappy: {len(vectors)} cases, exact C bytes, Python decoding, guards, allocation failures and Win64 ABI passed")
    print("Windows AMD64 conformance passed. ASan/UBSan unavailable in this MinGW toolchain; explicit guard pages and canaries enabled.")


if __name__ == "__main__":
    main()
