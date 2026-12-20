#!/usr/bin/env python3
"""Explicitly regenerate/check the frozen Windows AMD64 optimization references.

Normal benchmark runs assemble the saved files, never invoke this script.
The GCC baselines are retained alongside the entries so manual edits are visible.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile

Root = Path(__file__).resolve().parent.parent
Directory = Root / "benchmarks/amd64"
Flags = ["-O3", "-pthread", "-fno-strict-aliasing", "-ffp-contract=off",
         "-march=x86-64", "-mtune=generic", "-masm=intel"]
Cores = {
    "raytracer": ("benchmarks/raytracer_straight.c", ["-DRAY_STRAIGHT_NO_MAIN"]),
    "json_parser": ("benchmarks/json_parser_straight.c", ["-DJSON_STRAIGHT_NO_MAIN"]),
    "snappy": ("benchmarks/snappy_straight.c", ["-DSNAPPY_NO_MAIN"]),
    "json_document": ("benchmarks/arm64/json_document_nifty_adapter.c", []),
    "path_fill": ("benchmarks/path_fill_hand.c", ["-DPATH_FILL_NO_MAIN"]),
}
Header = ("/* Frozen GCC-derived Windows AMD64 reference; see the adjacent manifest.\n"
          " * Baseline instructions are retained except documented manual edits. */\n"
          "#if !defined(_WIN32) || !defined(__x86_64__)\n"
          '#error "This reference requires the Windows AMD64 ABI"\n'
          "#endif\n")


def digest(data):
    return hashlib.sha256(data).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cc", default="gcc")
    parser.add_argument("--check", action="store_true")
    options = parser.parse_args()
    target = subprocess.check_output([options.cc, "-dumpmachine"], text=True).strip()
    if not target.startswith("x86_64-") or "mingw" not in target:
        parser.error("Use an x86_64 MinGW GCC compiler (Windows ABI)")
    version = subprocess.check_output([options.cc, "--version"], text=True).strip()
    with tempfile.TemporaryDirectory(prefix="nifty-amd64-") as temporary:
        for name, (source, defines) in Cores.items():
            output = Path(temporary) / (name + ".s")
            subprocess.run([options.cc] + Flags + defines + ["-S", source, "-o", str(output)],
                           cwd=Root, check=True)
            baseline = output.read_text()
            entry = baseline
            changes = []
            sources = [source]
            if name == "path_fill":
                spans = "benchmarks/amd64/path_spans_win64.inc"
                loop = re.search(r"\.L49:\n.*?(?=\.L6:\n)", entry, flags=re.S)
                if not loop or digest(loop.group().encode()) != "afa5930c9bc7a6bd8ada5d28933003cbcd52d9df61f1c7adaf9b5db58f10225e":
                    raise ValueError("GCC pathFill loop changed; review register allocation and labels before applying the manual replacement")
                entry, count = re.subn(r"\.L49:\n.*?(?=\.L6:\n)",
                                      lambda _: (Root / spans).read_text() + "\n",
                                      entry, flags=re.S)
                if count != 1:
                    raise ValueError("Expected exactly one GCC pathFill subsample loop")
                tuning = "benchmarks/amd64/path_digest_win64.inc"
                entry, count = re.subn(r"\t\.globl\tpathDigest\n.*?\t\.seh_endproc\n",
                                      lambda _: (Root / tuning).read_text() + "\n",
                                      entry, flags=re.S)
                if count != 1:
                    raise ValueError("Expected exactly one GCC pathDigest function")
                sources += [spans, tuning]
                changes.append("Group subsamples within each covered pixel, preserving partial writes on coverage overflow; crossings and rows already bound all pixel addresses.")
                changes.append("Replace pathDigest with handwritten SSE2 16-byte weighted reduction; scalar bounded tail; mask coverage >16; no AVX required.")
            if name == "json_document":
                sources += ["benchmarks/arm64/json_document_nifty_core.inc",
                            "benchmarks/json_document_hand.c", "benchmarks/json_parser_straight.c"]
            baseline = baseline.encode()
            entry = (Header + entry).encode()
            manifest = {
                "name": "ASM reference (AMD64)", "target": target,
                "platform": "Windows AMD64", "abi": "Win64, PE/COFF, SSE2",
                "implementation": "Frozen GCC -O3 output" + (" with handwritten pathFill span loop and SSE2 pathDigest" if changes else "; no manual instruction changes"),
                "compiler": version, "flags": Flags + defines,
                "source": source,
                "included_sources_sha256": {p: digest((Root / p).read_bytes()) for p in sources},
                "command": [options.cc] + Flags + defines + ["-S", source, "-o", f"benchmarks/amd64/{name}_gcc.s"],
                "regenerate_command": "python benchmarks/regenerate_amd64_asm.py",
                "check_command": "python benchmarks/regenerate_amd64_asm.py --check",
                "baseline_assembly_sha256": digest(baseline),
                "hand_assembly_sha256": digest(entry),
                "changes": changes,
                "license": "LICENSE",
            }
            if name == "json_document":
                manifest["nifty_source_provenance"] = "benchmarks/arm64/json_document_manifest.json"
            outputs = {name + "_gcc.s": baseline, name + "_hand.S": entry,
                       name + "_manifest.json": (json.dumps(manifest, indent=2) + "\n").encode()}
            for filename, data in outputs.items():
                path = Directory / filename
                if options.check:
                    if path.read_bytes() != data:
                        raise ValueError("Regenerated file differs: " + str(path))
                else:
                    path.write_bytes(data)
            print(("Verified " if options.check else "Wrote ") + name)


if __name__ == "__main__":
    main()
