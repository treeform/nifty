# Float32 ray tracer

`raytracer_float32.nifty` is a single-precision version of the existing scene.
It keeps the camera, materials, shadows, reflection depth, loop structure,
operation order, and rounded/wrapped RGB output. The original float64 source
and its golden images remain unchanged.

All geometry, colors, material values, reflection arrays, and intermediate
floating values use float32. The math imports are `sqrtf`, `floorf`, `powf`, and
`roundf`, with float32 arguments and results. The three initially inferred
floating locals (`radius2`, `distance`, and `closest`) are explicitly typed.
The clock, indices, counters, and checksums retain their integer types.
The experimental branch also keeps float32 `.toInt` saturation checks in
float32; the +/-2^63 limits are exactly representable. Tests cover infinities,
NaNs, adjacent limit values, and 2,000 random input bit patterns in both the
interpreter and native execution.

`raytracer_float32_straight.c` is the corresponding separate C renderer. Its
floating literals have `f` suffixes to avoid silently promoting arithmetic to
double. It retains the recursive reflection implementation from the C
reference; Nifty retains its bounded reflection arrays. Compile without
fast-math or floating contraction. The float64 handwritten assembly is not
compatible with this renderer and is excluded from float32 runs.

From the project root, with a built Nifty compiler:

```powershell
$run = (New-Item -ItemType Directory -Path ('tmp/runway-build.' + [guid]::NewGuid().ToString('N')) -ErrorAction Stop).FullName
nim c -d:release --nimcache:$run/cache --out:$run/run_ray.exe benchmarks/run.nim
& $run/run_ray.exe --float32 --compiler ./nifty.exe --output $run/results
```

`--size`, `--repeat`, `--samples`, and `--warmups` work as in the float64
benchmark. The runner locks each benchmark process automatically. Its default
float32 output directory is `benchmarks/output/raytracer-float32`; float64 uses
its original directory. Reports identify precision and reference provenance,
and `raytracer.rgb` contains the verified output bytes.

Validation on Windows AMD64 checked 4x4, 16x16, and 64x64 renders. The separate
C renderer, Nifty C backend, and Nifty native AMD64 backend matched every RGB
byte. `tests/test_rayfloat32.nim` also checks the lowered IR of all 22 renderer
functions for accidental float64 values and checks the math-call signatures.

For 64x64, eight frames per sample and 20 samples, native AMD64 measured
0.920 ms/frame minimum and 0.980 ms/frame median. This is the scalar float32
baseline for the SIMD experiment, not a four-pixel SIMD result.
The subsequent [four-pixel SIMD comparison](RAY_SIMD.md) includes fresh,
alternating scalar/SIMD timings and documents the working prototype's limits.

Float32 does not promise byte-identical output to float64. Rounding can change
intersection decisions and final RGB quantization. The float32 validation uses
the separate float32 C renderer, not the float64 Nimkey golden.
At 64x64, 6 of 4,096 pixels differ from the float64 golden (14 channels; maximum
channel difference 22). The rendered PNG and raw benchmark results are in
[`docs/vectorization-ray-float32`](../docs/vectorization-ray-float32/).
