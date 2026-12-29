# Finding profitable SIMD regions

The [code-generation follow-up](SIMD_CODEGEN.md) adds a `fast` mode to the region
runner and measures reduced masked-execution overhead. Pass `reference` to
retain the earlier emitter.

The [AVX2 follow-up](RAY_AVX2.md) extends these tools to eight lanes and records
fresh four- and eight-lane measurements. Results below are the earlier SSE study.

This experiment adds lane-occupancy profiling and a direct four-lane path for
selected straight-line IR regions. It retains the general masked backend for
whole-call-graph experiments. These are opt-in tools on `Nifty-Vectorization`;
the ordinary compiler pipeline does not enable them automatically.

The useful distinction is execution coverage versus profitability. The
whole-pixel prototype can execute the scene, but its slow result does not
establish that whole-program SIMD is intrinsically unprofitable. In particular,
floating-point divergence alone cannot explain its earlier eightfold loss.

## What the ray profile says

The same 64x64 float32 scene, four pixels per packet, with exact RGB agreement:

| Pixel grouping | Active float lanes / available lanes | All-four-active float instructions | Packed float instructions issued |
| --- | ---: | ---: | ---: |
| Four adjacent pixels | 87.42% | 77.91% | 663,241 |
| 2x2 tiles | 91.14% | 83.35% | 636,154 |
| Pixels separated by a quarter image | 53.87% | 17.23% | 1,076,413 |

All groupings perform exactly 2,319,286 active floating lane operations. Tiling
reduces issued packed floating operations by 4.1% relative to adjacent pixels;
it is a coherence improvement, not a measured 4.1% frame-time improvement.
These are separate instrumented runs, never the timed executables.

Each grouping still performs 2,306,041 scalar lane IR instructions, including
213,744 memory instructions and 32,516 math-library calls. Those categories
overlap: memory and host instructions are included in the scalar count.
Source lines, constants and address calculations contribute to these totals.
Counts are not CPU cycles. The profile also records block masks and branch
splits. Source attribution follows the original lines after helper inlining;
the per-function buckets are not inclusive function timings.

This points to two separate jobs: keep related rays together, and remove the
generic packet/dispatch overhead where the execution shape is simple.

## Measured on/off results

Ryzen 9 5900X, Windows AMD64, GCC 11.1.0 `-O2`, SSE2, no fast-math/FMA.
Each experiment uses 21 samples, rotating variant order and a discarded warmup.
The shared benchmark lock is held for individual worker processes. Packing,
loads, stores, tails and loop control are included. Data initialization and
correctness checks are outside the kernel timer.

The scalar kernel baseline is an ordinary Nifty array loop with helper calls
inlined by the normal native optimizer. It is not four scalar function calls
per packet. Generated native-loop IR is saved for inspection. Native math
specialization remains enabled in that baseline.

| Region and batch size | Native scalar median | Best tested SIMD median | Scalar / SIMD | Decision for this experiment |
| --- | ---: | ---: | ---: | --- |
| Primary rays, 1 | 16.64 ns | 121.00 ns | 0.14x | Scalar |
| Primary rays, 3 | 30.64 ns | 139.67 ns | 0.22x | Scalar |
| Primary rays, 4 | 37.93 ns | 32.49 ns | 1.17x | SIMD candidate |
| Primary rays, 16 | 128.42 ns | 79.96 ns | 1.61x | SIMD candidate |
| Primary rays, 256 | 2.02 us | 2.40 us | 0.84x | No demonstrated win |
| Primary rays, 4,099 | 33.98 us | 30.22 us | 1.12x | Modest candidate; remeasure |
| Dot products, 4,099 | 3.93 us | 7.45 us | 0.53x | Scalar |
| Normalize vectors, 4,099 | 13.59 us | 18.23 us | 0.75x | Scalar |
| Intersection search, 4,099 | 46.57 us | 465.91 us | 0.10x | Scalar with this backend |

For primary-ray batches of four, all 21 paired samples favored SIMD by more
than 5%; for batches of 16, 19 of 21 did. Results at other sizes varied more,
so these measurements do not justify a universal `count >= 4` policy. Packing,
memory behavior and surrounding code matter even with full lane occupancy.
One- and three-element cases use the safe masked path and expose its overhead.
The larger 4,099-element cases include a three-element tail.

A separate positive control uses the existing native two-pair pass: six
chained arithmetic helpers, 24 float operations per independent input. With
helpers inlined and 262,147 inputs, scalar measured **1.6054 ms**, versus
**0.7887 ms** with SIMD and a scalar tail: **2.04x faster**, exact bits. With
calls retained, the same comparison was 4.9178 versus 3.9451 ms, only 1.25x.
This is a synthetic arithmetic workload, not ray-tracing time. It demonstrates
the benefit of fusing enough independent arithmetic into a SIMD loop. Its
four logical iterations use two float32x2 packets; the ray-region backend uses
one float32x4 packet.

## Does the ray tracer get faster overall?

Not demonstrably yet. A C harness runs native Nifty pixel entries, then compares
factoring out primary-ray generation with selecting SIMD for that phase:

| Full-frame variant | Minimum ms | Median ms | Maximum ms |
| --- | ---: | ---: | ---: |
| Native complete pixel entry | 1.476 | 1.662 | 2.900 |
| Native primary-ray phase + native shading | 1.407 | 1.982 | 2.605 |
| SIMD primary-ray phase + native shading | 1.286 | 1.807 | 2.399 |

Every frame matches the independent float32 C image hash. Each timing includes
eight complete frames and a checksum per frame. This is a shared harness
comparison of native entries and the hybrid, not a remeasurement of the old
standalone program's `main` timing. The distributions overlap substantially;
the hybrid's median does not beat the complete native pixel entry. A local
kernel improvement is insufficient evidence for enabling the hybrid by default.
Primary-ray generation is a small portion of the work, and introducing a new
phase boundary also changes calls and data movement.

## Implementation

`emitSimdC(module, roots, profile=true)` emits counters for active masks, packed
float instructions, scalar lane operations, memory and host calls. The current
reporter groups the single-file ray fixture by source line/function. Multi-file
source lines are not disambiguated by this experimental report format.

`emitSimdC(module, roots, dense=true)` specializes eligible single-block regions
without direct calls. Float SSA values use `__m128` locals, address expressions
are folded, and scalar lane glue is unrolled. The loop calls its known helper
directly so the C compiler can eliminate the packet call ABI. Unsupported
straight-line shapes retain the generic dense code; control-flow regions retain
the masked dispatcher. Partial packets also use the masked path, which checks
activity before touching pointers. Callers still have to establish independence.

The SIMD kernel pipeline retains `sqrtf` identity until emission, instead of
inheriting the native backend's scalar guard diamond. A checked square root
helper handles ordinary lanes with SSE and exceptional lanes with `sqrtf`.
Negative zero, infinities, subnormals and NaNs are tested; no fast-math assumption
is added. The scalar native baseline continues using its usual math lowering.

Eligibility is not a profitability decision. `dense=true` provides a mechanism
to test selected roots; it is not an automatic compiler cost model. Tiny dot
products demonstrate why a structurally eligible region can still lose.

## Selection approach

1. Establish independent iterations and safe effects/memory first.
2. Profile candidate loop bodies, including helpers after inlining. Look for
   substantial arithmetic, coherent paths and little scalar fallback work.
3. Keep enough arithmetic together to amortize packing and dispatch. Hoist
   truly uniform values instead of recomputing them in each lane. Avoid putting
   a SIMD call boundary around every tiny vector operation.
4. Compare the scalar and SIMD region with the actual batch size, memory layout
   and tail. Require a repeatable gain, then check the complete workload.
5. Keep explicit scalar and vector versions while exploring. Enable by measured
   region/workload, rather than inferring speed from occupancy alone. Coherent
   loop regions are candidates; divergent or effect-heavy parts can stay scalar.

Next useful ray work is larger fused geometry/lighting regions and uniform camera
or scene inputs. The measurements here do not establish a gain for those future
changes. The full masked execution path remains available for coverage work.

## Reproduce and inspect

From the project root:

```powershell
$run = (New-Item -ItemType Directory -Path ('tmp/runway-build.' + [guid]::NewGuid().ToString('N')) -ErrorAction Stop).FullName
nim c -d:release --nimcache:$run/cache --out:$run/regions.exe benchmarks/run_simd_regions.nim
& $run/regions.exe $run/results 21
```

The optional final argument is the GCC executable. The runner compiles the
native and SIMD kernels, validates every batch against native results, validates
the full image against the independent reference hash, and runs the separate
occupancy builds. It takes the benchmark lock automatically. Files include
generated Nifty/C, scalar-loop IR, raw counters and `regions.json`.

`tests/test_irsimdc_dense.nim` compares scalar IR with dense and masked execution
for every mask, invalid inactive pointers, ordinary arithmetic and exceptional
square roots. It also checks profile counter totals. `tests/test_irsimdc.nim`
continues to cover varying loops, early returns, nested calls and private globals.
Use a separate fresh tmp directory for each test/benchmark build.

Raw measurements: [regions.json](../docs/vectorization-regions/regions.json),
[native arithmetic loop](../docs/vectorization-regions/native-inline-large.json).
Earlier whole-pixel comparison: [RAY_SIMD.md](RAY_SIMD.md).
