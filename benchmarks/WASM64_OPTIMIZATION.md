# WASM64 control flow and narrow loads

See the [SIMD dot product](#follow-up-on-signed-16-bit-reductions) and
[operand stack and guarded updates](#operand-stack-and-guarded-updates)
sections for subsequent optimizations and timings.

On December 31, 2026, we compared Nifty `b3b40ff` and `eee2965` on a
Ryzen 9 5900X running Windows AMD64 and Node.js 24.22.3. The compiler
changes affect WASM64 only. The workload sources and input sizes were
identical between builds.

## What changed

Previously, even a jump to the next block wrote a program counter and
returned to a dispatch loop. A tree of comparisons then located the next
block. Tight loops paid this cost on every trip through the loop.

The [WASM64 emitter](../src/nifty/backend/irwasms.nim) now plans nested
`block` and `loop` scopes in IR layout order. Adjacent edges fall through.
Other edges jump directly to labels, using `br_if` when the taken branch
has no arguments to copy. Values passed to a block are still assigned in
parallel. Functions with crossing loops or external jumps into a loop body
retain the dispatcher. Narrow integer loads now select the signed or
unsigned extending opcode directly. Boolean loads retain the low-bit mask.

## WASM64 execution

Times are **minimum µs per operation**. Speedup divides the old time by the
new time. Time saved measures the reduction from the old time. The last
column measures the extra time over assembly, sorted largest first.
All calculations use unrounded samples. Each of the eight WASM64 files
also shrank, by 3.4% to 7.6% including the embedded runtime.

| Workload | AMD64 ASM | WASM64 before | WASM64 after | Speedup | Time saved | WASM64 vs ASM |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Dot product (1,048,576 pairs) | 64.7 | 4,299.3 | 2,073.1 | 2.07× | 51.8% | +3,104.2% |
| Path filling | 10.0 | 823.5 | 225.6 | 3.65× | 72.6% | +2,146.1% |
| Byte histogram | 223.2 | 8,415.5 | 3,107.5 | 2.71× | 63.1% | +1,292.3% |
| JSON tree | 327.0 | 6,738.4 | 3,413.4 | 1.97× | 49.3% | +943.9% |
| Snappy repetitive | 35.5 | 697.9 | 263.6 | 2.65× | 62.2% | +642.3% |
| JSON document | 129.8 | 1,683.7 | 575.7 | 2.92× | 65.8% | +343.4% |
| Snappy random | 18.7 | 540.2 | 58.1 | 9.30× | 89.2% | +210.4% |
| Raytracing | 837.7 | 5,354.5 | 2,276.0 | 2.35× | 57.5% | +171.7% |
| Snappy mixed | 202.4 | 4,738.1 | 491.7 | 9.64× | 89.6% | +142.9% |
| Indexed chain | 168.1 | 424.0 | 227.3 | 1.87× | 46.4% | +35.2% |

## Default compiled references

[The standard suite](run_all.nim) ran separately on the same host with
`b3b40ff` and MinGW-w64 GCC 11.1.0. C builds used `-O2`. The
[AMD64 references](AMD64_ASM.md) include handwritten kernels and saved
compiler listings. Times are minimum µs per operation, sorted by the native
backend's extra time over assembly.

| Workload | AMD64 ASM | Hand C | Nifty → C | Nifty → AMD64 | Native vs ASM |
| --- | ---: | ---: | ---: | ---: | ---: |
| Dot product (1,048,576 pairs) | 64.7 | 387.2 | 435.9 | 441.6 | +582.5% |
| Path filling | 10.0 | 108.6 | 36.0 | 52.3 | +420.5% |
| Snappy random | 18.7 | 18.3 | 50.3 | 66.6 | +255.7% |
| Snappy repetitive | 35.5 | 46.6 | 64.0 | 91.1 | +156.5% |
| Snappy mixed | 202.4 | 237.3 | 440.1 | 516.2 | +155.1% |
| JSON tree | 327.0 | 408.2 | 484.8 | 804.0 | +145.9% |
| Byte histogram | 223.2 | 447.3 | 467.2 | 449.1 | +101.2% |
| JSON document | 129.8 | 164.8 | 174.5 | 238.8 | +84.0% |
| Raytracing | 837.7 | 1,584.4 | 2,607.8 | 1,369.0 | +63.4% |
| Indexed chain | 168.1 | 169.6 | 168.2 | 168.4 | +0.2% |

## Measurement details

- Both runs used the [default sizes, repetitions and sample counts](TIMING.md).
  Snappy sums compression and decompression from the same sample, divided
  by 100. Dot product processes 1,048,576 pairs per sample.
- A local Nim driver reused each suite's source configuration and output
  checks, including exact pixels, coverage masks, JSON checksums, Snappy
  decoding and kernel results. It used clock ID 1 for WASM64, built each
  variant with `--emit-wasm --opt:speed`, and ran each sample in a fresh
  `node tools/wasm/run.mjs` process. Each build and execution held the
  [shared lock](LOCKING.md) separately.
- Each variant had one discarded warmup. The order alternated between
  samples. Timers inside the workloads exclude process startup. Engine
  optimization during the timed interval can affect short runs.
- In a separate 10-sample comparison, repetitive Snappy took 173.5 µs with
  structured control flow alone and 263.0 µs with the additional conditional
  branches and extending loads. Disabling V8's baseline compiler with
  `--no-liftoff` gave 87.7 and 89.0 µs respectively. This suggests engine
  tiering contributes to the difference. These diagnostic runs are excluded
  from both tables.

## Remaining gaps at `eee2965`

The [dot product](KERNELS.md) used a scalar integer reduction in
WASM64. The assembly version uses packed SSE2 multiply-adds and sums with
bounds specific to the benchmark inputs. A general SIMD implementation
needs to preserve the language's integer semantics for all inputs.

The [assembly histogram](amd64/kernels_hand.S) uses four independent
counter banks to break dependencies between updates to the same bucket.
The Nifty loop updates a single array and checks the count on each step.
In [path filling](amd64/path_fill_hand.S), the reference uses SSE2 for
the weighted checksum, while Nifty still checks and sums coverage values
one pixel at a time.

## Follow-up on signed 16-bit reductions

On December 31, 2026, we compared `d717310` and `e7a5bd2` on the same
Ryzen 9 5900X using Node.js 24.22.3 and the procedure above. One discarded
warmup and 100 alternating measured samples per compiler gave the following
minimum times in µs for 1,048,576 signed pairs. The reference columns came
from a fresh run of the default suite with `d717310`.

| Workload | AMD64 ASM | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 after |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Dot product | 65.7 | 393.6 | 440.6 | 447.8 | 2,177.9 | 186.3 |

WASM64 was **11.69× faster** on this reduction. The [selector](../src/nifty/backend/irwasmdots.nim)
checks for a pure loop with two signed 16-bit loads, a two-byte stride,
a constant bound and a 64-bit sum. The emitter processes eight pairs per
vector, unrolls by four when the vector count permits, and runs the original
loop for any remaining pairs. Shared memory and volatile loads stay scalar.

A pair of signed products can sum to 2,147,483,648, one more than the largest
signed 32-bit integer. Biasing each packed sum by 2,147,418,112 modulo 2³²
puts every possible result in the unsigned 32-bit range. The emitter widens
these values to 64 bits and removes the accumulated bias once at the end.
This supports the full input range without assuming the benchmark's small
values. The [selector tests](../tests/test_irwasm.nim) cover both extremes,
separate arrays and offsets, nonzero seeds, unrolled groups and scalar tails.

The dot module grew by 597 bytes. Comparing function bodies showed that
only the standalone reduction and its inlined copy changed. The histogram
and chain modules also contain the unused standalone reduction. Their hot
loops stayed identical. The other benchmark modules were byte-identical.

## Operand stack and guarded updates

The [WASM64 emitter](../src/nifty/backend/irwasms.nim) now keeps a
single-use intermediate on the operand stack when its consumer can use
it directly in the same basic block. Each value still gets computed at
its original position. A commutative integer operation can take its
right operand from the stack first. Floating-point operand order stays
unchanged. Uses on branches, return paths and argument transfers count
when deciding whether a local can be omitted.

Small loops with a signed 64-bit counter, a constant upper bound and a
conditional update can process eight iterations per loop test. A group
starts only when all eight indices are in range. Each update checks its
own condition and observes every earlier write, including repeated hits
on one histogram bucket. The original loop handles the tail. This pass
leaves shared memory, volatile accesses and calls alone.

We compared the compiler at `eb0ba3c` with these changes on the same
Windows AMD64 machine with Node.js 24.22.3, following the
[measurement procedure](#measurement-details).
The [default batch counts](TIMING.md) apply to both compilers. Each cell
is the minimum time in µs per operation. The final columns show the new
WASM64 time relative to AMD64 assembly and to the previous WASM64 time,
with negative changes indicating less time.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Path filling | 10.3 | 111.1 | 36.7 | 54.4 | 230.5 | 179.9 | +1,648.6% | -21.9% |
| Byte histogram | 228.3 | 456.5 | 477.5 | 458.9 | 3,294.1 | 2,400.4 | +951.3% | -27.1% |
| JSON tree | 374.8 | 447.8 | 567.7 | 1,008.9 | 3,338.1 | 2,995.5 | +699.2% | -10.3% |
| Snappy repetitive | 35.6 | 46.9 | 64.4 | 91.2 | 275.8 | 255.5 | +617.1% | -7.4% |
| JSON document | 141.9 | 176.4 | 204.8 | 258.2 | 586.7 | 515.7 | +263.4% | -12.1% |
| Snappy random | 19.0 | 18.9 | 50.3 | 67.2 | 59.9 | 59.5 | +213.2% | -0.7% |
| Snappy mixed | 202.0 | 238.0 | 445.1 | 531.5 | 519.8 | 519.9 | +157.4% | +0.04% |
| Dot product | 74.7 | 399.0 | 445.4 | 452.2 | 165.4 | 175.2 | +134.5% | +5.9% |
| Raytracing | 893.5 | 1,682.0 | 2,780.8 | 1,415.8 | 2,337.7 | 2,016.2 | +125.7% | -13.8% |
| Indexed chain | 170.3 | 169.1 | 169.2 | 169.4 | 231.7 | 248.1 | +45.6% | +7.1% |

All eight modules shrank. Together they went from 3,257,805 to 3,163,781
bytes, including the embedded runtime. The generated functions had 23.0%
fewer declared locals and 11.5% fewer local reads and writes.

The histogram improved in 100 of 100 sample pairs and path filling in
98 of 100. The [AMD64 histogram](amd64/kernels_hand.S) still has an
advantage from splitting updates across four counter arrays. WASM64
retains the original array and the check on each update.

We kept the original minima above and repeated the two slower kernels
separately with the compiler order reversed, again using 100 measured
samples each. The indexed chain slowdown repeated (235.8 to 250.8 µs,
+6.3%). Its median also rose in both runs. Each load determines the next
address. The exact cause of the slowdown is still open.

Dot product went from 151.9 to 152.9 µs on the repeat (+0.7%). The new
build won 49 of 100 pairs in the original run and 50 of 100 in the repeat.
After renumbering locals, the SIMD loop instructions and constants matched
in both the standalone function and the inlined copy.

[Selector tests](../tests/test_irwasm.nim) cover operand order, reused
values, grouped updates, scalar tails and rejection of volatile or
non-unit-stride loops. Both optimization modes passed the WASM64 corpus
and the [floating-point matrix](../tests/test_float_matrix.nim).
