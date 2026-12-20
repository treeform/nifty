#!/usr/bin/env python3
"""Run the fixed benchmark suite sequentially and record its total wall time."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import time

Root = Path(__file__).resolve().parent.parent
Workloads = (
    ("raytracer", "run.py", []),
    ("json-document", "run_json.py", []),
    ("json-tree", "run_json.py", ["--model", "tree", "--repeat", "10"]),
    ("path-fill", "run_path_fill.py", []),
    ("snappy", "run_snappy.py", []),
    ("kernels", "run_kernels.py", []),
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=Root / "benchmarks/output/suite")
    parser.add_argument("--compiler", type=Path)
    parser.add_argument("--cc")
    options = parser.parse_args()
    output = options.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    summary = output / "suite.json"
    summary.unlink(missing_ok=True)
    common = []
    if options.compiler:
        common += ["--compiler", str(options.compiler.resolve())]
    if options.cc:
        common += ["--cc", options.cc]
    started = time.perf_counter()
    runs = []
    for name, script, arguments in Workloads:
        command = [sys.executable, str(Root / "benchmarks" / script), *arguments,
                   *common, "--output", str(output / name)]
        before = time.perf_counter()
        subprocess.run(command, cwd=Root, check=True)
        runs.append(dict(workload=name, wall_seconds=time.perf_counter() - before,
                         command=command, results=str(output / name / "results.json")))
    report = dict(wall_seconds=time.perf_counter() - started, runs=runs,
                  scope="Benchmark compilation, warmups, measured runs, validation, and reporting; excludes building the Nifty compiler")
    summary.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"\nComplete suite: {report['wall_seconds']:.1f} seconds. Details: {summary}")


if __name__ == "__main__":
    main()
