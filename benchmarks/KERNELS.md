# Arithmetic and memory kernels

These are three new comparison rows, independent of the existing application
benchmarks. They isolate gaps that JSON parsing, Snappy, raytracing, and path
filling do not measure directly:

| Workload | What it isolates | Difference from existing workloads |
| --- | --- | --- |
| `dot` | Contiguous signed int16 loads, widening multiply and reduction, SIMD opportunity | Dense reduction without raytracing's branches, geometry, or math-library calls |
| `histogram` | Byte loads and data-dependent read/modify/write into 256 counters | A frequency table, without compression's match finding or parser allocation |
| `chase` | Serial dependent uint32 indexed loads through a shuffled cycle | Indexed traversal without JSON tree construction, strings, or digest arithmetic |

Each row has handwritten C, handwritten AMD64 assembly, Nifty compiled to C,
and the host's native Nifty backend. All execute the same input, storage widths,
and observable operation. Assembly is an optimization reference; it is not
assumed to win at every size. Existing ARM64 application assembly remains
separate. This suite has **no ARM64 assembly implementation**: ARM64 hosts can
compare Hand C, Nifty C, and native ARM64, and explicitly requesting Hand ASM
fails there. Windows AMD64 is locally validated; Linux/macOS paths and the
System V assembly ABI are implemented but not executed in this validation.

## Run

From the repository root:

```sh
nim r tools/build.nim
python benchmarks/run_kernels.py --emit-ir
python benchmarks/test_kernels.py
python benchmarks/test_kernels.py --integration
```

Defaults: dot product uses 1,048,576 pairs and one repetition (two 2 MiB
int16 arrays, 4 MiB total); histogram uses
1,048,576 bytes and 8 repetitions; indexed chain uses 65,536 links and 8
repetitions. Each implementation gets one warmup and 100 measured processes.
The headline is the minimum batch time divided by its repetition count, with
the full batch time shown alongside it. These are fixed settings; see
[timing](TIMING.md). All builds finish before timing;
implementation order rotates each round. Default implementations on AMD64:
`hand-asm,hand-c,c,amd64`. Use `--backend`, `--workload`, `--size`, `--repeat`,
`--samples`, `--warmups`, `--compiler`, `--cc`, `--opt`, and `--output` to select
a comparison. Nifty uses `speed`; both C paths use the existing `-O2` flags.
No LTO or host-specific ISA flags are added. The C reference kernels are in a
separate translation unit so repeated calls cannot be hoisted out of the driver.

Example cache-size comparison, keeping each size a separate measurement:

```sh
python benchmarks/run_kernels.py --size 4096 --output benchmarks/output/kernels-4k
python benchmarks/run_kernels.py --size 1048576 --output benchmarks/output/kernels-1m
```

Dot size is limited to 1..16,777,216 pairs; histogram and chain remain limited
to 1..1,048,576 elements. Repetitions are limited to 1..1,024. For tiny sizes use
at least `--repeat 257`; a zero-duration clock interval is rejected, so extremely
short batches may require more repetitions. Sizes need not be vector multiples
or powers of two. The complete suite uses only Python's standard library,
Nifty, and a GCC/Clang-compatible compiler with its assembler.

## Work and timing contracts

Input creation, allocation/zero initialization, first touch of result storage,
process/runtime startup, output, and oracle validation occur outside the
internal monotonic interval. The timer is QueryPerformanceCounter on Windows
and clock_gettime(CLOCK_MONOTONIC) elsewhere. Reported time divides the entire
batch by its repetition count; whole-process wall time and compilation time
are retained separately. Each fresh process creates the same deterministic
input. This is single-threaded with initialized input, not a forced cold-memory
or allocation-throughput measurement. Dot scans a 4 MiB working set once
per process; its cache and memory behavior differs from both the earlier
64 MiB input and the old 256 KiB input scanned 512 times. The other kernels
retain repeated access within a batch.

* **Dot:** two int16 arrays hold values in [-31,31]. Change `a[0]` with the
  repetition number, compute the complete signed dot product, and retain its
  int64 result. The SIMD reference uses SSE2 `pmaddwd` and packed int32 sums
  in chunks of at most 1,048,576 pairs. Each chunk's total magnitude is at most
  1,007,681,536, so its packed and horizontal sums cannot overflow. Sign-extend
  each chunk total into the int64 running sum before processing the next
  chunk, then handle the bounded scalar tail. The maximum complete sum is
  16,122,904,576. It is not a general full-range int16 dot-product routine.
* **Histogram:** use the high byte of a fixed 32-bit linear-congruential
  sequence. Change `data[0]` per repetition, clear all 256 int64 bins, and count
  every byte. Each repetition writes its own result row; all bins are printed
  after timing, so validation is exact without a checksum in the hot loop.
  Nifty includes the count bound needed by its overflow proof. That guard is
  always true for these inputs; C and assembly need no explicit guard.
  Assembly clears with SSE2 stores and unrolls counting four bytes at a time.
  The timed default uses broadly distributed bytes, not an all-equal skew.
* **Chase:** Fisher-Yates shuffle the indices with the same fixed sequence,
  then connect them into one cycle. Each repetition starts at `r % size` and
  follows `size + 17` links, returning the last index. The extra 17 steps keep
  the answer from being simply the starting index for ordinary sizes. All
  implementations check the loaded next index against the array size. Setup
  and shuffling are outside timing; the assembly hot loop is scalar because
  every next address depends on the preceding load. This is a packed indexed
  graph, not heap pointers or multiple independent chains.

These inputs deliberately avoid I/O, foreign calls in the kernel, and dynamic
allocation. They do not cover sorting, matrix multiplication, synchronization,
system-call overhead, allocator throughput, or unpredictable branch-heavy
search. Those remain separate coverage gaps; adding slight variants of these
three kernels would not fill them.

## Correctness and artifacts

The Python oracle uses arbitrary-precision dot sums, `Counter` for frequencies,
and a direct jump in permutation positions for chase (not a second linked
walk). Every warmup and sample must match every result, including every bin of
every histogram repetition. Clock status, normalized timestamp fields,
dimensions, repetition counts, protocol framing, and positive elapsed time
are checked. A failure removes/withholds `results.json` and `results.md`.
Source/compiler fingerprint changes during measurement also reject the run.

`benchmarks/output/kernels/` preserves:

* `results.json`: machine and C compiler details, revision, source/compiler and
  executable hashes, exact build commands, sample order, raw timing samples,
  process wall times, and summaries.
* `results.md`: timing table.
* `build/WORKLOAD/BACKEND/`: configured source, executable, build logs, generated
  Nifty C, and optional native IR from `--emit-ir` (outside measured build time).

The focused tests exercise malformed/missing/wrong outputs, clock failures,
stale report removal, rotating sample order, and fingerprint rejection. Direct
C/assembly comparisons cover sizes 1..33 and other vector boundaries, random
signed operands, chunk boundaries and tails, positive/negative totals exceeding
int32 at the maximum input size, zero/all-255/random
histograms, destination guard words, and invalid next links. `--integration`
additionally compiles all available comparison columns at sizes 1, 7, 8, 9,
and 257, with 257 repetitions to cover all first-byte values and SIMD tails.

## Current 1M dot product, December 20, 2026

The default is now **1,048,576 pairs**, reduced from 16,777,216 at the user's
request. The two int16 arrays occupy 2 MiB each, 4 MiB total. Each timed batch
still computes one complete dot product, with one discarded warmup and 100
measured processes per implementation. Histogram and chain defaults are
unchanged, and explicit larger dot sizes remain supported.

Windows AMD64, Ryzen 9 5900X, Nifty compiler `87f1319` with `--opt:speed`,
GCC 11.1.0 `-O2`. All four implementations were rebuilt and measured with
rotating execution order. Minimum microseconds per dot product:

| Name | Assembly | Hand C | Nifty C | Nifty native | Native slower than assembly |
| --- | ---: | ---: | ---: | ---: | ---: |
| Dot product, 1,048,576 pairs | 101.800 | 416.000 | 466.100 | 596.700 | 486.1% |

Slowdown is `(native / assembly - 1) * 100%`. Every warmup and measured result
matched the independent Python sum. Existing protocol/oracle and direct
C/assembly boundary tests passed, including chunk boundaries and large signed
accumulators. The full application suite was not remeasured. This changes the
amount of work and cache behavior, so these times are not compiler speedups
relative to the historical 16M or 65K results below.

Raw samples, source snapshots, hashes, and build commands are preserved in
`benchmarks/output/dot-1m-fixed/`. Reproduce the current default with:

```sh
python benchmarks/run_kernels.py --workload dot
```

## Historical 16M dot product, December 20, 2026

This earlier dot workload contained 16,777,216 pairs, 256 times the former
65,536 pairs. Each of the two input arrays is 32 MiB. One complete dot product
is timed per process, with one warmup and 100 measured processes per backend;
the minimum is reported without division by multiple dot products.

Windows AMD64, Ryzen 9 5900X, Nifty compiler built from `a392731`, GCC 11.1.0
`-O2`. All four columns were freshly measured. Microseconds per dot product:

| AMD64 assembly | Hand C | Nifty C | Native Nifty AMD64 |
| ---: | ---: | ---: | ---: |
| 2724.400 | 6539.000 | 7232.700 | 17764.500 |

Every result matched the independent Python sum. Direct C/assembly tests also
passed chunk boundaries and positive/negative sums larger than int32. The dot
runner took 34.43 seconds including all four builds, input preparation,
validation and 100 samples per backend. The full application suite was not
remeasured for this input-size change. Reports and source snapshots are in
`benchmarks/output/dot-16m-fixed/`.

```sh
python benchmarks/run_kernels.py --workload dot --size 16777216
```

## Initial Windows AMD64 baseline

Compiler source revision `d02c7e6`, freshly built in the benchmark worktree;
65,536 elements, 128 repetitions, seven samples, one warmup. Median microseconds
per iteration (lower is better), using the same machine and fresh results for
every cell:

| Workload | Hand ASM | Hand C | Nifty C | Nifty AMD64 |
| --- | ---: | ---: | ---: | ---: |
| Dot product | 3.632 | 25.927 | 29.060 | 52.562 |
| Byte histogram | 16.704 | 30.287 | 30.964 | 190.045 |
| Indexed chain | 182.787 | 183.276 | 182.125 | 229.650 |

All exact outputs passed. These are local baselines, not backend speedup claims
or comparisons with the older Apple M4 application timings. The C/assembly
differences on chase are within the observed sample ranges. Dot and histogram
provide larger arithmetic/address-generation targets; chase helps distinguish
those gains from dependent-load latency. Raw reports and IR are in
`benchmarks/output/kernels-baseline/` on the validation computer.
