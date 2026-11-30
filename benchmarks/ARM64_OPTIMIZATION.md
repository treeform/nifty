# ARM64 optimization study

The study started at `31fcd01`, using ten agents in separate worktrees.
Each lane examined a different source or compiler bottleneck. The goal was
to improve complete workloads while preserving inputs, outputs, and timing
scope. The integrated implementation is at `127c073`.

## Integrated changes

| Lane | Change | Scope | Main commit |
| --- | --- | --- | --- |
| Path filling | Group consecutive subpixel contributions into one checked pixel update. | Benchmark source | `28c6661` |
| JSON parsing | Scan ordinary ASCII efficiently, simplify frame closing, and skip impossible literal-parser calls. | JSON library | `6569230`, `883f94e` |
| JSON checksum | Batch four bytes into one exact modular reduction; avoid temporary node copies. | Benchmark source | `e4b8436` |
| Raytrace math | Lower exact macOS ARM64 `sqrt`/`sqrtf` declarations to hardware square roots. | Compiler | `d7d4fc7` |
| Snappy compression | Use bounded word reads, batch match scanning, and simplify literal writes. | Snappy library | `256e00c` |
| Snappy decompression | Specialize offset decoding and streamline literal and overlapping-copy loops. | Snappy library | `f87f52d` |
| Register allocation | Make x9–x11 available while preserving call and scratch-register rules. | ARM64 backend | `8f53a81` |
| Memory operations | Coalesce bounded little-endian byte loads; inline nonowning sequence pops. | Compiler | `2be5abd`, `9f227a1` |
| Integer instruction fusion | Evaluate additional MADD/MSUB selection. | Experiment, not integrated | — |
| Constant division | Use an exact reciprocal and shift when the error bound permits removing correction operations. | IR optimizer | `6464abc` |

Direct square-root lowering is limited to matching declarations on macOS
ARM64. Tests check result bits, rounding behavior, exception flags, and
errno. Constant folding, dead-code removal, and reuse preserve observable
floating-point effects. Other targets retain guarded libm paths.

Additional MADD/MSUB fusion did not establish a reliable standalone gain.
Larger inlining limits, floating-value reuse, frame changes, and an extra
JSON parser state change also failed to establish useful improvements.
Those experiments are excluded from the integrated compiler.

## Comparison boundaries

Path filling is a source improvement inspired by the tuned assembly. It
performs the same intersections and 4×4 coverage calculation, combining
equivalent updates to a pixel. Hand C retains its original per-subpixel
implementation. This is not a compiler-only improvement.

The raytrace source is unchanged; its improvement comes from the compiler.
JSON and Snappy combine library/source changes with compiler improvements.
Hand C and Hand ASM sources and flags are unchanged throughout the study.

The measured workloads remain:

- Raytrace: complete 256×256 frames, with an RGB checksum for each frame.
- JSON: 128 records, timing parsing, checksum consumption, and cleanup.
- Snappy: the same 256 KiB mixed fixture, timing paired compression and
  decompression. Compressed bytes and restored input must match.
- Path filling: the same 128×128 outline, sixteen translation phases, and
  4×4 sampling. Coverage masks must match the independent oracle.

No cached images, parsed documents, compressed outputs, or checksums are
used. Additional sizes and failure cases are correctness tests, separate
from the timed workloads.

## Validation and measurement

Focused checks cover arithmetic boundaries, register pressure and foreign
calls, guard-page load boundaries, sequence-pop lifetimes, JSON parsing,
Snappy interoperability, exact pixels, and floating-point environment effects.
The integrated build passed native parity, WASM and interpreter conformance,
and C/ARM64 Snappy checks in both optimization modes, with sanitizers on C.

Agents stopped builds and tests before controlled timing. Final runs use
seven measured processes after one warmup, rotating backend order. Build,
input setup, and PNG writing remain outside workload timing. Each runner
checks output before reporting a result.

See [the comparison table](COMPARISON.md) for final measurements and commands.
Raw reports include source/executable hashes, build commands, sample order,
and individual measurements under these local, ignored paths:

```text
benchmarks/output/arm64-wins-20261130/screen.json
benchmarks/output/arm64-wins-20261130/screen2.json
benchmarks/output/arm64-wins-20261130/final/
```

The screening reports compare isolated candidates; the final directory
measures the integrated compiler. Screening timings are not substituted
for final results.
