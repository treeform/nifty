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

## Small integer constants and scaled addresses

The [WASM64 emitter](../src/nifty/backend/irwasms.nim) can now issue an
`i64.const` at each use of a signed or unsigned 64-bit literal whose bit
pattern takes at most two signed LEB128 bytes. This avoids a local for
the constant and lets a baseline compiler see immediates inside loops.
Multiplication by one of these positive power-of-two constants becomes
an immediate shift, or just the other operand for a factor of one.
Both operations wrap modulo 2⁶⁴. Narrow integers and floating-point
operations keep their original lowering.

In the [indexed chain](amd64/kernels_hand.S), each loaded index determines
the next address. The hand-written AMD64 load scales the index by four in
its addressing mode. In V8's Liftoff output for the inlined loop, we saw
a reload of the scale and `imulq` become `shlq` by two. The counter now
increments by an immediate. The separate address addition and the bounds
checks remain.

Across the eight modules, the generated Nifty functions contain 406
`i64.mul` instructions, down from 748, and 342 additional `i64.shl`
instructions. They declare 14.1% fewer locals and use 13.9% fewer local
reads and writes. All eight modules shrank, from 3,163,781 to 3,110,219
bytes in total including the runtime.

We compared `9bf3b20` and this change on the same Ryzen 9 5900X running
Windows with Node.js 24.22.3. The [measurement procedure](#measurement-details)
and [default sample counts](TIMING.md) are unchanged. The table shows
minimum µs per operation. The last two columns compare the new WASM64
minimum with assembly and with the previous WASM64 minimum. Negative
changes mean less time.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Path filling | 10.7 | 117.2 | 38.2 | 56.1 | 180.4 | 174.8 | +1,530.6% | -3.1% |
| JSON tree | 352.7 | 441.0 | 550.6 | 896.4 | 3,349.6 | 3,271.4 | +827.6% | -2.3% |
| Byte histogram | 231.7 | 462.8 | 483.9 | 465.1 | 2,432.2 | 1,782.3 | +669.3% | -26.7% |
| Snappy repetitive | 38.5 | 51.6 | 70.4 | 93.8 | 265.8 | 234.7 | +510.1% | -11.7% |
| JSON document | 140.6 | 174.8 | 186.4 | 258.6 | 523.2 | 475.8 | +238.4% | -9.1% |
| Snappy random | 21.3 | 21.3 | 53.2 | 69.2 | 62.8 | 63.5 | +198.3% | +1.1% |
| Snappy mixed | 219.6 | 251.6 | 486.2 | 573.3 | 543.6 | 547.2 | +149.2% | +0.7% |
| Raytracing | 861.2 | 1,621.1 | 2,713.8 | 1,397.2 | 2,073.3 | 2,041.0 | +137.0% | -1.6% |
| Dot product | 80.8 | 411.8 | 463.8 | 467.6 | 154.9 | 162.4 | +101.0% | +4.8% |
| Indexed chain | 171.7 | 172.4 | 171.0 | 171.9 | 246.4 | 211.6 | +23.2% | -14.1% |

The histogram improved in 100 of 100 pairs and the indexed chain in
90 of 100. The chain is now faster than it was before the operand stack
change in the preceding section. The geometric mean of the ten ratios
of new to old minima was 0.933, giving each workload equal weight.

Mixed and random Snappy had slightly higher minima and slightly lower
medians. Dot product was slower by 4.8% at the minimum in the full run.
Repeating 100 pairs with the compiler order reversed gave 167.4 µs
before and 161.8 µs after, a 3.3% decrease. The new compiler won 46 pairs
in the first run and 47 in the second. The SIMD loop instructions matched
after local renumbering in both the standalone and inlined functions.
The timing changes for these three workloads are inconclusive.

The table uses a complete rerun of the four reference backends. An
earlier run under heavy machine load stopped on a Windows lock-file
sharing error. No samples from that interrupted run are included.

## Weighted byte sums and conditional values

The [WASM64 selector](../src/nifty/backend/irwasmsums.nim) recognizes a
loop that adds `byte[i] * (i + 1)` when the byte and the new sum each
pass an upper bound. It requires a zero starting index, unit stride,
a nonnegative constant seed, and a private, nonvolatile byte stream.
For a byte threshold `b` and length `n`, every contribution is
nonnegative and their total cannot exceed `b * n * (n + 1) / 2`.
The selector checks this bound against both the remaining sum budget
and the range of an unsigned 32-bit accumulator. It also requires the
weights to fit in signed 16-bit lanes.

The [emitter](../src/nifty/backend/irwasms.nim) loads eight bytes with
`v128.load8x8_u`, masks out values above the threshold, then uses
`i32x4.dot_i16x8_s` to multiply by consecutive weights and sum pairs.
After the last full group it widens the four lanes and adds them to
the seed. The scalar loop handles up to seven remaining bytes. The
[hand-written path digest](amd64/path_fill_hand.S) handles sixteen
bytes at a time using separate contributions for the block offset and
the weights within each block.

A second change handles a comparison whose two outcomes pass different
values to the same next block. If both values already exist, the emitter
can use `select` without evaluating either arm speculatively. This
replaced 19 conditional transfers across path filling, raytracing and
the two JSON workloads. The path module grew by 259 bytes, and the other
three shrank by 74 bytes in total. The Snappy, histogram, indexed chain
and dot product modules were byte-identical across builds.

We compared `c1efd45` and this change on the Ryzen 9 5900X running Windows
and Node.js 24.22.3 using the [default batch counts](TIMING.md) and the
[measurement procedure](#measurement-details). The table shows minimum
µs per operation, sorted by the new WASM64 slowdown against assembly.
Negative changes indicate less execution time.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Path filling | 10.5 | 113.3 | 37.3 | 54.7 | 178.1 | 143.5 | +1,266.8% | -19.5% |
| JSON tree | 340.2 | 425.9 | 509.5 | 859.6 | 3,177.5 | 3,172.8 | +832.7% | -0.1% |
| Byte histogram | 232.8 | 466.4 | 485.9 | 467.8 | 1,816.9 | 1,814.1 | +679.1% | -0.2% |
| Snappy repetitive | 36.2 | 47.1 | 64.9 | 92.0 | 231.7 | 233.0 | +543.9% | +0.5% |
| JSON document | 137.6 | 173.9 | 180.5 | 251.4 | 458.9 | 458.6 | +233.3% | -0.1% |
| Snappy random | 19.7 | 19.7 | 51.1 | 68.3 | 63.2 | 62.9 | +218.8% | -0.6% |
| Snappy mixed | 207.9 | 239.6 | 459.4 | 543.2 | 540.8 | 531.2 | +155.5% | -1.8% |
| Raytracing | 874.2 | 1,660.8 | 2,756.8 | 1,429.4 | 2,087.2 | 2,060.7 | +135.7% | -1.3% |
| Dot product | 73.0 | 407.7 | 455.9 | 459.5 | 161.7 | 158.7 | +117.4% | -1.9% |
| Indexed chain | 173.4 | 172.8 | 176.7 | 171.3 | 212.9 | 212.8 | +22.7% | -0.1% |

Path filling improved in 94 of 100 sample pairs, with a 19.5% lower
minimum and a 17.8% lower median. The [path runner](run_path_fill.nim)
checked all 32 timed checksums and exact coverage for all 16 translations.
The other changed modules showed small differences. The new build won
11 of 20 raytracing pairs, 12 of 20 JSON tree pairs and 50 of 100 JSON
document pairs. Timing changes in the byte-identical modules are
measurement variation.

The [selector tests](../tests/test_irwasm.nim) cover both outcomes of
the conditional value, inclusive limits, the scalar fallback just below
the required sum budget, skipped bytes, nonzero seeds and volatile loads.
An additional check on Node and Wasmtime covered all eight tail lengths
and the transition from 32,767 to 32,768 weights in both optimization modes.

## Checked byte increments inside a span

The [byte-span selector](../src/nifty/backend/irwasmspans.nim) recognizes
an inclusive range with special endpoint handling and a constant positive
increment in the interior. It follows the successful path through the IR
and checks that each iteration reads and writes the same byte, the address
advances by one, and no other effects would be skipped. It rejects volatile
accesses and varying displacements. The [emitter](../src/nifty/backend/irwasms.nim)
uses this path only for structured control flow in private memory.

The [hand-written assembly](amd64/path_fill_hand.S) checks a whole group
before updating any bytes. The WASM64 loop now follows the same approach.
It handles 16, 8 or 4 interior bytes at a time. Every lane must be at
most `ceiling - increment` for the vector store to proceed. This proves
both scalar bounds checks and rules out byte overflow. A failing group
resumes at its first scalar iteration, preserving earlier writes and
the original failure behavior. Both endpoints and shorter tails remain
scalar. Near the end of linear memory the loop requires room for a full
16-byte load even for smaller groups, so a speculative read cannot trap
past an earlier scalar exit.

The [selector tests](../tests/test_irwasm.nim) check each group width,
fallback after a failed check, non-unit strides, volatile loads, varying
offsets and an early exit three bytes from the end of memory. A separate
400-case local test compared every byte and return value against a
one-subsample-at-a-time reference in Node and Wasmtime, with and without
optimization. All cases matched, including 252 early exits.

We compared `479c377` with this change on the Ryzen 9 5900X running
Windows and Node.js 24.22.3. The table uses the [default batch counts](TIMING.md)
and [measurement procedure](#measurement-details), with minimum times
in µs per operation. Rows are sorted by the new WASM64 slowdown
against assembly.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 346.6 | 430.7 | 522.5 | 851.6 | 2,935.7 | 2,914.2 | +740.9% | -0.7% |
| Byte histogram | 235.0 | 472.0 | 488.2 | 469.9 | 1,791.5 | 1,794.4 | +663.6% | +0.2% |
| Path filling | 10.5 | 113.6 | 37.7 | 54.9 | 144.4 | 66.6 | +535.6% | -53.9% |
| Snappy repetitive | 36.9 | 47.7 | 67.3 | 92.7 | 227.8 | 231.4 | +527.0% | +1.6% |
| JSON document | 135.8 | 174.6 | 181.5 | 252.2 | 447.6 | 463.9 | +241.5% | +3.6% |
| Snappy random | 19.7 | 19.8 | 51.7 | 67.7 | 61.9 | 62.4 | +217.0% | +0.9% |
| Snappy mixed | 208.8 | 244.7 | 466.6 | 548.0 | 535.2 | 528.4 | +153.1% | -1.3% |
| Raytracing | 859.5 | 1,614.9 | 2,785.6 | 1,414.3 | 2,080.4 | 2,124.5 | +147.2% | +2.1% |
| Dot product | 83.1 | 412.0 | 457.2 | 458.2 | 155.5 | 154.8 | +86.3% | -0.5% |
| Indexed chain | 173.7 | 173.0 | 172.8 | 171.3 | 209.1 | 209.9 | +20.8% | +0.4% |

Path filling ran faster in all 100 pairs. Its minimum fell by 53.9%
and its median fell from 153.7 to 72.4 µs. The [runner](run_path_fill.nim)
verified every timed checksum and compared the exact pixel coverage of
all 16 translations with the point-in-polygon oracle. The module grew
by 661 bytes. The other seven modules, covering nine workloads, were
byte-identical in the two builds. Their timing differences reflect
measurement variation.

## Resolve container operations once and inline ownership transfers

Profiling JSON tree pointed to `nifty_dispatch`. Each container call
looked up its operation by comparing its name with the names in
`HostOperation`. Both WASM runtimes now resolve those names once per
program, before starting any workers. In a 12-pair experiment with that
change alone, the JSON tree minimum fell from 2,956.8 to 2,385.6 µs.

At `--opt:speed` with private memory, the selector also emits direct
instructions for three operations on validated dynamic descriptors.

- A string or sequence with no owned elements can clear its length.
- A pop transfers the last owned element and zeros its old slot.
- A move into a sequence with spare capacity transfers the argument,
  zeros the source and reports success. The dispatcher still handles
  growth and allocation failure.

Copies that require new owners and clears that must destroy elements
remain in the runtime. Shared memory retains the runtime's locking.
The [selector tests](../tests/test_irwasm.nim) check the transferred
bytes, source cleanup, returned status and fallback to the dispatcher.

For one complete JSON tree invocation, including setup and reporting,
instrumented builds counted 118,243 calls to the dispatcher before and
29,983 after. Direct code eliminated 19,200 clears, 26,890 pops and
42,170 of 47,370 move appends. We timed uninstrumented builds.

We compared `2662332` with this change on Windows, a Ryzen 9 5900X and
Node.js 24.22.3 using the [default batch counts](TIMING.md) and
[measurement procedure](#measurement-details). Each time is a minimum
in µs per operation. Rows are sorted by WASM64 slowdown against assembly.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Byte histogram | 230.8 | 459.8 | 479.4 | 462.9 | 1,789.3 | 1,761.9 | +663.4% | -1.5% |
| JSON tree | 358.1 | 451.4 | 540.4 | 839.8 | 3,213.4 | 2,273.2 | +534.8% | -29.3% |
| Path filling | 10.6 | 116.0 | 38.1 | 56.0 | 67.0 | 66.9 | +528.0% | -0.2% |
| Snappy repetitive | 37.3 | 48.3 | 66.0 | 91.3 | 229.3 | 225.7 | +504.9% | -1.6% |
| JSON document | 142.8 | 175.5 | 190.0 | 259.3 | 487.4 | 485.8 | +240.2% | -0.3% |
| Snappy random | 19.7 | 19.6 | 51.6 | 69.0 | 60.3 | 60.2 | +205.2% | -0.1% |
| Snappy mixed | 210.1 | 246.6 | 464.0 | 553.2 | 528.6 | 527.3 | +151.0% | -0.3% |
| Dot product | 70.1 | 416.2 | 461.4 | 476.3 | 192.9 | 164.5 | +134.7% | -14.7% |
| Raytracing | 901.8 | 1,666.4 | 2,866.1 | 1,464.1 | 2,028.3 | 2,041.9 | +126.4% | +0.7% |
| Indexed chain | 170.3 | 170.8 | 170.2 | 169.7 | 222.6 | 221.0 | +29.8% | -0.7% |

JSON tree improved in all 20 pairs. Its minimum fell 29.3% and its median
fell from 3,463.5 to 2,460.8 µs. The module grew by 2,150 bytes, including
978 bytes for the runtime. JSON document improved in 51 of 100 pairs,
with little change in its minimum or median.

The selector changed functions in JSON tree, JSON document, Snappy and
the path filling driver. With the same cached runtime, enabling the
selector changes produced identical binaries for dot product, histogram,
indexed chain and raytracing. In particular, the lower dot product minimum
is inconclusive. Its median moved less than 1% and its sixth-fastest
sample went from 199.9 to 198.7 µs.

## Hoist checks for byte-indexed counter updates

The [histogram kernel](kernels.nifty) reads a byte, loads its 64-bit
counter and increments it only if it is below a ceiling. The
[AMD64 reference](amd64/kernels_hand.S) distributes increments over
four banks. The WASM64 selector keeps one table and preserves the order
of every byte read and counter update, including when the input and
counters overlap.

For a counted loop starting at zero, the [selector](../src/nifty/backend/irwasmcounters.nim)
identifies the largest prefix consisting of complete 4,096-byte blocks.
It checks that all 256 counters lie inside private linear memory, then
checks each signed counter against the ceiling minus the prefix length.
Even if every key is identical, the counter can reach the ceiling only
on the final increment or later. If either check fails the original loop
starts at zero. Otherwise it resumes after the prefix to handle any tail.
Volatile accesses and shared memory retain the original code.

A first version emitted the unchecked updates inside the caller. In a
20-pair trial its minimum fell just 4.9%. Node's compilation trace showed
the large caller running in Liftoff. Moving the updates to a 238-byte
helper let V8 compile that loop separately with TurboFan. Each block
takes one direct call and the helper processes eight bytes per iteration.
It has no entry in the indirect function table.

The [selector tests](../tests/test_irwasm.nim) cover exact headroom,
saturation, overlapping storage, a partially accessible table at the end
of memory, mismatched stores and volatile reads. An additional local
test compared all 32,256 counters in 126 cases against an independent
reference. Node, Wasmtime, AMD64, generated C and the interpreter matched
in both optimization modes.

We compared `120ade4` with this change on Windows, a Ryzen 9 5900X and
Node.js 24.22.3 using the [default batch counts](TIMING.md) and
[measurement procedure](#measurement-details). Times are minima in µs
per operation, sorted by WASM64 slowdown against assembly.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Path filling | 10.3 | 111.3 | 37.1 | 53.5 | 66.6 | 66.3 | +541.5% | -0.5% |
| Snappy repetitive | 35.9 | 47.1 | 64.4 | 90.1 | 219.6 | 223.9 | +524.5% | +2.0% |
| JSON tree | 343.8 | 425.7 | 508.2 | 851.3 | 1,968.7 | 1,989.8 | +478.8% | +1.1% |
| JSON document | 135.2 | 171.2 | 182.1 | 242.0 | 455.8 | 461.3 | +241.3% | +1.2% |
| Snappy random | 19.6 | 19.0 | 50.0 | 66.6 | 57.4 | 58.9 | +200.3% | +2.7% |
| Snappy mixed | 202.7 | 239.5 | 453.2 | 532.4 | 521.6 | 517.4 | +155.3% | -0.8% |
| Raytracing | 862.9 | 1,620.7 | 2,681.6 | 1,407.5 | 1,990.8 | 2,004.7 | +132.3% | +0.7% |
| Dot product | 79.4 | 399.7 | 447.7 | 453.4 | 170.3 | 167.6 | +111.1% | -1.6% |
| Byte histogram | 229.7 | 458.8 | 478.5 | 462.4 | 1,759.1 | 465.5 | +102.7% | -73.5% |
| Indexed chain | 170.9 | 170.1 | 169.8 | 169.9 | 209.2 | 207.2 | +21.3% | -1.0% |

Byte histogram won all 100 pairs. Its minimum fell 73.5% (3.78× speedup)
and its median fell from 1,840.9 to 488.2 µs. The module grew by 403 bytes.

The three memory and arithmetic kernels share a source file. In each
module, only the histogram and its driver changed, plus the new helper.
The dot product and indexed chain loops were unchanged. The other five
modules, covering seven workloads, were byte-identical across builds.
We attribute the speedup to histogram alone.

## Keep larger WASM64 functions separate

At `--opt:speed`, the [WASM64 pipeline](../src/nifty/nativeoptimizations.nim)
now considers functions with up to 160 active IR instructions for
inlining. The previous limit was 768. A smaller limit lets V8 compile
heavily used routines independently of a large caller. Small helpers
can still inline, and the caller and module budgets are unchanged.
The WASM64 IR dump and binary emitter use the same optimization path.

We tested several limits on callee size and total caller size. A very
small callee limit made mixed Snappy slower. A tighter caller budget
also lost some of the JSON document improvement. The chosen limit gave
a better balance across the workloads in the trials.

- The Snappy compressor fragment calls `snappyLiteral` twice and shrank
  from 9,746 to 6,212 bytes. The decoder keeps two calls to its
  little-endian reader and shrank from 16,202 to 14,842 bytes.
- The raytracer's render function shrank from 6,615 to 1,534 bytes.
  Both the renderer and its inlined copy call `traceRay` directly.
- Path filling now calls `fill` at both sites. Further inlining elsewhere
  grew that module by 1,373 bytes. The other seven modules shrank.
  Combined size fell from 3,120,980 to 3,085,624 bytes.

In a separate diagnostic run, `--trace-wasm-compilation-times` showed V8
optimizing `fill`, `traceRay` and `naturalColor` individually. TurboFan
reported 5 ms each for the Snappy compressor fragment and decoder,
down from 11 ms each. Those are compiler timings for a single run.
The measurements below use the normal engine without tracing.

The [regression tests](../tests/test_irwasm.nim) check the cutoff at
160 and 161 instructions, the unoptimized path and native inlining.
Across all eight benchmark sources, unoptimized WASM64 binaries,
optimized AMD64 and ARM64 IR, and generated C remained byte-identical.

We compared `497661f` with this change on Windows, a Ryzen 9 5900X and
Node.js 24.22.3 using the [default batch counts](TIMING.md) and
[measurement procedure](#measurement-details). Times are minima in µs
per operation, sorted by WASM64 slowdown against assembly.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 336.6 | 422.8 | 491.3 | 849.6 | 2,049.2 | 1,813.4 | +438.7% | -11.5% |
| Path filling | 10.3 | 111.1 | 36.7 | 53.3 | 66.3 | 49.6 | +383.2% | -25.2% |
| Snappy repetitive | 35.9 | 47.3 | 63.8 | 89.6 | 223.8 | 127.6 | +255.5% | -43.0% |
| Snappy random | 19.1 | 18.5 | 50.5 | 66.5 | 60.5 | 59.2 | +210.0% | -2.2% |
| JSON document | 134.2 | 170.2 | 179.1 | 244.5 | 443.4 | 368.6 | +174.6% | -16.9% |
| Snappy mixed | 204.8 | 238.1 | 446.5 | 528.0 | 524.4 | 514.7 | +151.4% | -1.8% |
| Dot product | 66.9 | 397.1 | 445.3 | 454.0 | 162.7 | 163.8 | +144.8% | +0.7% |
| Byte histogram | 229.0 | 455.2 | 478.7 | 460.9 | 463.7 | 466.2 | +103.6% | +0.6% |
| Raytracing | 866.9 | 1,616.4 | 2,646.8 | 1,403.3 | 2,004.0 | 1,253.6 | +44.6% | -37.4% |
| Indexed chain | 169.3 | 170.0 | 168.8 | 169.0 | 210.9 | 209.4 | +23.6% | -0.7% |

Repetitive Snappy, raytracing and path filling improved in all 10, 20
and 100 pairs respectively. JSON document improved in 98 of 100 pairs
and JSON tree in 18 of 20. Their medians also fell. The results include
V8's runtime optimization during the timed region and can differ for
other engines or longer-running programs.

Mixed and random Snappy improved in only 4 and 6 of 10 pairs. The three
kernel modules changed only in their reporting function. Dot product
and byte histogram had slightly higher minima and slightly lower medians.
We saw no consistent change in those five workloads.

## Reuse WASM64 locals within a block

The [WASM64 emitter](../src/nifty/backend/irwasms.nim) used to reserve
a local for nearly every IR value that needed storage. It also copied
incoming arguments into fresh locals. It now reads parameters directly
and assigns storage only to definitions in the final instruction stream.

An instruction result can share a local if all its uses are instructions
in the defining block. After the last read, another result of the same
WASM type can use that local. Integers, f32, f64 and v128 each have a
separate pool. Block parameters and values read by terminators, edges
or other blocks retain their own locations. The [selector tests](../tests/test_irwasm.nim)
check local counts and execute mixed integer and float operations with
values that survive a jump.

Across all eight benchmark modules, locals in the generated functions
fell from 33,012 to 11,505 (65.1% fewer). Shorter local indices also
reduced instruction size. The complete modules shrank from 3,085,624
to 2,971,394 bytes (3.7%). In JSON tree, `jsonParseBody` went from 526
locals to 84 and `jsonStringScanBody` from 415 to 91.

All eight optimized IR dumps were byte-identical before and after.
Decoding the 291 generated function bodies confirmed that apart from
local declarations and indices, the only instruction changes were
755 removed parameter copies. A separate trial that kept more aggregate
copies and clears as bulk operations slowed raytracing and JSON
document, so the scalar expansion policy is unchanged.

We compared `c049f1a` with this change on Windows, a Ryzen 9 5900X and
Node.js 24.22.3 using the [default batch counts](TIMING.md) and
[measurement procedure](#measurement-details). Times are minima in µs
per operation, sorted by WASM64 slowdown against assembly.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 340.1 | 428.2 | 522.0 | 858.6 | 1,799.0 | 1,654.0 | +386.3% | -8.1% |
| Path filling | 10.3 | 111.9 | 36.9 | 53.5 | 49.7 | 50.2 | +386.2% | +0.9% |
| Snappy repetitive | 36.4 | 47.1 | 65.3 | 91.0 | 125.7 | 135.7 | +272.5% | +8.0% |
| Snappy random | 19.3 | 19.2 | 50.5 | 67.2 | 60.8 | 60.0 | +210.3% | -1.3% |
| JSON document | 134.8 | 170.6 | 181.1 | 251.3 | 361.5 | 365.2 | +170.9% | +1.0% |
| Snappy mixed | 211.2 | 240.1 | 457.5 | 533.5 | 512.8 | 510.2 | +141.6% | -0.5% |
| Dot product | 75.2 | 399.3 | 449.7 | 457.2 | 159.1 | 157.7 | +109.7% | -0.9% |
| Byte histogram | 228.9 | 458.6 | 480.4 | 459.6 | 465.3 | 471.6 | +106.0% | +1.4% |
| Raytracing | 857.0 | 1,614.6 | 3,008.1 | 1,401.6 | 1,256.8 | 1,270.4 | +48.2% | +1.1% |
| Indexed chain | 170.0 | 170.8 | 169.3 | 169.6 | 210.9 | 210.1 | +23.6% | -0.4% |

JSON tree improved in 19 of 20 pairs. Its median fell from 1,995.4
to 1,758.9 µs. Repetitive Snappy slowed in 9 of 10 pairs, with a
median of 175.6 µs, up from 139.3 µs. Path filling slowed in 77 of
100 pairs (median 55.5 to 58.4 µs). The other seven minima moved by
less than 1.5% each. The geometric mean of the ten minimum time ratios
was essentially flat (+0.06%).

### Effects of runtime compilation

We ran separate diagnostics to investigate the regressions. These runs
are excluded from the table.

- With normal V8 tiering, a 50-sample comparison confirmed the repetitive
  Snappy slowdown (median 136.5 to 145.1 µs). Restoring only the previous
  `run` driver while retaining the new compressor and decoder gave a median
  of 116.9 µs. The surrounding function affects how fast the same loop
  runs inside the timed interval.
- With `node --no-liftoff`, the repetitive Snappy minimum changed from
  85.9 to 85.3 µs (20 pairs) and path filling from 27.5 to 27.7 µs
  (25 pairs). The much smaller differences suggest that the timing of
  runtime compilation contributes to the regressions.
- We also measured launch through exit with normal Node settings, including
  setup and output. Over 30 pairs the median for the entire Snappy process
  (all three distributions) fell from 163.1 to 158.3 ms, improving in 24
  pairs. Path filling fell from 108.6 to 106.2 ms, improving in 23 pairs.
  These process times include work outside the benchmark timers.

## Fold WASM64 constants and address offsets

The [WASM64 emitter](../src/nifty/backend/irwasms.nim) now sign-extends
or masks narrow integer literals at compile time. Values from −8,192
through 8,191 can go straight on the operand stack in at most two signed
LEB128 bytes. Larger constants keep the usual storage policy. The emitter
also skips zero address additions and combines fixed field or immediate
offsets with signed displacements using wrapping 64-bit arithmetic.
Floating-point operations are unchanged.

Across eight benchmark modules, the generated functions contained 8,114
fewer `i64.add` instructions and 22,662 fewer local reads and writes.
Instruction bytes fell from 755,571 to 701,874 (7.1%). The full binaries,
including their runtimes, shrank from 2,971,394 to 2,916,753 bytes (1.8%).
These are counts of emitted instructions and bytes, independent of how
frequently each function runs.

The [selector tests](../tests/test_irwasm.nim) check signed and unsigned
narrow values, the immediate cutoff, boolean low bits, cancelling offsets
and both directions of signed overflow. All eight sources produced
byte-identical optimized IR for WASM64, AMD64 and ARM64, and identical C,
when compared with the previous compiler.

We also tried SIMD comparisons for loops that check four consecutive
64-bit words and exit on the first mismatch. One inline version was
slower on mixed Snappy in 23 of 25 pairs. A separate helper did not
consistently improve the repetitive case. Neither experiment is included.

We compared `187b3ab` with this change on Windows, a Ryzen 9 5900X and
Node.js 24.22.3 using the [default batch counts](TIMING.md) and
[measurement procedure](#measurement-details). Times are minima in µs
per operation, sorted by WASM64 slowdown against assembly.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Path filling | 10.3 | 111.2 | 36.8 | 53.4 | 50.5 | 49.1 | +376.4% | -2.7% |
| JSON tree | 341.2 | 424.2 | 510.9 | 852.5 | 1,677.4 | 1,611.1 | +372.2% | -3.9% |
| Snappy repetitive | 35.9 | 46.6 | 64.3 | 90.5 | 135.4 | 140.0 | +289.8% | +3.5% |
| Snappy random | 19.1 | 19.1 | 50.6 | 66.0 | 59.4 | 60.9 | +218.3% | +2.6% |
| JSON document | 134.6 | 170.5 | 179.5 | 246.0 | 350.8 | 374.0 | +177.8% | +6.6% |
| Snappy mixed | 203.8 | 237.2 | 454.0 | 524.3 | 512.6 | 515.4 | +152.9% | +0.5% |
| Dot product | 79.9 | 402.0 | 451.5 | 457.5 | 162.3 | 164.3 | +105.6% | +1.2% |
| Byte histogram | 230.9 | 465.0 | 483.3 | 464.2 | 460.1 | 465.7 | +101.7% | +1.2% |
| Raytracing | 860.0 | 1,616.4 | 2,650.2 | 1,395.8 | 1,268.8 | 1,278.2 | +48.6% | +0.7% |
| Indexed chain | 171.2 | 171.4 | 170.7 | 170.6 | 212.2 | 212.9 | +24.4% | +0.4% |

Path filling and JSON tree had lower minima. The other eight minima
increased. The geometric mean of the ten after/before ratios was 0.97%
higher for minima and 1.06% higher for medians. This change reduces
generated code size but does not show an overall execution speedup.

We ran three separate diagnostics, excluded from the table.

- With the starting order reversed and 40 pairs per workload, the
  geometric mean rose 0.81% for minima and 0.16% for medians. The JSON
  document minimum increased 0.6% on this repeat. Repetitive Snappy's
  minimum rose 7.5%, though its median fell 1.8%.
- With `node --no-liftoff` (16 pairs per workload), the minimum time
  for repetitive Snappy rose 0.4%. The change in compiler settings
  affects when V8 compiles functions inside the timed interval.
- To measure eager compilation alone, we loaded the eight binaries
  into memory before timing `new WebAssembly.Module` for each one
  with `node --no-wasm-lazy-compilation --liftoff-only`. We rotated
  module order and alternated builds in fresh processes. After one
  discarded warmup per build, median time per set fell from 56.76 to
  55.03 ms (3.0%), improving in 26 of 40 pairs. This configuration
  compiles every function up front, unlike the default Node runs.

## Recovering direct branches after inlining

An inlined helper can sit after its continuation in the IR. A jump back
to that continuation then looks like a loop, even in straight-line code.
When the first layout cannot use nested WASM labels, the emitter now
tries the existing block ordering pass on a private copy of that
function. The pass places each loop header before its body. The emitter
uses the new order only if it permits direct branches. Functions that
already fit the WASM label structure skip the retry.

The [selector regression](../tests/test_irwasm.nim) puts the body of a
counting loop before its header, checks the direct loop and verifies that
the input IR is unchanged. The two-entry loop still takes the fallback.
We also executed all 30 permutations of the non-entry blocks of these
two fixtures in Wasmtime.

### Guarded scripts

For four local game workloads, the embedding host adds depth and memory
checks before inlining. We ran the same headless web player with the
layout retry disabled and enabled. Each process ran 120 warmup ticks and
300 measured ticks with fixed 16 ms input steps. We alternated the
starting version across four pairs per workload. Timing includes the
VM step and host calls. It excludes compilation and GPU rendering.

Of 8,561 game functions, 1,798 used the dispatcher before the retry
and one still needed it afterwards. Total game module size fell from
11,888,200 to 9,830,166 bytes (17.3%). The new version took less time
in all 16 pairs. Minimum time per tick fell by 7.25% to 42.59% across
the four scenarios. One scenario ran without an external bot because
the web player cannot launch guest processes. The same limitation
applied to both versions.

We checked command counts, HUD numbers and reported memory each tick,
and sampled exposed scalar state and canvas text every ten ticks.
Those traces matched across all eight runs of each scenario.

### Standard workloads

All eight standard WASM64 binaries and their optimized IR were
byte-identical to those from `adece40`. The timing differences between
the two WASM64 columns measure run variation. These workloads already
used direct branches throughout.

We used the [default batch counts](TIMING.md) and
[measurement procedure](#measurement-details) on Windows with a Ryzen 9
5900X and Node.js 24.22.3. The table shows minimum µs per operation,
sorted by WASM64 slowdown against assembly. Both percentages refer to
the new WASM64 minimum.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 356.2 | 446.5 | 531.7 | 905.0 | 1,672.2 | 1,692.2 | +375.1% | +1.2% |
| Path filling | 10.5 | 113.2 | 37.3 | 54.2 | 49.3 | 49.9 | +374.6% | +1.2% |
| Snappy repetitive | 36.6 | 48.0 | 65.5 | 91.8 | 140.6 | 153.6 | +320.0% | +9.2% |
| Snappy random | 19.9 | 19.9 | 51.6 | 66.9 | 61.1 | 60.7 | +204.9% | -0.6% |
| JSON document | 134.5 | 169.7 | 182.9 | 246.1 | 385.1 | 383.1 | +184.8% | -0.5% |
| Snappy mixed | 210.2 | 245.1 | 459.8 | 545.6 | 518.4 | 522.0 | +148.3% | +0.7% |
| Dot product | 80.7 | 405.4 | 457.6 | 462.3 | 176.0 | 168.0 | +108.2% | -4.5% |
| Byte histogram | 234.0 | 468.3 | 487.7 | 468.3 | 467.7 | 473.3 | +102.3% | +1.2% |
| Raytracing | 858.1 | 1,625.2 | 2,708.7 | 1,414.4 | 1,247.5 | 1,304.4 | +52.0% | +4.6% |
| Indexed chain | 173.7 | 173.8 | 173.0 | 172.5 | 213.7 | 213.9 | +23.2% | +0.1% |

## Smaller guarded calls and WASM local declarations

Guarded script helpers used to write the current call depth and memory
on entry, then read and restore both on return. A leaf that cannot
observe the private runtime context has no use for those intermediate
values. The [guard builder](../src/nifty/scriptnativeir.nim) still checks
both limits, rejects calls at the same boundaries and updates peak memory.
It keeps the full counter updates for direct, indirect and host calls,
invokes and explicit uses of the context. This change applies to guarded
scripts in both the web player and native scripting.

The [WASM encoder](../src/nifty/backend/wasmbinaries.nim) now describes
each consecutive run of locals of the same type with a single count and
type. It preserves the original local indices. Rebuilding both embedded
runtimes changed only their source stamps.

The [guard tests](../tests/test_scriptnativeir.nim) check explicit context
reads and the depth and memory seen inside callbacks. The
[encoder tests](../tests/test_irwasm.nim) cover empty, mixed and repeated
types, including multi-byte counts for both runs and groups. A separate
Wasmtime check exercised 576 combinations of guarded calls with and
without optimization, including exact limits and pre-existing peaks.

### Game workloads

We compared `eb2bf7d` with both changes enabled using the same headless
web player on Windows, a Ryzen 9 5900X and Node.js 24.22.3. Four local
game scenarios each ran in four pairs of fresh processes with alternating
order. Each process discarded 120 warmup ticks, then measured the next
300 VM steps at fixed 16 ms input intervals. The timings include host
calls and exclude startup, compilation and GPU rendering. The web player
could not launch a guest bot in one scenario, so both versions ran that
match without the bot.

The modules shrank from 9,830,166 to 8,965,124 bytes (8.8%). Compared
with the counter optimization alone, local declaration groups fell from
210,940 to 13,974. Decoding all 8,561 game functions confirmed that the
expanded local types and instruction bytes stayed identical.

The smaller guard sequences also changed which calls fit the inlining
budget. Across the four game modules we counted 14,889 fewer scalar loads,
28,083 fewer scalar stores and 1,649 fewer direct calls in the binaries.
These are static counts.

The combined change lowered time in 14 of 16 pairs. Minimum µs per tick
fell by 0.46%, 3.88%, 4.91% and 6.03%. The smallest change is within
the variation between runs. The geometric mean of the four minimum
ratios fell by 3.84%. All eight runs of each workload agreed on command
counts, HUD numbers and reported memory per tick, as well as sampled
scalar state and canvas text every ten ticks.

### Standard workloads

The eight standalone benchmark modules do not use the script guards.
Total binary size fell from 2,916,753 to 2,895,603 bytes. We decoded
all 2,747 function bodies, including the embedded runtimes, and checked
that the local types and order, instruction bytes, and other sections
were unchanged. The time differences here include run variation.

We compared `eb2bf7d` with both changes on the same machine using the
[default batch counts](TIMING.md) and the
[measurement procedure](#measurement-details). Times are minimum µs
per operation. The last two columns compare the new WASM64 time with
assembly and the previous WASM64 time, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 330.8 | 417.7 | 502.1 | 840.4 | 1,629.0 | 1,618.9 | +389.4% | -0.6% |
| Path filling | 10.2 | 110.2 | 36.5 | 52.7 | 48.6 | 49.0 | +381.1% | +0.8% |
| Snappy random | 18.0 | 18.4 | 50.3 | 65.4 | 59.1 | 58.7 | +225.4% | -0.7% |
| Snappy repetitive | 35.7 | 46.5 | 63.2 | 90.0 | 117.9 | 111.7 | +212.5% | -5.3% |
| JSON document | 132.4 | 166.4 | 172.9 | 240.0 | 333.3 | 357.0 | +169.7% | +7.1% |
| Snappy mixed | 199.5 | 235.8 | 437.3 | 518.0 | 510.5 | 509.3 | +155.3% | -0.3% |
| Dot product | 64.0 | 392.3 | 443.1 | 446.6 | 152.0 | 152.1 | +137.7% | +0.1% |
| Byte histogram | 226.3 | 454.2 | 472.4 | 455.7 | 461.8 | 463.6 | +104.9% | +0.4% |
| Raytracing | 848.0 | 1,592.2 | 2,634.1 | 1,386.0 | 1,253.9 | 1,247.2 | +47.1% | -0.5% |
| Indexed chain | 168.1 | 168.4 | 168.2 | 167.6 | 209.0 | 211.6 | +25.8% | +1.2% |

The minimum for JSON document rose 7.1% while its median rose 0.9%.
Repetitive Snappy's minimum fell 5.3% while its median rose 3.3%.
These measurements show no consistent execution speedup for the
standalone workloads.

## Signed division and branch conditions

The WASM64 emitter used to push the operands of every signed division,
drop both values and reload them for the overflow check and the division.
Only `int64.low / -1` can overflow `i64.div_s`. Narrow signed values have
already been extended to i64 and the quotient is normalized to its
declared width. A known dividend other than the minimum or a divisor
other than -1 also rules out overflow.

The emitter now uses wrapping multiplication for a literal -1. When
overflow is still possible, it checks the divisor alone and uses
wrapping negation for -1. Zero still reaches the WASM divide-by-zero
trap. Divisions that need no guard can consume operands directly from
the stack.

A single-use comparison immediately before a branch can now emit the
opposite integer predicate when the true arm falls through. Testing
against zero uses `i64.eqz`, including when only the high bits are set.
Floating-point branches still invert the comparison result explicitly
so unordered comparisons retain their NaN behavior.

### Game scripts

We compared `3505add` and the new emitter in one headless web player
using the same four workloads and alternating order. Each version ran
four times per workload. We discarded the first 120 ticks of each run
and took the lowest mean over the following 300 simulation ticks.
The measurements include host callbacks and exclude compilation and
GPU rendering. All eight runs per workload agreed on command counts,
HUD numbers, reported memory and the sampled scalar state and text.

Across 8,561 game functions the static instruction count fell from
4,473,473 to 4,356,792 (2.61%). The modules shrank from 8,965,124 to
8,786,042 bytes (2.00%). All 1,210 redundant drops disappeared. One
frequently executed drawing function with 24 signed divisions shrank
from 10,200 to 8,847 body bytes, excluding the size prefix.

Minimum time per tick fell by 0.22%, 0.28%, 2.02% and 3.85%. Only
the last workload improved in all four pairs. Its median fell from
752.31 to 731.61 µs. Each of the other workloads improved in two
pairs, so the smaller differences are inconclusive.

### Standard workloads

The eight standalone modules had byte-identical IR before and after
this change. Total WASM64 size fell from 2,895,603 to 2,893,475 bytes.
We used the [default batch counts](TIMING.md) and the
[measurement procedure](#measurement-details) on the same machine.
Values are minimum µs per operation. The last two columns compare
the new WASM64 time with assembly and with `3505add`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 329.9 | 412.3 | 501.6 | 826.6 | 1,645.3 | 1,595.3 | +383.5% | -3.0% |
| Path filling | 10.2 | 110.2 | 36.3 | 52.9 | 49.0 | 48.6 | +377.3% | -0.8% |
| Snappy repetitive | 35.7 | 46.0 | 63.6 | 89.2 | 130.8 | 134.7 | +277.2% | +3.0% |
| Snappy random | 18.2 | 18.0 | 49.7 | 64.2 | 59.7 | 58.3 | +220.3% | -2.3% |
| JSON document | 131.4 | 167.6 | 174.7 | 240.0 | 363.8 | 356.2 | +171.1% | -2.1% |
| Snappy mixed | 199.9 | 235.7 | 436.4 | 519.6 | 511.6 | 509.4 | +154.8% | -0.4% |
| Dot product | 71.7 | 391.3 | 442.9 | 445.1 | 154.2 | 154.3 | +115.2% | +0.1% |
| Byte histogram | 226.6 | 454.2 | 473.7 | 455.3 | 459.2 | 461.4 | +103.6% | +0.5% |
| Raytracing | 850.8 | 1,592.2 | 2,570.3 | 1,390.6 | 1,233.7 | 1,237.8 | +45.5% | +0.3% |
| Indexed chain | 167.8 | 168.2 | 167.9 | 167.6 | 209.2 | 211.3 | +25.9% | +1.0% |

The geometric mean of the ten minimum time ratios fell 0.40%. Five
minima rose and five fell. JSON document improved by 2.1% at the
minimum and 2.2% at the median. JSON tree and random Snappy had lower
minima but slightly higher medians. Repetitive Snappy's minimum rose
3.0% while its median fell 22.1%. These samples give little evidence
of a consistent speedup across the standalone workloads.

## Context memory offsets and local.tee

Two WASM64 instruction patterns were common in the game scripts.
Calls check depth, memory use and failure state through a live runtime
context. Each access used a separate integer constant and address
addition. The emitter now uses the load or store's memory offset when
the base is exactly the context, the positive displacement fits signed
32 bits, and every direct and indirect call forwards the context
unchanged. Other addresses retain explicit wrapping addition. This
matters because a WASM memory offset does not wrap at 64 bits.

The emitter also replaces an immediately adjacent `local.set` and
`local.get` of the same local with `local.tee`. This keeps the value
both in its local and on the operand stack. Tracking the exact start
and end of the write prevents matching inside an immediate or across
an intervening instruction or control label.

### Game scripts

Compared with `221c9e2`, the four game modules used 226,277 memory
offsets and 117,205 fused local operations in place of the longer
sequences. Expanding those changes reproduced the original bytes of
all 8,561 game function bodies. The number of instructions dropped
from 4,356,792 to 3,787,033 (13.08%). Total module size fell from
8,786,042 to 7,865,227 bytes (10.48%).

To isolate engine compilation cost, we timed `WebAssembly.compile`
on the saved bytes in fresh Node processes, excluding file reads,
instantiation and deferred optimization. After one discarded warmup,
the new modules compiled faster in 38 of 48 alternating pairs. The
four minimum times fell by 4.08%, 7.76%, 9.46% and 9.63%.

We used the same headless player and input traces for both versions.
Each game ran four pairs of 300 measured ticks after 120 warmup ticks.
The geometric mean of the minimum time ratios fell 0.21%. One game
improved in all four pairs (minimum −1.29%). Two split their pairs
evenly (−0.79% and +0.58%). The fourth was slower in all four pairs
(+0.67%). In four longer pairs on that workload, its minimum rose
0.21% and median rose 0.72% over 1,200 ticks after a 600-tick warmup.
All runs for each scenario agreed on command counts, HUD numbers,
reported memory and sampled scalar state and canvas text.

### Standard workloads

The standalone workloads used 8,057 additional `local.tee` instructions.
All eight modules had identical IR before and after. The 2,747 function
bodies matched after expanding the fused operations. Total module
size fell from 2,893,475 to 2,875,738 bytes.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Values are minimum µs
per operation. The last two columns compare the new WASM64 time with
assembly and with `221c9e2`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 328.9 | 414.1 | 487.2 | 820.7 | 1,637.0 | 1,630.6 | +395.7% | -0.4% |
| Path filling | 10.2 | 109.9 | 36.4 | 52.8 | 48.5 | 48.5 | +375.4% | -0.2% |
| Snappy random | 17.8 | 17.8 | 50.0 | 65.5 | 58.9 | 58.7 | +229.4% | -0.3% |
| Snappy repetitive | 35.5 | 46.5 | 63.0 | 88.8 | 134.8 | 115.3 | +224.8% | -14.5% |
| JSON document | 131.0 | 168.0 | 175.8 | 240.0 | 342.9 | 358.6 | +173.7% | +4.6% |
| Snappy mixed | 199.9 | 233.4 | 436.2 | 516.6 | 501.3 | 505.6 | +152.9% | +0.8% |
| Byte histogram | 225.5 | 452.9 | 470.6 | 455.1 | 460.7 | 459.9 | +104.0% | -0.2% |
| Dot product | 75.0 | 391.4 | 441.0 | 448.2 | 153.8 | 149.6 | +99.5% | -2.7% |
| Raytracing | 909.6 | 1,602.0 | 2,704.1 | 1,393.9 | 1,230.4 | 1,241.5 | +36.5% | +0.9% |
| Indexed chain | 168.2 | 168.2 | 167.7 | 167.6 | 209.7 | 210.3 | +25.0% | +0.3% |

Six of the ten minima fell. The geometric mean of the minimum time
ratios fell 1.28%, compared with 0.28% for the median time ratios.
Repetitive Snappy accounted for most of the gain. Its minimum fell
14.5% and its median fell 3.3%, with lower times in eight of ten
pairs. JSON document's minimum rose 4.6% and its median rose 0.4%.
It had a lower time in 51 of 100 pairs.

## Direct short-circuit branches and selects

A short-circuit expression can pass the tested Boolean directly to a
later block. The WASM64 emitter used an `if`, a local copy and a branch
for that edge. In structured functions it now uses `local.tee` to save
the Boolean in the forward target's dedicated parameter local and
`br_if` to jump there. The other edge still performs its own parameter
transfers. This preserves short-circuit evaluation, including a skipped
operation that would trap. Back edges retain conditional copies so that
a loop's current value survives when the branch is not taken.

For an IR select, a single-use comparison immediately before the select
can supply the i32 predicate directly. Both inputs must be available
outside the operand stack because the choices have to go below the
comparison. Otherwise the emitter reverses the two already-computed
choices and uses one `i64.eqz` to test the original Boolean. Ordered
floating-point predicates keep their NaN behavior in both paths.

### Game scripts

We compared `e8324a7` and the new emitter in the same headless web
player on four workloads. Each ran four pairs of 300 measured ticks
after 120 warmup ticks, alternating the order of the two builds.
The new modules had lower minimum tick times in three workloads
(−0.65%, −1.20%, −1.53%) and a higher minimum in one (+0.28%).
The geometric mean of the minimum time ratios fell 0.78%. The first
run of one workload was unusually slow at 205.12 µs per tick, compared
with 157.45 µs before. A separate four-pair replay of that workload
using 1,200 ticks after 600 warmup ticks lowered the minimum from
133.68 to 130.75 µs. All runs for each scenario agreed on command
counts, HUD numbers, reported memory and sampled scalar state and text.

Across the four modules, 9,217 short-circuit edges became direct
branches. All 8,176 selects lost the double Boolean test. The total
instruction count fell from 3,787,033 to 3,716,184 (1.87%). Module
size fell from 7,865,227 to 7,759,893 bytes (1.34%). The sequence
of memory and call instructions, integer division, remainder and
explicit traps matched in all 8,561 game functions.

The new modules compiled faster in 31 of 48 alternating pairs of
fresh Node processes. Minimum times fell by 0.55% to 4.62%. This
measures only `WebAssembly.compile` on saved bytes, excluding file
reads, Nifty compilation, instantiation and deferred optimization.

### Standard workloads

The eight standalone modules had identical IR in both versions.
The WASM64 emitter changed the raytracing, JSON number and Snappy
code. In path filling, dot product, byte histogram and indexed chain,
only the helper for printing floating-point numbers changed. Their
timed kernels had byte-identical instructions.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Values are minimum µs
per operation. The last two columns compare the new WASM64 time with
assembly and with `e8324a7`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 328.3 | 417.8 | 500.6 | 832.4 | 1,594.8 | 1,606.6 | +389.4% | +0.7% |
| Path filling | 10.2 | 110.1 | 36.5 | 52.7 | 48.9 | 48.3 | +375.4% | -1.2% |
| Snappy repetitive | 35.3 | 46.6 | 63.9 | 90.6 | 129.9 | 120.7 | +242.0% | -7.1% |
| Snappy random | 18.7 | 17.8 | 49.7 | 66.2 | 58.2 | 59.3 | +216.7% | +2.0% |
| JSON document | 131.3 | 167.6 | 177.8 | 242.4 | 363.4 | 343.3 | +161.4% | -5.5% |
| Snappy mixed | 202.1 | 234.6 | 434.3 | 516.0 | 506.5 | 504.5 | +149.6% | -0.4% |
| Dot product | 61.9 | 390.8 | 440.7 | 447.5 | 156.0 | 148.9 | +140.5% | -4.6% |
| Byte histogram | 225.9 | 453.5 | 472.3 | 454.4 | 463.2 | 460.1 | +103.7% | -0.7% |
| Raytracing | 850.1 | 1,597.7 | 2,670.9 | 1,381.7 | 1,232.4 | 1,222.9 | +43.9% | -0.8% |
| Indexed chain | 168.1 | 167.9 | 168.0 | 167.7 | 210.0 | 206.8 | +23.0% | -1.5% |

Eight of the ten minimum times fell. The geometric mean of minimum
time ratios fell 1.94%, compared with 0.26% for median ratios. Repetitive
Snappy's minimum fell 7.1% while its median fell 0.5%, with lower times
in five of ten pairs. JSON document's minimum fell 5.5% and its median
fell 1.3%, with lower times in 51 of 100 pairs. Even the unchanged dot
product kernel measured 4.6% lower at its minimum. These runs do not
establish a speedup of that size from the new instructions.

## Frame-relative memory operations and contiguous zero stores

Local aggregates often start as a stack slot address, an untyped
bitcast, then a series of field accesses. The WASM64 emitter now
tracks fixed slots through address bitcasts. For loads and stores
within the frame, it uses the immutable frame local with the combined
slot and field offset as a memory immediate. An address passed once to
a direct call can be formed there. If any address of a slot is indexed
or escapes, all its definitions retain their original lowering.
Offsets outside the frame still use wrapping addition because WASM
memory immediates do not wrap.

When adjacent integer zero stores cover exactly 2, 4 or 8 contiguous
bytes in one known slot, the emitter can use one wider store. The
scan stops at gaps, overlap, changes of base, volatile writes,
unknown values, nonzero values and the slot boundary. It leaves
shared memory and floating-point stores alone.

The first experiment replaced runs of three or more stores with
`memory.fill`, including runs of full-width stores. That made the
code smaller but slowed down raytracing. Over 60 alternating pairs
its median rose 4.36% and it lost 50 pairs. A second version kept
full-width writes but still folded offsets for array initialization.
Its median rose 2.40%. Keeping indexed slots on their original path
restored the entire trace function byte for byte. Over 60 pairs this
version's minimum rose 0.62% and its median rose 1.39%.

### Game scripts

Against `dc5b99e`, four game modules shrank from 7,759,893 to
7,722,998 bytes (0.48%). The 8,561 functions contained 20,084 fewer
instructions (0.54%), including 3,689 fewer `i64.add` instructions.
The numbers of loads, stores and fills stayed the same. The savings
here came from address calculations and local variables.

We ran four alternating pairs per game in the same headless web
player. Each process timed 300 ticks after 120 warmup ticks. The
traces agreed on command counts, HUD numbers, reported memory and
sampled scalar state and text. Minimum tick times changed by +1.78%,
+0.78%, +0.25% and −2.32%. The geometric mean rose 0.11%, with ten
of sixteen pairs faster. In fresh Node processes the new modules
compiled faster in 20 of 48 pairs. Minimum `WebAssembly.compile` time
changed by −0.39% to +4.73%. Neither set of measurements shows a
consistent speedup.

### Standard workloads

All eight standalone workloads had identical IR before and after.
Their modules shrank from 2,875,234 to 2,738,577 bytes (4.75%).
There were 12,450 fewer scalar stores. The benchmark drivers named
`run*`, the header function and the echo helpers accounted for
124,002 of the 136,657 bytes saved. The raytracing, path filling,
dot product, byte histogram and indexed chain kernels themselves
were byte-identical.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Values are minimum µs
per operation. The last two columns compare the new WASM64 time with
assembly and with `dc5b99e`, respectively. The four reference
columns come from one run of the unchanged backends during this
comparison.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 336.3 | 419.4 | 505.9 | 845.8 | 1,632.9 | 1,633.3 | +385.7% | +0.0% |
| Path filling | 10.2 | 110.5 | 36.5 | 53.2 | 48.8 | 48.0 | +371.5% | -1.7% |
| Snappy repetitive | 35.3 | 46.5 | 64.5 | 89.5 | 134.1 | 113.0 | +219.7% | -15.7% |
| Snappy random | 18.6 | 18.7 | 49.9 | 66.0 | 59.2 | 59.0 | +217.7% | -0.4% |
| JSON document | 132.6 | 168.1 | 177.1 | 240.4 | 359.1 | 372.3 | +180.9% | +3.7% |
| Snappy mixed | 201.1 | 238.4 | 437.0 | 515.1 | 508.1 | 504.3 | +150.8% | -0.7% |
| Dot product | 68.0 | 395.9 | 443.0 | 449.1 | 156.5 | 152.4 | +124.1% | -2.6% |
| Byte histogram | 227.2 | 454.7 | 474.0 | 457.1 | 459.6 | 458.2 | +101.6% | -0.3% |
| Raytracing | 856.9 | 1,610.0 | 2,619.8 | 1,392.5 | 1,229.7 | 1,262.8 | +47.4% | +2.7% |
| Indexed chain | 168.8 | 169.1 | 168.2 | 167.6 | 210.7 | 211.0 | +25.0% | +0.2% |

The geometric mean of minimum time ratios fell 1.63%. Without
repetitive Snappy it rose 0.08%. Across all ten rows the geometric
mean of median ratios fell 0.55%. Even unchanged kernels moved in
both directions, so small differences should be treated cautiously.

Repetitive Snappy's minimum fell 15.74%, but its median rose 3.34%
and it was faster in only two of ten pairs. In a separate 60-pair
check with identical binaries, the minimum fell 11.05% and the median
fell 1.02%, with 27 faster pairs. Mixed Snappy was more consistent.
It was faster in 45 of those 60 pairs and its median fell 1.31%.
Random Snappy's median changed by −0.07%.

## Reusing address parameters and stacking store values

A first field, a pointer bitcast or an offset that cancels its
immediate displacement can name the original argument. The function
entry has no incoming edges and its parameters stay in dedicated
WASM locals. The emitter now uses that same local through chains of
these address operations. It still emits an addition for nonzero
displacements and leaves dynamic offsets and block arguments alone.

A computed store used to put its result in a local, fetch the
destination and read the result back. The stack planner now tracks
the first instruction of each single-use expression in a block.
It can read the destination local before that instruction, leaving
the address below the expression on the operand stack. The store
pops both operands. No memory operation, call or arithmetic moves.
The explicit addition for a wrapping offset and the special handling
of frame slots still use the existing paths.

### Game scripts

We compared `0d4ac74` with the new emitter in a single headless web
player. Four alternating pairs per scenario ran 120 warmup ticks and
300 measured ticks in separate Node processes. We timed VM steps
including host callbacks, excluding compilation and GPU rendering.
All eight executions per scenario agreed on command counts, HUD
numbers, reported memory, sampled scalar state and text.

The four modules shrank from 7,722,998 to 7,384,404 bytes (4.38%).
The minimum tick times changed by +0.18%, −0.65%, −1.53% and −2.88%.
The geometric mean fell 1.23%, with lower times in ten of sixteen
pairs. The second scenario had three slower short runs, so we
also timed 1,200 ticks after a 600-tick warmup in four more pairs.
Its minimum fell from 934.91 to 923.70 µs per tick and the median
fell from 955.79 to 949.89 µs. The new code was faster in three
of those four pairs.

Across 8,561 game functions, 82,428 `local.get`, 82,428 `local.set`
and 2,767 `local.tee` instructions disappeared. The instruction count
fell from 3,696,100 to 3,528,477 (4.54%). We decoded both versions
and skipped the local declarations and these three opcodes. Every
remaining instruction and its immediates matched in every function.
The runtime checks above exercise the values carried by the locals.

Cold compilation of the saved modules was faster in 30 of 48 pairs.
Minimum times fell by 0.89% to 3.78%. Each fresh Node process timed
only `WebAssembly.compile` on bytes in memory. That excludes file
reads, Nifty compilation, instantiation and deferred optimization.

### Standard workloads

The eight modules had identical IR. Their size fell from 2,738,577
to 2,729,724 bytes. The generated functions had 759 fewer locals and
3,672 fewer instructions. The same instruction comparison passed
here, including the loads, stores, calls and floating-point operations.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Values are minimum µs
per operation. The last two columns compare the new WASM64 time with
assembly and with `0d4ac74`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 330.1 | 418.4 | 499.2 | 837.3 | 1,684.1 | 1,638.8 | +396.5% | -2.7% |
| Path filling | 10.2 | 110.4 | 36.5 | 53.2 | 48.9 | 49.6 | +384.8% | +1.4% |
| Snappy repetitive | 35.7 | 46.5 | 63.4 | 90.8 | 142.5 | 119.7 | +234.7% | -16.0% |
| Snappy random | 18.8 | 18.3 | 49.9 | 66.6 | 59.8 | 59.5 | +217.3% | -0.5% |
| JSON document | 135.2 | 169.5 | 177.5 | 245.2 | 369.4 | 370.8 | +174.2% | +0.4% |
| Snappy mixed | 200.6 | 235.1 | 439.1 | 523.8 | 510.2 | 513.3 | +155.9% | +0.6% |
| Dot product | 66.1 | 392.4 | 442.7 | 449.5 | 152.9 | 153.4 | +132.1% | +0.3% |
| Byte histogram | 227.6 | 456.1 | 473.8 | 457.3 | 457.9 | 460.9 | +102.5% | +0.7% |
| Raytracing | 857.5 | 1,617.7 | 2,648.6 | 1,416.2 | 1,282.5 | 1,251.9 | +46.0% | -2.4% |
| Indexed chain | 168.2 | 168.4 | 167.8 | 168.4 | 213.1 | 218.1 | +29.7% | +2.4% |

The geometric mean of minimum time ratios fell 1.73%. The geometric
mean of median ratios fell 0.60%. Without repetitive Snappy the
minimum ratio was within 0.01% of unchanged. Its minimum fell
16.04% in the default run and 10.20% in a separate 60-pair run with
the same binaries. In the latter, the median rose 0.21% and only
27 pairs were faster. The large minimum difference did not carry
over to typical runs.

Indexed chain regressed. Its minimum rose 2.36% in the default run
and 2.47% in 60 extra pairs. The latter median rose 3.94%. We
exchanged one function body at a time between the two modules,
retaining all output checks. Each comparison used 48 rounds in
balanced order. Changing only the inner loop, `chase`, did not
reproduce the slowdown. With the new module, restoring the previous
`runChase` caller lowered the median from 236.39 to 222.54 µs.
With the old module, using the new caller raised it from 223.31
to 227.16 µs. This isolates the effect to the caller in this test,
but does not identify the engine-level cause.

## Fixed fields of stack records

The emitter used to turn a stack record into a pointer local and
compute another pointer for each field. The selector now follows the
slot and its byte offset through nested field addresses and pointer
bitcasts. A load or store can use the frame local directly, with the
combined displacement in its WASM memory operand. A computed store
can leave that local below the value on the operand stack.

We form the exact argument pointer at the call only when the call
is its last use in emission order. An index, a later use of the
same pointer or an edge copy keeps the slot materialized. We check
field offsets against the slot size, limit packed zero stores to the
remaining bytes and retain wrapping addition for accesses outside the
checked frame. This changes no floating-point operations or
evaluation order.

### When to keep a pointer

An earlier version also reconstructed addresses for records that a
helper fills and the caller reads. Mixed Snappy slowed down in 47
of 60 pairs. We exchanged just the `snappyUncompressBody` function
between the original and experimental modules for 48 rounds in
balanced order, checking the outputs each time. With the original
module, the experimental function raised the median from 487.51 to
489.97 µs. With the experimental module, restoring the original
function lowered it from 491.44 to 486.63 µs. The caller reads the
result of `snappyReadLittle` immediately after the call. The final
version keeps that pointer. All three changed Snappy compression and
decompression routines now match the original bodies byte for byte.

### Game scripts

We ran `06c675d` and the new emitter in one headless web player.
Each scenario ran four alternating pairs in fresh Node processes.
We timed a batch of 300 VM steps after 120 warmup ticks. The steps
include host callbacks and exclude compilation and GPU rendering.
Command counts, reported work and memory, HUD numbers, sampled
scalar state and text agreed within each scenario.

| Scenario | Before µs/tick | Now µs/tick | Change | WASM bytes before | WASM bytes now | Faster pairs |
|---|---:|---:|---:|---:|---:|---:|
| Driving | 964.68 | 1,002.17 | +3.89% | 887,216 | 869,470 | 1/4 |
| Four bots | 520.76 | 524.26 | +0.67% | 1,624,798 | 1,593,197 | 1/4 |
| Local match without guest AI | 156.73 | 156.13 | −0.38% | 2,343,448 | 2,288,313 | 4/4 |
| Practice | 718.84 | 712.09 | −0.94% | 2,528,942 | 2,451,615 | 2/4 |

The geometric mean of minimum tick time ratios rose 0.79%. We repeated
the slower scenarios with 600 warmup and 1,200 timed ticks in four
more pairs. Driving went from 896.94 to 909.81 µs (+1.44%) and the
four-bot match from 628.83 to 633.88 µs (+0.80%). The new version
won one pair in each case. The game measurements show a reduction
in code size with mixed results for execution time.

The four modules shrank from 7,384,404 to 7,202,595 bytes (2.46%).
They contained 124,463 fewer instructions (3.53%), including 35,856
fewer `i64.add` operations. The number of local declarations fell
by 7,688. In 12 alternating pairs per module, minimum cold compile
times changed by −2.03%, +0.73%, −1.96% and −5.48% in table order.
Each fresh Node process timed only `WebAssembly.compile` on bytes
in memory. The new version was faster in 27 of 48 pairs.

A linear scan followed constant offsets from the stack pointer
through local assignments in the 3,495 changed functions. It found
matching offsets for 111,901 frame accesses, 62,481 bytes of zero
stores and 66,903 frame arguments to calls. This checks the emitted
instructions without exploring all control-flow paths.

### Standard workloads

The eight modules had identical IR. Their size fell from 2,729,724
to 2,726,259 bytes. The generated functions had 556 fewer additions
and 2,294 fewer instructions overall.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Values are minimum µs
per operation. The last two columns compare the new WASM64 time with
assembly and with `06c675d`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 326.6 | 412.0 | 500.4 | 833.1 | 1,590.2 | 1,593.9 | +388.1% | +0.2% |
| Path filling | 10.2 | 110.0 | 36.4 | 53.0 | 48.2 | 48.7 | +377.2% | +1.0% |
| Snappy repetitive | 35.3 | 46.5 | 63.3 | 89.0 | 116.1 | 132.2 | +274.2% | +13.8% |
| Snappy random | 17.9 | 17.9 | 49.9 | 65.6 | 57.6 | 58.6 | +227.5% | +1.8% |
| JSON document | 131.6 | 168.1 | 177.4 | 241.7 | 358.0 | 359.9 | +173.5% | +0.5% |
| Snappy mixed | 201.9 | 235.2 | 435.6 | 518.2 | 493.7 | 498.0 | +146.6% | +0.9% |
| Dot product | 66.6 | 391.3 | 442.7 | 446.8 | 150.6 | 147.9 | +122.1% | -1.8% |
| Byte histogram | 225.2 | 452.5 | 471.4 | 453.8 | 455.0 | 458.6 | +103.6% | +0.8% |
| Raytracing | 852.9 | 1,598.0 | 2,669.7 | 1,380.3 | 1,239.7 | 1,236.3 | +45.0% | -0.3% |
| Indexed chain | 167.9 | 167.7 | 168.2 | 167.4 | 217.5 | 216.6 | +29.0% | -0.4% |

The geometric mean of the minimum time ratios rose 1.58% and
that of the median ratios rose 0.47%. Repetitive Snappy accounted
for most of the minimum difference. Its minimum rose 13.82% in ten
pairs, but fell 2.34% in a separate 60-pair check of the same
binaries. The latter median rose 0.22%.

In the same 60-pair check the mixed and random Snappy minima fell
0.03% and 0.63% while their medians rose 0.27% and 0.31%. Indexed
chain's minimum fell 0.75% and its median rose 0.87%. These extra
samples are separate from the table. The clearest benefit of this
change is smaller game modules.

## Compare with a computed right operand

Game scripts frequently compare a saved counter with a limit read
from memory. The WASM selector used to save a single-use limit in a
temporary, read the counter and reload the limit. It can now keep the
limit on the operand stack. For example, the following signed check
branches to the same target when the counter reaches the limit.

```wat
;; Previous
local.get $context
i64.load offset=32
local.set $limit
local.get $counter
local.get $limit
i64.ge_s
br_if $exit

;; Current
local.get $context
i64.load offset=32
local.get $counter
i64.le_s
br_if $exit
```

The new path requires a single-use right operand at the top of
the stack. When both values are stacked, their original order
already works. Reversing the relation is independent of inverting
a branch for fallthrough. Equality and inequality are symmetric.
The selector preserves signedness, keeps floating-point comparisons
unchanged and leaves an adjacent select eligible for fusion.
No memory access moves.

### Game scripts

We compared `b47d5d7` and the new emitter in one headless web player.
Each scenario ran four alternating pairs in fresh Node processes.
We timed batches of 300 VM steps after 120 warmup ticks. The steps
include host callbacks and exclude compilation and GPU rendering.
The observed command counts, reported memory and work, HUD numbers,
sampled scalar state and text agreed across runs of each scenario.

| Scenario | Before µs/tick | Now µs/tick | Change | WASM bytes before | WASM bytes now | Faster pairs |
|---|---:|---:|---:|---:|---:|---:|
| Driving | 982.25 | 989.19 | +0.71% | 869,470 | 864,454 | 1/4 |
| Practice | 718.66 | 721.35 | +0.37% | 2,451,615 | 2,436,145 | 2/4 |
| Local match without guest AI | 156.37 | 155.02 | −0.86% | 2,288,313 | 2,272,975 | 2/4 |
| Four bots | 527.07 | 511.51 | −2.95% | 1,593,197 | 1,581,799 | 3/4 |

The geometric mean of the minimum time ratios fell 0.69%. We also
repeated the longer replays from the previous experiment. With 600
warmup and 1,200 timed ticks in four pairs, driving went from 926.63
to 930.63 µs (+0.43%) and the four-bot match from 644.46 to 657.26 µs
(+1.99%). Both were faster in only one of four longer pairs.

As a separate check, we alternated the old and new modules every ten
ticks in an ABBA sequence within one player, reversing the schedule
and varying instantiation order across four runs per scenario. Each
version ran each measured tick twice. The four-bot workload was
particularly sensitive to which ticks the module ran. Averaged over
the balanced schedule, driving took 962.13 and 963.34 µs (+0.13%)
and the four-bot match took 644.85 and 640.52 µs (−0.67%).
All eight traces matched the original longer replays. These mixed
measurements do not establish a consistent game speedup.

Minimum cold compile times changed by +4.11%, −2.46%, −1.90% and
−2.79% in table order. Each fresh Node process timed only
`WebAssembly.compile` on bytes in memory. The new modules compiled
faster in 34 of 48 pairs.

The four game modules shrank from 7,202,595 to 7,155,373 bytes
(0.66%). They lost 11,830 `local.set`, 11,830 `local.get` and
21 `local.tee` instructions. After accounting for a uniform change
to the private stack base in one scenario, 5,276 of 8,561 functions
changed. We compared instructions after skipping local operations
and grouping integer comparisons with their operand-reversed forms.
All other opcodes and immediates, including floating-point and
memory operations, matched. This checks structure. The runtime tests
also exercise the comparison results.

### Standard workloads

The eight modules had identical IR. The generated bodies lost
842 local writes and 842 local reads. Total module size fell from
2,726,259 to 2,722,735 bytes.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Values are minimum µs
per operation. The last two columns compare the new WASM64 time with
assembly and with `b47d5d7`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 332.5 | 415.2 | 492.8 | 818.7 | 1,623.3 | 1,638.1 | +392.7% | +0.9% |
| Path filling | 10.2 | 110.0 | 36.5 | 52.8 | 48.4 | 49.2 | +383.3% | +1.6% |
| Snappy repetitive | 35.5 | 46.4 | 64.3 | 89.3 | 134.3 | 135.3 | +281.3% | +0.7% |
| Snappy random | 18.7 | 18.4 | 50.0 | 65.5 | 58.4 | 58.7 | +213.6% | +0.6% |
| JSON document | 132.4 | 167.7 | 176.9 | 246.7 | 353.6 | 362.7 | +173.9% | +2.6% |
| Snappy mixed | 203.2 | 237.9 | 436.6 | 519.3 | 500.0 | 499.3 | +145.7% | -0.1% |
| Dot product | 63.1 | 392.7 | 442.8 | 449.4 | 149.5 | 150.2 | +138.0% | +0.5% |
| Byte histogram | 226.4 | 453.7 | 472.6 | 455.0 | 454.7 | 459.4 | +102.9% | +1.0% |
| Raytracing | 854.0 | 1,603.2 | 2,644.7 | 1,393.7 | 1,237.9 | 1,255.4 | +47.0% | +1.4% |
| Indexed chain | 168.5 | 168.2 | 168.2 | 167.8 | 217.4 | 216.7 | +28.6% | -0.3% |

The geometric mean of minimum time ratios rose 0.89%. The geometric
mean of median ratios fell 0.06%. We repeated both JSON workloads
using 60 alternating pairs of the same binaries. The document minimum
rose 0.14% and the tree minimum fell 0.39%. Their medians rose 0.33%
and 0.93% respectively. These follow-up samples are separate from
the default table.

## Place scalar literals at their operands

The WASM64 backend used to emit floating-point constants as signed
integers followed by reinterpretation. Single precision also needed
an integer wrap. The emitter now writes the low 32 or all 64 bits
of the IR literal directly in little-endian order. This preserves
signed zeros, subnormals, infinities and NaN payloads without a host
floating-point conversion.

A single-use scalar literal can now go straight to its operand even
when it is too large to duplicate cheaply. This also lets an earlier
load or calculation stay on the stack. For example, subtracting a
constant from a value loaded at runtime can change as follows.

```wat
;; Previous
i64.const 0x3ff4000000000000
f64.reinterpret_i64
local.set $rhs
local.get $address
f64.load
local.get $rhs
f64.sub

;; Current
local.get $address
f64.load
f64.const 1.25
f64.sub
```

The selector keeps shared floats and large integers in locals.
It retains the existing two-byte immediate rule for shared small
integers and the fallback for the reserved integer bit pattern
`int64.low`. This change does not reorder arithmetic,
memory accesses or host calls.

### Game scripts

We compared `afc30bc` and the new emitter in one headless web player.
Each scenario ran four alternating pairs in fresh Node processes.
We timed batches of 300 VM steps after 120 warmup ticks. The steps
include host callbacks and exclude compilation and GPU rendering.
The observed command counts, reported memory and work, HUD numbers,
sampled scalar state and text agreed across runs of each scenario.

| Scenario | Before µs/tick | Now µs/tick | Change | WASM bytes before | WASM bytes now | Faster pairs |
|---|---:|---:|---:|---:|---:|---:|
| Four bots | 521.68 | 529.32 | +1.46% | 1,581,799 | 1,575,284 | 2/4 |
| Driving | 980.37 | 985.49 | +0.52% | 864,454 | 851,780 | 3/4 |
| Local match without guest AI | 157.56 | 156.22 | −0.84% | 2,272,975 | 2,271,727 | 2/4 |
| Practice | 717.34 | 709.68 | −1.07% | 2,436,145 | 2,432,425 | 2/4 |

The geometric mean of minimum time ratios rose 0.01%. The longer
replays used 600 warmup and 1,200 timed steps. Driving went from
910.67 to 921.25 µs (+1.16%) and the four-bot match from 633.89
to 638.43 µs (+0.72%). Both were faster in one of four pairs.

In a separate check we alternated versions every ten ticks in an
ABBA sequence within one player. We reversed the schedule and varied
instantiation order over four runs. Each version ran each measured
tick twice. The balanced mean for driving went from 959.07 to
947.70 µs (−1.19%). The four-bot mean went from 651.34 to 654.66 µs
(+0.51%) and the winner depended on which ticks each version ran.
All eight traces agreed with the longer replays. These measurements
do not show a consistent runtime improvement.

Minimum cold compile times changed by +4.88%, −1.46%, +4.31% and
+2.70% in table order. Each fresh Node process timed only
`WebAssembly.compile` on bytes in memory. The new modules compiled
faster in 21 of 48 pairs.

The four modules shrank from 7,155,373 to 7,131,216 bytes (0.34%).
Using 933 direct f32 and 5,199 direct f64 constants removed 7,065
wrap and reinterpret instructions. The modules also lost 2,718
local writes, 2,718 local reads and 766 local tees, for a total of
13,267 fewer instructions. These are static counts.

We checked all 1,526 changed functions. After treating integer
reinterpretations of constants as raw float bits, the multiset of
literal values in each function matched. Ignoring local accesses and
grouping operand-reversed integer comparisons, the remaining opcodes
and immediates matched in order. The embedded runtimes were regenerated
because their source stamp includes the binary writer. Both runtime
payloads stayed byte-for-byte identical.

### Standard workloads

All eight modules had identical input IR and retained the same
embedded runtime code. Their combined size fell from 2,722,735 to
2,712,329 bytes. The generated bodies lost 2,118 instructions.
An IR operand with one use can still appear multiple times in WASM
when its loop is unrolled. In the indexed-chain setup, each of eight
extra copies of a mask replaces a local read.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Times are minimum µs
per operation. The last two columns compare the new WASM64 time with
assembly and with `afc30bc`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 330.8 | 416.0 | 498.6 | 813.0 | 1,624.5 | 1,602.7 | +384.4% | -1.3% |
| Path filling | 10.2 | 110.0 | 36.4 | 52.6 | 47.7 | 47.5 | +367.6% | -0.3% |
| Snappy repetitive | 35.5 | 46.5 | 63.7 | 88.4 | 134.5 | 133.5 | +276.4% | -0.8% |
| Snappy random | 18.0 | 18.2 | 49.2 | 65.4 | 58.6 | 58.9 | +227.0% | +0.4% |
| JSON document | 129.5 | 167.8 | 176.2 | 242.1 | 363.7 | 365.9 | +182.6% | +0.6% |
| Snappy mixed | 200.3 | 234.6 | 437.3 | 517.0 | 499.8 | 493.9 | +146.6% | -1.2% |
| Dot product | 64.8 | 393.6 | 440.6 | 447.5 | 149.9 | 151.1 | +133.2% | +0.8% |
| Byte histogram | 226.6 | 454.1 | 473.2 | 454.7 | 454.1 | 458.5 | +102.3% | +1.0% |
| Raytracing | 847.5 | 1,595.0 | 2,623.8 | 1,394.8 | 1,239.2 | 1,238.2 | +46.1% | -0.1% |
| Indexed chain | 168.3 | 168.1 | 167.3 | 167.6 | 217.5 | 198.3 | +17.8% | -8.9% |

The geometric mean of minimum time ratios fell 1.01% and the
geometric mean of median ratios fell 0.73%. The indexed chain ran
faster in 85 of 100 pairs. Its inner loop now compares against
65,553 iterations and 65,536 elements directly. Both checks remain.

We ran 60 more alternating pairs of each kernel using the same
binaries. The indexed-chain minimum fell 8.69% and the median fell
8.07%, with 57 faster pairs. The dot product minimum rose 3.47%
and its median rose 3.27%, with 28 faster pairs. The histogram
minimum rose 0.97% and its median rose 0.31%, with 26 faster pairs.
These repeats are separate from the default table.

## Keep jump arguments and return values on the operand stack

A loop often passes a newly computed value to its next iteration.
The previous selector wrote that value to a temporary with `local.tee`
and immediately copied it to the loop parameter. The temporary had
no later use. A simple update can now write the destination directly.

```wat
;; Previous
local.get $index
i64.const 1
i64.add
local.tee $next
local.set $index
br $loop

;; Current
local.get $index
i64.const 1
i64.add
local.set $index
br $loop
```

For an unconditional jump, the selector matches single-use results
at the top of the stack against the arguments in reverse order.
It pushes the other sources before writing any destinations. It then
pops those extra operands first and the existing stack values last.
This preserves parallel assignment even when loop parameters swap.
Passing a parameter to itself needs no copy. Conditional jumps retain
their separate paths. A first return value can stay on the stack
below the remaining results in signature order.

### Game scripts

We compared `08ca445` with the new emitter in the same headless web
player. Each scenario ran four alternating pairs in fresh Node
processes. These are minimum mean times for 300 VM steps after 120
warmup ticks, including host callbacks and excluding compilation
and GPU rendering. The recorded command counts, HUD numbers,
reported memory and work, sampled globals and text matched within
each scenario.

| Scenario | Before µs/tick | Now µs/tick | Change | WASM bytes before | WASM bytes now | Faster pairs |
|---|---:|---:|---:|---:|---:|---:|
| Local match without guest AI | 154.85 | 156.03 | +0.76% | 2,271,727 | 2,256,594 | 0/4 |
| Four bots | 523.12 | 520.40 | −0.52% | 1,575,284 | 1,562,834 | 2/4 |
| Driving | 976.54 | 969.25 | −0.75% | 851,780 | 847,432 | 3/4 |
| Practice | 730.09 | 718.26 | −1.62% | 2,432,425 | 2,417,081 | 1/4 |

The geometric mean of minimum time ratios fell 0.53%. We repeated
the local match and practice with 600 warmup and 1,200 timed ticks
in four pairs. The local match went from 133.99 to 135.91 µs
(+1.43%) and won three pairs. Practice went from 674.53 to
675.47 µs (+0.14%) and won one pair.

To balance the measured ticks we alternated the versions every ten
ticks in an ABBA sequence within one player. We reversed the sequence
and varied instantiation order over four runs of each scenario.
Each version ran each measured tick twice. The balanced mean for
the local match went from 144.99 to 143.08 µs (−1.31%), with the
winner switching when the tick schedule flipped. Practice went from
696.31 to 701.87 µs (+0.80%). All eight traces agreed with the
longer replays. These timings do not show a consistent speedup.

Minimum cold compile times changed by +4.79%, −1.25%, −1.14% and
+1.28% in table order. Each fresh Node process timed only
`WebAssembly.compile` on bytes in memory. The new modules compiled
faster in 29 of 48 pairs.

The four modules shrank from 7,131,216 to 7,083,941 bytes (0.66%).
They declare 16,115 fewer locals (8.36%). Removing 14,630 local
tees, 1,493 local reads and 1,493 local writes saved 17,616
instructions. These are static counts. Across all 3,175 changed
functions, every opcode and immediate other than local accesses
matched in order. A separate loop test checked 147,456 results
against a reference implementation of parallel assignment. Cases
included permutations, unchanged parameters and up to 130 values
plus the loop counter.

### Standard workloads

The eight modules had identical input IR before and after the change.
Their combined size fell from 2,712,329 to 2,708,564 bytes. The
generated bodies lost 927 locals and 1,469 instructions. All
non-local instructions matched, including the vector helpers.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Times are minimum µs
per operation. The last two columns compare the new WASM64 time with
assembly and with `08ca445`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 327.6 | 413.0 | 491.4 | 809.3 | 1,596.0 | 1,552.2 | +373.8% | -2.7% |
| Path filling | 10.2 | 109.9 | 36.3 | 52.7 | 48.4 | 47.5 | +366.3% | -1.9% |
| Snappy repetitive | 35.3 | 46.6 | 63.4 | 88.7 | 113.6 | 136.9 | +288.0% | +20.5% |
| Snappy random | 17.9 | 18.0 | 50.3 | 65.6 | 60.3 | 59.4 | +231.4% | -1.5% |
| JSON document | 132.7 | 167.8 | 174.6 | 240.6 | 353.1 | 342.9 | +158.5% | -2.9% |
| Snappy mixed | 200.5 | 234.9 | 434.9 | 516.4 | 499.4 | 502.8 | +150.8% | +0.7% |
| Dot product | 69.1 | 390.7 | 442.9 | 448.1 | 153.5 | 149.3 | +116.1% | -2.7% |
| Byte histogram | 226.7 | 453.9 | 473.1 | 455.0 | 461.9 | 463.1 | +104.3% | +0.3% |
| Raytracing | 847.9 | 1,605.2 | 2,831.6 | 1,397.0 | 1,263.2 | 1,263.9 | +49.1% | +0.1% |
| Indexed chain | 168.4 | 168.5 | 168.1 | 167.6 | 200.1 | 195.7 | +16.2% | -2.2% |

Six of ten minima improved. The geometric mean of minimum time
ratios rose 0.56% and the geometric mean of median ratios fell
0.23%. The largest swing was repetitive Snappy. Its old minimum
of 113.6 µs was far below the second fastest old sample of 139.1 µs.

We repeated all three Snappy workloads for 100 alternating pairs
using the same binaries. The repetitive minimum went from 109.14
to 110.43 µs (+1.19%). The new version won 62 pairs and its median
fell 1.21%. Only one old and four new samples were as fast as the
old minimum from the ten-sample run. The mixed minimum fell 0.18%
and the random minimum rose 0.32%. These extra samples are separate
from the default table.

## Store a shared result with local.tee

Guarded scripts record the memory used by a call and then compare
the same value with the peak. The selector saved the sum to a local,
pushed the destination and reloaded the sum. It now pushes the
destination before the expression. A single `local.tee` saves the
value for the later comparison and leaves it ready for the store.

```wat
;; Previous
local.get $used
i64.const 544
i64.add
local.set $newUsage
local.get $address
local.get $newUsage
i64.store

;; Current
local.get $address
local.get $used
i64.const 544
i64.add
local.tee $newUsage
i64.store
```

The same rule applies to other shared results immediately followed
by a store in the same block. The destination must be independent
of the result. It can be a plain address or a context field with
a known non-wrapping offset. Displaced raw pointers keep their
explicit wrapping addition. Only the destination read moves.
The expression, memory accesses and runtime guards retain their
original order.

### Game scripts

We compared `edd872e` with the new emitter in the same headless web
player. Each scenario ran four alternating pairs in fresh Node
processes. These are minimum mean times for 300 VM steps after 120
warmup ticks, including host callbacks and excluding compilation
and GPU rendering. The recorded command counts, HUD numbers,
reported memory and work, sampled globals and text matched within
each scenario.

| Scenario | Before µs/tick | Now µs/tick | Change | WASM bytes before | WASM bytes now | Faster pairs |
|---|---:|---:|---:|---:|---:|---:|
| Practice | 725.72 | 727.09 | +0.19% | 2,417,081 | 2,412,434 | 3/4 |
| Four bots | 526.98 | 524.14 | −0.54% | 1,562,834 | 1,559,375 | 2/4 |
| Local match without guest AI | 155.42 | 154.43 | −0.64% | 2,256,594 | 2,251,257 | 2/4 |
| Driving | 983.43 | 976.05 | −0.75% | 847,432 | 844,713 | 4/4 |

The geometric mean of minimum time ratios fell 0.44%. We repeated
the local and four-bot matches with 600 warmup and 1,200 timed ticks
over four pairs. The local match went from 133.21 to 135.12 µs
(+1.44%) and won one pair. The four-bot match went from 634.18 to
641.65 µs (+1.18%) and lost all four pairs.

To balance the measured ticks we alternated versions every ten
ticks in an ABBA sequence within one player. We reversed the schedule
and varied instantiation order across four runs of each scenario.
Each version ran each measured tick twice. The local match went from
145.48 to 144.97 µs (−0.35%) and the four-bot match went from
643.73 to 643.41 µs (−0.05%) on these balanced means. The winner
switched with the schedule. All eight traces matched the longer
replays. These timings do not show a consistent speedup.

Minimum cold compile times changed by −1.13%, −0.83%, +2.00% and
+2.33% in table order. Each fresh Node process timed only
`WebAssembly.compile` on bytes in memory. The new modules compiled
faster in 25 of 48 pairs.

The four modules shrank from 7,083,941 to 7,067,779 bytes (0.23%).
They lost 7,983 local reads and 7,983 local writes and gained 7,983
`local.tee` instructions, saving 7,983 instructions in total. These
are static counts. Across all 5,208 changed functions, every opcode
and immediate other than local accesses matched in order. Expanding
tees back to a write and a read exposed 7,827 moved destination
reads. None crossed a write to that local or a control boundary.

### Standard workloads

The eight modules had identical input IR before and after the
change. Their combined size fell from 2,708,564 to 2,705,960 bytes.
The generated bodies lost 1,302 instructions. The affected code
includes output helpers, so these static savings also include
instructions outside the timed loops.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Times are minimum µs
per operation. The last two columns compare the new WASM64 time with
assembly and with `edd872e`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 328.6 | 417.6 | 495.1 | 824.2 | 1,583.6 | 1,571.1 | +378.2% | -0.8% |
| Path filling | 10.2 | 109.8 | 36.4 | 52.9 | 48.0 | 48.3 | +374.4% | +0.5% |
| Snappy repetitive | 35.5 | 46.2 | 63.2 | 89.2 | 132.5 | 133.1 | +275.3% | +0.4% |
| Snappy random | 17.7 | 18.1 | 49.8 | 64.6 | 58.5 | 58.7 | +230.7% | +0.4% |
| JSON document | 130.5 | 167.5 | 175.2 | 239.7 | 341.0 | 363.5 | +178.4% | +6.6% |
| Snappy mixed | 200.8 | 234.3 | 433.5 | 518.8 | 502.5 | 505.5 | +151.7% | +0.6% |
| Dot product | 64.8 | 391.4 | 440.7 | 444.6 | 147.6 | 148.9 | +129.8% | +0.9% |
| Byte histogram | 226.0 | 452.1 | 471.9 | 454.8 | 461.8 | 462.8 | +104.8% | +0.2% |
| Raytracing | 849.4 | 1,601.6 | 2,714.2 | 1,392.7 | 1,249.8 | 1,262.0 | +48.6% | +1.0% |
| Indexed chain | 168.1 | 168.1 | 167.8 | 166.9 | 196.7 | 195.4 | +16.3% | -0.6% |

The geometric mean of minimum time ratios rose 0.90% and the
geometric mean of median ratios rose 0.21%. JSON document had the
largest change in minimum time (+6.59%). Its medians were 393.95
and 393.96 µs. The 1,151-byte region between its clock calls and
the parser and digest functions were byte-for-byte identical.

In a separate repeat of 100 alternating pairs, the JSON document
minimum again rose, from 331.08 to 352.45 µs (+6.45%). The median
rose from 389.82 to 395.59 µs (+1.48%). The new version won 45 of
those pairs and 52 of the original 100. The increase in minimum
time repeated, but its cause is unresolved. The table uses only
the original run.

## Lean WASM64 function entry and direct exits

In the earlier build, a leaf function with no local storage still
subtracted its frame size from the incoming stack top and saved the
result to an unused local. The limit check and the stack reservation
are distinct. The check must still trap on the same call even when
the frame address is unused.

The emitter now checks the original limit in every ordinary function.
It computes the frame base only for functions that address a slot or
pass a reduced stack top to a direct or indirect Nifty call. A frame
local with an index below 128 takes one byte to address. At index
128 and above the emitter reuses the hidden stack parameter so that
each access still takes one index byte. The caller's stack value
is unchanged. Host calls have their own calling convention.

An earlier candidate reused the parameter for every frame. That
reduced the combined game modules by only 108 more bytes and slowed
the indexed chain. In 100 alternating pairs the minimum rose 5.71%
and the median rose 6.13%. Swapping just the frame local in the
measured function reproduced the slowdown with the original exit
code. Retaining the dedicated local also helped dot product in
the same comparison. The tables below use the revised emitter.

An empty block that only returns from a void function no longer needs
a separate WASM scope. A conditional branch can target the implicit
function label at the current nesting depth. An unconditional jump
can return immediately. A final void return in the direct layout
falls through to the end. The dispatcher still explicitly returns
from its loop, and typed return bundles retain their result handling.

### Game replays

We compared `9ec2c00` and the new emitter in the same headless web
player on a Ryzen 9 5900X running Windows AMD64 and Node 24.22.3.
The table gives the minimum of four mean times per version, in µs
per tick. Each run used a fresh process, 120 warmup ticks and 300
measured ticks. We alternated the execution order. The timer
includes host callbacks and excludes compilation and GPU rendering.

| Scenario | Before µs/tick | Now µs/tick | Change | WASM bytes before | WASM bytes now | Faster pairs |
|---|---:|---:|---:|---:|---:|---:|
| Four bots | 520.84 | 524.22 | +0.65% | 1,559,375 | 1,534,480 | 1/4 |
| Driving | 978.48 | 981.68 | +0.33% | 844,713 | 826,571 | 1/4 |
| Practice | 734.11 | 724.49 | −1.31% | 2,412,434 | 2,381,117 | 1/4 |
| Local match without guest AI | 155.66 | 152.67 | −1.92% | 2,251,257 | 2,221,734 | 3/4 |

The geometric mean of the minimum time ratios fell 0.57%. The new
build won six of 16 pairs. The minimum for practice improved even
though the median rose from 744.30 to 770.25 µs. Across all 32 runs,
the recorded command counts, HUD numbers, reported peak memory and
work, sampled globals and text matched within each scenario.

Minimum cold compilation times fell by 1.67%, 0.23%, 0.44% and 0.50%
in table order. Each fresh Node process timed only
`WebAssembly.compile` on bytes in memory. There were 12 measured
pairs per module.

For a longer comparison we alternated versions every ten ticks
within one player. We reversed the schedule and varied instantiation
order over four runs per scenario. After 600 warmup ticks, each
version ran each of the next 1,200 ticks twice. These are balanced
means. The recorded traces agreed across all four runs per scenario.

| Scenario | Before µs/tick | Now µs/tick | Change |
|---|---:|---:|---:|
| Driving | 928.19 | 933.40 | +0.56% |
| Local match without guest AI | 145.34 | 146.09 | +0.51% |
| Four bots | 638.46 | 639.03 | +0.09% |
| Practice | 699.53 | 698.07 | −0.21% |

Driving was slightly slower in all four longer runs. The winner in
both matches switched with the tick schedule. These replays show
no consistent overall speedup.

Across the four modules, 3,442 functions skipped the frame
subtraction and 133 reused the incoming stack parameter. The
emitter eliminated 3,575 locals, 11,088 block scopes and 44,504
instructions in total. The combined size fell from 7,067,779 to
6,963,902 bytes (1.47%). These are static counts.

We decoded both sets of functions and compared the stack checks,
then followed both arms of each reachable conditional branch.
After accounting for local renumbering, frame setup and direct
exits, the instruction and operand comparisons matched. Separate
tests exercised nested early returns and call chains just below,
at and above the stack limit.

### Standard workloads

The eight modules had byte-identical input IR between builds. Their
combined size fell from 2,705,960 to 2,699,032 bytes. The generated
bodies lost 934 instructions and 158 local declarations. For dot product,
byte histogram and indexed chain, the instructions between the clock
calls matched the original build byte for byte.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Times are minimum µs
per operation. The last two columns compare the new WASM64 time with
assembly and with `9ec2c00`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Path filling | 10.2 | 110.0 | 36.5 | 52.8 | 46.7 | 48.5 | +375.6% | +3.7% |
| JSON tree | 338.8 | 418.6 | 502.7 | 834.1 | 1,562.7 | 1,598.2 | +371.7% | +2.3% |
| Snappy random | 18.0 | 18.1 | 49.9 | 66.3 | 59.4 | 59.0 | +228.0% | -0.6% |
| Snappy repetitive | 35.6 | 46.4 | 63.6 | 88.7 | 134.3 | 110.5 | +210.2% | -17.7% |
| JSON document | 131.0 | 167.8 | 175.5 | 240.2 | 345.4 | 346.1 | +164.2% | +0.2% |
| Snappy mixed | 202.0 | 237.1 | 435.8 | 519.8 | 496.3 | 494.8 | +144.9% | -0.3% |
| Dot product | 66.5 | 391.3 | 442.3 | 448.2 | 148.6 | 148.7 | +123.6% | +0.1% |
| Byte histogram | 226.0 | 452.1 | 472.6 | 454.3 | 464.7 | 465.6 | +106.0% | +0.2% |
| Raytracing | 863.5 | 1,626.0 | 2,714.3 | 1,403.9 | 1,243.4 | 1,239.3 | +43.5% | -0.3% |
| Indexed chain | 168.3 | 168.5 | 167.9 | 167.6 | 197.5 | 198.6 | +18.0% | +0.6% |

The geometric mean of minimum time ratios fell 1.38%. The geometric
mean of median ratios rose 0.71%. A single workload accounted for
the aggregate improvement. Repetitive compression had a 17.72%
lower minimum across ten pairs. The other nine minima together
rose 0.63% by geometric mean.

We ran 100 additional alternating pairs for the three Snappy inputs,
JSON tree and path filling using the same binaries. These extra
samples are separate from the default table.

| Workload | Before µs | Now µs | Minimum change | Median change | Faster pairs |
|---|---:|---:|---:|---:|---:|
| Path filling | 48.94 | 49.41 | +0.95% | +1.56% | 45/100 |
| Snappy random | 56.73 | 56.75 | +0.04% | +0.44% | 43/100 |
| JSON tree | 1,571.39 | 1,564.34 | -0.45% | +0.26% | 44/100 |
| Snappy repetitive | 110.38 | 109.82 | -0.51% | +0.33% | 55/100 |
| Snappy mixed | 477.15 | 473.58 | -0.75% | -0.02% | 51/100 |

The large minimum improvement for repetitive compression did
not repeat. The path filling minimum and median rose in both
runs. The consistent benefit across these workloads and the game
scripts was reduced module size.

## Keep shared integer inputs on the WASM64 stack for branches

In guarded scripts, a depth check reads the current depth and the
limit from the same context. The successful path needs the depth
again. The old emitter saved the depth to a local, loaded the limit,
then fetched the depth back for the comparison.

```wat
;; Before
local.get $context
i64.load offset=24 align=1
local.set $depth
local.get $context
i64.load offset=32 align=1
local.get $depth
i64.le_s
br_if $tooDeep

;; After
local.get $context
i64.load offset=24 align=1
local.tee $depth
local.get $context
i64.load offset=32 align=1
i64.ge_s
br_if $tooDeep
```

The comparison now has the operands in the opposite order.
The emitter reverses the integer relation and still handles the
fall-through arm independently. The same pattern applies when a
branch compares a sum with a counter loaded through a pointer.
Only a contiguous chain of dependent loads can separate the
shared load or sum from the comparison. The matching comparison
consumes the stack copy. Other uses still read the local.

The order of memory accesses, including volatile reads, stays the
same. The emitter keeps the limits and all branches intact. Floating-point
comparisons use their existing path.

### Game replays

We compared `71bb12a` and the new emitter in one headless web
player on a Ryzen 9 5900X running Windows AMD64 and Node 24.22.3.
The times below are the minimum of four mean times per version, in
µs per tick. We alternated the execution order, starting a fresh
process for each run with 120 warmup ticks and 300 measured ticks.
The timer includes host callbacks and excludes compilation and GPU
rendering.

| Scenario | Before µs/tick | Now µs/tick | Change | WASM bytes before | WASM bytes now | Faster pairs |
|---|---:|---:|---:|---:|---:|---:|
| Local match without guest AI | 153.93 | 156.17 | +1.46% | 2,221,734 | 2,211,141 | 2/4 |
| Practice | 717.63 | 717.79 | +0.02% | 2,381,117 | 2,370,083 | 3/4 |
| Driving | 976.33 | 975.83 | −0.05% | 826,571 | 821,685 | 2/4 |
| Four bots | 525.92 | 524.68 | −0.24% | 1,534,480 | 1,525,956 | 4/4 |

The new build won 11 of 16 pairs. The geometric mean of the minimum
time ratios rose 0.30%. Across all 32 runs, the recorded command counts,
HUD numbers, reported peak memory and work, sampled globals and text
agreed within each scenario.

Minimum cold compilation times changed by +0.32%, −0.41%, +1.67%
and +0.74% in table order. We timed `WebAssembly.compile` on bytes
already in memory, using fresh Node processes and 12 measured pairs
per module.

We also switched versions every ten ticks in one player, varying
both the schedule and the instantiation order across four runs per
scenario. After 600 warmup ticks, each version ran each of the next
1,200 ticks twice. The table below shows the mean of those matched
samples.

| Scenario | Before µs/tick | Now µs/tick | Change |
|---|---:|---:|---:|
| Four bots | 643.13 | 650.35 | +1.12% |
| Local match without guest AI | 141.05 | 141.29 | +0.17% |
| Practice | 705.35 | 706.20 | +0.12% |
| Driving | 934.11 | 931.10 | −0.32% |

The recorded traces matched across all four runs of each scenario.
In both matches the winner switched with the tick schedule. The
replays show no consistent speedup.

The four modules shrank from 6,963,902 to 6,928,865 bytes (0.50%).
Decoding 8,561 functions showed 17,212 fewer `local.get` instructions.
Of these sites, 7,483 matched the direct limit load and 9,704 matched
the pointer and counter loads. Another 25 used other addresses.
The counts describe the generated code, independently of how often
a given check runs.

We checked that each changed sequence replaced a `local.set` with a
`local.tee`, preserved the intervening loads, removed one read of
the same local and used the equivalent integer predicate. The remaining
instructions, including branch targets, matched byte for byte. A separate
test compared 7,892,352 branch decisions and subsequent uses against
a BigInt reference across all six comparisons, both operand orders,
both fall-through choices and eight signed and unsigned integer types.

### Standard workloads

The eight modules had byte-identical input IR between builds. JSON
document lost 17 local reads, JSON tree 16, Snappy three and path
filling one. The other four modules were byte-identical. Together
the modules shrank by 75 bytes, from 2,699,032 to 2,698,957.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Times are minimum µs
per operation. The last two columns compare the new WASM64 time with
assembly and with `71bb12a`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 327.5 | 416.3 | 493.0 | 815.7 | 1,574.1 | 1,593.8 | +386.7% | +1.2% |
| Path filling | 10.2 | 110.2 | 36.5 | 53.1 | 47.9 | 49.1 | +381.8% | +2.5% |
| Snappy random | 18.4 | 17.8 | 49.7 | 65.6 | 61.2 | 61.3 | +233.2% | +0.2% |
| Snappy repetitive | 35.7 | 46.4 | 63.4 | 89.0 | 136.1 | 117.7 | +229.4% | -13.5% |
| JSON document | 133.4 | 166.9 | 175.4 | 241.6 | 357.2 | 351.2 | +163.3% | -1.7% |
| Snappy mixed | 201.6 | 236.4 | 436.4 | 515.3 | 513.6 | 508.6 | +152.3% | -1.0% |
| Dot product | 63.6 | 393.2 | 440.6 | 447.4 | 146.8 | 148.7 | +133.8% | +1.3% |
| Byte histogram | 226.8 | 453.7 | 472.9 | 453.9 | 461.1 | 469.3 | +106.9% | +1.8% |
| Raytracing | 855.4 | 1,607.8 | 2,709.0 | 1,384.4 | 1,286.8 | 1,306.1 | +52.7% | +1.5% |
| Indexed chain | 168.4 | 168.4 | 168.2 | 167.6 | 197.9 | 197.6 | +17.3% | -0.1% |

The geometric mean of minimum time ratios fell 0.89%, while the
geometric mean of median time ratios rose 0.34%. The minimum for
byte histogram rose 1.77% with identical binaries.

The large change for repetitive compression came from ten pairs.
We repeated Snappy, JSON tree and path filling with 100 alternating
pairs each. These measurements are separate from the defaults above.
The times are minimum µs per operation.

| Workload | Before | Now | Minimum change | Median change | Faster pairs |
|---|---:|---:|---:|---:|---:|
| Snappy mixed | 473.60 | 474.69 | +0.23% | -0.45% | 60/100 |
| Snappy random | 56.63 | 56.39 | -0.41% | +0.14% | 42/100 |
| Snappy repetitive | 109.95 | 109.48 | -0.43% | +0.58% | 48/100 |
| JSON tree | 1,570.74 | 1,563.86 | -0.44% | +0.54% | 50/100 |
| Path filling | 48.92 | 48.47 | -0.93% | +0.60% | 46/100 |

The large improvement for repetitive compression and the higher
minima for path filling and JSON tree did not repeat. The reliable
benefit here is smaller modules, especially for guarded game code.

## Fold short-circuit integer bounds into one WASM64 branch

A common guard tests whether a signed index falls outside a range.
The previous emitter compared against the lower bound, passed the
result to a Boolean parameter and branched around the upper test if
the index was already too small. Both paths widened the comparison
result to i64. The final branch narrowed the Boolean back to i32.

When the lower bound is zero, the unsigned representation of every
negative index exceeds any nonnegative signed upper bound. The
fall-through version of `x < 0 or x > 262143` can therefore branch
to the valid case with just four instructions.

```wat
local.get $x
i64.const 262143
i64.le_u
br_if $valid
```

For other lower bounds the emitter compares the wrapping difference
`x - lo` with `hi - lo` as unsigned 64-bit values. It also handles
the complementary AND and exclusive upper bounds. Unknown bounds
and empty intervals retain the original code.

Both tests must use the same signed value. Only the comparison and
an optional constant used solely by it can occupy the second block.
The emitter checks incoming edges and all uses of the Boolean results
before dropping the short-circuit scope and its two Boolean locals. A read,
store, call, additional predecessor or extra use keeps the original
control flow. The dispatcher and floating-point comparisons are
unchanged.

We compared `8d3336b` with the new emitter on Windows AMD64, using
a Ryzen 9 5900X and Node 24.22.3.

### Isolated range check

To measure the check itself we built a loop directly in the verified
IR used by the selector tests. The same input went to both emitters.
The loop counts out-of-range values in an array of 262,144 signed
64-bit indices. Valid indices are 0 through 262,143 inclusive.
Invalid inputs were split approximately equally between negative
values and values above the upper bound. We shuffled the inputs
with a different deterministic seed for each process.

Each of ten fresh Node processes instantiated both modules. For
each input distribution it discarded 32 warmup pairs, then measured
ten pairs with alternating order. The timer covered one call to the
exported function per sample, excluding data generation and result
checks. We checked every returned count against the input array.
Times are µs per scan of the full array.

| Rejected indices | Min before | Min now | Min change | Median before | Median now | Faster pairs |
|---|---:|---:|---:|---:|---:|---:|
| 131,072 (50%) | 861.90 | 751.90 | −12.76% | 914.95 | 793.60 | 100/100 |
| 2,621 (about 1%) | 211.10 | 135.00 | −36.05% | 216.05 | 138.55 | 100/100 |
| 0 | 190.70 | 120.20 | −36.97% | 199.70 | 123.95 | 98/100 |

The loop executes the same check on every element. That makes it
sensitive to the cost of the branch. Whole game ticks also spend
time on unrelated work, including host calls.

### Game replays

Both versions used the same headless web player. Each time is
the minimum of four means in µs per tick. We alternated versions,
using a fresh process, 120 warmup ticks and 300 measured ticks per
run. The timer includes host callbacks and excludes compilation
and GPU rendering.

| Scenario | Before µs/tick | Now µs/tick | Change | WASM bytes before | WASM bytes now | Faster pairs |
|---|---:|---:|---:|---:|---:|---:|
| Driving | 974.85 | 984.54 | +0.99% | 821,685 | 821,685 | 0/4 |
| Four bots | 525.26 | 527.30 | +0.39% | 1,525,956 | 1,524,530 | 2/4 |
| Local match without guest AI | 153.19 | 152.68 | −0.33% | 2,211,141 | 2,206,607 | 4/4 |
| Practice | 739.06 | 718.94 | −2.72% | 2,370,083 | 2,366,025 | 2/4 |

The driving modules were byte-identical. The difference in driving
time gives some context for the small timing shifts here. The
geometric mean of the four minimum time ratios fell 0.43%. All 32
runs agreed within each scenario on command counts, numeric HUD
values, reported peak memory and work, sampled globals and text.

Minimum cold compilation times changed by +2.48%, −0.28%, +3.75%
and +1.26% in table order. Each fresh Node process measured only
`WebAssembly.compile` on bytes in memory, with 12 measured pairs
per scenario.

We also alternated versions every ten ticks within one player.
Four runs per scenario varied the schedule and instantiation order.
After 600 warmup ticks, each version executed each of the next 1,200
ticks twice. The following times are the means of those matched
samples.

| Scenario | Before µs/tick | Now µs/tick | Change |
|---|---:|---:|---:|
| Driving | 929.93 | 932.60 | +0.29% |
| Local match without guest AI | 150.25 | 149.88 | −0.24% |
| Practice | 704.19 | 698.69 | −0.78% |
| Four bots | 650.28 | 642.69 | −1.17% |

All four long runs in each scenario produced the same recorded traces.
Practice improved in three of four runs. The local match improved in
only one of four. With four bots the winner switched when we reversed
the tick schedule. Small changes in these means should be interpreted
with caution.

The emitter combined 435 range checks in 341 functions. Across the
four modules it eliminated 435 branch instructions, 435 block scopes,
870 local declarations and 6,386 instructions in total. The modules
shrank from 6,928,865 to 6,918,847 bytes (0.14%). A helper for tile
indices went from 190 to 175 instructions.

We decoded all 8,561 functions and checked that the ordered sequences
of load, store and call instructions were unchanged. For each changed
function we independently derived the bounds, predicate and branch
target from the old checks and compared them with the emitted unsigned
tests. All 435 matched. A separate test compared 10,524,672 decisions
from 512 generated modules against a BigInt reference. It covered
both branch layouts, all signed widths, inclusive and exclusive
bounds, and intervals crossing zero.

### Standard workloads

None of the eight standard modules contained an eligible range
branch. All eight had byte-identical input IR and byte-identical
WASM64 output between builds. The two WASM64 columns below are
independent measurements of that same code.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Times are minimum µs
per operation. The last two columns compare the new WASM64 time with
assembly and with `8d3336b`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 344.5 | 432.2 | 511.8 | 868.6 | 1,611.8 | 1,591.9 | +362.1% | -1.2% |
| Path filling | 10.4 | 112.8 | 37.1 | 53.6 | 49.1 | 47.9 | +360.7% | -2.4% |
| Snappy repetitive | 36.1 | 47.0 | 65.6 | 92.4 | 114.0 | 115.1 | +219.3% | +1.0% |
| Snappy random | 19.1 | 18.8 | 50.8 | 67.6 | 59.3 | 59.4 | +211.3% | +0.1% |
| JSON document | 138.0 | 173.6 | 181.4 | 247.1 | 343.3 | 358.5 | +159.7% | +4.4% |
| Snappy mixed | 207.5 | 238.6 | 455.2 | 544.0 | 502.5 | 503.9 | +142.9% | +0.3% |
| Dot product | 67.2 | 398.0 | 445.1 | 453.1 | 148.2 | 148.4 | +120.8% | +0.1% |
| Byte histogram | 227.1 | 455.3 | 474.4 | 456.9 | 463.8 | 460.4 | +102.8% | -0.7% |
| Raytracing | 893.0 | 1,672.0 | 2,796.0 | 1,424.3 | 1,272.1 | 1,270.1 | +42.2% | -0.2% |
| Indexed chain | 168.5 | 168.4 | 168.2 | 167.6 | 196.6 | 197.0 | +16.9% | +0.2% |

The minimum time differences here reflect run-to-run variation.
For example, JSON document rose 4.40% at the minimum, fell 1.76%
at the median and split the 100 pairs evenly. The two runs executed
identical bytes. The isolated scan and the game scenarios above
exercise the new code.

## Branch directly from short-circuit Boolean tests

In a short-circuit OR the first test can take the true exit immediately.
In an AND it can take the false exit. The previous WASM64 emitter often
forwarded that result to a Boolean block parameter, then tested the
parameter to decide which exit to take. This required a local and a
round trip between WASM's i32 predicates and the IR's i64 carriers.

The emitter now sends the short-circuit edge directly to the known
exit. The remaining path evaluates the right-hand side and branches
on its result. This also lets adjacent comparisons feed branches
directly. The lowering leaves loads, calls and potential traps on the
same paths as before.

The rewrite requires a private right-hand side and a join with just
two incoming edges. The join must do nothing except branch on its
only parameter. The direct exit must be forward and need no argument
copies. The emitter leaves candidate bounds checks for the earlier
[unsigned range optimization](#fold-short-circuit-integer-bounds-into-one-wasm64-branch).
It rebuilds the structured labels and retains the original layout if
the new edges would require a dispatcher.

We compared `b3a01c6` and the new emitter on Windows AMD64 with a
Ryzen 9 5900X and Node 24.22.3.

### Isolated short-circuit loop

We built a loop from the same verified IR with both emitters. It
counts pairs of signed 32-bit integers matching `x < 0 or y > 262143`.
The load of `y` must happen only when `x` is nonnegative. We varied
the fraction of negative first fields, chose the second field above
the threshold about one eighth of the time and shuffled the pairs.

Ten fresh Node processes instantiated both versions. Each process
discarded 32 pairs per distribution and measured ten alternating
pairs, checking every result against a reference count. The timer
covered one call scanning 262,144 pairs, excluding setup and input
generation. Times are in µs per scan.

We first tested skip rates of 0%, 1%, 50% and 100%. The minimum
time fell by 9.20%, 8.37% and 9.13% for the three skewed cases,
respectively. It rose 1.38% for the even split. We repeated the
test with different seeds and four more distributions.

| Second reads skipped | Min before | Min now | Min change | Median change | Faster pairs |
|---|---:|---:|---:|---:|---:|
| 50% | 855.6 | 867.0 | +1.33% | +1.17% | 21/100 |
| 25% | 627.3 | 622.2 | −0.81% | −0.06% | 43/100 |
| 75% | 542.5 | 524.9 | −3.24% | −3.51% | 98/100 |
| 10% | 470.3 | 452.0 | −3.89% | −3.98% | 93/100 |
| 90% | 307.3 | 288.1 | −6.25% | −8.82% | 94/100 |
| 1% | 387.9 | 356.8 | −8.02% | −8.41% | 96/100 |
| 100% | 157.5 | 142.8 | −9.33% | −9.11% | 93/100 |
| 0% | 372.7 | 337.6 | −9.42% | −9.41% | 98/100 |

The small regression on randomly balanced inputs repeated. The
largest gains came when the first test usually took the same path.

### Game replays

Each time is the minimum of four means in µs per tick. We
alternated versions, starting the same headless web player in a
fresh process with 120 warmup ticks and 300 measured ticks per
run. The timer includes host callbacks and excludes compilation
and GPU rendering.

| Scenario | Before µs/tick | Now µs/tick | Change | WASM bytes before | WASM bytes now | Faster pairs |
|---|---:|---:|---:|---:|---:|---:|
| Four bots | 514.15 | 525.45 | +2.20% | 1,524,530 | 1,516,617 | 1/4 |
| Local match without guest AI | 153.21 | 153.94 | +0.48% | 2,206,607 | 2,195,753 | 2/4 |
| Driving | 974.45 | 967.64 | −0.70% | 821,685 | 819,086 | 3/4 |
| Practice | 721.65 | 714.98 | −0.92% | 2,366,025 | 2,354,862 | 1/4 |

The geometric mean of minimum time ratios rose 0.25%. All 32
runs agreed within each scenario on command counts, numeric HUD
values, reported peak memory and work, sampled globals and text.

Minimum cold compilation times changed by +1.59%, +2.36%, −1.62%
and −6.26% in table order. Each fresh Node process measured only
`WebAssembly.compile` on bytes in memory, with 12 measured pairs
per scenario.

We also alternated versions every ten ticks within one player.
Four runs per scenario varied the schedule and instantiation order.
After 600 warmup ticks, each version executed each of the next 1,200
ticks twice. The table shows means for those matched samples.

| Scenario | Before µs/tick | Now µs/tick | Change |
|---|---:|---:|---:|
| Driving | 952.09 | 952.70 | +0.06% |
| Local match without guest AI | 144.69 | 144.01 | −0.47% |
| Four bots | 690.35 | 682.84 | −1.09% |
| Practice | 715.60 | 704.35 | −1.57% |

All four longer runs of each scenario produced the same recorded
traces. Practice improved in three runs. In the other scenarios the
winner switched with the tick schedule. The apparent slowdown with
four bots in the short runs did not repeat.

Of 8,561 functions, 1,397 changed. The four modules shrank from
6,918,847 to 6,886,318 bytes (0.47%). They lost 20,668 instructions,
including 3,529 i32 wraps and 3,529 unsigned extensions, plus 3,522
local declarations. We decoded both sets of functions and compared
the ordered load, store, division and call instructions. These matched.

A separate test checked 2,954,880 branch decisions across 432
modules with signed, unsigned and floating-point inputs. It checked
whether the right-hand side ran by observing a volatile store.
The test covered both short-circuit directions, both branch layouts,
all six comparisons on each side and 285,188 cases involving
unordered floating-point comparisons.

We also generated chains of two to 128 short-circuit tests with
shared exits. The previous and new emitters both matched the
reference result and the precise set of evaluated operands on
112,000 inputs.

### Standard workloads

All eight standard modules had byte-identical input IR and
byte-identical WASM64 output between builds. The two WASM64 columns
below measure the same code independently.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Times are minimum µs
per operation. The last two columns compare the new WASM64 time with
assembly and with `b3a01c6`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Path filling | 10.2 | 110.1 | 36.4 | 52.8 | 48.0 | 48.5 | +376.6% | +1.0% |
| JSON tree | 332.6 | 415.5 | 492.3 | 850.6 | 1,598.4 | 1,585.0 | +376.6% | -0.8% |
| Snappy repetitive | 35.4 | 46.2 | 63.7 | 89.9 | 126.8 | 113.5 | +220.9% | -10.5% |
| Snappy random | 18.4 | 17.9 | 49.7 | 65.8 | 59.6 | 58.1 | +216.5% | -2.5% |
| JSON document | 132.2 | 168.2 | 179.8 | 242.9 | 345.9 | 348.8 | +163.8% | +0.8% |
| Snappy mixed | 202.5 | 234.2 | 435.9 | 516.7 | 501.5 | 498.3 | +146.0% | -0.7% |
| Dot product | 64.5 | 392.9 | 442.9 | 448.3 | 155.4 | 155.1 | +140.5% | -0.2% |
| Byte histogram | 225.6 | 453.1 | 473.4 | 455.5 | 466.4 | 462.0 | +104.8% | -0.9% |
| Raytracing | 851.4 | 1,603.2 | 2,945.3 | 1,384.6 | 1,230.0 | 1,255.7 | +47.5% | +2.1% |
| Indexed chain | 169.2 | 168.0 | 168.0 | 168.2 | 197.5 | 196.2 | +16.0% | -0.7% |

Treat these differences as measurement variation. For example,
the minimum for repetitive compression fell 10.51% even though the
binaries were identical. The median fell 0.88%, and the second
version was faster in four of ten pairs. The game replays and
the isolated loop above exercise the new lowering.

## Combine constant displacements in WASM64 address chains

An indexed field in a global array often involves two constant
offsets. One locates the array and the other selects a field in
the indexed record. For example, one game calculated the address
of a floating-point load like this.

```text
before    ((globals + 1024) + (index << 7)) + 72
now       (globals + (index << 7)) + 1096
```

This saves one `i64.const` and one `i64.add`. The emitter tracks the
preceding displacement through single-use address calculations in
the same basic block. It combines constants at the later addition,
including constant indices already scheduled for emission at their
use. It leaves the globals pointer load, dynamic indices and memory
operations in their original order. A shared pointer retains its
full value.

Address arithmetic wraps modulo 2⁶⁴. Folding a positive displacement
into the memory instruction itself could trap on an address that
should wrap. We keep explicit wrapping addition for arbitrary
pointers. The existing frame and context rules still apply.

We compared `8b06613` with the new emitter on Windows AMD64 using a
Ryzen 9 5900X and Node 24.22.3.

### Isolated address calculations

We repeated the [short-circuit scan](#isolated-short-circuit-loop)
with an array offset of 1,024 and field offsets of 72 and 76.
Each field access computed its own address from the same base and
index. The input layout, predicate and number of reads were the
same in both versions.

Ten fresh Node processes each ran 32 warmup pairs and ten measured
pairs per distribution. Execution order alternated and every result
matched an independent reference count. Times are µs per scan of
262,144 pairs.

| Second reads skipped | Min before | Min now | Min change | Median change | Faster pairs |
|---|---:|---:|---:|---:|---:|
| 50% | 1,059.1 | 1,018.0 | −3.88% | −3.85% | 99/100 |
| 1% | 489.8 | 444.5 | −9.25% | −9.12% | 94/100 |
| 0% | 475.1 | 430.0 | −9.49% | −8.98% | 97/100 |
| 100% | 191.6 | 153.5 | −19.89% | −19.44% | 98/100 |

The minimum and median fell for every distribution. The largest
gain came when the loop only had to check the first field.

### Game replays

We alternated versions over four pairs per scenario, each run in a
fresh process using the same headless web player. After 120 warmup
ticks we timed 300 ticks, including host callbacks and excluding
compilation and GPU rendering. The table shows the lowest of four batch
means in µs per tick, sorted by largest slowdown first.

| Scenario | Before µs/tick | Now µs/tick | Change | WASM bytes before | WASM bytes now | Faster pairs |
|---|---:|---:|---:|---:|---:|---:|
| Local match without guest AI | 153.07 | 156.06 | +1.95% | 2,195,753 | 2,183,299 | 2/4 |
| Four bots | 525.88 | 533.34 | +1.42% | 1,516,617 | 1,508,116 | 2/4 |
| Practice | 715.67 | 714.91 | −0.11% | 2,354,862 | 2,341,704 | 1/4 |
| Driving | 978.82 | 975.03 | −0.39% | 819,086 | 817,340 | 3/4 |

The geometric mean of minimum time ratios rose 0.71%. Across all 32
runs, each scenario matched on command counts, numeric HUD values,
reported peak memory and work, sampled globals and text.

Minimum cold compilation times changed by +0.06%, +2.78%, +1.35%
and −3.38% in table order. Each fresh Node process measured only
`WebAssembly.compile` on bytes in memory, with 12 measured pairs per
scenario.

We also ran four longer replays of each scenario. The player
alternated versions every ten ticks. We varied the starting version
and instantiation order. After 600 warmup ticks each version ran
each of the next 1,200 ticks twice. These are the matched means.

| Scenario | Before µs/tick | Now µs/tick | Change |
|---|---:|---:|---:|
| Local match without guest AI | 150.55 | 152.52 | +1.31% |
| Four bots | 693.54 | 698.73 | +0.75% |
| Practice | 702.72 | 702.82 | +0.01% |
| Driving | 939.51 | 937.43 | −0.22% |

Driving was slightly faster in all four long runs. Both matches
changed direction when we reversed the ten-tick schedule. Dropping
the slowest 1% of ticks for each version reduced the local match
difference to +0.64% and left the four-bot difference at +0.74%.
The table includes all measured ticks.

To check sensitivity to tick order, we repeated the long runs with
a pseudorandom choice of which version ran first in each two-tick
pair. We reversed every choice in the next run. We then repeated
this with a different seed and the opposite instantiation order.

| Scenario | Before µs/tick | Now µs/tick | Change |
|---|---:|---:|---:|
| Driving | 942.77 | 943.53 | +0.08% |
| Practice | 707.82 | 705.52 | −0.32% |
| Four bots | 685.85 | 680.90 | −0.72% |
| Local match without guest AI | 146.00 | 144.34 | −1.14% |

All eight long replays agreed on the recorded outputs in each
scenario. The mean timing changes reversed direction in all four
scenarios when the schedule changed. The isolated scan shows a
clear benefit. We could not establish a consistent change in
whole-game tick time.

### Checking the emitted code

The four modules shrank from 6,886,318 to 6,850,459 bytes (0.52%).
Of 8,561 functions, 1,990 changed. They lost 10,394 `i64.const` and
10,394 `i64.add` instructions. We decoded the functions and removed
adjacent constant-add pairs for comparison. The remaining instructions
and local declarations were identical, and the sum of the removed
constants agreed modulo 2⁶⁴ in each function.

A separate check generated 256 modules with shared and private
pointers, dynamic indices, positive and negative displacements,
block boundaries and wrapping address calculations. Both loads and
stores matched a BigInt reference for 524,544 in-bounds accesses.
All 1,024 out-of-bounds accesses trapped.

### Standard workloads

All eight modules had identical input IR between builds. Their
combined size fell from 2,698,957 to 2,696,587 bytes. The generated
functions lost 790 constant additions (1,580 instructions), with
unchanged local counts. The differences were concentrated in the
benchmark drivers and output helpers. These workloads give little
coverage of indexed fields in global arrays compared with the
isolated scan and game replays.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Times are minimum µs
per operation. The final columns compare the new WASM64 time with
assembly and with `8b06613`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 328.2 | 414.4 | 495.2 | 839.1 | 1,579.8 | 1,586.0 | +383.3% | +0.4% |
| Path filling | 10.2 | 110.0 | 36.4 | 52.7 | 49.2 | 46.6 | +357.5% | -5.3% |
| Snappy repetitive | 35.7 | 46.3 | 63.2 | 88.8 | 131.5 | 132.7 | +271.9% | +0.9% |
| Snappy random | 17.9 | 17.9 | 50.0 | 65.5 | 57.6 | 57.1 | +218.7% | -0.9% |
| JSON document | 130.5 | 168.5 | 174.8 | 240.2 | 340.7 | 357.4 | +173.9% | +4.9% |
| Snappy mixed | 200.8 | 234.0 | 434.8 | 510.7 | 479.3 | 478.5 | +138.3% | -0.2% |
| Byte histogram | 226.2 | 453.7 | 474.0 | 454.6 | 461.7 | 463.3 | +104.8% | +0.3% |
| Dot product | 74.8 | 392.6 | 442.6 | 446.5 | 147.6 | 147.5 | +97.2% | -0.1% |
| Raytracing | 848.6 | 1,596.9 | 2,641.8 | 1,393.2 | 1,224.2 | 1,198.8 | +41.3% | -2.1% |
| Indexed chain | 171.1 | 171.5 | 168.3 | 168.8 | 197.5 | 194.9 | +13.9% | -1.3% |

The geometric mean of the ten minimum time ratios fell 0.36%.
We repeated the two largest changes in minimum time and the largest
change in median time with 100 fresh pairs each. The same binaries
gave minimum changes of −1.28% for JSON document, +0.18% for path
filling and +0.95% for dot product. The new version won 51, 54 and
50 pairs respectively. The initial differences did not repeat.

## Compute single-use parameter field addresses at the memory access

A function reading several fields often calculated all their addresses
before loading any of them. The first address could not stay on top
of the WASM operand stack while the function computed the second.
The emitter saved them to locals and read them back later.

Entry parameters already have dedicated, immutable locals. When a
fixed field address has a single use in a load or store in the same
block, the emitter can read the parameter and add the displacement
at that use. For a store it can also prepare the address underneath
the expression that computes the value. This keeps the load and
store order intact, including volatile accesses. The address still
uses wrapping `i64.add`.

A shared address or a dynamic index stays on the original path.
The [address chain optimization](#combine-constant-displacements-in-wasm64-address-chains)
can carry a constant through a dynamic index, so a known displacement
alone is insufficient. The emitter checks the instruction that
defines the memory operand.

We compared `00a71b7` with the new emitter on Windows AMD64 using
a Ryzen 9 5900X and Node 24.22.3.

### Reading fields through an argument

A small loop calls a helper that reads 2, 4, 8 or 16 signed 32-bit
fields from its argument. The input IR computes all field addresses
before reading the first. The helper sums squared differences of
adjacent pairs with wrapping 64-bit arithmetic. A scan processes
262,144 pairs regardless of the number of fields per call.

The first attempt delayed every eligible address. The minimum time
for two fields rose 25.45%. With a new seed, reversed instantiation
order and 60 warmup pairs it rose 25.56%. In V8's optimized machine
code, the two address calculations originally preceded both loads.
The second calculation moved after the first load in the slower
version.

The final emitter preserves the original schedule when a block has
just two eligible field loads and both addresses are ready before
the first load. This makes the two-field module byte-identical to
the baseline. The other modules kept the smaller code.

Ten fresh Node processes each discarded 32 warmup pairs and timed
ten alternating pairs per width. We checked every scan against a
BigInt reference. Times are µs per scan.

| Fields per call | Min before | Min now | Min change | Median change | Faster pairs |
|---|---:|---:|---:|---:|---:|
| 2 | 176.5 | 175.3 | −0.68% | +0.11% | 47/100 |
| 8 | 168.8 | 163.0 | −3.44% | −3.94% | 98/100 |
| 4 | 186.3 | 172.2 | −7.57% | −7.54% | 98/100 |
| 16 | 177.9 | 158.6 | −10.85% | −10.75% | 100/100 |

A separate test generated 1,024 modules with shared and private
addresses, constant and dynamic indices, split blocks and wrapping
displacements. All 525,312 in-bounds results and 4,096 expected
traps matched the reference. We also checked that an earlier
volatile store took effect before any out-of-bounds trap.

### Game replays

We ran the previous and new versions in alternating order over four
pairs of fresh processes per game. The same headless web player ran
each scenario for 120 warmup ticks and 300 measured ticks including
host callbacks. The timer excluded compilation and GPU rendering.
We report the minimum of the four batch means in µs per tick.

| Scenario | Before µs/tick | Now µs/tick | Change | WASM bytes before | WASM bytes now | Faster pairs |
|---|---:|---:|---:|---:|---:|---:|
| Practice | 704.31 | 725.44 | +3.00% | 2,341,704 | 2,340,098 | 2/4 |
| Four bots | 513.83 | 520.83 | +1.36% | 1,508,116 | 1,506,694 | 2/4 |
| Driving | 977.28 | 963.63 | −1.40% | 817,340 | 815,958 | 4/4 |
| Local match without guest AI | 155.11 | 151.77 | −2.16% | 2,183,299 | 2,181,575 | 3/4 |

The geometric mean of minimum time ratios rose 0.18%. Minimum cold
compilation times changed by +0.29%, −3.66%, +0.38% and +1.59% in
table order. The cold measurements timed only `WebAssembly.compile`
on bytes already in memory in fresh Node processes, with 12
measured pairs per scenario.

For a second comparison we alternated modules in the same running
player. We randomly chose the first version in each two-tick pair
and reversed the choices in the next replay. We repeated this
with another seed and the opposite instantiation order. After 600
warmup ticks, both versions ran each of the next 1,200 ticks twice.
These are the means for the matched ticks.

| Scenario | Before µs/tick | Now µs/tick | Change |
|---|---:|---:|---:|
| Practice | 851.60 | 856.12 | +0.53% |
| Driving | 995.31 | 1,000.32 | +0.50% |
| Local match without guest AI | 152.04 | 152.20 | +0.10% |
| Four bots | 649.65 | 647.86 | −0.28% |

The short runs and the longer comparison agree on the direction of
change only for practice. Even there, one replay averaged around
1,100 µs per tick and another around 700 µs for both versions.
We saw a consistent improvement in the isolated scans of larger
records, while the effect on total tick time remains uncertain.

For each scenario the recorded outputs matched across the eight
short runs and separately across the four long runs. We compared
command counts, numeric HUD values, reported peak memory and work,
sampled globals and text.

The four modules shrank from 6,850,459 to 6,844,325 bytes. Of
8,561 functions, 742 changed. We removed 854 local declarations
and 3,079 instructions, including 1,539 fewer `local.set` and
1,539 fewer `local.get` instructions. Decoding the changed functions
showed the same ordered memory accesses, calls and integer divisions.
In all four games, a drawing helper that used several argument
fields shrank from 231 instructions to 209.

### Standard workloads

The two builds produced byte-identical input IR for the eight
standard modules. Together the modules shrank by 28 bytes. Only
14 instructions disappeared. Each module saved one instruction in
an output helper. The only other changes were in `jsonLiteral` in
the two JSON workloads and `getPoint` in the ray tracer.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Times are minimum µs
per operation. The final columns compare the new WASM64 time with
assembly and with `00a71b7`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 329.8 | 409.9 | 502.5 | 827.8 | 1,578.6 | 1,582.5 | +379.8% | +0.2% |
| Path filling | 10.2 | 110.0 | 36.5 | 52.6 | 48.3 | 47.6 | +368.5% | -1.3% |
| Snappy repetitive | 35.5 | 46.5 | 63.1 | 89.3 | 128.9 | 128.9 | +263.5% | +0.0% |
| Snappy random | 18.3 | 18.0 | 50.6 | 65.9 | 57.9 | 59.0 | +222.9% | +1.9% |
| JSON document | 133.2 | 168.1 | 176.7 | 242.9 | 343.4 | 337.3 | +153.3% | -1.8% |
| Snappy mixed | 201.3 | 235.1 | 434.8 | 516.3 | 498.7 | 499.4 | +148.2% | +0.1% |
| Dot product | 66.8 | 390.1 | 441.3 | 446.3 | 150.3 | 150.9 | +125.9% | +0.4% |
| Byte histogram | 226.3 | 453.8 | 473.4 | 454.3 | 460.3 | 462.5 | +104.3% | +0.5% |
| Raytracing | 849.8 | 1,594.2 | 2,826.0 | 1,381.3 | 1,211.4 | 1,238.3 | +45.7% | +2.2% |
| Indexed chain | 168.7 | 168.2 | 167.7 | 167.8 | 197.0 | 198.3 | +17.5% | +0.6% |

The geometric mean of minimum time ratios rose 0.28%. We repeated
raytracing and all three compression inputs with the same binaries
over 100 new pairs. Raytracing's minimum rose 1.33% and its median
rose 0.56%. The new version was faster in 48 pairs. Minimum times
for repetitive, mixed and random compression fell by 0.66%, 0.01%
and 1.03%, respectively. Results for random input changed direction
from the default run. The compression loop itself was unchanged.

## Combine comparison chains that produce a Boolean value

One game checks whether a point is inside a grid using four tests.

```text
x >= 0 and y >= 0 and x < size and y < size
```

The function already had both coordinates and the size in locals.
The previous emitter still branched after each of the first three
comparisons. Each join passed a Boolean through an i64 local, then
narrowed it to i32 for the next branch.

The new emitter combines the comparison results on the operand stack
with `i32.and` or `i32.or` and widens just the final value. The grid
function shrank from 311 instructions to 288.

We require a private right-hand block containing only a comparison
and optional constants already scheduled for emission at their uses.
The comparison reads values available on either path. A load, call,
division or conversion in the skipped path keeps the branch. The
join must have exactly the two expected predecessors. Mixed chains
retain the original grouping, and floating-point comparisons keep
their original relations, including for unordered inputs.

We compared `b3a63a8` and the new emitter on Windows AMD64 with a
Ryzen 9 5900X and Node 24.22.3.

### Grid scan

We compiled the same verified IR for both versions. A loop reads
both signed 32-bit coordinates before evaluating the four tests
above and counts points inside a grid of size 262,144. We varied
the fraction of negative x coordinates and placed y above the
upper limit about one eighth of the time, then shuffled the points.

We tested two sets of four distributions. For each set, ten fresh
Node processes ran 32 warmup pairs and ten measured pairs per
distribution, alternating execution order. We checked every scan
against a reference count. Times are µs per 262,144 points.

| Negative x | Min before | Min now | Change | Median before | Median now | Faster pairs |
|---:|---:|---:|---:|---:|---:|---:|
| 100% | 284.9 | 285.4 | +0.18% | 294.20 | 294.00 | 32/100 |
| 0% | 303.9 | 285.4 | −6.09% | 310.35 | 291.55 | 99/100 |
| 1% | 315.0 | 284.3 | −9.75% | 324.45 | 291.30 | 96/100 |
| 90% | 400.3 | 283.6 | −29.15% | 406.30 | 288.20 | 99/100 |
| 10% | 423.7 | 282.2 | −33.40% | 430.50 | 286.85 | 100/100 |
| 75% | 575.0 | 282.3 | −50.90% | 596.25 | 288.70 | 100/100 |
| 25% | 606.0 | 280.9 | −53.65% | 621.10 | 286.70 | 100/100 |
| 50% | 870.9 | 285.7 | −67.19% | 899.85 | 295.70 | 100/100 |

The largest saving came at a 50/50 split, where the first branch
was hardest to predict. At 100% negative x the old code could
always skip three comparisons. There the minimum rose 0.18% and
the median fell 0.07%. The new loop took nearly the same time
across all eight distributions.

### Game replays

We ran the previous and new versions in alternating order over four
pairs of fresh processes per game. The same headless web player ran
each scenario for 120 warmup ticks and 300 measured ticks including
host callbacks. The timer excluded compilation and GPU rendering.
We report the minimum of the four batch means in µs per tick.

| Scenario | Before µs/tick | Now µs/tick | Change | WASM bytes before | WASM bytes now | Faster pairs |
|---|---:|---:|---:|---:|---:|---:|
| Driving | 966.88 | 971.64 | +0.49% | 815,958 | 815,653 | 1/4 |
| Four bots | 522.93 | 524.26 | +0.25% | 1,506,694 | 1,505,819 | 3/4 |
| Local match without guest AI | 153.52 | 153.62 | +0.06% | 2,181,575 | 2,179,890 | 3/4 |
| Practice | 740.35 | 723.43 | −2.29% | 2,340,098 | 2,337,459 | 4/4 |

The geometric mean of minimum time ratios fell 0.38%. Minimum cold
compilation times changed by −4.51%, −4.02%, +1.32% and −3.45% in
table order. The cold measurements timed only `WebAssembly.compile`
on bytes already in memory in fresh Node processes, with 12
measured pairs per scenario.

For a second comparison we alternated modules in the same running
player. We randomly chose the first version in each two-tick pair
and reversed the choices in the next replay. We repeated this
with another seed and the opposite instantiation order. After 600
warmup ticks, both versions ran each of the next 1,200 ticks twice.
These are the means for the matched ticks.

| Scenario | Before µs/tick | Now µs/tick | Change |
|---|---:|---:|---:|
| Practice | 695.16 | 702.58 | +1.07% |
| Driving | 936.86 | 937.84 | +0.10% |
| Local match without guest AI | 146.43 | 146.13 | −0.20% |
| Four bots | 651.96 | 649.68 | −0.35% |

Practice won all four short pairs and lost the first four long
comparisons. We ran two more sets of four long replays with new
random schedules. The changes in mean time were −0.71% and −0.59%.
Across all 12 long replays practice averaged 712.75 µs before and
712.10 µs after (−0.09%). The game results do not show a consistent
improvement in whole ticks.

The recorded outputs matched within each scenario and replay length.
We compared command counts, numeric HUD values, reported peak memory
and work, sampled globals and text.

The four modules shrank from 6,844,325 to 6,838,821 bytes. Of
8,561 functions, 259 changed. Each changed function used fewer
instructions. The new code replaces 475 conditional branches with
257 ANDs and 218 ORs. It removes 474 local declarations and
3,273 instructions in total, including 475 extensions and 475 wraps.
The order of memory accesses, calls and integer divisions in the
emitted code stayed the same.

We also counted how often the optimized comparisons ran in a
separate replay. The instrumented modules recorded one evaluation
per new `i32.and` or `i32.or`. The last column counts left operands
that would previously have skipped the right comparison. These
counts cover the same 1,200 ticks as the longer comparison. We
excluded all instrumented runs from the timings.

| Scenario | Sites reached | Evaluations | Would skip right |
|---|---:|---:|---:|
| Driving | 12/25 | 91,204 | 60,460 |
| Four bots | 8/76 | 142,374 | 19,200 |
| Local match without guest AI | 12/144 | 1,177,149 | 63,780 |
| Practice | 17/230 | 5,905,358 | 1,249,843 |

The grid check ran 338,991 times in the local match. None of its
three Boolean operators ever skipped the next comparison. That
explains why the shuffled 50/50 scan is a poor predictor of the
change in the game. In practice mode another helper ran almost
20 million times just to clamp a coordinate. It already used two
selects for the clamp and retained all four runtime checks.

### Standard workloads

The two compilers produced identical input IR for all eight modules.
Only the two JSON modules changed. In each, `jsonNumberDigit` lost
one branch, one local and eight instructions. Both modules shrank by
13 bytes. The six other modules were byte-identical.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Times are minimum µs
per operation. The final columns compare the new WASM64 time with
assembly and with `b3a63a8`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Path filling | 10.1 | 110.6 | 36.5 | 53.1 | 55.5 | 54.8 | +440.8% | -1.1% |
| JSON tree | 338.2 | 418.7 | 523.5 | 860.3 | 1,574.0 | 1,574.7 | +365.6% | +0.0% |
| Snappy repetitive | 35.6 | 46.6 | 64.0 | 89.5 | 129.3 | 114.0 | +220.2% | -11.8% |
| Snappy random | 19.0 | 18.7 | 49.1 | 65.3 | 57.6 | 57.8 | +204.9% | +0.3% |
| JSON document | 133.9 | 169.3 | 177.5 | 241.3 | 345.7 | 341.3 | +154.9% | -1.3% |
| Snappy mixed | 201.4 | 236.0 | 443.9 | 523.6 | 485.2 | 485.4 | +141.0% | +0.0% |
| Dot product | 68.7 | 393.4 | 444.2 | 449.2 | 164.3 | 158.2 | +130.3% | -3.7% |
| Byte histogram | 226.4 | 455.1 | 475.7 | 455.6 | 481.8 | 475.6 | +110.0% | -1.3% |
| Raytracing | 854.0 | 1,606.4 | 2,690.8 | 1,402.3 | 1,225.6 | 1,229.0 | +43.9% | +0.3% |
| Indexed chain | 168.0 | 168.8 | 168.2 | 167.9 | 198.2 | 196.4 | +16.9% | -0.9% |

The geometric mean of the minimum time ratios fell 2.03%. Much of
this came from variations in unchanged binaries. In 100 more pairs
the minimum for repetitive compression rose 1.21%, reversing the
11.84% drop in the default run. Both builds emitted the same bytes.

In the same repeat, the JSON document minimum fell 2.40% and the
tree minimum fell 0.01%. Their medians rose 1.38% and 0.99%,
respectively. The new versions won 46 and 47 of the 100 pairs.
The lower document minimum alone does not establish a reliable
improvement across runs.

### Correctness checks

The selector test runs all eight input combinations for a mixed
AND/OR chain and verifies the generated opcodes. It also checks a
join with an extra predecessor and a division that would trap if
evaluated on the skipped path.

Separate comparisons covered 2,954,880 decisions including unordered
floating-point inputs. We also compared 112,000 decisions on mixed
chains of up to 128 terms against the previous emitter. All 2,070
rows from the floating-point reference corpus matched on Node,
Wasmtime, AMD64, generated C and the interpreter, with both
optimization settings.

## Emit compact two-use constants and put integer bounds first in selects

A coordinate helper in a game clamps each input to the interval
from −1,000,000 to 1,000,000. Each limit occurs twice in the IR,
once in an integer comparison and once in the corresponding select.
Previously both limits went into locals. For a single-byte local
index, one set and two gets take six bytes before tee folding.
Repeating an `i64.const` that has at most four signed LEB128 payload
bytes costs at most five extra bytes.

The emitter now places these integers directly at both uses when
both occur in the defining block. That keeps a constant defined
before a loop from moving inside it. The existing rules still
handle single-use literals and small integers with more uses.
The cutoff uses the normalized value of the signed or unsigned
integer.

We also tested the two equivalent ways of selecting an integer
bound. When the same two values are compared and selected, we
put the constant in the true arm. For example, `lo <= x ? x : lo`
becomes `lo > x ? lo : x`. This only applies to ordered integer
relations. It preserves equality at the boundary and leaves the
evaluation of both choices unchanged.

The helper already used that order, so only the constant change
applied there. It shrank from 74 instructions to 70 and from
157 bytes to 153. The stack check, call-depth check, memory limit
and peak accounting stayed in place. We compared the new emitter with
`4acb4b4` on a Ryzen 9 5900X running Windows AMD64 and Node 24.22.3.

### Clamp scan

We measured a loop that sums 262,144 signed 64-bit coordinates
clamped to ±1,000,000. The inputs were shuffled with random signs.
We generated both forms of the loop from verified IR. With the new
emitter their WASM binaries were byte-identical.

An earlier experiment put the fresh input first to use `local.tee`.
It saved two more WASM instructions in the loop but slowed the scan.
In V8's optimized x64 output the order changed the destination of
the conditional moves and the surrounding register copies. The
faster version kept the input as the default and conditionally moved
the bound into the result. We discarded the earlier experiment.

Each form ran in ten fresh Node processes. Each process alternated
32 warmup pairs and ten measured pairs per distribution. We checked
every sum against a reference. Times are µs per scan. The order in
the first column describes the input to the compiler.

| True choice | Outside | Min before | Min now | Change | Median before | Median now | Faster pairs |
|---|---:|---:|---:|---:|---:|---:|---:|
| Bound | 50% | 131.0 | 132.1 | +0.84% | 137.50 | 137.70 | 49/100 |
| Bound | 0% | 132.7 | 132.0 | −0.53% | 137.30 | 137.40 | 49/100 |
| Bound | 100% | 132.2 | 130.9 | −0.98% | 138.75 | 137.55 | 57/100 |
| Bound | 1% | 132.0 | 130.0 | −1.52% | 136.55 | 136.10 | 53/100 |
| Variable | 50% | 150.3 | 130.2 | −13.37% | 154.70 | 135.45 | 100/100 |
| Variable | 1% | 149.1 | 129.0 | −13.48% | 154.80 | 135.85 | 98/100 |
| Variable | 0% | 153.6 | 132.2 | −13.93% | 156.55 | 136.70 | 100/100 |
| Variable | 100% | 151.6 | 129.7 | −14.45% | 155.95 | 136.65 | 99/100 |

The new code won 397 of 400 pairs for the form that previously put
the variable first. For the form already used by the coordinate
helper it won 208 of 400 pairs.

### Game replays

We ran the previous and new versions in alternating order over four
pairs of fresh processes per game. The same headless web player ran
each scenario for 120 warmup ticks and 300 measured ticks including
host callbacks. The timer excluded compilation and GPU rendering.
We report the minimum of the four batch means in µs per tick.

| Scenario | Before µs/tick | Now µs/tick | Change | WASM bytes before | WASM bytes now | Faster pairs |
|---|---:|---:|---:|---:|---:|---:|
| Practice | 717.27 | 719.17 | +0.26% | 2,337,459 | 2,337,268 | 1/4 |
| Four bots | 527.38 | 524.31 | −0.58% | 1,505,819 | 1,505,064 | 3/4 |
| Local match without guest AI | 152.21 | 151.00 | −0.80% | 2,179,890 | 2,179,880 | 3/4 |
| Driving | 996.51 | 980.36 | −1.62% | 815,653 | 815,431 | 2/4 |

The geometric mean of minimum time ratios fell 0.69%. Minimum cold
compilation times changed by +0.80%, −1.45%, −1.59% and −0.25% in
table order. The cold measurements timed only `WebAssembly.compile`
on bytes already in memory in fresh Node processes, with 12
measured pairs per scenario.

For a second comparison we alternated modules in the same running
player. We randomly chose the first version in each two-tick pair
and reversed the choices in the next replay. We repeated this
with another seed and the opposite instantiation order. After 600
warmup ticks, both versions ran each of the next 1,200 ticks twice.
These are the means for the matched ticks.

| Scenario | Before µs/tick | Now µs/tick | Change |
|---|---:|---:|---:|
| Four bots | 772.99 | 789.60 | +2.15% |
| Driving | 1,035.85 | 1,039.55 | +0.36% |
| Practice | 805.85 | 807.04 | +0.15% |
| Local match without guest AI | 157.16 | 157.35 | +0.12% |

Four further runs of the four-bot scenario with two new seeds gave
690.74 µs before and 685.70 µs after (−0.73%). Across all eight runs,
the means were 731.87 and 737.65 µs (+0.79%). The short-run minima and
longer runs do not establish a consistent game speedup.

The four binaries shrank by 1,178 bytes in total. Of the 8,561
game functions, 533 changed. Of these, 366 used fewer instructions,
41 used the same number and 126 used more. Putting the bound first
can cost an extra local read when the alternative allowed a tee.
The total fell by 1,645 instructions and 215 local declarations.
The order of memory accesses, calls and integer divisions in the
emitted code stayed the same.

To count executed instructions we instrumented both versions of the
game functions in separate replays. We counted original WASM opcodes
between control transfers over ticks 600 through 1,799. The counts
exclude block and loop markers, else and end markers, the entry
wrapper, host code and the counters themselves. Both instrumented
runs matched the uninstrumented traces. No instrumented runs
contributed to the timing tables.

| Scenario | Opcodes before | Opcodes now | Change | Reordered selects executed |
|---|---:|---:|---:|---:|
| Driving | 2,203,291,169 | 2,203,026,326 | −0.012% | 0 |
| Four bots | 1,993,401,627 | 1,991,944,424 | −0.073% | 0 |
| Local match without guest AI | 927,995,552 | 925,904,948 | −0.225% | 138,720 |
| Practice | 7,316,293,112 | 7,222,853,742 | −1.277% | 6,259,445 |

In practice mode the coordinate helper saved four instructions on
each of 19,766,816 calls, accounting for 79,067,264 of the
93,439,370 fewer instructions. The engine can resolve local traffic
during compilation, so these counts do not measure CPU work.

### Standard workloads

Both compilers produced byte-identical input IR for all eight
modules. The WASM binaries shrank by 828 bytes and the generated
functions used 812 fewer instructions and 70 fewer locals. The
changes were confined to the drivers, timing headers and output
helpers.

We also tried placing constants at their two uses across block
boundaries. The indexed chain minimum rose 10.67%, then 10.53%
in 100 more pairs. The median rose 10.64% in the repeat. The
opcodes between the timing calls stayed the same but local indices
changed after a constant moved from a loop preheader into the loop.
With the defining-block restriction, both the chain function and
its caller match the previous emitter byte for byte. Over 40 pairs
the minimum went from 197.80 to 195.99 µs and the median from
205.28 to 206.12 µs.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Times are minimum µs
per operation. The final columns compare the new WASM64 time with
assembly and with `4acb4b4`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Path filling | 10.2 | 110.0 | 36.5 | 53.1 | 48.6 | 48.0 | +370.0% | -1.4% |
| JSON tree | 345.6 | 432.9 | 540.9 | 874.7 | 1,595.5 | 1,579.5 | +357.0% | -1.0% |
| Snappy repetitive | 35.7 | 57.4 | 64.4 | 91.5 | 110.6 | 116.6 | +226.6% | +5.4% |
| Snappy random | 18.6 | 18.7 | 50.1 | 66.7 | 58.0 | 58.8 | +216.1% | +1.4% |
| JSON document | 133.6 | 169.2 | 177.7 | 243.3 | 347.5 | 337.0 | +152.3% | -3.0% |
| Snappy mixed | 201.6 | 246.9 | 453.4 | 538.8 | 492.6 | 489.9 | +143.0% | -0.6% |
| Dot product | 68.6 | 421.2 | 469.3 | 470.8 | 148.9 | 150.7 | +119.7% | +1.2% |
| Byte histogram | 240.9 | 491.6 | 514.4 | 485.8 | 463.8 | 463.0 | +92.2% | -0.2% |
| Raytracing | 850.9 | 1,603.8 | 2,600.5 | 1,403.2 | 1,230.5 | 1,222.2 | +43.6% | -0.7% |
| Indexed chain | 178.7 | 180.2 | 179.7 | 178.8 | 197.0 | 197.3 | +10.4% | +0.1% |

The geometric mean of the minimum time ratios rose 0.11%. The
corresponding figure for medians fell 2.11%. We ran 100 additional
pairs for the following workloads, separately from the table above.

| Workload | Minimum change | Median change | Faster pairs |
|---|---:|---:|---:|
| Dot product | +2.76% | +1.61% | 53/100 |
| Snappy random | +1.62% | +0.31% | 46/100 |
| Snappy mixed | −0.53% | +1.21% | 41/100 |
| Snappy repetitive | −0.73% | −0.67% | 51/100 |
| Path filling | −4.49% | −1.60% | 57/100 |

The repeat reversed the 5.38% increase in the repetitive compression
minimum. The dot product median fell 10.35% in the first run but
rose 1.61% in the repeat, even though both compilers emitted the same
dot product kernel. Path filling had a lower minimum and median in
both comparisons.

### Correctness checks

The selector tests cover both ends of the four-byte signed LEB128
range, values just beyond them, a literal shared by three uses,
uses in other blocks and clamping at, above and below each limit.
The clamp test checks the integer comparison opcodes as well as
executing the result.

We also tested 624 pairs of modules covering signed and unsigned
comparisons, all six integer relations, both operand orders and
both orders of choices. Every one of 2,555,904 results matched
the previous emitter and an independent BigInt reference.

The floating-point corpus matched all 2,070 reference rows in Node,
Wasmtime, AMD64, generated C and the interpreter with optimization
both disabled and set to speed. A separate raw-bit check matched
43,712 outputs including 10,926 NaNs.

## Fold field offsets for records passed by address

A helper in a game multiplies two fields of an input record. Given
the address in local 2, the old and new instruction sequences for
the multiplication are

```wat
;; Before
local.get 2
i64.const 32
i64.add
i64.load align=1
local.get 2
i64.const 16
i64.add
i64.load align=1
i64.mul

;; After
local.get 2
i64.load offset=32 align=1
local.get 2
i64.load offset=16 align=1
i64.mul
```

An explicit `i64.add` wraps. A WASM memory offset can trap on the
same operands. For example, adding 17 to the maximum unsigned address
produces 16 with wrapping arithmetic. The emitter must preserve this
behavior for arbitrary pointers.

The emitter now checks the direct calls to each private function.
For each parameter it records the smallest frame slot passed at
any call site. An unknown argument at even one call site rules out
that parameter. The entry wrapper supplies its own arguments, so
entry points are excluded. Modules with an indirect call keep the
previous behavior because raw IR can use a table index.

Every caller has already checked the frame containing its slot.
A positive displacement below the smallest slot size cannot wrap.
The emitter uses that displacement in the memory instruction,
including when a single-use field address and the access both
contribute an offset. It combines the two terms with wrapping
arithmetic before testing the result. The memory operation still
checks the entire access at its original position.

### Reading a record

We compared `25f15f8` with the new emitter on a Ryzen 9 5900X running
Windows AMD64 and Node 24.22.3. A loop updates the first measured
field of a 72-byte stack record from random input and calls a helper
to sum one, two, four or eight fields. The helper computes the field
addresses before reading them. Each scan makes 262,144 calls.

Ten fresh Node processes alternated the two versions for 32 warmup
pairs and ten measured pairs at each width. We checked every sum
against an independent reference. Times are µs per scan. The last
column counts pairs in which the new version was faster.

| Fields | Helper bytes before → now | Min before | Min now | Change | Median before | Median now | Faster pairs |
|---|---:|---:|---:|---:|---:|---:|---:|
| 1 | 27 → 24 | 115.5 | 115.8 | +0.26% | 123.0 | 122.7 | 43/100 |
| 2 | 46 → 30 | 158.0 | 143.7 | −9.05% | 165.7 | 151.0 | 98/100 |
| 4 | 54 → 42 | 217.8 | 178.1 | −18.23% | 225.2 | 184.6 | 99/100 |
| 8 | 91 → 66 | 523.3 | 321.8 | −38.51% | 541.9 | 332.0 | 100/100 |

The only differing WASM function in each pair was the helper. In
a separate diagnostic run with `--no-liftoff --print-wasm-code`,
V8 inlined the eight-field helper. The optimized x64 caller went
from 748 to 604 bytes. Eight `lea` instructions, eight comparisons
and their conditional branches disappeared. The caller still
checked its stores, and the loads reused the same base and offsets.
The normal timings above used Node's default compilation settings.

### Game replays

The same headless web player compiled identical game snapshots with
each emitter. Each version ran four times per game in fresh processes,
alternating which ran first. The times below are the minimum mean µs
per tick across 300-tick batches following 120 warmup ticks. Timing
includes callbacks to the host and excludes compilation, GPU drawing
and presentation.

| Scenario | Before | Now | Change | WASM bytes before | WASM bytes now | Faster pairs |
|---|---:|---:|---:|---:|---:|---:|
| Four bots | 520.13 | 537.20 | +3.28% | 1,505,064 | 1,501,268 | 2/4 |
| Local match without guest AI | 152.00 | 156.85 | +3.19% | 2,179,880 | 2,171,613 | 1/4 |
| Practice | 719.66 | 732.23 | +1.75% | 2,337,268 | 2,328,082 | 0/4 |
| Driving | 975.94 | 976.00 | +0.01% | 815,431 | 813,937 | 2/4 |

The geometric mean of the minimum time ratios rose 2.05%. Timing
varied substantially between processes. For example, the driving
scenario ranged from 976 to 1,385 µs per tick with the new emitter.

We also loaded both modules into the same player and alternated
versions in random order within pairs of ticks. We repeated the
replay with the opposite order on every tick, then with a second
seed and the opposite module instantiation order. After 600 warmup
ticks, each version ran each of the next 1,200 ticks twice.

| Scenario | Mean before µs/tick | Mean now µs/tick | Change |
|---|---:|---:|---:|
| Local match without guest AI | 170.15 | 171.30 | +0.68% |
| Driving | 987.47 | 984.82 | −0.27% |
| Four bots | 711.98 | 709.81 | −0.30% |
| Practice | 780.45 | 773.02 | −0.95% |

All differences in these matched means were under 1%. Neither
set of game measurements showed a consistent speedup across games.
The isolated scan benefits from repeated reads of the same fields
the caller has just written. A game spends only some of its time
in helpers of that form.

We separately timed `WebAssembly.compile` on bytes already in memory
in fresh Node processes. Across 12 pairs per game the minimum times
changed by +3.47%, +0.08%, −0.97% and +0.37% in matched table order.

The four binaries shrank by 22,743 bytes. After accounting for the
player's stack placement, 1,907 of 8,561 functions changed. Together
they used 14,892 fewer instructions and 64 fewer local declarations.
We removed 7,302 constant additions and 144 pairs of local reads and
writes. The order of memory accesses, calls and divisions stayed
the same.

To count executed instructions we instrumented both versions of the
game functions in separate replays. We counted original WASM opcodes
between control transfers over ticks 600 through 1,799. The counts
exclude block and loop markers, else and end markers, the entry
wrapper, host code and the counters themselves. Both instrumented
runs matched the uninstrumented traces. No instrumented runs
contributed to the timing tables.

| Scenario | Opcodes before | Opcodes now | Change | Accesses using the new offsets |
|---|---:|---:|---:|---:|
| Four bots | 1,991,944,424 | 1,979,082,142 | −0.646% | 6,082,865 |
| Local match without guest AI | 925,904,948 | 914,140,636 | −1.271% | 5,838,956 |
| Driving | 2,203,026,326 | 2,173,952,072 | −1.320% | 12,386,177 |
| Practice | 7,222,853,742 | 7,017,517,628 | −2.843% | 102,620,575 |

The two loads in the example above each ran 5,671,614 times in
practice mode. They accounted for 22,686,456 fewer WASM instructions.
The two versions executed each changed memory access the same number
of times. WASM instruction counts do not predict the number of CPU
instructions that the optimizing engine executes.

### Standard workloads

Both compilers produced byte-identical input IR for all eight
modules. The WASM binaries shrank by 902 bytes and the functions
used 600 fewer instructions. The changed helpers include
`jsonStringScanBody` in both JSON workloads, `snappyReadLittle`,
`naturalColor` and the text output helper. The binaries for path
filling, dot product, byte histogram and indexed chain were identical
between builds. Differences in their times measure run-to-run variation.

We used the [default batch counts](TIMING.md) and the same
[measurement procedure](#measurement-details). Times are minimum µs
per operation. The last columns compare the new WASM64 time with the
assembly reference and with `25f15f8`, respectively.

| Workload | Assembly | Hand C | Nifty → C | Nifty → AMD64 | WASM64 before | WASM64 now | vs ASM | vs before |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| JSON tree | 331.6 | 431.6 | 513.7 | 860.2 | 1,607.0 | 1,654.9 | +399.0% | +3.0% |
| Path filling | 10.2 | 110.1 | 36.5 | 53.0 | 48.7 | 49.5 | +386.1% | +1.7% |
| Snappy repetitive | 35.7 | 46.8 | 63.7 | 89.7 | 133.5 | 115.4 | +223.5% | -13.6% |
| Snappy random | 18.9 | 18.7 | 49.8 | 66.6 | 58.8 | 59.4 | +214.1% | +1.0% |
| JSON document | 131.8 | 167.2 | 177.3 | 240.7 | 340.4 | 353.3 | +168.0% | +3.8% |
| Snappy mixed | 203.5 | 235.4 | 441.3 | 520.7 | 505.6 | 503.9 | +147.6% | -0.3% |
| Dot product | 65.6 | 387.4 | 442.9 | 448.5 | 149.1 | 148.4 | +126.2% | -0.5% |
| Byte histogram | 226.3 | 453.5 | 471.8 | 456.8 | 464.8 | 456.9 | +101.9% | -1.7% |
| Raytracing | 852.5 | 1,593.1 | 3,156.6 | 1,386.0 | 1,251.2 | 1,222.7 | +43.4% | -2.3% |
| Indexed chain | 168.4 | 168.8 | 168.2 | 168.1 | 196.6 | 196.8 | +16.8% | +0.1% |

The geometric mean of the ten minimum time ratios fell 0.99%.
The 13.61% drop in repetitive Snappy was based on ten pairs.
We repeated all six workloads with changed binaries for another
100 pairs each, keeping these results separate from the default run.

| Workload | Min before | Min now | Minimum change | Median change | Faster pairs |
|---|---:|---:|---:|---:|---:|
| JSON tree | 1,571.04 | 1,581.45 | +0.66% | +1.73% | 41/100 |
| Raytracing | 1,207.38 | 1,212.79 | +0.45% | -0.28% | 54/100 |
| Snappy mixed | 476.84 | 478.34 | +0.31% | -0.21% | 53/100 |
| JSON document | 355.23 | 350.87 | -1.23% | -0.43% | 56/100 |
| Snappy random | 57.22 | 56.39 | -1.45% | +0.24% | 46/100 |
| Snappy repetitive | 116.98 | 113.00 | -3.40% | -0.21% | 53/100 |

Across the six repeats the geometric mean of the minimum time
ratios fell 0.79% and that of the median time ratios rose 0.14%.
The JSON tree minimum was higher in both runs. The JSON document
minimum reversed direction in the repeat. The multi-field scan
shows a clear improvement, while differences in the larger programs
are small compared with the variation across runs.

### Correctness checks

The selector tests cover slots of different sizes, an argument
that wraps to a valid address, a table call, a non-private callee,
volatile accesses and a store whose two offsets combine to a
positive displacement. They check the emitted memory immediates
and execute the valid cases in Wasmtime.

A differential test generated 702 module pairs using 13 scalar
and vector types, six address forms and nine offsets. Both versions
matched an independent byte-level reference on 359,424 full
256-byte records, including overlapping source and destination
ranges, unaligned fields, signed offsets and arbitrary float bits.

We also checked the 2,070-row floating-point reference corpus with
optimization off and on in Node, Wasmtime, AMD64, generated C and the
interpreter. All outputs matched. A raw-bit check verified 43,712
outputs including 10,926 NaNs.
