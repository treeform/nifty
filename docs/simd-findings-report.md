**SIMD is useful in Nifty when a region contains enough independent arithmetic to pay for packing, control flow, memory handling and scalar fallback. The tight-loop follow-up now establishes an overall ray-tracer improvement for this scene.**

The latest [tight-loop study](../benchmarks/SIMD_TIGHT_LOOPS.md) keeps the native
renderer scalar and vectorizes only four-light geometry and shadows. It measures
about 10% higher whole-frame throughput with SSE2 and 5% with AVX2, with exact
pixels. This supersedes the earlier overall-speedup limitation in the historical
findings below; automatic region selection remains unimplemented.

The earlier [code-generation study](../benchmarks/SIMD_CODEGEN.md) roughly doubles
general AVX2 pixel throughput without changing pixels, while still falling
short of ordinary native scalar speed.

The later [SSE2/AVX2 report](../benchmarks/RAY_AVX2.md) adds eight-lane execution
and new measurements: about 2.2x for selected primary-ray batches, but no full
pixel-backend improvement over SSE2. The report below preserves the earlier
four-lane findings and explains the broader execution model.

This report consolidates the experiments through `f052dd3` on the
`Nifty-Vectorization` branch. It uses the recorded local measurements rather
than introducing a new benchmark run. The normal compiler pipeline still
does not automatically choose scalar or vector execution for ordinary loops.

Your proposed execution model works for the supported pixel computation:
four independent inputs can travel together through arithmetic, helpers,
branches, loops and local arrays. The remaining questions are how cheaply we
can implement that model, and where applying it is worthwhile. Arbitrary
application runtime, allocation and I/O are not covered by the current prototype.

A lane is one value position inside a vector register. We do not put a whole
function's code into a register. We give each varying variable four values,
and execute a common instruction stream over those values. Conceptually:

```text
Scalar:  result = a * b + c

Packet:  A = [a0, a1, a2, a3]
         B = [b0, b1, b2, b3]
         C = [c0, c1, c2, c3]
         Result = A * B + C
```

The packet uses one packed multiply followed by one packed addition. For a
loop, lanes can represent iterations i through i+3. For the ray tracer, they
represent four pixels. Shared values, such as a camera constant, can in
principle be calculated once and broadcast; values such as pixel coordinates,
directions and hit distances vary between lanes.

This shares arithmetic instructions. It does not automatically eliminate the
four inputs, four outputs, memory traffic or external effects. Nor does one
active lane provide parallel throughput. Scalar float32 operations on AMD64
already use the low element of SIMD registers; the additional benefit comes
from processing independent values in the other elements.

Branches and loops require masks. If lanes 0 and 2 take one branch, that
branch runs with those lanes active. The other lanes may take another path.
Results merge at a reconvergence point. In the general backend, this uses a
software task stack and dispatch loop. The earlier pure-function native
experiment instead computes both paths and selects the appropriate results.
Those are different implementation strategies with different costs.

For a loop requiring 2, 6, 3 and 6 iterations in its four lanes, all four lanes
are active for iterations 1-2, three for iteration 3, and two for iterations
4-6. That is 17 useful lane iterations out of 24 possible: about 71% occupancy.
Finished lanes retain their results and stop producing effects; they do not
need to overwrite their state with zero. The group continues after the
required lanes reach the reconvergence point. This is the behavior you wanted
from the GPU analogy.

Masks must also guard memory and host effects. An inactive lane must not read
an invalid address and then merely discard the result. Our tests deliberately
give inactive lanes invalid pointers. Both a scalar cleanup loop and a masked
last packet are implemented in the experiments; choosing between them is a
performance decision once correctness is established.

There are three implementations behind the numbers below:

| Implementation | What it provides | Important limitation |
| --- | --- | --- |
| Native pair pass | Packs pure float32 work and a specific independent map loop; carries values through supported helpers | Four logical iterations use two two-lane packets; it is not the new four-wide backend |
| General four-lane backend | Emits C/SSE2 for a reachable pixel call graph, including masked branches, varying loops, local arrays and direct calls | Float arithmetic is packed, but integer, memory and most library operations execute per lane |
| Direct selected-region path | Keeps float values in `__m128` locals, folds address expressions and removes generic packet bookkeeping from eligible straight-line regions | Eligibility does not establish profitability; partial packets and unsupported shapes fall back |

The general ray path retains scalar image traversal, timing, checksumming and
printing in its harness. Calls such as `floorf`, `roundf` and `powf` are
supported through scalar lane execution. The direct path handles ordinary
square roots with packed instructions and exceptional arguments through
`sqrtf`. Unsupported runtime effects are rejected rather than silently omitted.
The experiments have not evaluated an eight-lane AVX2 implementation.

The clearest positive result is the native arithmetic experiment. Each of
262,147 independent inputs passes through six helpers containing four float
operations each: 24 operations per input. With helpers inlined, scalar took
1.6054 ms and SIMD with a scalar remainder took 0.7887 ms: **2.04x faster**.
The masked-remainder version took 0.8098 ms and also won. Every tested output
matched bit-for-bit.

Keeping the calls reduced the gain: scalar took 4.9178 ms and the SIMD version
with the same scalar-tail policy took 3.9451 ms, or 1.25x faster. The loop is
synthetic, not a ray-tracing frame. It establishes that sufficient independent
arithmetic benefits from our native SIMD implementation, and that helper-call
overhead can consume much of that benefit. The two-lane representation also
explains why this result is not evidence of four-wide throughput.
See the [native arithmetic samples](vectorization-regions/native-inline-large.json)
and [calls-retained samples](vectorization-regions/native-calls-large.json).

Primary-ray generation is the real ray-tracer region where the new four-lane
path showed wins. It converts pixel coordinates into camera directions,
combines camera basis vectors and normalizes the result. It contains more
work than a single dot product and follows a common path for these inputs.

These are times for the entire batch, including packing, memory transfers,
loop control and tails. The scalar baseline is an ordinary Nifty array loop
with helpers inlined by the native optimizer.

| Primary rays in batch | Scalar median | Best tested SIMD median | Scalar / SIMD |
| --- | ---: | ---: | ---: |
| 1 | 16.64 ns | 121.05 ns | 0.14x |
| 3 | 30.64 ns | 139.67 ns | 0.22x |
| 4 | 37.93 ns | 32.49 ns | 1.17x |
| 16 | 128.42 ns | 79.96 ns | **1.61x** |
| 256 | 2.02 us | 2.40 us | 0.84x |
| 4,099 | 33.98 us | 30.22 us | 1.12x |

A ratio above 1 means SIMD won. For batches of four, all 21 paired samples
favored SIMD by more than 5%; for batches of 16, 19 of 21 did. The one- and
three-element cases pay for the general masked path without enough parallel
work. The 4,099-element case includes a three-element tail.

The nonmonotonic size results matter. We cannot conclude that every batch of
four or more should use SIMD. Machine-load variation, layout and memory
behavior are possible contributors, but we have not isolated the cause of
each size's result. The four- and sixteen-element wins are stronger evidence
than a universal crossover threshold.

Several natural candidates lost in the current implementation:

| Region, 4,099 inputs | Scalar median | Best tested SIMD median | Outcome |
| --- | ---: | ---: | --- |
| Dot products | 3.93 us | 7.45 us | SIMD about 1.9x slower |
| Vector normalization | 13.59 us | 18.23 us | SIMD about 1.34x slower |
| Intersection search | 46.57 us | 465.91 us | SIMD about 10x slower |

Tiny arithmetic regions offer little saving against their representation and
boundary costs. Even full lanes can lose. The intersection search additionally
uses the general control-flow machinery rather than the direct straight-line
path. These results describe our implementations; they do not establish that
dot products, normalization or intersections are inherently bad SIMD problems.
We have not assigned a precise cycle cost to every source of overhead.
The [region study](../benchmarks/SIMD_REGIONS.md) records the implementation
and [raw samples](vectorization-regions/regions.json).

The earlier branch experiment supplies an important counterexample to a
simple "divergence is bad" rule. It tests 65,539 inputs with pure arithmetic
branches. Its eager native SIMD variant evaluates both paths and selects the
result, so its runtime is nearly independent of branch distribution:

| Input branch pattern | Scalar median | Eager SIMD median | Outcome |
| --- | ---: | ---: | --- |
| All positive | 0.1213 ms | 0.2994 ms | Scalar about 2.47x faster |
| Randomly mixed | 0.4507 ms | 0.2994 ms | **SIMD about 1.51x faster** |

Predictable scalar branching can cheaply avoid unnecessary work. Unpredictable
scalar branches can be expensive enough that evaluating both paths wins.
That interpretation is consistent with CPU branch-prediction costs, but we
did not collect hardware counters or compare a branchless scalar version.
The result therefore combines a SIMD change with a control-flow strategy
change. It does not prove that the whole improvement comes from packed math.
See [predictable inputs](vectorization-branch-results/inline-positive.json)
and [mixed inputs](vectorization-branch-results/inline-mixed.json).

We also measured how busy the four float lanes actually were during complete
pixel execution. Occupancy here means active floating lane operations divided
by four times the number of issued packed float operations. It is not overall
CPU utilization, a hardware-counter measurement or a percentage speedup.

| Pixel grouping | Float lane occupancy | Issued packed float operations |
| --- | ---: | ---: |
| Four adjacent pixels | 87.42% | 663,241 |
| 2x2 tiles | **91.14%** | 636,154 |
| Widely separated pixels | 53.87% | 1,076,413 |

Every grouping performs the same 2,319,286 useful floating lane operations and
produces the same image. Tiles reduce issued packed float operations by about
4.1% relative to adjacent pixels. We did not measure a corresponding 4.1%
frame-time reduction. These counters come from separate instrumented runs.

Each grouping still executes 2,306,041 scalar lane IR instructions, including
213,744 memory instructions and 32,516 math-library calls. Memory and host
counts are subsets of the scalar count, not extra categories to add to it.
The unchanged scalar work helps explain why improving float occupancy alone
cannot make this backend efficient. Its register storage, mask updates and
control dispatch also have costs that occupancy does not measure.

Grouping related pixels is useful: they are more likely to follow similar
paths through surfaces, shadows and reflection depths. However, the adjacent
case was already reasonably coherent. The earlier eightfold performance loss
cannot be explained by floating-lane underutilization alone.

In the initial full-pixel comparison, using the same 64x64 float32 workload,
eight frames per sample and 20 measured samples, the medians were:

| Version | Time per frame |
| --- | ---: |
| Ordinary native float32 renderer | **1.153 ms** |
| General SIMD backend, one active lane | 27.169 ms |
| General SIMD backend, four active pixels | 9.178 ms |

Four active lanes improve the prototype's throughput by 2.96x relative to one
active lane. But the prototype begins with so much overhead that the ordinary
native renderer remains 7.96x faster. Correct multi-lane execution and a useful
parallel gain within an engine do not by themselves establish a faster engine.
The [full-pixel comparison](../benchmarks/RAY_SIMD.md) contains those samples.

We then tried a hybrid: generate primary rays in SIMD and keep the complete
shading computation native and scalar. This later comparison used a shared
C harness calling native Nifty entries. It is a different harness and run
from the standalone timing above, so its absolute times should not be mixed
with that earlier table.

| Later full-frame variant | Minimum | Median | Maximum |
| --- | ---: | ---: | ---: |
| Native complete pixel entry | 1.476 ms | **1.662 ms** | 2.900 ms |
| Scalar primary-ray phase plus scalar shading | 1.407 ms | 1.982 ms | 2.605 ms |
| SIMD primary-ray phase plus scalar shading | 1.286 ms | 1.807 ms | 2.399 ms |

The hybrid has not demonstrated a repeatable overall win. Its median is about
8.7% slower than the complete native pixel entry in this run, and timing
variation is substantial. Extracting a stage changes calls and data movement;
a local arithmetic improvement can be consumed at that boundary.

There is also the limit from the fraction of execution being improved. For
illustration, doubling a stage responsible for 10% of runtime improves the
whole workload by only about 5%, even before transition costs. That 10% is an
example, not a measured fraction for this renderer. We need whole-workload
measurements rather than assuming a 1.6x helper gain becomes a 1.6x frame gain.

The evidence is from one Ryzen 9 5900X Windows AMD64 machine, with SSE2 and GCC
11.1.0 `-O2` for generated C. Fast-math and fused multiply-add were not enabled.
The native arithmetic and selected-region studies use 21 samples; the branch
study uses 15; the initial whole-pixel comparison uses 20. Variant order rotates,
and measured sections exclude compilation, process startup and lock waiting.
The shared benchmark lock serializes benchmark workers, but does not eliminate
all background machine activity. Raw samples and ranges are retained.

All tested finite kernel results and ray images matched their scalar reference.
The float32 image also matches the separate float32 C renderer. These are
float32-to-float32 comparisons: switching the original renderer from float64
to float32 is a separate numerical change and is not the claimed SIMD gain.
Tests additionally cover varying loop lengths, early returns, nested calls,
independent global state, inactive pointers, tails and exceptional square
roots. Coverage remains bounded by the supported IR and runtime operations.

Based on those findings, I would select vector regions with this process:

1. Prove that iterations are independent. Overlapping writes, ordered effects
   and loop-carried dependencies can prevent a legal transformation regardless
   of apparent speed. The ray experiment explicitly chooses independent pixels.
2. Keep enough arithmetic together. Inline useful helpers and retain values
   in vector registers across operations. Creating a packet boundary around
   every dot product is too fine-grained in our current implementation.
3. Share values only when they are truly uniform. Camera and scene constants
   are promising candidates for hoisting or broadcast. This needs compiler
   knowledge; matching values in a single test is not a proof of uniformity.
4. Group work with similar paths. Test adjacent pixels or tiles, while treating
   the cost of any sorting, gathering or queueing as part of the optimization.
5. Measure complete region cost: arithmetic, scalar fallback, memory layout,
   packing, masks, tails and the transition back to scalar code. Then measure
   the complete application. Occupancy is a diagnostic, not the cost model.
6. Keep scalar and vector versions and enable only the combinations with a
   repeatable benefit. The measured batch-size results do not yet justify an
   automatic global threshold or blanket SIMD switch.

For this branch, the priorities supported by the evidence are larger fused
geometry or lighting regions, cheaper memory/argument handling, and analysis
of uniform inputs. Whether those changes improve frame time remains to be
tested. The general masked execution path remains valuable for expanding
coverage; the direct path gives us a way to pursue speed in selected regions.
