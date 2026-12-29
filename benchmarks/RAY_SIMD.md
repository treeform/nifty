# Four-pixel float32 ray experiment

The newer [SSE2/AVX2 comparison](RAY_AVX2.md) preserves this mode and adds
eight-lane execution, with fresh timings, mask tests and occupancy profiles.
The measurements below describe the original four-lane implementation.

The follow-up [selective-region experiment](SIMD_REGIONS.md) profiles lane
occupancy, adds direct SIMD kernels, and tests where enabling SIMD helps.

The branch now has a runnable four-lane version of the complete float32 pixel
computation. `backend/irsimdc.nim` translates a reachable Nifty IR call graph
to C with explicit SSE2 packed float32 arithmetic. The benchmark keeps the
scene, materials, operation order, shadows, reflection loops, local arrays,
camera and RGB conversion from `raytracer_float32.nifty`. It extracts a pixel
entry and batches the outer pixel loop in groups of four. Normal Nifty
optimization runs before translation, including helper inlining.

This is an execution-coverage prototype, not a mature SIMD optimizer. It is
separate from the earlier two-pair native experiment and is not enabled in
the normal compiler. The image traversal, clock, checksum and printing stay
in a scalar harness; this is the complete pixel call graph, not an arbitrary
application's runtime, allocation and I/O system.

## Measured comparison

On the Ryzen 9 5900X, Windows AMD64, GCC 11.1.0 with `-O2`, 64x64 pixels,
eight frames per process,
20 measured processes per version, one warmup round, rotating version order:

| Version | Minimum ms/frame | Median ms/frame | Maximum ms/frame |
| --- | ---: | ---: | ---: |
| Ordinary Nifty native float32 | 0.932 | 1.153 | 1.825 |
| Four-wide backend, one active lane | 25.790 | 27.169 | 29.575 |
| Four-wide backend, four active pixels | 8.841 | 9.178 | 10.508 |

The ordinary native renderer is **7.96x faster** by median. Within the new
backend, four active lanes provide **2.96x** the throughput of one active
lane. SIMD execution works, but this prototype's overhead is much larger
than the parallel arithmetic saving. Register values are stored in packet
arrays, float operations blend masked results, and control flow uses a
dispatch loop. Integer operations, memory accesses and most math-library
calls still execute separately for each active lane. These are plausible
optimization targets; their individual costs have not been profiled.

Every RGB byte matched the independent float32 C renderer and the ordinary
Nifty native/C backends, on every measured invocation. Validation also covers
one, two and three active lanes, and a 5x5 image whose final four-pixel batch
has only one active lane. The earlier 4x4 smoke test also matched. Disassembly
confirms real packed `addps`, `subps`, `mulps`, `divps` and `sqrtps` instructions.
There is no AVX2 requirement and no fast-math or fused multiply-add.

All measurements use the shared benchmark lock, released between processes.
Machine load still varies; minima and raw samples are retained. The large
gap is present in both minima and medians. Process startup, compilation,
printing and lock waiting are excluded from the render timer. Each timed
frame includes its RGB checksum in both implementations.

Raw report: [comparison-64.json](../docs/vectorization-ray-simd/comparison-64.json).
The companion scalar validation report identifies the reference image hash.

## Execution model and limits

- Immediate postdominators identify reconvergence points. A masked task
  stack executes divergent paths and waits for loop lanes to finish before
  the combined group continues. Early-returned lanes remain retired.
- Each lane owns its local slots. Callers supply independent mutable inputs
  and global contexts. Memory accesses and library calls are masked before
  execution; inactive pointer values may be invalid.
- Direct calls carry packets and an active mask. The test suite preserves
  nested calls instead of inlining them, and compares against the scalar IR
  interpreter for 20 input groups and every mask from 0 through 15, including
  different loop counts, early returns, arrays and persistent private globals.
- Integer arithmetic is scalar per lane. Float64 is also scalar per lane.
  Only float32 arithmetic is four-wide in this backend.
- Supported external calls are `sqrtf`, `floorf`, `roundf` and `powf`.
  Allocation, arbitrary host effects, indirect calls, invoke/unwind edges,
  existing nested vector values and some uncommon IR operations are rejected.
  Unsupported code is never silently omitted.
- Failure reporting is an experimental lane bitmask, not the full Nifty
  runtime diagnostic protocol. A depth limit and dispatch budget protect the
  harness. This is not integrated with the sandbox resource accounting.
- There is no automatic choice of independent outer loop or proof of
  cross-lane memory independence. The benchmark explicitly selects pixels,
  whose outputs and mutable state are disjoint. Shared mutable programs
  cannot simply be run this way while retaining their scalar ordering.

## Reproduce

From the worktree root, use a current Nifty compiler and a fresh directory:

```powershell
$run = (New-Item -ItemType Directory -Path ('tmp/runway-build.' + [guid]::NewGuid().ToString('N')) -ErrorAction Stop).FullName
nim c -d:release --nimcache:$run/cache --out:$run/run_ray_simd.exe benchmarks/run_ray_simd.nim
& $run/run_ray_simd.exe $run/results ./nifty.exe 64 20
```

An optional final argument specifies GCC. The runner writes generated Nifty,
IR and C, the executable, scalar validation artifacts and `comparison.json`.
It locks individual commands automatically; do not add an outer lock.
The current benchmark harness uses the Windows performance counter.

For the independent execution tests, use another fresh directory:

```powershell
$run = (New-Item -ItemType Directory -Path ('tmp/runway-build.' + [guid]::NewGuid().ToString('N')) -ErrorAction Stop).FullName
nim c -r --nimcache:$run/cache --out:$run/test.exe tests/test_irsimdc.nim $run
```
