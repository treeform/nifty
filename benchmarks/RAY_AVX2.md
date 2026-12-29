# SSE2 four lanes and AVX2 eight lanes

The later [code-generation experiment](SIMD_CODEGEN.md) reduces general SIMD
execution overhead and roughly doubles AVX2 pixel throughput. This document
preserves the original width comparison.

The experimental IR-to-C backend now supports both widths. The complete
float32 pixel computation runs correctly with eight pixels in flight, including
its helper calls, branches, reflection loops and local arrays. AVX2 improves
some selected arithmetic regions, but widening the general pixel backend does
not improve the complete renderer in this experiment.

This work is on `Nifty-Vectorization`. It does not enable SIMD automatically
in the normal compiler or add arbitrary application runtime support.

## What changed

`emitSimdC(module, roots, target=...)` accepts `Sse2Simd` and `Avx2Simd`.
SSE2 remains the default. Width is propagated through the general masked path,
the dense straight-line path, function calls, local storage, masks, branch
reconvergence and profiling. All 16 SSE masks and all 256 AVX2 masks are supported.

SSE uses 128-bit XMM arithmetic with four float32 values; AVX2 uses 256-bit YMM
arithmetic with eight. These are lanes within a register, not the number of
registers. Eight float32 lanes do not require AVX-512. The machine used here is
an AMD Ryzen 9 5900X running Windows AMD64.

The executable entry checks CPU AVX2 support and the OS's XMM/YMM context-save
support before entering AVX code. That entry itself is compiled for the baseline
ISA; checking only after entering an AVX-compiled function would be too late.
The comparison runner keeps SSE available and skips AVX2 if unsupported. These
are separate experimental executables, not automatic dispatch in Nifty programs.

Disassembly confirms YMM `vaddps`, `vsubps`, `vmulps`, `vdivps` and `vsqrtps`,
plus `vzeroupper` at transitions. The SSE renderer contains no VEX instructions.
Both modes disable FMA and floating-point contraction; neither uses fast-math.

The port also exposed a MinGW GCC 11.1 alignment problem with an out-of-line
256-bit vector return. Keeping the small mask, blend and square-root helpers
inline resolves the failure. The same helper policy is used for both widths.
Consequently, compare the two freshly built modes below; earlier SSE timings
from other reports describe an older emitter and a different run.

## Complete ray tracer

64x64 pixels, eight frames per process, 21 measured processes per version,
one warmup round, rotating version order. Each timed frame includes its RGB
checksum. Compilation, process startup, printing, and lock waiting are excluded.
Every process acquires and releases the shared benchmark lock independently.

| Version | Minimum ms/frame | Median ms/frame | Maximum ms/frame |
| --- | ---: | ---: | ---: |
| Ordinary Nifty native scalar | 0.894 | 0.960 | 1.237 |
| SSE2, one active lane | 20.485 | 20.921 | 42.261 |
| SSE2, four adjacent pixels | 7.192 | 7.344 | 8.137 |
| SSE2, 2x2 pixel tiles | 7.166 | 7.339 | 13.040 |
| AVX2, one active lane | 35.772 | 36.131 | 59.165 |
| AVX2, four active lanes | 12.498 | 12.765 | 22.178 |
| AVX2, eight adjacent pixels | 7.756 | 7.913 | 15.303 |
| AVX2, 4x2 pixel tiles | 7.452 | 7.592 | 10.827 |

Eight adjacent lanes provide **4.57x** the throughput of one active lane within
the AVX2 backend. But AVX2 x8 is **7.7% slower** than SSE2 x4 for adjacent pixels.
Tiling improves AVX2's median by about **4.1%**, without overtaking SSE2. Ordinary
native code remains about **7.9x faster** than the best full-pixel AVX2 variant.

The wider backend thus demonstrates execution coverage, not a whole-renderer
speedup. It still represents many values in a packet register file, dispatches
control flow, and executes integer operations, addresses, memory accesses and
most library calls separately for active lanes. Its packet storage doubles
with width. Widening floating-point arithmetic does not remove those costs.
We have not measured hardware cycle attribution, so these implementation facts
identify optimization targets rather than assigning exact percentages of time.

Raw data, including all timing samples:
[comparison-64.json](../docs/vectorization-avx2/comparison-64.json).

## Where selective AVX2 wins

The selected-region harness uses ordinary compiled Nifty array loops as the
scalar control. Helpers are inlined in those scalar loops. SIMD timings include
packing inputs, storing outputs and handling the final partial packet. Dense
SIMD applies only to eligible straight-line regions; intersections use the
general masked path. Results are checked against native output exactly.

Each width has its own 21-sample run, rotating scalar, masked and dense modes
within each process. Compare each SIMD result with its own scalar control;
cross-width ratios also include differences in run conditions and C codegen.

Median microseconds per **4,099-element batch**:

| Region | Scalar in SSE run | SSE2 | Scalar in AVX run | AVX2 | AVX2 versus its scalar control |
| --- | ---: | ---: | ---: | ---: | --- |
| Primary-ray generation (`getPoint`) | 30.140 | 23.013 | 30.720 | 14.233 | **2.16x faster** |
| Vector normalization | 13.453 | 12.340 | 13.920 | 11.800 | **1.18x faster** |
| Dot products | 3.987 | 18.133 | 3.980 | 6.253 | 1.57x slower |
| Scene intersections, general masked path | 51.727 | 466.640 | 46.220 | 430.280 | 9.31x slower |

At 256 primary rays, AVX2 takes 0.841 microseconds versus scalar's 1.838,
a **2.18x** speedup. This is the strongest useful result: a region with enough
arithmetic, regular control flow and full packets pays for its data conversion.
Normalization has less work and a smaller gain. A dot product is too cheap to
recover the current packing/store cost, despite all lanes being occupied.

Batch size also matters. Four primary rays take about 32 ns with SSE2 versus
42 ns scalar in that run. The same four-item workload takes about 246 ns through
AVX2's partial-packet fallback versus 38 ns scalar in its run. At eight items,
AVX2 can use its dense path and takes about 44 ns versus 68 ns scalar. A wider
instruction set is not a reason to select a wider packet for every call.

These measurements support keeping small or irregular work scalar, using SSE
where four lanes fit, and considering AVX2 for sustained full batches. The
compiler does **not** yet select these regions or widths automatically. A cheap
scalar or SSE tail is a promising replacement for the general masked fallback
when only a few elements remain.

Raw reports: [SSE2 regions](../docs/vectorization-avx2/regions-sse2.json),
[AVX2 regions](../docs/vectorization-avx2/regions-avx2.json).

## Why eight lanes diverge more

Branches split the active mask. Each path runs for the lanes taking it, and
those lanes reconverge at a common point. A loop continues until its remaining
active lanes finish. Finished lanes stop making memory accesses or effects;
the vector arithmetic may still spend issue capacity on their masked positions.
AVX2 implements these masks in software; this is not AVX-512 predicated execution.

More pixels per packet increases the chance of different objects, shadow
conditions or reflection lengths occurring together. Separate, untimed IR
profiles of the same 64x64 image show:

| Grouping | SSE2 float-lane occupancy | AVX2 float-lane occupancy |
| --- | ---: | ---: |
| Adjacent pixels | 87.42% | 76.99% |
| Compact tiles: 2x2 / 4x2 | 91.14% | 83.15% |
| Pixels spread across the image | 53.87% | 44.49% |

Every grouping performs 2,319,286 useful float lane operations. Adjacent SSE
issues 663,241 packed float IR operations; adjacent AVX2 issues 376,576. That
is a 43.2% reduction, rather than the ideal 50% from doubling width. Tiled AVX2
issues 348,652. All retain **2,306,041 scalar lane IR operations**, including
213,744 memory operations and 32,516 host math calls. Memory and host counts
are subsets of the scalar count, not extra totals to add to it.

Occupancy counts useful float lanes divided by available float lanes in issued
packed IR operations. These are not CPU instructions, cycle measurements or a
prediction of speedup. They show why coherent grouping helps, and why improving
occupancy alone cannot remove the backend's scalar and control-flow overhead.

## Does the hybrid renderer win overall?

Using SIMD only for primary-ray generation and ordinary native code for shading
is much closer to the desired architecture. In the AVX2 hybrid harness, medians
were 1.360 ms for native pixels, 1.356 ms for scalar factored code, and 1.314 ms
with AVX2 primary rays. The last is a small, approximately 3.3% median reduction
against native pixels in this run. The sample distributions overlap substantially.

This is encouraging, but not a robust claim of an end-to-end speedup. The
primary-ray helper is only part of rendering time. The hybrid harness has a
different call boundary and surrounding code from the standalone 0.960 ms
native renderer above; those absolute numbers must not be compared as though
they were the same benchmark. The SSE hybrid run was noisier and likewise
does not establish a reliable overall improvement.

## Correctness and current boundary

- General execution: 20 input groups, every mask, two successive calls with
  per-lane global state, differing loop counts, nested helpers, early returns
  and local arrays; exact comparison against the scalar IR interpreter.
- Dense and profiled execution: every mask, exact finite arithmetic, exceptional
  square roots including signed zero, subnormals, infinities and NaNs. NaN
  results are checked as NaNs without requiring identical payloads.
- Inactive lanes have invalid pointers and sentinel outputs in the unit tests.
  Both widths preserve those outputs and avoid invalid accesses.
- Full images: 64x64 and 9x9, every active prefix length and three grouping
  options, all RGB bytes equal to scalar. The 9x9 image has a one-lane final
  eight-wide packet; unsupported tile shapes fall back to ordinary ordering.
  Both images are also cross-checked by the existing native/C/independent-C
  float32 validation. [Odd-size report](../docs/vectorization-avx2/comparison-9.json).
- Both SSE and AVX2 generated C compile at `-O2`. Tests cover the general,
  dense and profiling variants. Disassembly verifies the ISA width and the
  baseline capability-check entry. An actual non-AVX2 machine was not available.

The supported scope remains the reachable numerical call graph, not arbitrary
`main` plus operating-system effects. Allocation, arbitrary host callbacks,
indirect calls and general I/O remain unsupported. Independent mutable lane
state is the caller's responsibility; the experiment does not prove arbitrary
loop iterations independent. The native two-pair packet experiment remains
separate from this SSE2/AVX2 IR-to-C backend.

## Reproduction

Use the project root and a fresh directory for each invocation. For example,
with an existing Nifty compiler executable in `$compiler`:

```powershell
Set-Location C:\p\nifty-vectorization
$cc = 'C:/p/nim-2.2.2/dist/mingw64/bin/gcc.exe'
$run = (New-Item -ItemType Directory -Path ('tmp/runway-build.' + [guid]::NewGuid().ToString('N')) -ErrorAction Stop).FullName
nim c -r -d:release --nimcache:$run/cache --out:$run/compare.exe benchmarks/run_ray_simd_widths.nim $run $compiler 64 21 $cc
```

The runner builds both modes, probes availability, validates every active prefix
and grouping, and rotates the timed variants. Change size to 9 for the tail check.
Do not wrap this runner in another benchmark lock.

For selected regions, repeat with a fresh directory for each target:

```powershell
foreach ($target in @('sse2', 'avx2')) {
  $run = (New-Item -ItemType Directory -Path ('tmp/runway-build.' + [guid]::NewGuid().ToString('N')) -ErrorAction Stop).FullName
  nim c -r -d:release --nimcache:$run/cache --out:$run/regions.exe benchmarks/run_simd_regions.nim $run 21 $cc $target
}
```

`tests/test_irsimdc.nim` and `tests/test_irsimdc_dense.nim` accept the same
`OUTPUT CC sse2|avx2` arguments, and do not require the benchmark lock.
The [environment record](../docs/vectorization-avx2/environment.json) identifies
the exact local outputs, flags, source hashes and correctness runs used here.
