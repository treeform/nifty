#!/usr/bin/env python3
"""Compare distinct arithmetic and memory kernels, with exact Python oracles."""
import argparse
from collections import Counter
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sys
import time

import run as Bench
from run_path_fill import WindowsClock

Root = Path(__file__).resolve().parent.parent
Workloads = ("dot", "histogram", "chase")
DefaultSizes = {"dot": 16777216, "histogram": 1048576, "chase": 65536}
DefaultRepetitions = {"dot": 1, "histogram": 8, "chase": 8}
MaximumSizes = {"dot": 16777216, "histogram": 1048576, "chase": 1048576}
TimingScope = {
    "dot": "Mutate a[0], signed int16 dot product into int64, store each result.",
    "histogram": "Mutate data[0], clear 256 int64 bins, count bytes into a separate result row per repetition.",
    "chase": "Follow size+17 dependent uint32 links, checking each next index, and store the final index.",
}


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def reference(workload, size, repeat):
    """Use arbitrary-precision sums, Counter, and permutation positions as oracles."""
    if workload == "dot":
        # Stream the independent exact sum; large inputs need no Python arrays.
        total = sum(((i * 17 + 3) % 63 - 31) * ((i * 29 + 11) % 63 - 31)
                    for i in range(1, size))
        return [[total + (r % 63 - 31) * (11 - 31)] for r in range(repeat)]
    state = 12345
    if workload == "histogram":
        counts = Counter()
        first = None
        for _ in range(size):
            state = (state * 1664525 + 1013904223) % (1 << 32)
            value = state >> 24
            if first is None:
                first = value
            counts[value] += 1
        counts[first] -= 1
        return [[counts[i] + (i == r % 256) for i in range(256)] for r in range(repeat)]
    order = list(range(size))
    for i in range(size):
        state = (state * 1664525 + 1013904223) % (1 << 32)
        j = state % (i + 1)
        order[i], order[j] = order[j], order[i]
    positions = {value: i for i, value in enumerate(order)}
    # Jump in the permutation rather than reimplementing the measured linked walk.
    return [[order[(positions[r % size] + 17) % size]] for r in range(repeat)]


def configured_source(text, workload, size, repeat, system):
    for name, value in (("Workload", Workloads.index(workload)), ("Size", size),
                        ("Repetitions", repeat), ("ClockId", getattr(time, "CLOCK_MONOTONIC", 1))):
        text, count = re.subn(rf"(?m)^const {name} = [0-9]+$", f"const {name} = {value}", text)
        if count != 1:
            raise Bench.BenchmarkError("Expected unique constant: " + name)
    if system == "Windows":
        old = 'extern "libc":\n  proc clock_gettime(clock: int32, value: var Timespec): int32'
        if text.count(old) != 1:
            raise Bench.BenchmarkError("Expected one POSIX clock declaration")
        text = text.replace(old, WindowsClock.replace("pathBenchmarkClock", "benchmarkClock"))
        text = text.replace("clock_gettime(ClockId,", "benchmarkClock(")
    return text


def parse_output(output, workload, size, repeat, expected):
    output = output.replace(b"\r\n", b"\n")
    rows = sum(map(len, expected))
    if not output.endswith(b"\n") or len(output) > 1024 + rows * 80:
        raise Bench.BenchmarkError("Invalid kernel output framing")
    lines = output.splitlines()
    if len(lines) != 9 + rows or lines[0] != b"NIFTY_KERNELS_V1":
        raise Bench.BenchmarkError("Incomplete kernel protocol")
    names = ("workload", "size", "repeat", "start_sec", "start_nsec", "end_sec", "end_nsec")
    fields = {}
    for name, line in zip(names, lines[1:8]):
        match = re.fullmatch(name.encode() + rb" (0|[1-9][0-9]{0,18})", line)
        if not match:
            raise Bench.BenchmarkError("Invalid kernel field: " + name)
        fields[name] = int(match[1])
    if (fields["workload"], fields["size"], fields["repeat"]) != (Workloads.index(workload), size, repeat):
        raise Bench.BenchmarkError("Kernel workload mismatch")
    elapsed = (fields["end_sec"] - fields["start_sec"]) * 10**9 + fields["end_nsec"] - fields["start_nsec"]
    if (lines[8] != b"clock_status 0 0" or elapsed <= 0 or
            fields["start_nsec"] >= 10**9 or fields["end_nsec"] >= 10**9):
        raise Bench.BenchmarkError("Invalid kernel clock interval or status")
    position = 9
    for r, values in enumerate(expected):
        for i, value in enumerate(values):
            if lines[position] != f"result {r} {i} {value}".encode():
                raise Bench.BenchmarkError(f"{workload}: incorrect result at repetition {r}, element {i}")
            position += 1
    return dict(elapsed_ns=elapsed, ns_per_iteration=elapsed / repeat, clock_fields=fields)


def assembly_supported(host):
    return host["physical_architecture"] == "amd64" and not host["runner_translated"]


def build(workload, backend, options, host, env):
    directory = options.output / "build" / workload / backend
    directory.mkdir(parents=True, exist_ok=True)
    executable = directory / ("kernel.exe" if host["system"] == "Windows" else "kernel")
    executable.unlink(missing_ok=True)
    sources = []
    if backend in ("hand-c", "hand-asm"):
        originals = [Root / "benchmarks/kernels_driver.c", Root / "benchmarks" /
                     ("kernels_hand.c" if backend == "hand-c" else "amd64/kernels_hand.S")]
        for original in originals:
            copied = directory / original.name
            copied.write_bytes(original.read_bytes())
            sources.append(copied)
        command = [options.cc] + Bench.StraightCFlags + [
            f"-DKERNEL_SIZE={options.size}", f"-DREPETITIONS={options.repeat}",
            f"-DWORKLOAD={Workloads.index(workload)}", f"-DCLOCK_ID={getattr(time, 'CLOCK_MONOTONIC', 1)}",
            *map(str, sources), "-o", str(executable)]
        if host["system"] == "Windows":
            command.append("-static")
    else:
        source = directory / "kernel.nifty"
        source.write_text(configured_source((Root / "benchmarks/kernels.nifty").read_text(),
                          workload, options.size, options.repeat, host["system"]), encoding="utf-8", newline="\n")
        sources.append(source)
        command = [str(options.compiler), "build", str(source), "--backend:" + backend,
                   "--opt:" + options.opt, "-o", str(executable)]
    response, elapsed = Bench.runCommand(command, options.timeout, env)
    (directory / "build.stdout").write_bytes(response.stdout)
    (directory / "build.stderr").write_bytes(response.stderr)
    if Bench.binaryArchitectures(executable) != [host["physical_architecture"]]:
        raise Bench.BenchmarkError("Unexpected executable architecture: " + backend)
    if backend == "c":
        sources.append(directory / "kernel.c")
    if options.emit_ir and backend in ("amd64", "arm64"):
        ir_command = [str(options.compiler), "build", str(sources[0]), "--backend:" + backend,
                      "--opt:" + options.opt, "--emit-ir", "-o", str(directory / "kernel.ir")]
        Bench.runCommand(ir_command, options.timeout, env)
    print(f"Built {workload}/{backend} in {elapsed/1e9:.2f}s", flush=True)
    return dict(workload=workload, backend=backend, compile_wall_ns=elapsed, build_command=command,
                source_sha256={str(p): digest(p) for p in sources}, executable_sha256=digest(executable),
                execution_command=[str(executable)], samples=[])


def markdown(report):
    lines = ["# Arithmetic and memory kernels", "",
             f"{report['machine']['system']} {report['machine']['physical_architecture']}; "
             f"{report['samples']} timed samples. Fixed sizes and repetitions are shown per workload.", "",
             "Best = minimum timed batch divided by its fixed repetition count. Every result matches the independent Python oracle.", "",
             "| Workload | Backend | Elements | Repetitions | Best batch (us) | Best (us/op) | Median (us/op) | Max (us/op) |",
             "| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |"]
    for result in report["results"]:
        stats = result["timing"]
        repeat = report["repetitions"][result["workload"]]
        lines.append(f"| {result['workload']} | {result['backend']} | {report['sizes'][result['workload']]} | {repeat} | {stats['min']*repeat/1000:.3f} | {stats['min']/1000:.3f} | "
                     f"{stats['median']/1000:.3f} | {stats['max']/1000:.3f} |")
    return "\n".join(lines) + "\n"


def main(arguments=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workload", default=",".join(Workloads))
    parser.add_argument("--backend")
    parser.add_argument("--size", type=int, help="Override fixed sizes: dot=16777216, histogram=1048576, chase=65536")
    parser.add_argument("--repeat", type=int, help="Override fixed counts: dot=1, histogram=8, chase=8")
    parser.add_argument("--samples", type=int, default=100)
    parser.add_argument("--warmups", type=int, default=1)
    parser.add_argument("--opt", choices=("none", "speed"), default="speed")
    parser.add_argument("--compiler", type=Path, default=Root / ("nifty.exe" if os.name == "nt" else "nifty"))
    parser.add_argument("--cc", default=os.environ.get("CC", "gcc" if os.name == "nt" else "cc"))
    parser.add_argument("--output", type=Path, default=Root / "benchmarks/output/kernels")
    parser.add_argument("--timeout", type=float, default=300)
    parser.add_argument("--emit-ir", action="store_true")
    options = parser.parse_args(arguments)
    for name, low, high in (("size", 1, max(MaximumSizes.values())), ("repeat", 1, 1024), ("samples", 1, 1000), ("warmups", 0, 1000)):
        if name in ("repeat", "size") and getattr(options, name) is None:
            continue
        if not low <= getattr(options, name) <= high:
            parser.error(f"--{name} must be in {low}..{high}")
    if not 0 < options.timeout <= 3600:
        parser.error("--timeout must be in (0,3600]")
    host = Bench.hostInfo()
    if host["system"] not in ("Windows", "Linux", "Darwin") or host["physical_architecture"] not in ("amd64", "arm64"):
        parser.error("Requires Windows, Linux, or macOS on AMD64 or ARM64")
    default = (["hand-asm"] if assembly_supported(host) else []) + ["hand-c", "c", host["physical_architecture"]]
    backends = list(dict.fromkeys(options.backend.split(",") if options.backend else default))
    workloads = list(dict.fromkeys(options.workload.split(",")))
    if any(w not in Workloads for w in workloads):
        parser.error("Unknown workload")
    for w in workloads:
        if options.size is not None and options.size > MaximumSizes[w]:
            parser.error(f"--size for {w} must be at most {MaximumSizes[w]}")
    if any(b not in ("hand-asm", "hand-c", "c", host["physical_architecture"]) for b in backends):
        parser.error("Unknown or non-native backend")
    if "hand-asm" in backends and not assembly_supported(host):
        parser.error("Hand ASM requires native AMD64; no ARM64 assembly is provided")
    options.compiler = options.compiler.resolve()
    options.output = options.output.resolve()
    options.cc = shutil.which(options.cc)
    needs_nifty = any(b in ("c", "amd64", "arm64") for b in backends)
    if needs_nifty and not options.compiler.is_file():
        parser.error("Build the Nifty compiler first")
    if any(b in ("c", "hand-c", "hand-asm") for b in backends) and not options.cc:
        parser.error("A GCC/Clang compatible C compiler is required")
    options.output.mkdir(parents=True, exist_ok=True)
    for name in ("results.json", "results.md"):
        (options.output / name).unlink(missing_ok=True)
    paths = [Path(__file__), Root / "benchmarks/run.py", Root / "benchmarks/run_path_fill.py"]
    if needs_nifty:
        paths += [options.compiler, Root / "benchmarks/kernels.nifty"]
    if options.cc:
        paths.append(Path(options.cc))
    if any(b in ("hand-c", "hand-asm") for b in backends):
        paths.append(Root / "benchmarks/kernels_driver.c")
    if "hand-c" in backends:
        paths.append(Root / "benchmarks/kernels_hand.c")
    if "hand-asm" in backends:
        paths.append(Root / "benchmarks/amd64/kernels_hand.S")
    fingerprints = {str(p): digest(p) for p in paths}
    env = dict(os.environ)
    if options.cc:
        env["CC"] = options.cc
    results, order = [], []
    # Finish all builds and reference generation before measuring any workload.
    requested_size = options.size
    sizes = {w: requested_size or DefaultSizes[w] for w in workloads}
    requested_repeat = options.repeat
    repetitions = {w: requested_repeat or DefaultRepetitions[w] for w in workloads}
    expected = {w: reference(w, sizes[w], repetitions[w]) for w in workloads}
    results = []
    for w in workloads:
        options.size = sizes[w]
        options.repeat = repetitions[w]
        results.extend(build(w, b, options, host, env) for b in backends)
    for w in workloads:
        variants = [r for r in results if r["workload"] == w]
        for round_index in range(options.warmups + options.samples):
            offset = round_index % len(variants)
            rotated = variants[offset:] + variants[:offset]
            order.append(dict(workload=w, warmup=round_index < options.warmups,
                              backends=[r["backend"] for r in rotated]))
            for result in rotated:
                response, wall = Bench.runCommand(result["execution_command"], options.timeout, env)
                if response.stderr:
                    raise Bench.BenchmarkError(response.stderr.decode("utf-8", "replace"))
                try:
                    sample = parse_output(response.stdout, w, sizes[w], repetitions[w], expected[w])
                except Bench.BenchmarkError as error:
                    raise Bench.BenchmarkError(f"{w}/{result['backend']}: {error}") from error
                if round_index >= options.warmups:
                    result["samples"].append(dict(sample, process_wall_ns=wall))
    for result in results:
        result["timing"] = Bench.summarize([s["ns_per_iteration"] for s in result["samples"]])
    if any(digest(p) != value for p, value in fingerprints.items()):
        raise Bench.BenchmarkError("Input changed during measurement; results discarded")
    report = dict(schema="nifty-kernels-v1", machine=host, size=requested_size, sizes=sizes, repeat=requested_repeat,
                  repetitions=repetitions,
                  samples=options.samples, warmups=options.warmups, opt=options.opt,
                  timing_scope=TimingScope, source_sha256=fingerprints, sample_order=order,
                  cc=Bench.optionalCommand([options.cc, "--version"]) if options.cc else None,
                  revision=Bench.optionalCommand(["git", "-C", str(Root), "rev-parse", "HEAD"]),
                  oracle_sha256=hashlib.sha256(json.dumps(expected).encode()).hexdigest(), results=results)
    text = markdown(report)
    (options.output / "results.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    (options.output / "results.md").write_text(text, encoding="utf-8")
    print(text)
    return report


if __name__ == "__main__":
    try:
        main()
    except Bench.BenchmarkError as error:
        print("kernel benchmark: " + str(error), file=sys.stderr)
        raise SystemExit(1)
