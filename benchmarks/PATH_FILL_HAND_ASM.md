# Hand ASM path filling

The ARM64 baseline starts from Clang `-O2` output for the existing Hand C
rasterizer. The untuned listing is [path_fill_clang.s](arm64/path_fill_clang.s),
and [path_fill_hand.S](arm64/path_fill_hand.S) retains the manually tuned
version. The [manifest](arm64/path_fill_manifest.json) records source and
assembly hashes, the compiler version, the generation command, and ABI.

```sh
python3 benchmarks/run_path_fill.py --backend hand-asm,hand-c,c,arm64 --samples 7
python3 benchmarks/test_path_fill_hand_asm.py
python3 benchmarks/test_path_fill_hand_asm.py --assembly benchmarks/arm64/path_fill_clang.s
```

Hand ASM is available on native ARM64 macOS. It links into the same C
workload, timer, checksum protocol, and output driver as Hand C. The assembly
accepts the image size at runtime, so one frozen listing covers all runner
sizes from 16 through 512. The core also accepts sizes 1 through 15 for
boundary tests. Hand C keeps its existing compile-time size specialization.
`--hand-asm-source` can select the untuned listing for direct comparison.

Regenerate the untouched compiler baseline from the repository root:

```sh
cc -O2 -pthread -fno-strict-aliasing -ffp-contract=off \
  -DPATH_FILL_NO_MAIN -S benchmarks/path_fill_hand.c \
  -o benchmarks/arm64/path_fill_clang.s
```

The manual changes preserve integer edge intersections, clipping, insertion
sorting, even-odd spans, and the exact 4x4 sample-center coverage rule:

- A span groups the consecutive subsamples belonging to one pixel. One
  checked load/add/store replaces up to four individual coverage updates.
  Sorted, clipped crossings prove those pixels remain within the image.
  Coverage overflow retains the C loop's partial update before failure.
- The weighted checksum uses sixteen-byte NEON loads, masks coverage bytes
  greater than 16, applies the exact position weights, and accumulates in
  64-bit lanes. Scalar tails avoid reading beyond the buffer. The maximum
  possible retained sum is `8*n*(n+1)` for `n=size*size`, which is bounded by
  the C limit `16*n*n`; no intermediate maximum test is needed.

There are no cached masks or checksums, reduced sampling, floating-point
approximations, or changes to the outline. Each timed operation still clears
the image, fills it, and reads every pixel into its checksum. Sixteen quarter
pixel translations remain part of the workload.

The native test compares complete buffers against a sanitized C oracle for
twenty sizes from 1 through 512, all sixteen phases, and 3,600 bounded random
edge sets. It also checks odd crossing failures and partial output, clipped
and empty spans, arbitrary checksum bytes, invalid dimensions and phases,
page guards at both output boundaries, an edge-array guard, and preserved
registers and stack state. The runner separately checks all sixteen masks
against its independent integer point-in-polygon oracle.

The core expects eleven edges whose calculations are defined in the original
C implementation. It does not provide overflow protection for unrestricted
64-bit coordinates. This is the existing bounded benchmark geometry, not a
general path or font rendering library.

The first rotated screening run on the Apple M4 Pro used 128 by 128 pixels,
512 fills per process, one warmup, and nine measured processes per variant:

| Implementation | Median milliseconds per fill |
| --- | ---: |
| Original Hand C specialization | 0.144602 |
| Untuned Clang ARM64 listing | 0.151309 |
| Tuned Hand ASM | 0.036135 |

The tuned listing was about 4.19 times as fast as the untuned listing.
The original and updated default Hand C sources produce byte-identical
assembly at the standard 128-pixel settings, so exposing the assembly ABI
does not weaken the handwritten baseline. Raw screening data is saved in
`benchmarks/output/hand-asm-additions-20261130/screen/comparison.json`.
