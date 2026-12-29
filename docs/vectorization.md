# Nifty Vectorization experiment

The [tight-loop follow-up](../benchmarks/SIMD_TIGHT_LOOPS.md) keeps the native
renderer scalar and vectorizes only four-light geometry/shadow work. It now
measures about 10% higher complete-frame throughput with SSE2 and 5% with AVX2,
with exact pixels. The four useful lights favor the smaller width.

The [code-generation follow-up](../benchmarks/SIMD_CODEGEN.md) roughly doubles
general AVX2 pixel throughput through packed predicates, constants, square
roots and grouped lane operations. The selected path still trails ordinary
native scalar code. Both SSE2 and AVX2 retain exact pixels and masked tails.

The [SSE2/AVX2 follow-up](../benchmarks/RAY_AVX2.md) adds real eight-float32-lane
execution alongside the four-lane backend. Both render exact images. AVX2
improves selected primary-ray and normalization kernels, while the complete
pixel backend in that earlier experiment was slower than native code and SSE2.

The [full findings report](simd-findings-report.md) explains the lane model,
measured wins and losses, branch behavior, and the limits of the current results.

The [selective SIMD study](../benchmarks/SIMD_REGIONS.md) adds occupancy
profiling and a direct float32x4 path for selected straight-line regions.
It finds measured wins for fused native arithmetic and some primary-ray
batches, while retaining scalar execution for regions that lose.

The [four-pixel float32 ray experiment](../benchmarks/RAY_SIMD.md) now runs the
complete pixel call graph, reflection loops and local arrays using a separate
IR-to-C SSE2 backend. Output matches the scalar renderer exactly. At 64x64,
the ordinary native renderer is about eight times faster than this initial
coverage-oriented prototype. The earlier native two-pair pass described below
remains separate and retains its narrower execution limits.

This branch explores how far SIMD execution can extend through functions and
programs. Execution coverage is the priority; a slower working prototype is
useful evidence too. Mainline integration is a later, separate decision.
Experiments and commits stay on `Nifty-Vectorization`, and the normal compiler
and sandbox pipeline remain unchanged. The existing optional float-pair
expression packer remains separate.

## Implemented

`backend/irpackets.nim` provides:

- `vectorizeFloatMap(module, index, tail)`: recognizes a specific scalar
  `output[i] = helper(input[i])` IR loop, proves its complete instruction and
  def-use shape, then replaces it with four-iteration batches and a tail.
  Unsupported loop shapes remain unchanged, with a diagnostic reason.
- `packetizeFloatFunctions(module, root)`: clones a pure, nonrecursive float32
  call graph with acyclic control flow. Each scalar parameter and return becomes
  two float32 lanes. Direct calls target corresponding generated variants,
  so helpers can call helpers without requiring inlining.
- `floatMap(scalar, packet, tail)`: constructs the canonical scalar or packet
  map for experiments. Its public entry accepts `(context, input, output,
  countPointer)`, with contiguous float32 arrays and a uint64 element count.

The initial machine representation is **two float32x2 packets per four
iterations**, not a new float32x4 type. Packed uint64 values carry each pair
across the existing private scalar ABI; bitcasts recover SIMD values inside
each callee. AMD64 emits `mulps`, `addps`, `subps`, and `divps`. ARM64 code
generation also passes, but was not executed on this Windows AMD64 machine.
The upper half of each 128-bit register is not useful computation yet.

The supported operations are float32 constants, addition, subtraction,
multiplication, division, negation, comparisons, selections, boolean logic,
and direct calls. Operation order within each active lane and binary32
rounding are preserved; there is no reassociation, reciprocal replacement,
or FMA introduction. The context pointer is uniform and can only be forwarded.

Two tail strategies are available:

- **Scalar:** execute the remaining one to three scalar iterations.
- **Masked packet:** process a valid pair where possible, then duplicate the
  last valid scalar into a pair and store only its low result. Every memory
  access is guarded before it happens. This uses software lane selection,
  not hardware masked loads.

Consequently, running the pure program root over one input still uses packet
arithmetic throughout its generated call graph. Four inputs run as two pairs.
These are independent computations with no per-lane mutable runtime state.

## Divergent branches

Each lane can now take different `if`/`else` paths, including nested branches,
different early returns, and calls to helpers that also branch. Control-flow
blocks are emitted in topological order. Each block carries two scalar boolean
predicates, one per lane. Edge predicates select floating and boolean block
parameters at joins; return predicates select each lane's own final result.
Parallel edges to the same successor and physical block order are handled.

This first implementation evaluates both sides eagerly and merges the results.
Floating arithmetic stays packed; comparisons and selections currently lower
to scalar per-lane operations. The generated variant has one straight-line
block even when the original function has many branches. Unreachable blocks
are not executed. Negation flips each lane's sign bit, preserving signed zero
and NaN payloads.

Eager execution is legal here because the entire reachable call graph must be
pure, non-failing, and finite. It is not a mask for side effects: putting a
memory access or host callback on an untaken branch still causes rejection.
It can do much more work than the scalar program, especially through deep
conditional call trees. Varying loops need a different execution strategy.

The loop pass permits exact in-place updates and backward-overlapping output.
When output starts within the unread portion of input, it executes the entire
map in scalar order. Both arrays must cover the declared count; this low-level
API does not replace the sandbox's bounds and resource checks.

## Current boundary

This is a narrow IR loop recognizer, **not automatic vectorization of ordinary
Nifty source loops yet**. The frontend source test demonstrates normalization
and packetization of a real pure helper. It inlines the source helper chain
before packetization; separate IR tests preserve calls between packet variants.

The transformation refuses cycles in function control flow, recursion,
memory inside helpers, globals, allocation, host or indirect calls, potentially
failing functions, and non-float32 data arguments. Rejection is transactional.
It cannot run an arbitrary game or a complete effectful `main` in SIMD.

Floating results, including signed zero, subnormals, infinities, and NaN
payloads, are checked against scalar execution. Floating exception flags and
unmasked hardware floating traps are outside this experiment's contract; packed
instructions may also compute unused physical lanes.

## Local measurements

December 29, 2026; Windows AMD64; AMD Ryzen 9 5900X. Each element passes through
six helper calls, each containing four float operations. Fixed workload:
262,147 elements, 21 samples, rotated execution order, one complete map per
sample. Compilation, verification, locking, and output checks are excluded.
Every output is compared bit-for-bit with the scalar implementation.

| Generated code | Scalar median | Packet/scalar tail | Packet/masked tail |
|---|---:|---:|---:|
| Calls retained | 3.542 ms | 3.055 ms | 3.079 ms |
| Helpers inlined | 1.407 ms | 0.707 ms | 0.705 ms |

Inlining gives approximately **2.00x** throughput versus the inlined scalar
version. Retaining calls gives approximately **1.15x**. These are synthetic
kernel measurements, not game-frame speedups. True four-lane storage and calls
are still needed to use the full 128-bit float capacity.

The same runner measures one and four inputs using 50,000 invocations per
sample. These timings include the repeated host-to-generated-code call cost:

| Inlined entry | Scalar median | Packet with scalar tail | Packet with masked tail |
|---|---:|---:|---:|
| One input | 9 ns | 11 ns | 11 ns |
| Four inputs | 21 ns | 15 ns | 15 ns |

One active lane is possible, but it loses here. A profitability decision should
normally retain scalar execution for small counts. Raw samples and code offsets
are in [vectorization-results](vectorization-results/).

### Branch experiment

The follow-up uses 65,539 inputs and 15 samples on the same machine. The scalar
function has nested conditionals, joins, arithmetic, and helper calls. Input
signs choose the branch. Median times after inlining:

| Branch outcomes | Scalar | Eager SIMD | Scalar / SIMD |
|---|---:|---:|---:|
| All positive | 0.121 ms | 0.299 ms | 0.40x |
| All negative | 0.121 ms | 0.302 ms | 0.40x |
| Alternating | 0.119 ms | 0.300 ms | 0.40x |
| Randomly mixed | 0.451 ms | 0.299 ms | 1.51x |

The packet result is almost insensitive to the branch distribution because it
computes both paths. Predictable scalar branching wins by about 2.5x; randomly
mixed branching loses to this prototype. This illustrates an execution
tradeoff, not a general recommendation to replace branches. The scalar kernel
uses scalar branches; a branchless scalar comparison is not part of this run.
All outputs match bit-for-bit. Raw samples are in
[vectorization-branch-results](vectorization-branch-results/).

## Validation and reproduction

Tests cover zero through 35 elements, every tail length, identity bit patterns,
special floating values, unary and binary helpers, nested calls, exact aliasing,
overlaps in both directions, rejection without mutation, and interpreter/native
agreement. Windows no-access guard pages catch out-of-bounds tail reads and
writes. Both native emitters are exercised, with actual execution on AMD64.
The packet suite also passes with register allocation disabled.

`tests/test_packetbranches.nim` adds all six float comparisons, all combinations
of special-value pairs, random float payloads, nested joins, early returns,
boolean joins and logic, branches inside called helpers, parallel edges,
unreachable blocks, and rejection of loops and memory accesses. It checks
scalar versus packet execution in the interpreter and native AMD64, with and
without inlining, and exercises both native emitters. It also passes with
register allocation disabled. `tests/test_packetsource.nim` now includes a
Nifty function whose lanes take different branches and return at different sites.

From the project root, create a fresh output directory for each command:

```powershell
$run = (New-Item -ItemType Directory -Path ('tmp/runway-build.' + [guid]::NewGuid().ToString('N')) -ErrorAction Stop).FullName
nim c -r --nimcache:$run/cache --out:$run/test.exe tests/test_irpackets.nim
```

Also run `tests/test_packetsource.nim`. To stress spills, add
`-d:nimkeyNoIrAllocation` to the packet test. Build the benchmark with:

```powershell
$run = (New-Item -ItemType Directory -Path ('tmp/runway-build.' + [guid]::NewGuid().ToString('N')) -ErrorAction Stop).FullName
nim c -d:release --nimcache:$run/cache --out:$run/run_packets.exe benchmarks/run_packets.nim
& $run/run_packets.exe $run
```

The runner takes the shared benchmark lock separately for each short worker
process and releases it between workers. Do not wrap it in another lock. It
writes JSON samples, IR, and raw machine-code images to the supplied directory.
Build `benchmarks/run_packetbranches.nim` the same way to run the branch
experiment. That runner also takes and releases the shared lock per worker.

## Next stages

1. Improve the four-lane C prototype's varying-loop and call execution. It now
   uses active masks and postdominator reconvergence, including loops whose
   lanes exit at different times. Measure and reduce packet storage, dispatch,
   blending and scalar fallback costs before porting it to native code.
2. Add true float32x4 and integer vector types, full-width spills, constants,
   loads/stores, interpreter values, and native private vector-call conventions.
   Remove packed integer call overhead and add a cost model.
3. Extend the C prototype's masked memory handling to more runtime effects.
   Compare eager execution, skipping blocks with no active lanes, and scalar
   handling of unsupported
   operations. Explore the cost even when it is too high for mainline use.
4. Extend function specialization to uniform/varying values and aggregate
   layouts. Support independently owned memory per lane and explicit
   serialization of observable effects.
5. Add an explicit multi-instance program entry with lane-specific globals,
   allocation state, random state, failure state, and resource budgets. Start
   with one active lane for correctness, then two/four independent instances.
   Keep scalar execution as a first-class choice; arbitrary shared side effects
   cannot safely be treated as independent SIMD iterations.

General frontend loop recognition, game-loop profitability, and integration
with production bounds/work/depth checks come later, once the execution model
has been explored. No mainline merge is implied by this roadmap.
