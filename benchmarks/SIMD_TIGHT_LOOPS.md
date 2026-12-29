# SIMD inside a scalar ray tracer

Keeping the renderer scalar and vectorizing its four-light geometry/shadow
kernel produces a repeatable whole-frame improvement. On this Ryzen 9 5900X,
the selected SSE2 version improves throughput by about **10%**, and AVX2 by
about **5%**. Every rendered byte matches the ordinary float32 renderer.

This is an explicit experiment on `Nifty-Vectorization`, using the Nifty native
backend outside the kernel and generated SIMD C inside it. The normal compiler
does not automatically discover or select this boundary.

## Matched measurements

The final 64x64 comparisons used 31 samples, eight complete frames per sample,
one warmup round, and rotating order across five variants in the same process.
Each column has its own native scalar control. Values are median milliseconds
per complete frame; lower is better.

| Variant | SSE2 build | AVX2 build |
| --- | ---: | ---: |
| Original native scalar renderer | 1.2893 | 1.2431 |
| Scalar outer + original scalar light helper | 1.5136 | 1.4758 |
| Scalar outer + condensed scalar light helper | 1.6028 | 1.5699 |
| Scalar outer + SIMD, generic packet setup | 1.2034 | 1.2696 |
| Scalar outer + SIMD, fixed lane setup | **1.1716** | **1.1864** |
| Selected throughput / original native | **1.100x** | **1.048x** |

The selected SSE2 result reduces frame time by 9.1%; AVX2 reduces it by 4.6%.
SSE2 beats its native control in all 31 corresponding sample rounds. AVX2 does
so in 30 of 31. Separate earlier 64x64 runs measured 1.093x and 1.065x,
respectively. These are local measurements, not universal speedup guarantees.

The larger image confirms that the benefit is not limited to a tiny frame:

| 128x128 renderer | Original native | Selected SIMD | Throughput gain |
| --- | ---: | ---: | ---: |
| SSE2 | 5.1197 ms | 4.6630 ms | 9.8% |
| AVX2 | 5.1632 ms | 4.9130 ms | 5.1% |

The 128x128 measurements also use 31 samples. There are occasional scheduling
outliers, retained in the raw data. The 9x9 runs use seven samples primarily
as correctness checks. Absolute times vary between runs; compare each variant
with its own matched control, not with an older report's scalar time.

Raw samples: [SSE2 64](../docs/vectorization-tight/comparison-sse2-64.json),
[AVX2 64](../docs/vectorization-tight/comparison-avx2-64.json),
[SSE2 128](../docs/vectorization-tight/comparison-sse2-128.json),
[AVX2 128](../docs/vectorization-tight/comparison-avx2-128.json).
Repeat runs, odd-size checks, source hashes and local artifact paths are in
[vectorization-tight](../docs/vectorization-tight/).

## What runs where

The ordinary native renderer still handles pixel traversal, primary rays,
reflection depth, closest-hit traversal for reflected rays, material selection,
`powf`, and ordered color accumulation.

At each surface hit, the small kernel processes the four lights together.
Each lane computes a light direction, length, diffuse/specular dot products,
and shadow intersection distances against the plane and two spheres. It returns
three floats per light: illumination, specular strength, and a shadow flag.
The scalar renderer consumes those results in the original light order.

The scene-specific kernel explicitly replaces the object loop and its branch
tree with a fixed sequence of arithmetic and selections. It retains the
original closest-distance comparisons, including negative sphere distances
and the far-plane limit. Safe selected operands prevent the newly eager
alternatives from taking a square root of a negative discriminant or dividing
by a rejected plane denominator. No approximate reciprocal, approximate power,
reassociation, or fused multiply-add is introduced.

There is no varying loop or task stack inside this kernel. It is one condensed
IR block after inlining and optional value selection. Masks select results;
they are not arithmetic multiplication by zero, which would mishandle NaNs.

## Which slowdowns were removed

The dense emitter now supports float comparisons, Boolean vector operations,
and float/Boolean selections as real SIMD values. It also forwards nonescaping
private Boolean slots directly as vector masks. Previously, an inlined helper's
Boolean argument could force a fallback to the generic packet representation,
with per-lane memory stores and predicate reconstruction.

The optional IR selection pass now handles short single-arm joins as well as
two-arm diamonds. It retains its speculation restrictions: memory accesses,
calls, potentially trapping operations, and conditional floating arithmetic
are not silently moved out of their branches. This pass remains opt-in.

The boundary itself matters. A generic loop constructed lane input records
and pointer packets, then the kernel gathered the same shared position,
normal and reflection values again. Fixed lane addresses let GCC eliminate
much of that setup and expose broadcasts of shared inputs. This removes more
scalar lane bookkeeping without widening the scalar outer renderer.

The scalar helper controls show the cost clearly: merely extracting or
condensing this loop makes the complete renderer slower. SIMD must repay
that boundary cost. The compact boundary does; generic AVX2 packet setup does
not consistently do so. The comparison includes both vectorization and
code-generation differences between Nifty native code and the GCC-built
kernel; it is not an isolated measurement of hardware instruction width.

## Why SSE2 wins more here

There are exactly four lights. SSE2 uses four useful float32 lanes. The AVX2
comparison duplicates those lights in its upper four lanes to use the existing
full-packet fast path, and stores only the first four results. It does **not**
perform eight useful light calculations. The report records `usefulLights: 4`
separately from the physical lane count.

Both modes remain supported, but four lanes fit this region better. Filling
eight lanes usefully would require a different boundary, such as collecting
light work from two independent surface hits. That entails batching/state
management and has not been implemented or measured here.

Whole-program execution coverage remains useful for experimentation, but the
earlier general pixel backend still has substantial dispatch, memory and lane
overhead. This result shows a profitable smaller boundary; it does not turn
the general backend into a fast whole-program implementation.

## Validation and limitations

- All five variants produce identical RGB at 9x9, 64x64 and 128x128. The 64x64
  result also matches the previously established float32 SHA-256
  `4398197cf90d216be4ff1c5f1b6d1cb446a1f42b7dbebd07d999c03c3ccffbf9`.
- Each build checks 4,096 position/normal/reflection combinations across all
  four lights against the original scalar shadow calculation, including
  inside-sphere positions and zero-length light rays. Finite results must
  match bits; exceptional results may differ only in NaN payload.
- New dense-predicate tests compare all six float relations, selections,
  private masks, and Boolean memory fallback with the IR interpreter. They
  cover NaNs, signed zero, infinities, subnormals, and every one of the 16 SSE2
  and 256 AVX2 masks, with invalid pointers in inactive lanes.
- Existing dense arithmetic, exceptional square-root, and profile-counter
  tests pass on both targets. IR selection tests cover both native emitters,
  execute AMD64, and verify that untaken exceptional arithmetic stays untaken.

The condensed scene kernel deliberately performs some arithmetic that the
original branch tree skips. RGB and returned numeric results are checked;
floating exception flags and `errno` equivalence for this source refactoring
are not claimed. The lower-level selection tests' exception checks do not
establish that stronger guarantee for the whole refactored scene.

The baseline is compiled from the original renderer in a separate module.
It does not contain the experimental helper roots, so their inlining budgets
cannot perturb the control. All timings include rendering and the RGB checksum;
they exclude compilation, image comparisons, file I/O, startup and lock waiting.

## Reproduce

From `C:\p\nifty-vectorization`, create a fresh directory for each run:

```powershell
$run = (New-Item -ItemType Directory -Path ('tmp/runway-build.' + [guid]::NewGuid().ToString('N')) -ErrorAction Stop).FullName
$env:TMP = $run
$env:TEMP = $run
nim c -r -d:release --nimcache:$run/cache --out:$run/run_tight.exe benchmarks/run_ray_tight.nim $run 64 31 sse2 C:/p/nim-2.2.2/dist/mingw64/bin/gcc.exe
```

Use `avx2` for the eight-lane build, or change `64` to `128`. The runner acquires
the shared benchmark lock separately for each foreground command; do not add
an outer lock. AVX2 checks CPU and OS support before running target instructions.
Generated Nifty sources, the kernel IR, generated C, executable, RGB and JSON
remain in the run directory. The runner asserts that the kernel actually
uses the typed SIMD path, preventing an unnoticed generic fallback.

The implementation is in [run_ray_tight.nim](run_ray_tight.nim),
[ray_light_kernel.nifty](ray_light_kernel.nifty), and
[ray_tight_harness.c](ray_tight_harness.c).
