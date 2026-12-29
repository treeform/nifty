# Reducing SIMD execution overhead

The next optimization experiment roughly doubles the throughput of the general
AVX2 ray-tracing backend while retaining exact pixels. It also improves SSE2.
The ordinary native renderer remains faster. The gains come from making the
existing four/eight-lane execution cheaper, without changing the scene,
reflection depth, floating-point precision or arithmetic order.

This follows the [AVX2 width experiment](RAY_AVX2.md). It stays on the
`Nifty-Vectorization` branch and in the experimental IR-to-C backend. The normal
Nifty compiler does not automatically enable these transformations.

The final selected-preset run confirmed the result with fresh matched controls:

| Renderer | Median ms/frame |
| --- | ---: |
| Ordinary native scalar | 0.951 |
| SSE2 reference | 7.420 |
| SSE2 selected preset | 4.316 |
| AVX2 reference | 8.133 |
| AVX2 selected preset | **4.098** |

That is **1.98x** the reference AVX2 throughput, still **4.31x slower** than
native scalar. The generated AVX2 C is byte-identical to the winning ablation
configuration below. [Final timing samples](../docs/vectorization-codegen/comparison-64.json),
[odd-image validation](../docs/vectorization-codegen/comparison-9.json), and
[environment and test paths](../docs/vectorization-codegen/environment.json)
are saved alongside the exploratory runs.

## Measured results and selection

The controlled ablation run used the Ryzen 9 5900X, Windows AMD64, GCC 11.1.0,
64x64 pixels, eight frames per process, 21 measured processes per variant and
one warmup round. Process order rotated. Each child held the shared benchmark
lock only for its own command. Timing includes the RGB checksum and excludes
compilation, startup, printing and lock waiting.

| General pixel renderer | Median ms/frame |
| --- | ---: |
| Ordinary native scalar | 0.957 |
| SSE2 reference backend | 7.549 |
| SSE2 selected optimizations | 4.425 |
| AVX2 reference backend | 8.234 |
| AVX2 common optimization set | 4.241 |
| AVX2 common set plus direct block jumps | **4.091** |
| AVX2 with every experiment enabled | 4.752 |

The selected AVX2 combination is **2.01x faster than the reference SIMD
backend**, and still **4.28x slower than ordinary native code** in this run.
SSE2 improves by **1.71x**. These are improvements to the complete pixel
computation, including intersection, shadow and reflection work; this is not
just another primary-ray microbenchmark.

The API exposes a common `FastSimdC` set and `fastSimdCOptions(target)` presets.
Both targets use uniform constants, packed predicates, packed square roots and
grouped scalar lane operations. The selected AVX2 preset also uses direct block
jumps. SSE retains the dispatcher configuration measured above. These are
experimental presets based on this machine, not a general CPU cost model.

Raw [ablation results](../docs/vectorization-codegen/grouped-ablation-64.json)
include minima, maxima and every timing sample. Small differences should not
be treated as universal performance guarantees.

## Which changes paid off?

The common AVX2 set took 4.241 ms. Removing one optimization at a time gave:

| Change to the common set | Median ms/frame |
| --- | ---: |
| Remove packed predicates and packed value transfers | 6.474 |
| Remove packed square-root handling | 4.636 |
| Remove grouping of scalar lane operations | 4.617 |
| Remove uniform constants | 4.407 |
| Add separate C variables for IR values | 4.271 |
| Add direct block jumps | 4.091 |
| Add both separate variables and direct jumps | 4.752 |

Packed predicates make the largest difference here. The effects are not
additive: changing control flow and storage representation changes the C
compiler's optimization choices too. An earlier run, before grouping scalar
lane work, made the direct-jump/separate-variable combination look promising
in isolation but worse than disabling either member. The subsequent ablation
is why the selected preset includes direct jumps without separate variables.
We retain the independent switches for future experiments instead of enabling
everything indiscriminately.

The [initial ablation](../docs/vectorization-codegen/initial-ablation-64.json)
records that earlier stage; compare variants within their own run.

## What the implementation does

**Packed predicates.** Floating comparisons now produce a vector comparison
and a compact lane mask. Boolean operations manipulate those masks directly.
For example:

```text
condition = compare_eight_floats(x, limit)
yes = active & condition
no  = active & ~condition
```

That replaces eight scalar comparisons and repeated reconstruction of Boolean
lane values. Boolean arguments and returns are converted at function boundaries;
inside functions they remain compact masks. Floating and Boolean values passed
between basic blocks also use packed assignments, preserving inactive lanes and
parallel SSA-copy semantics. Disassembly shows 28 packed float-comparison sites
in the optimized renderer versus none in the reference renderer.

**Grouped scalar lane work.** Previously, consecutive scalar instructions each
ran their own loop over lanes and tested the active mask again. The new pass can
execute a sequence of those instructions inside one active-lane loop. This
amortizes mask checks and exposes address calculations and dependent loads to
the C optimizer together. It stops at packed instructions, function calls,
control flow and host math calls. It preserves instruction order within each
lane and relies on the existing requirement that mutable lane states be
independent.

In the common-set generated ray C, the number of emitted lane-loop sites falls
from 628 to 136. This is a static source count, not a CPU instruction count or a
claim that runtime overhead fell by that percentage.

**Uniform constants.** Proven IR constants are represented as literals or vector
broadcasts. They no longer need per-lane packet assignments, mask tests or
preservation of inactive copies. This is deliberately narrower than general
uniform/varying analysis: we have not yet proved arbitrary camera or scene loads
shared, or made varying loop counters uniform.

**Packed square roots.** The optimized lowering preserves `sqrtf` identity
instead of expanding it into scalar guard diamonds before vectorization. A
packed guard and packed square root handle ordinary inputs. Exceptional lanes
retain the scalar library path. Inactive lanes are sanitized before arithmetic;
their pointers and effects remain guarded. This does not approximate `powf`,
relax rounding, enable FMA, or use fast-math.

**Direct block jumps.** The optional control-flow path emits direct jumps for
ordinary basic-block transitions. Divergent paths still use masks and a task
stack, and resuming a suspended path still requires dispatch. It does not
remove every scalar jump or implement a completely structured SIMD CFG.
Scalar jumps remain useful for skipping work when a mask is empty or all lanes
take the same branch.

**Register retention experiment.** Emitting a separately named C object for
each IR value did not reliably improve throughput and is excluded from the
presets. A C variable name does not guarantee a hardware register. We have not
established a reduction in spill traffic; register allocation and the remaining
packet storage still need work.

## Selected regions and remaining limits

The selected-region run used the common AVX2 set, before adding the optional
direct-jump selection. Median times for 4,099 inputs were:

| Region | Ordinary native scalar | Dense SIMD or general masked SIMD |
| --- | ---: | ---: |
| Primary-ray generation | 29.133 us | 13.260 us, dense: **2.20x faster** |
| Normalization | 13.420 us | 11.113 us, dense: **1.21x faster** |
| Dot products | 3.733 us | 5.953 us, dense: still slower |
| Scene intersections | 43.393 us | 211.273 us, general masked: still slower |

The intersections path has substantially less overhead than the earlier
430-us measurement, although those are different runs. Its fresh scalar control
still wins by about 4.87x. The new work has not made every region profitable.

The hybrid experiment, with SIMD primary rays and native shading, measured
1.253 ms versus 1.274 ms for native pixels in its own harness. That is a small
1.6% median reduction with overlapping samples, not evidence of a substantial
end-to-end renderer win. Its call boundaries differ from the standalone native
renderer; do not compare those absolute times directly.

The [region report](../docs/vectorization-codegen/regions-avx2-base-fast.json)
records the optimization set explicitly. Its occupancy profiles were generated
by the reference emitter and are labeled accordingly. Profile counters describe
IR operations rather than machine cycles; instrumented runs are not timed.

The backend still performs much integer work and memory access separately per
lane. Allocation, arbitrary host callbacks, indirect calls and general I/O
remain unsupported. Neither this experiment nor its speedups establish that
all arbitrary programs can be vectorized safely or profitably.

## Correctness and reproducibility

Validation covers both widths, the selected presets and the all-options mode:

- Differing loop counts, nested calls, early returns, local arrays and independent
  persistent globals, compared against the scalar IR interpreter.
- Every mask: 16 for SSE and 256 for AVX2. Inactive lanes use invalid pointers
  and sentinel outputs.
- All six floating comparisons, signed zeros, subnormals, infinities, quiet and
  signaling NaNs; Boolean arguments/returns; Boolean and floating loop values
  exchanged across branches. The predicate test covers all 100 pairs drawn
  from its ten exceptional/ordinary input values, in every lane mask.
- Dense and masked arithmetic, exceptional square roots and profiling counters.
- Narrow raw IR constants with unused high bits, normalized before substitution.
- Exact RGB agreement on 64x64 and 9x9 images, including all active prefix lengths
  and a one-lane final packet. Both images also pass the existing ordinary
  native, generated C and independent C float32 validation.

SSE remains free of VEX instructions. Both renderers contain no FMA instructions.
The AVX2 CPU/OS feature check and baseline entry remain in place.

Use a fresh output directory from the project root:

```powershell
Set-Location C:\p\nifty-vectorization
$cc = 'C:/p/nim-2.2.2/dist/mingw64/bin/gcc.exe'
# Set $compiler to an existing Nifty compiler executable.
$run = (New-Item -ItemType Directory -Path ('tmp/runway-build.' + [guid]::NewGuid().ToString('N')) -ErrorAction Stop).FullName
nim c -r -d:release --nimcache:$run/cache --out:$run/compare.exe benchmarks/run_simd_codegen.nim $run $compiler 64 21 $cc
```

Append `ablation` to compare disabled components and the separate-variable
experiment. Use size 9 for the tail check, with another fresh directory. The
runner locks each child separately; do not place an outer benchmark lock around it.

The region runner now accepts `OUTPUT SAMPLES CC sse2|avx2 fast|reference|all`;
`fast` is its default mode. Unit tests `test_irsimdc.nim`,
`test_irsimdc_dense.nim` and `test_irsimdc_masks.nim` accept
`OUTPUT CC sse2|avx2 fast|all`. The first two also retain their reference default.
Each test invocation should have a fresh directory; ordinary tests do not take
the benchmark lock.

Embedding the backend directly uses
`emitSimdC(module, roots, target=Avx2Simd, optimizations=fastSimdCOptions(Avx2Simd))`.
For packed math, lower with `optimizeNative(..., specializeMath=false)` so the
backend can recognize the original math host calls. Leaving `optimizations={}`
retains the reference emitter.
