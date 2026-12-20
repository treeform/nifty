# AMD64 integer normalization performance

Local Windows AMD64 measurements, 2026-12-20. Baseline: `4141a2c`.

The emitter repeated integer normalization already performed by loads and
constant construction. It now relies on MOVZX/MOVSX/MOVSXD and 32-bit MOV
for load extension, emits boolean normalization as one immediate AND, and
uses the immediate planner's canonical integer representation when emitting
constants. This removes runtime masks and extensions while preserving signed
narrow values and the one-bit representation of booleans.

The Snappy source's generated native code shrank from 217,388 to 208,801 bytes.
Disassembly and native images are preserved in the local result directories.

## Interleaved before/after comparison

Existing native executables were alternated, reversing order each round,
with one discarded warmup. Every execution acquired `C:\p\benchmark` and
released it before the next execution. Histogram used 100 measured batches;
Snappy used 10. These runs use the default input and repetition counts.
All outputs passed the existing independent oracles.

| Workload | Before, minimum us/op | After, minimum us/op | Time change |
| --- | ---: | ---: | ---: |
| Byte histogram | 730.613 | 660.038 | -9.7% |
| Snappy repetitive | 709.602 | 671.926 | -5.3% |
| Snappy mixed | 1248.626 | 1201.640 | -3.8% |
| Snappy random | 1011.173 | 1015.046 | +0.4% |

Snappy times are minimum paired compression-plus-decompression intervals.
The largest Snappy improvement is in decompression; random-input roundtrip
time is approximately unchanged. These are best-observed times on this
machine, not a guarantee of improvement on every workload. Checked byte-copy
loops and repeated metadata loads remain substantial gaps against the ASM
reference.

## Default four-backend table

This separate complete suite uses the fixed defaults in
[`benchmarks/TIMING.md`](../benchmarks/TIMING.md). All times are minimum
microseconds per operation. Dot uses 1,048,576 pairs. Slowdown is
`(native / assembly - 1) * 100`, sorted worst first.

| Benchmark | Assembly | Hand C | Nifty to C | Nifty native | Native slower than ASM |
| --- | ---: | ---: | ---: | ---: | ---: |
| Snappy random | 19.1 | 18.4 | 414.1 | 1012.0 | +5193.1% |
| Snappy repetitive | 54.0 | 47.4 | 434.9 | 665.5 | +1132.5% |
| Dot product | 77.6 | 396.7 | 448.8 | 580.8 | +648.5% |
| Snappy mixed | 225.6 | 235.5 | 819.9 | 1200.1 | +432.0% |
| JSON tree | 402.9 | 437.3 | 495.4 | 1281.1 | +217.9% |
| Byte histogram | 249.8 | 458.9 | 458.6 | 658.9 | +163.8% |
| JSON document | 145.8 | 169.5 | 171.2 | 284.6 | +95.1% |
| Path filling | 47.6 | 112.7 | 37.9 | 67.8 | +42.4% |
| Indexed chain | 170.8 | 171.4 | 170.4 | 184.8 | +8.2% |
| Raytracing | 948.5 | 1602.2 | 2257.3 | 980.9 | +3.4% |

ASM includes GCC -O3-derived application cores, manual path-fill tuning, and
handwritten kernels. Both C columns use the existing -O2 configuration.
See [assembly provenance](../benchmarks/AMD64_ASM.md).

## Validation and artifacts

- `tests/test_amdimmediates.nim`: 319,200 arithmetic/comparison checks,
  including narrow signed/unsigned constants, booleans, and retained inputs.
- `tests/test_amdshifts.nim`: 7,680 constant/variable shift cases.
- `tests/test_irloadpacks.nim`: exact-width byte-load packing and native
  execution checks (platform-specific guard-page checks where supported).
- `tests/test_snappy.py --backend amd64`: 4,013 decode vectors and 70
  independent round trips in each of `none` and `speed` modes.
- Complete default benchmark suite: all independent correctness checks passed.

Raw local data under `benchmarks/output/`:

- `astra-ranges-before/`: frozen baseline compiler results and Snappy image.
- `astra-normalization-after/`: final suite, source snapshots, executables,
  `suite.json`, `performance-table.md`, and Snappy disassembly.
- `astra-normalization-after-paired.json`: interleaved Snappy samples.
- `astra-normalization-histogram-paired.json`: interleaved histogram samples.

The earlier integer-range-folding experiment was rejected after interleaved
Snappy runs showed a regression; its source and measurements remain only in
ignored local experiment directories.

Reproduce the default table's measurements with:

```text
python benchmarks/run_all.py --output benchmarks/output/astra-normalization-after
```
