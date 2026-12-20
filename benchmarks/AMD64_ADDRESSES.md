# AMD64 address selection, products, loads, and loop layout

Follow-up to [immediate operands](AMD64_IMMEDIATES.md), using compiler
`26fac1d` as the baseline. All changes are general AMD64 code generation;
there are no benchmark-name, input-size, or algorithm special cases.

These measurements retain their original dot sizes. The default has since
changed to 1,048,576 pairs; see [current kernel results](KERNELS.md).

## Current fixed-scale measurements, December 20, 2026

These final runs use benchmark revision `0435719`, including the 16,777,216-pair
dot product, 1,048,576-byte histogram, and Windows AMD64 assembly references.
The other benchmark thread had finished; no other benchmark jobs were running
when these runs began. Before and after suites ran sequentially, without this
task's builds or correctness tests running alongside measurements.

Windows 11, AMD Ryzen 9 5900X, release-built Nifty with `--opt:speed`, MinGW-w64
GCC 11.1.0. All sizes, repetition counts, sample counts, and the one discarded
warmup use the defaults in [TIMING.md](TIMING.md). Both compilers built matching
Nifty source snapshots; the audit checks source hashes, input hashes, and
configuration equality. Every sample passed the existing independent oracle.

Values are **minimum timed batch divided by its fixed operation count**, in
microseconds per operation, not typical latency. Snappy uses the minimum
paired compression/decompression sum. C and assembly columns are from the
after suite; both were also measured in the before suite. Variant order rotates
within each suite, but the two compiler suites themselves are sequential.

| Workload | AMD64 before | AMD64 after | Less time | Nifty C | Hand C | ASM reference |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Raytracing | 954.900 | 965.500 | -1.1% | 2253.000 | 1591.000 | 940.237 |
| JSON document | 281.825 | 269.009 | 4.5% | 167.725 | 167.537 | 140.825 |
| JSON tree | 1300.580 | 1285.490 | 1.2% | 487.130 | 422.620 | 407.290 |
| Path fill | 80.575 | 74.431 | 7.6% | 37.644 | 111.375 | 47.112 |
| Snappy repetitive | 754.937 | 687.950 | 8.9% | 419.631 | 46.068 | 52.349 |
| Snappy mixed | 1288.478 | 1204.539 | 6.5% | 794.255 | 232.058 | 218.874 |
| Snappy random | 940.839 | 970.161 | -3.1% | 404.125 | 17.912 | 17.624 |
| Dot product, 16,777,216 pairs | 17597.100 | 14278.700 | 18.9% | 7142.100 | 6410.900 | 2768.700 |
| Histogram, 1,048,576 bytes | 956.350 | 754.888 | 21.1% | 455.887 | 457.212 | 248.900 |
| Dependent indexed loads | 219.238 | 189.762 | 13.4% | 169.750 | 171.838 | 170.213 |

The new ASM application references are mostly frozen GCC `-O3` output; path
filling additionally has handwritten loops, and the three kernels are
handwritten. See [assembly provenance](AMD64_ASM.md). The label does not imply
that every reference was handwritten or that it wins every workload.

Raytracing and random Snappy regress. A separate alternating replay of the same
native binaries confirms both: raytracing takes about 1.9% longer by median
paired ratio and wins only 4/20 rounds; random Snappy takes about 3.4% longer
and wins 0/10. Repetitive and mixed Snappy improve in that replay, winning 8/10
and 10/10 rounds respectively. Each replay uses the public fixed batch size
and sample count, revalidates outputs, and checks executable hashes. The small
JSON-tree difference is not treated as an established gain. The retained
change trades these regressions for the larger reductions above.

Reproduction from the worktree, with the baseline compiler retained locally:

```text
python benchmarks/run_all.py --compiler benchmarks/output/amd64-addresses/before.exe --output benchmarks/output/amd64-addresses/latest-before
python benchmarks/run_all.py --compiler nifty.exe --output benchmarks/output/amd64-addresses/latest-after
python benchmarks/output/amd64-addresses/summarize_latest.py
python benchmarks/output/amd64-addresses/paired_fixed.py
```

The suites took 102.2 and 101.4 seconds including benchmark builds, warmups,
execution, and validation; these totals are not compiler-speed measurements.
Raw reports and source/binary hashes are in `latest-before/` and `latest-after/`.
`latest-audit.json` records the matching-source audit; `paired-latest.json`
contains the alternating ray/Snappy measurements. All are under
`benchmarks/output/amd64-addresses/`. The intermediate `fixed-before/` and
`fixed-after/` runs used the superseded `a392731` benchmark revision and are
not the final comparison.

## Changes

- Form stack, global, field, and indexed addresses with `LEA` directly in the
  allocated result register. The old path copied the base and index through
  scratch registers, added them, and copied the result again. Signed 32-bit
  displacement limits are checked; larger offsets retain the existing path.
  Field displacement addition preserves modulo-64-bit address arithmetic.
- Replace integer multiplication by a canonical power-of-two literal with an
  immediate shift, on either operand side. Multiplication by one is a copy.
  Narrow results still normalize to their declared width. Zero, other factors,
  and canonical negative narrow factors retain the ordinary multiplication.
  The existing use-count planner removes a literal's register or spill slot
  only when all active uses consume immediates.
- Load signed 8-, 16-, and 32-bit values with `MOVSX`/`MOVSXD` directly from
  memory, replacing a zero-extending load followed by register sign extension.
  Each load accesses exactly its original width. Unsigned and Boolean load
  handling is unchanged.
- Align backward-edge block targets and function entries to 32 bytes. Padding
  precedes the label, so loop backedges skip it. Fallthrough padding uses
  multi-byte NOPs. Cached functions retain the same alignment when relocated,
  and direct-call displacements are patched against the aligned offsets.

Address selection does not fold producers across instructions or extend any
SSA value's lifetime. In particular, combining a scaled index into a memory
operand remains future work; doing that safely also requires updating register
allocation's view of the consumed operands.

## Experiments and regressions

The first seven-round screens tested address selection and power-of-two
products separately. Neither was a universal improvement: address selection
helped repetitive/mixed Snappy but slowed its random input; products helped
indexed loads but slowed repetitive Snappy by about 8%.

Combining the changes improved histogram and repetitive/mixed Snappy, but
slowed dot product by about 24%. Inspection of the inlined dot-product loop
found that its comparison crossed a 32-byte boundary after instruction sizes
changed. Adding loop alignment reduced that regression to about 1% in the
next screen. This is evidence of layout sensitivity, not proof of a particular
hardware bottleneck. Direct signed loads then made dot product about 12%
faster than the original compiler in the fifteen-round comparison.

The final diagnostic comparison used two warmups and fifteen measured fresh
processes per variant, rotating variant order each round. Both compilers built
identical source snapshots from `26fac1d`; C and executable AMD64 assembly
references ran alongside them. All timings excluded startup, compilation,
input generation, and output validation. The original runners' independent
oracles checked every result and Snappy's compressed-byte identity.

Median microseconds per operation at the **original diagnostic scales**:

These screens preceded coordination with the other benchmark thread and may
include contention. They document candidate selection; final performance
claims use the latest fixed-scale runs recorded separately below.

| Workload | Before | After | Less time | Faster paired rounds |
| --- | ---: | ---: | ---: | ---: |
| Path fill | 86.308 | 81.675 | 5.4% | 14/15 |
| JSON document | 298.118 | 276.741 | 7.2% | 14/15 |
| Dot product | 49.831 | 43.846 | 12.0% | 15/15 |
| Histogram, 65,536 bytes | 64.045 | 47.902 | 25.2% | 15/15 |
| Dependent indexed loads | 223.328 | 197.413 | 11.6% | 15/15 |
| Snappy repetitive | 817.125 | 749.850 | 8.2% | 15/15 |
| Snappy mixed | 1399.595 | 1303.560 | 6.9% | 13/15 |
| Snappy random | 1020.520 | 1036.605 | -1.6% | 4/15 |

The random Snappy regression is retained explicitly: the optimization is not
a universal speedup. These diagnostic medians must not be substituted for
the current suite's minimum-batch results, especially its larger histogram.

Diagnostic configuration: path fill 128x128, 1,024 fills; JSON document 128
records, 500 cycles; kernels 65,536 elements, 128 repetitions; Snappy 256 KiB,
twenty individually timed compression/decompression pairs per process. The
old Snappy runner needed the existing Windows clock adapter in generated
source copies. The benchmark bodies and timing boundaries were unchanged.

Code-size reductions outweigh the alignment padding in these programs:
path fill's native image drops from 114,248 to 106,519 bytes; JSON document
from 292,429 to 279,276; dot product from 148,416 to 137,911.

Local diagnostic artifacts, including commands, hashes, raw samples, and
correctness evidence, are under `benchmarks/output/amd64-addresses/`:

```text
before.exe
apps-screen/comparison.json        # address selection only
kernels-screen/comparison.json
snappy-screen/comparison.json
apps-power2/comparison.json        # products only
kernels-power2/comparison.json
snappy-power2/comparison.json
apps-combined/comparison.json      # addresses and products
kernels-combined/comparison.json
snappy-combined/comparison.json
apps-aligned/comparison.json       # adds loop/function alignment
kernels-aligned/comparison.json
snappy-aligned/comparison.json
apps-final/comparison.json         # also selects signed memory loads
kernels-final/comparison.json
snappy-final/comparison.json
```

These directories are ignored by Git. Their local comparison scripts target
the benchmark sources and helper APIs at `26fac1d`. The newer fixed-scale
suite is recorded separately: `a392731` changed timing contracts and fixed
the raytracer's rejected channel conversion; `199c2dd` added Windows AMD64
application assembly references; `0435719` enlarged dot product to 16,777,216
pairs. None of those incoming commits changed compiler code.

## Correctness validation

The retained implementation passed locally on Windows AMD64:

- 319,200 arithmetic/comparison outputs in each allocation mode, including
  every power-of-two factor, both operand orders, canonical narrow values,
  zero/non-power fallbacks, retained shared constants, and signed loads.
- 34,560 address-encoding cases and 2,080 IR address outputs in each mode.
  These exercise low/high registers, destination aliases, RSP/RBP/R12/R13
  addressing exceptions, signed displacement boundaries, 64-bit wrapping,
  large-displacement fallbacks, globals, stack slots, and register pressure.
- All 32 padding lengths, encoded backward targets, cold and warm function
  caches, relocation after changing another function, and patched direct calls,
  with allocation enabled and with forced spills.
- 7,680 shift checks in each mode; 76,818 constant-division/remainder and
  multiply-high checks; 188,480 memory cases; native IR and host-ABI tests.
- 923 regression checks in each of `--opt:none` and `--opt:speed`, with zero
  failures. Each run inspected 150 native executables and 150 ARM64 cross-target
  images and recorded 27 platform skips. ARM64 execution was not tested.
- A Linux AMD64 static compiler check. Linux execution was not tested.

The new coverage is in `tests/test_amdaddresses.nim` and
`tests/test_amdcodealign.nim`; `tests/test_amdimmediates.nim` now covers the
complete power-of-two range and signed memory-load encodings. Forced-spill
runs use `-d:nimkeyNoIrAllocation`. Logs are under the diagnostic output
directory, including `native-none.log`, `native-speed.log`, and
`linux-check.log`. No CI results were required or monitored.

## Remaining gaps

Integer SIMD reduction remains the largest kernel gap. The handwritten dot
product uses SSE2 with benchmark-specific input bounds; a general compiler
implementation must preserve the full multiplication and accumulator widths.
The older diagnostic dot loop also retained by-value array copies and reloaded
spilled base pointers inside the loop. At the current 16M scale and one
repetition, the base pointers already stay in registers, but the array copies
remain. The [follow-up assembly comparison](AMD64_BORROWS.md) measures and
removes those copies. Scaled memory operands and loop-aware register allocation
remain targets. The histogram's language-level count guard must remain unless
proven redundant.

The new assembly references expose an additional large application gap in
random Snappy, shared by Nifty C and native Nifty. Both compression and
decompression contain literal-copy loops with per-byte checks. Recognizing
proven bulk copies is a concrete next target, distinct from overlapping match
expansion, which must preserve its forward-copy semantics. These measurements
alone do not establish how much of the gap comes from those loops.
