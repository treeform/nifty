# AMD64 immediate operands and constant storage

Follow-up to [constant shifts](AMD64_OPTIMIZATION.md), based on `d02c7e6`.
The retained change affects only AMD64 instruction selection and the storage
assigned to constants. Workload sources, algorithms, inputs, optimization
levels, and correctness requirements are unchanged.

## Gaps addressed

The previous emitter loaded small arithmetic and comparison constants into
registers, even when x86 can embed the value in the consuming instruction.
Those definitions occupied registers or spill slots across loops.

The new planner runs before register allocation. It selects immediate forms
of addition, subtraction, bitwise AND/OR/XOR, comparisons,
and the existing constant shifts. Commutative operations can use a literal
on either side. Multiplication retains its existing register path after
the comparison below found a regression from its immediate form.

A constant loses its register and stack slot only when every active use
consumes an immediate. Calls, stores, returns, block arguments, and other
uses keep the ordinary definition. The planner counts active instruction,
terminator, and edge spans, ignores stale operand storage, and preserves
volatile definitions. It does not propagate constants across general
computations or change the shared IR optimizations.

The AMD64 64-bit ALU sign-extends its immediate. Selection therefore requires
the canonical value to fit a signed 32-bit integer. In particular, unsigned
`0xffffffff` must not become the 64-bit value `-1`. Narrow signed values are
normalized before eligibility is checked. Results retain the original
declared-width wrapping and comparisons preserve signed/unsigned flags.
Shift counts retain the existing six-bit machine semantics, including
Boolean normalization.

## Discarded experiments

The first candidate also selected immediate multiplication. It improved
path filling and JSONdoc, but regressed repetitive Snappy by about 6% in
fifteen rounds. A separate nine-round comparison isolated this decision:

| Snappy fixture | Before | All immediates | Keep constant storage | Exclude immediate multiplication |
| --- | ---: | ---: | ---: | ---: |
| Repetitive | 772.225 | 817.960 | 831.370 | 773.225 |
| Mixed | 1369.640 | 1371.165 | 1368.965 | 1324.200 |
| Random | 1070.440 | 956.365 | 946.850 | 948.985 |

Values are median microseconds per compression/decompression pair. Disabling
constant-storage omission did not fix the repetitive-input regression;
excluding immediate multiplication did. The retained implementation excludes
immediate multiplication globally, without recognizing benchmark names or
inputs. The temporary experiment switches were removed. Raw evidence:
`benchmarks/output/amd64-immediates/snappy-ablation/comparison.json`.

Removing the extra normalization after unsigned byte/word/dword loads was
correct for the selected load instructions, but did not help these workloads.
In a separate seven-round comparison against the first immediate candidate,
path filling increased from 78.870 to 81.865 microseconds, losing every
round. JSONdoc changed from 276.356 to 278.893 microseconds and won only
three rounds. That change was reverted. Results are retained locally in
`benchmarks/output/amd64-load-screen/comparison.json`.

## Reproduction and evidence

Measurements run locally on Windows AMD64, AMD Ryzen 9 5900X. Nifty compilers
use Nim release builds and `--opt:speed`; C uses the existing `-O2` settings.
Both versions compile identical prepared Nifty source. The before compiler
is byte-identical to the validated compiler from the preceding shift study.

The final comparisons use two warmups and fifteen measured fresh processes
per variant, rotating execution order within every round. Sampling runs
separately from this task's builds and correctness suites. Startup and compilation
are outside the workload timers. Raw timings, sample order, commands, and
compiler/source/executable hashes are retained in the local output reports.

## Final measurements, December 20, 2026

Median microseconds per operation; lower is better. The AMD64 before column
already includes the previous constant-shift optimization. These values are
from the retained implementation, with immediate multiplication excluded.

| Workload | AMD64 before | AMD64 after | Less time | Faster paired rounds | Nifty C | Hand C | Hand ASM |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Path fill | 100.992 | 81.323 | 19.5% | 15/15 | 38.712 | 113.449 | unavailable |
| JSONdoc | 311.595 | 291.361 | 6.5% | 15/15 | 175.534 | 173.149 | unavailable |
| Snappy repetitive | 777.840 | 790.740 | -1.7% | 4/15 | 436.140 | not measured | unavailable |
| Snappy mixed | 1387.520 | 1354.825 | 2.4% | 15/15 | 835.960 | not measured | unavailable |
| Snappy random | 1073.785 | 966.980 | 9.9% | 15/15 | 417.010 | not measured | unavailable |
| Dot product | 53.656 | 49.347 | 8.0% | 14/15 | 29.359 | 25.348 | 3.753 |
| Histogram | 188.738 | 62.255 | 67.0% | 15/15 | 30.320 | 29.815 | 16.405 |
| Dependent indexed loads | 219.932 | 218.292 | 0.7% | 11/15 | 170.895 | 169.884 | 170.347 |

Histogram is about 3.03x faster. Path filling, JSONdoc, random Snappy, and dot
product also show useful gains. The tiny indexed-load difference does not
establish a meaningful improvement. Repetitive Snappy retains a small local
regression: 1.7% by medians, about 2% by median paired ratio. This tradeoff is
reported explicitly; the change is not a universal speedup. Excluding
immediate multiplication reduced the earlier 6% regression substantially,
at the cost of some of the initial JSONdoc gain.

The largest remaining measured gap is integer SIMD reduction: the handwritten
dot-product core uses SSE2, while Nifty's native integer loop remains scalar.
The histogram and indexed-load comparisons also motivate examining scaled
memory addressing and loop instruction selection. The histogram reference
does not perform Nifty's explicit count-bound guard; removing that guard
would require an appropriate proof, not simply omitting work from the benchmark.

## Workload contracts

- Path filling: 128x128, 1,024 fills per process. Every timed checksum and
  every coverage byte in all sixteen phases must match the independent
  point-in-polygon oracle.
- JSONdoc: 128 records, 500 complete parse/digest/drop cycles per process.
  Every cycle must match the independent Python JSON checksum.
- Snappy: 256 KiB per fixture, twenty compression/decompression pairs per
  process, with prewarmed retained buffers. Independent decoding checks the
  complete input, and compressed bytes must match between variants and runs.
  The three fixtures remain separate report rows.
- New kernels from `2d77a5a`: 65,536 elements, 128 repetitions, with every
  result checked against the independent Python oracle. Dot product,
  histogram, and dependent indexed loads are compared with both compiler
  versions, Nifty C, Hand C, and the new handwritten AMD64 assembly.

Snappy still has a POSIX-only public runner. For this local
comparison, generated source copies use the same Windows performance-counter
adapter already used by JSONdoc and path filling. Only configuration
constants, copied-library import paths, and clock bindings are changed.
The benchmark bodies and timing boundaries stay intact; original sources
are not edited. Existing builders/oracles validate JSONdoc, path filling,
and the new kernels; the existing output parser/oracle validates Snappy.

Raytracing was attempted but not measured. Both compiler versions reject
the existing `channel` function's return: `rounded % 256` has a possible
range of -255..255 and cannot be proved to fit uint8. Generated Windows
clock bindings do not affect this failure. No raytracing speedup or
regression is claimed, and its source was not changed for this experiment.

The existing application assembly references target Apple ARM64 and are not
executable on this host. The new kernel assembly does target AMD64 and is
measured locally. No historical assembly timing is used as a fresh baseline.
The C variants are rerun alongside the native variants.

Local experiment scripts and reports (ignored by Git):

```text
benchmarks/output/amd64-immediates/before.exe
benchmarks/output/amd64-immediates/kept_confirm_final.py
benchmarks/output/amd64-immediates/final-kept/comparison.json
benchmarks/output/amd64-immediates/kept_compare_extra.py
benchmarks/output/amd64-immediates/extra-kept/comparison.json
benchmarks/output/amd64-immediates/kept_compare_kernels.py
benchmarks/output/amd64-immediates/kernels-kept/comparison.json
```

## Validation

The retained implementation passed locally:

- 74,480 arithmetic/comparison outputs with register allocation enabled and
  74,480 with forced spills. These cover immediate boundaries, canonical
  signed/unsigned values, both operand orders, large-literal fallbacks,
  Boolean/character widths, and constant-use accounting.
- 7,680 shift cases in each allocation mode.
- 76,818 division/remainder/multiply-high checks and native IR/ABI tests.
- 923 native regression checks in each of `none` and `speed` mode, with zero
  failures. Each mode inspected 150 native executables and 150 ARM64
  cross-target images, with 27 explicit platform skips. ARM64 execution was
  not tested.
- A Linux AMD64 static compiler check. Linux execution was not tested.

Logs are under `benchmarks/output/amd64-immediates/`, including
`native-kept-none.log`, `native-kept-speed.log`, and `linux-kept-check.log`.
No CI results were required or monitored.

Validation commands:

```text
nim r -d:release tests/test_amdimmediates.nim
nim r -d:release -d:nimkeyNoIrAllocation tests/test_amdimmediates.nim
nim r -d:release tests/test_amdshifts.nim
nim r -d:release -d:nimkeyNoIrAllocation tests/test_amdshifts.nim
nim r -d:release tests/test_amdconstantdiv.nim
nim r -d:release tests/test_backend_engine.nim
nim r -d:release tests/test_native.nim C:/p/nifty-performance/nifty.exe --opt:none
nim r -d:release tests/test_native.nim C:/p/nifty-performance/nifty.exe --opt:speed
```
