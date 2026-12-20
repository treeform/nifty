# Benchmark comparison

The current dot default is **1,048,576 pairs (4 MiB total input)**. See the
[current kernel measurements](KERNELS.md) and [timing contract](TIMING.md).
The tables below preserve their original input sizes and compiler revisions.

## Historical larger dot input, December 20, 2026

This run used **16,777,216 pairs (64 MiB total input)**, 256 times the data in
the preceding full-suite table. Each timed run computes one dot product;
the reported value is the minimum of 100 measured runs. All other workload
defaults remain as recorded in the complete AMD64 table below.

Same Ryzen 9 5900X, Nifty compiler `a392731`, and GCC 11.1.0 `-O2`.
These four cells were freshly measured; microseconds per operation:

| Workload | AMD64 ASM | Hand C | Nifty C | Native Nifty AMD64 |
| --- | ---: | ---: | ---: | ---: |
| Dot product (16,777,216 pairs) | 2724.400 | 6539.000 | 7232.700 | 17764.500 |

Every result passed the independent Python oracle. Assembly now periodically
widens its partial sums to int64, avoiding overflow on the larger input.
The four-way dot runner took 34.43 seconds including builds and validation;
the full suite was not remeasured. This is a larger working set with different
cache and memory behavior, so it is not a speedup/regression comparison with
the old small dot row. Details: [kernel contract](KERNELS.md). Raw artifacts:
`benchmarks/output/dot-16m-fixed/`.

## Complete AMD64 references, December 20, 2026

Windows AMD64, Ryzen 9 5900X; Nifty rebuilt from `a392731`, MinGW-w64
GCC 11.1.0. Microseconds per operation, minimum timed batch divided by its
fixed repetition count. All columns were measured together in one sequential
suite, with the sizes and sample counts in [TIMING.md](TIMING.md).

The five new application assembly cores are frozen GCC `-O3` output;
path filling also has handwritten grouped span and SSE2 digest loops.
The three small kernels retain their handwritten AMD64 assembly. Hand C
and Nifty C use `-O2`. See [AMD64 provenance and validation](AMD64_ASM.md).

| Workload | AMD64 ASM | Hand C | Nifty C | Native Nifty AMD64 |
| --- | ---: | ---: | ---: | ---: |
| Raytracing (64x64) | 967.775 | 1632.537 | 2303.850 | 969.388 |
| JSON tree (128 records) | 408.540 | 429.710 | 505.460 | 1337.830 |
| JSON document (128 records) | 146.331 | 173.850 | 173.084 | 293.597 |
| Path filling (128x128) | 47.591 | 112.672 | 38.050 | 81.381 |
| Snappy mixed (256 KiB) | 224.649 | 234.298 | 815.090 | 1317.185 |
| Snappy repetitive (256 KiB) | 53.589 | 46.930 | 432.163 | 774.212 |
| Snappy random (256 KiB) | 18.611 | 18.549 | 415.465 | 966.128 |
| Dot product (65,536 pairs) | 3.629 | 25.499 | 29.176 | 48.174 |
| Byte histogram (1 MiB) | 253.950 | 467.625 | 464.488 | 978.462 |
| Indexed chain (65,536 links) | 172.900 | 172.688 | 171.113 | 223.000 |

The complete suite took **83.35 seconds**, including compilation,
warmups, measured processes, validation, and reports; compiler construction
is excluded. All exact output checks passed. The separate Windows conformance
suite also passed guard-page, canary, allocation-failure, and Win64 ABI checks.

Assembly timings are now available for every row on this computer. They are
references for optimization, not a universal performance ceiling: Nifty C
still wins path filling, and Hand C wins repetitive Snappy. Snappy rows measure
paired compression plus decompression. The fixed batches contain 8 ray frames,
10 tree cycles, 32 document cycles or path fills, 100 Snappy roundtrips,
512 dot products, or 8 histogram/chain operations. Thus the small per-operation
numbers are derived from longer timed batches, not separate timers around each
operation. No calibration or timing-floor filtering occurs during normal runs.

Raw reports, build commands, input/assembly/compiler hashes, samples, PNGs,
and the combined `comparison.json` are saved locally in
`benchmarks/output/amd64-reference-final/`. The following historical tables
retain their original platform, workload sizes, compiler revisions, and statistics.

## Fixed scales, minimum timing, December 20, 2026

Windows AMD64, Ryzen 9 5900X; Nifty compiler `d02c7e6`, GCC `-O2`.
Microseconds per operation, using the minimum observed timed batch divided
by its fixed repetition count. Short workloads use 100 measured batches;
raytracing and JSON tree use 20; Snappy uses 10. See [fixed scales](TIMING.md).

| Workload | Hand ASM | Hand C | Nifty C | Nifty AMD64 |
| --- | ---: | ---: | ---: | ---: |
| Raytracing (64x64) | Unavailable | 1605.162 | 2261.338 | 1003.163 |
| JSON tree (128 records) | Unavailable | 416.260 | 492.680 | 1336.620 |
| Snappy mixed (256 KiB) | Unavailable | 233.290 | 798.675 | 1337.905 |
| JSON document (128 records) | Unavailable | 168.731 | 171.916 | 301.156 |
| Path filling (128x128) | Unavailable | 112.031 | 37.847 | 99.434 |
| Dot product (65,536 pairs) | 3.612 | 25.537 | 29.191 | 51.804 |
| Byte histogram (1 MiB) | 253.912 | 467.450 | 464.525 | 3007.875 |
| Indexed chain (65,536 links) | 173.450 | 174.088 | 173.375 | 223.900 |

All correctness checks passed. The application assembly references require
Apple ARM64, so their timings are absent here. The histogram input is now
1 MiB; it is not the same workload size as the initial 65,536-byte baseline.
The complete local suite, including all three Snappy inputs, took 76.95 seconds
including compilation and validation. Raw reports are saved locally under
`benchmarks/output/fixed-minimum-suite/`. Older tables below retain their
original median statistics, sizes, and platforms.

New workload rows: [arithmetic and memory kernels](KERNELS.md) add dot product,
byte histogram, and indexed-chain comparisons. Their fresh Windows AMD64
four-way baseline is documented separately from the historical ARM64 tables
below; timings from different machines must not be pooled.

## Nifty C and ARM64 refresh, November 30, 2026

Rebuilt Nifty from `c15e30f` and reran both Nifty columns on the Apple M4 Pro
with Apple Clang 21. Median milliseconds; lower is better. Hand ASM and
Hand C retain the latest saved measurements, including the refreshed
JSON document assembly; they were not rerun in this comparison. These
are newer reference measurements than the earlier `127c073` table.

| Workload | Hand ASM | Hand C | Nifty C | Nifty ARM64 |
| --- | ---: | ---: | ---: | ---: |
| Raytrace | 6.1992 | 7.5985 | 7.4568 | 6.5857 |
| JSON tree | 0.1297 | 0.1637 | 0.5987 | 3.3675 |
| Snappy | 0.2155 | 0.2334 | 0.3341 | 0.8339 |
| JSON document | 0.0667 | 0.1112 | 0.0648 | 0.1054 |
| Path filling | 0.0367 | 0.1506 | 0.0423 | 0.0604 |

Benchmarks ran sequentially with rotating C/ARM64 execution order and one
warmup per variant. Raytrace uses 256×256 pixels and 20 frames per process;
JSON tree uses 128 records and 100 complete cycles; Snappy uses 256 KiB
mixed input and 100 compression-plus-decompression pairs; path filling
uses 128×128 pixels and 256 fills across sixteen phases. Those four use
seven measured processes. JSON document uses 128 records, 1,000 complete
cycles per process, and fifteen measured processes. Nifty uses `speed`
optimization and C uses `-O2` with the existing benchmark flags.

All output checks passed: raytrace RGB agreement and small golden images,
JSON checksums, exact Snappy decoding, and path-fill coverage in every
phase. Comparing against retained baselines does not control for machine
conditions between runs; small timing differences should not be treated
as established speedups.

Raw reports, generated images, source/executable hashes, and the combined
per-cell provenance are saved under
`benchmarks/output/nifty-backends-c15e30f-20261130/`, including
`comparison.json`. Reproduce sequentially:

```sh
nim c -d:release -o:nifty src/nifty.nim
python3 benchmarks/run.py --backend c,arm64 --size 256 --repeat 20 --samples 7 --check --output benchmarks/output/nifty-backends-c15e30f-20261130/raytrace
python3 benchmarks/run_json_tree.py --backend c,arm64 --records 128 --repeat 100 --samples 7 --output benchmarks/output/nifty-backends-c15e30f-20261130/json-tree
python3 benchmarks/run_snappy.py --backend c,arm64 --size 262144 --repeat 100 --samples 7 --output benchmarks/output/nifty-backends-c15e30f-20261130/snappy
python3 benchmarks/run_json.py --backend c,arm64 --records 128 --repeat 1000 --samples 15 --output benchmarks/output/nifty-backends-c15e30f-20261130/json-document
python3 benchmarks/run_path_fill.py --backend c,arm64 --size 128 --repeat 256 --samples 7 --output benchmarks/output/nifty-backends-c15e30f-20261130/path-fill
```

## JSON Hand ASM refreshed from Nifty C, November 30, 2026

Apple M4 Pro, Apple Clang 21, Nifty source/compiler revision `9d276e1`.
Median milliseconds; lower is better. All four JSON document entries were
freshly measured with fifteen samples, one warmup, rotating execution order,
128 records, and 1,000 complete cycles per process. The other four rows are
retained from the preceding study below, not remeasured in this refresh.

| Workload | Hand ASM | Hand C | Nifty C | Nifty ARM64 |
| --- | ---: | ---: | ---: | ---: |
| Raytrace | 6.199 | 7.598 | 7.674 | **6.732** |
| JSON tree | 0.130 | 0.164 | 0.577 | 3.418 |
| Snappy | 0.215 | 0.233 | 0.393 | 0.964 |
| JSON document | **0.066694** | 0.111161 | 0.067216 | **0.106139** |
| Path filling | 0.037 | 0.151 | 0.043 | **0.062** |

JSON document Hand ASM now freezes Clang `-O2` output from Nifty's faster
generated C parser and digest, with an ABI adapter for the existing C
driver. It takes 40.0% less time than Hand C in this run and is effectively
tied with Nifty C. The persisted assembly has no manual instruction edits;
the gain comes from adopting the newer implementation. Hand C, benchmark
input, exact checksum, and full parse/consume/cleanup timing are unchanged.

A separate fifteen-round alternating comparison measured the previous
Hand ASM at 0.070982 ms and the replacement at 0.065686 ms: 7.5% less time,
with the replacement faster in all fifteen rounds. Raw reports, snapshots,
commands, hashes, and samples are in
`benchmarks/output/json-hand-asm-nifty-c-20261130/final/` and
`benchmarks/output/json-hand-asm-nifty-c-20261130/previous-vs-new.json`.

The frozen C snapshot reproduces from the recorded Nifty sources. Local
validation passed 657 Python-oracle cases, 21,971 comparisons with two C
references, guarded memory and ABI checks, 2,286 parse allocation failures,
317 digest allocation failures, sanitizers, and runner checks. See
[JSON document Hand ASM](JSON_DOCUMENT_HAND_ASM.md) for provenance and
reproduction commands.

## JSON-focused native follow-up, November 30, 2026

Apple M4 Pro, Apple Clang 21, Nifty revision `07e6223` in `speed` mode.
Median milliseconds; lower is better. Both C entries use `-O2`.
All four implementations were freshly measured with rotating execution order
and one warmup. Hand C and Hand ASM sources and flags are unchanged.

| Workload | Hand ASM | Hand C | Nifty C | Nifty ARM64 |
| --- | ---: | ---: | ---: | ---: |
| Raytrace | 6.199 | 7.598 | 7.674 | **6.732** |
| JSON tree | 0.130 | 0.164 | 0.577 | 3.418 |
| Snappy | 0.215 | 0.233 | 0.393 | 0.964 |
| JSON document | 0.074 | 0.112 | 0.068 | **0.108** |
| Path filling | 0.037 | 0.151 | 0.043 | **0.062** |

ARM64 beats Hand C on three workloads in this run. JSON document uses
fifteen measured processes with 1,000 complete parse/consume/cleanup cycles
per process. Its exact medians are 0.107668 ms for ARM64 and 0.112254 ms
for Hand C: 4.1% less time, with ARM64 ahead in all fifteen paired rounds.
Nifty C remains faster than ARM64. The other four workloads retain seven
samples and the workload sizes and repetitions documented below.

A separate fifteen-sample confirmation crossed the original compiler and
sources (`41ac6af`) with the final versions. Every cycle used the same
128 records and exact checksum:

| Compiler | Sources | JSON document (ms) |
| --- | --- | ---: |
| Original ARM64 | Original | 0.183160 |
| Updated ARM64 | Original | 0.150074 |
| Original ARM64 | Updated | 0.149410 |
| Updated ARM64 | Updated | 0.122277 |
| Hand C | Unchanged | 0.122823 |

That run attributes about 18% less time to compiler changes alone and 33%
to the combined changes. Its Hand C comparison is nearly tied by overall
medians; ARM64 won eleven of fifteen paired rounds, with a median paired
speedup of 1.034×. The JSON lead is small and varies between runs; the
4.1% result is not a claim of a universal advantage.

The compiler improvements cover stack spills, register availability,
immediate instructions, unsigned loads, and append-result handling. Parser
and exact digest improvements contribute too. The document representation,
input, checksum, allocation behavior, and full timed workload are preserved.
See [the ten-lane study](JSON_ARM64_OPTIMIZATION.md) for details and rejected
experiments. Local native, WASM, interpreter, sanitizer, and focused checks
passed; benchmark output checks passed in every measured process.

Raw reports are under `benchmarks/output/json-arm64-20261130/final/` and
`benchmarks/output/json-arm64-20261130/confirmation/`. Reproduce the primary
JSON comparison on an otherwise idle machine:

```sh
python3 benchmarks/run_json.py --backend hand-asm,hand-c,c,arm64 --records 128 --repeat 1000 --samples 15 --output benchmarks/output/json-arm64-20261130/final/json-document
```

## Optimized native comparison, November 30, 2026

Apple M4 Pro, Apple Clang 21. Median milliseconds; lower is better.
Seven measured processes follow one warmup, with rotating backend order.
Nifty uses revision `127c073` in `speed` mode; both C entries use `-O2`.
Hand C and Hand ASM sources and flags are unchanged from the table below.

| Workload | Hand ASM | Hand C | Nifty C | Nifty ARM64 |
| --- | ---: | ---: | ---: | ---: |
| Raytrace | 5.996 | 7.298 | 7.484 | **7.122** |
| JSON tree | 0.119 | 0.153 | 0.546 | 3.214 |
| Snappy | 0.161 | 0.177 | 0.337 | 0.978 |
| JSON document | 0.071 | 0.109 | 0.079 | 0.165 |
| Path filling | 0.035 | 0.144 | 0.041 | **0.079** |

ARM64 beats Hand C on raytrace by 2.4% and path filling by 45.3% in
elapsed time (1.02× and 1.83× speedups). Raytrace benefits from compiler
changes with unchanged benchmark source. Path filling combines a source
improvement—grouping coverage updates by pixel—with better register
allocation. JSON and Snappy improve but remain behind Hand C.
See the [ten-lane optimization study](ARM64_OPTIMIZATION.md) for scope,
implementation commits, rejected candidates, and validation.

The same workload sizes and timing boundaries are retained: raytrace uses
256×256 pixels and 20 frames per process; both JSON workloads use 128
records and 100 parse/consume/cleanup cycles; Snappy uses 256 KiB mixed
input and 100 compression/decompression pairs; path filling uses 128×128
pixels, 4×4 sampling, and 256 fills across sixteen translation phases.
Every measured process passes its correctness checks.

A separate raytrace confirmation used fifteen measured processes with
100 frames per process, rotating Hand C and ARM64 order. Medians were
7.338 ms for Hand C and 7.111 ms for ARM64; ARM64 was faster in all fifteen
paired rounds. The median paired speedup was 1.024×. These longer samples
confirm the small lead; they do not replace the seven-sample table.

Raw reports, source and executable hashes, commands, and individual samples
are saved under `benchmarks/output/arm64-wins-20261130/final/` and
`benchmarks/output/arm64-wins-20261130/ray-confirmation/`. Run the commands
sequentially without other builds or tests running:

```sh
python3 benchmarks/run.py --backend hand-asm,hand-c,c,arm64 --size 256 --repeat 20 --samples 7 --check --output benchmarks/output/arm64-wins-20261130/final/raytrace
python3 benchmarks/run_json_tree.py --backend hand-asm,hand-c,c,arm64 --records 128 --repeat 100 --samples 7 --output benchmarks/output/arm64-wins-20261130/final/json-tree
python3 benchmarks/run_snappy.py --backend hand-asm,hand-c,c,arm64 --size 262144 --repeat 100 --samples 7 --output benchmarks/output/arm64-wins-20261130/final/snappy
python3 benchmarks/run_json.py --backend hand-asm,hand-c,c,arm64 --records 128 --repeat 100 --samples 7 --output benchmarks/output/arm64-wins-20261130/final/json-document
python3 benchmarks/run_path_fill.py --backend hand-asm,hand-c,c,arm64 --size 128 --repeat 256 --samples 7 --output benchmarks/output/arm64-wins-20261130/final/path-fill
python3 benchmarks/run.py --backend hand-c,arm64 --size 256 --repeat 100 --samples 15 --check --output benchmarks/output/arm64-wins-20261130/ray-confirmation
```

## Before optimization, November 30, 2026

Apple M4 Pro, Apple Clang 21. Median milliseconds; lower is better.
Seven measured processes follow one warmup, with rotating backend order.
Nifty uses revision `375ec61` in `speed` mode; both C entries use `-O2`.

| Workload | Hand ASM | Hand C | Nifty C | Nifty ARM64 |
| --- | ---: | ---: | ---: | ---: |
| Raytrace | 6.133 | 7.586 | 7.596 | 7.904 |
| JSON tree | 0.126 | 0.162 | 0.566 | 3.340 |
| Snappy | 0.200 | 0.210 | 0.489 | 1.558 |
| JSON document | 0.072 | 0.111 | 0.101 | 0.243 |
| Path filling | 0.035 | 0.145 | 0.143 | 0.248 |

The first three rows retain the earlier investigation run on the same
revision. The last two were measured together with the new Hand ASM cores.
Raytrace uses 256 by 256 pixels and 20 frames per process. Both JSON
workloads use 128 records and 100 complete parse/consume/cleanup cycles.
Snappy uses 256 KiB mixed input and 100 compression/decompression pairs.
Path filling uses 128 by 128 pixels, 4x4 coverage sampling, and 256 fills.
Every measured process passes the workload's correctness checks.

Hand ASM is persisted Clang output with focused manual ARM64 edits, linked
to the same C driver as Hand C. The new cores preserve the untuned assembly
and provenance manifests. See [JSON document](JSON_DOCUMENT_HAND_ASM.md)
and [path filling](PATH_FILL_HAND_ASM.md) for the edits and validation.
JSON document tuning batches ASCII appends and checksum bytes. Path filling
groups subpixel updates and vectorizes the weighted checksum. Hand C keeps
its original implementation, including compile-time path dimensions.

Raw reports are under `benchmarks/output/investigation-375ec61-20261130/`
for the first three rows and `benchmarks/output/hand-asm-additions-20261130/`
for the last two. A separate nine-sample rotated comparison against the
untouched Clang listings is saved in the latter directory's
`screen/comparison.json`: JSON document fell from 0.108702 to 0.071274 ms,
and path filling from 0.151309 to 0.036135 ms. That screening used 1,000
JSON cycles and 512 fills per process; it is distinct from the table above.

```sh
python3 benchmarks/run_json.py --backend hand-asm,hand-c,c,arm64 --records 128 --repeat 100 --samples 7 --output benchmarks/output/hand-asm-additions-20261130/json-document
python3 benchmarks/run_path_fill.py --backend hand-asm,hand-c,c,arm64 --size 128 --repeat 256 --samples 7 --output benchmarks/output/hand-asm-additions-20261130/path-fill
```

## Historical full backend comparison, November 14, 2026

Apple M4 Pro, macOS 15.1, November 14, 2026. Median milliseconds;
lower is better. Each column measures the same work across implementations.

| Implementation | raytrace | JSON | snappy |
| --- | ---: | ---: | ---: |
| Hand ASM | 6.263 | 0.190 | 0.192 |
| Hand C | 6.760 | 0.252 | 0.211 |
| Nifty C backend | 7.321 | 1.237 | 0.522 |
| ARM64 backend | 7.468 | 3.801 | 1.672 |
| AMD64 via Rosetta | 10.839 | 6.331 | 1.681 |
| WASM64 (Wasmtime) | 43.691 | 8.223 | 15.214 |
| Interpreter (IR) | 543.807 | 21.670 | 148.047 |

Only the interpreter row was measured for this update. The first five rows
retain their measurements from commit `7bb1cbf`. The WASM row retains its
measurement from the union branch combined with the memory64 backend from
`main` at `fd5a79c`. Hand ASM runs on ARM64. Hand C is compiled
with Clang `-O2`; Nifty uses its normal C flags and native `speed` mode.
AMD64 runs through Rosetta. WASM64 runs in native ARM64 Wasmtime 49.0.0
with memory64 enabled. Its engine compilation and process startup are
outside the guest timers; first-use work inside each timer remains included.
The interpreter runs on ARM64 and executes the same optimized typed IR
directly, with libffi for foreign calls. Source checking, optimization,
and interpreter preparation occur before the guest timers in each fresh
process. No program executable or separate bytecode is generated.
All rows use one warmup process before the seven measured processes.

- Raytrace: 256 by 256 pixels, seven processes with twenty frames each.
- JSON: 128 records (26,753 bytes), seven processes with one hundred
  parse/consume/cleanup cycles each.
- Snappy: 256 KiB mixed fixture, seven processes with one hundred paired
  compression/decompression operations each. Buffers are retained.

Snappy uses the median of process means of paired operation sums, not
separately calculated compression and decompression medians. Input
creation and byte verification remain untimed. All seven implementations
produce identical compressed bytes and restore the complete input.

The raw local reports are `benchmarks/output/results.json`,
`benchmarks/output/json/results.json`, and
`benchmarks/output/snappy-hand/results.json`. These output directories
are ignored by Git. The new WASM reports are
`benchmarks/output/wasm-raytrace/results.json`,
`benchmarks/output/wasm-json/results.json`, and
`benchmarks/output/wasm-snappy/results.json`. The runners retain commands, source snapshots,
hashes, architecture, and raw timings in each report directory.
The interpreter reports are `benchmarks/output/interp-raytrace/results.json`,
`benchmarks/output/interp-json/results.json`, and
`benchmarks/output/interp-snappy/results.json`. Their outputs match the
previous pixel hash, JSON tree checksum, and compressed byte hashes.

See [raytrace](RAY_HAND_ASM.md), [JSON](HAND_ASM.md), and
[Snappy](SNAPPY_HAND_ASM.md) for implementation and validation details.

Reproduce the WASM row without rerunning the other implementations:

```sh
python3 benchmarks/run.py --backend wasm64 --size 256 --samples 7 --repeat 20 --check --output benchmarks/output/wasm-raytrace
python3 benchmarks/run_json_tree.py --backend wasm64 --records 128 --samples 7 --repeat 100 --output benchmarks/output/wasm-json
python3 benchmarks/run_snappy.py --backend wasm64 --size 262144 --samples 7 --repeat 100 --output benchmarks/output/wasm-snappy
```

The WASM integration passed 568 checks across Node and Wasmtime in both
optimization modes, including JSON/Snappy example parity and recursive
union ownership. Native parity passed 819 cases per optimization mode;
276 C golden/integration checks passed with memory sanitizers enabled.

Reproduce the interpreter row without rerunning other implementations:

```sh
python3 benchmarks/run.py --backend interp --size 256 --samples 7 --repeat 20 --check --timeout 3600 --output benchmarks/output/interp-raytrace
python3 benchmarks/run_json_tree.py --backend interp --records 128 --samples 7 --repeat 100 --timeout 3600 --output benchmarks/output/interp-json
python3 benchmarks/run_snappy.py --backend interp --size 262144 --samples 7 --repeat 100 --timeout 3600 --output benchmarks/output/interp-snappy
```

The interpreter passed 562 conformance checks on ARM64 and 562 under Rosetta,
each covering both optimization modes. Direct IR tests passed with memory
and undefined-behavior sanitizers. FFI tests exercised scalar types and mixed
register/stack arguments on both architectures. Native parity remained green
at 819 checks per optimization mode after the shared runtime changes.
