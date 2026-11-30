# JSON document on ARM64

This study started at `41ac6af`, with ten agents in ten separate worktrees.
The target was the existing 128-record JSON document workload: parse all
26,753 input bytes, consume the decoded document and ordered keys through
the original checksum, and release its storage. Hand C and Hand ASM sources,
compiler flags, input, and timing boundaries were retained.

The final fifteen-sample comparison measured ARM64 at 0.107668 ms and
Hand C at 0.112254 ms. A separate confirmation had nearly tied overall
medians, so this is a narrow local win. In that confirmation, compiler-only
changes reduced the original workload's time by about 18%; the complete
compiler and source changes reduced it by about 33%. Exact results and
qualifications are in [the comparison table](COMPARISON.md).

## Changes retained

The ARM64 backend now addresses integer spills directly from the stack
pointer, uses x1/x2 between calls, selects arithmetic and comparison
immediates, and avoids masking loads that the hardware already zero-extends.
These are general code-generation changes. Tests cover signed and unsigned
boundaries, comparison flags, register clobbering, stack arguments, and
large-frame fallback addressing.

Reserved-capacity container appends now keep their success result in a
scalar value. They construct runtime argument records only on the growth
path. The argument is still evaluated once, and the slow path captures it
before any relocating allocation. This removes repeated temporary stores
and reloads without changing allocation or failure behavior.

The JSON library reuses parser frame state, updates object-key fields
directly, scans number digit runs without redispatching the grammar for
every digit, and uses scalar hexadecimal-quad results internally. The
existing optional quad API, Unicode handling, error messages and offsets,
document layout, and ownership rules remain intact.

The benchmark digest caches the next container end, closes empty containers
in the same checksum order, and batches exact base-257 hash digits. Typed
checksum inputs/results remove redundant validity checks. Reducing fixed
polynomial coefficients modulo 1,000,000,007 permits a final group of four
bytes plus its zero delimiter without overflow. The largest intermediate
is 362,470,379,520,251,738, below the signed 64-bit limit. These are source
improvements; the complete gain is not attributed to the compiler alone.

## Ten lanes

| Lane | Outcome |
| --- | --- |
| Profiling and frames | Identified the append-result reload hotspot; leaf-frame change did not improve timing. |
| Registers | Retained direct spill addressing and the tested x1/x2 combination. |
| Loop loads | Removed redundant loads, but did not improve runtime; not integrated. |
| Aggregate storage | Byte-array packing and Boolean-field promotion did not establish a meaningful runtime gain; not integrated. |
| Call arguments | Pointer argument promotion had inconclusive isolated and combined gains; not integrated. |
| Instruction selection | Retained arithmetic/comparison immediates and unsigned-load normalization removal; rejected address-offset experiment. |
| Strings and numbers | Retained digit-run scanning and scalar quad decoding. |
| Parser | Retained frame and token-dispatch simplification. |
| Digest | Retained exact batching, bounded values, and container-end caching. |
| Containers | Retained scalar append results and delayed slow-path argument packing. |

## Evidence and reproduction

Sampling the first integrated build placed about one third of worker
samples in the document parser, one third in string scanning, and 23% in
parse-and-consume including its inlined digest. The hottest individual
instruction was the ASCII append-success reload. Sampling ran during
development and was used to locate costs, not to report absolute timings.
The sampled hot function bodies were checked against the timed image.

Performance screens paused all agent builds and tests, rotated execution
order, used one warmup followed by nine measured fresh processes, and
checked every cycle's result. Final JSON measurements use fifteen measured
processes with 1,000 cycles each. A separate confirmation crosses old/new
compiler and old/new sources to distinguish compiler and source effects.

Validation covers the exact checksum against an independent oracle,
Unicode and malformed input, number lexemes, deep container closures,
allocation failures, moving allocations, ABI behavior, and local native,
interpreter, and WASM execution. No work or output quality is omitted to
improve the measured time.

See [the comparison table](COMPARISON.md) for final measurements. The local
reports retain commands, snapshots, hashes, sample order, and raw samples:

```text
benchmarks/output/json-arm64-20261130/baseline/
benchmarks/output/json-arm64-20261130/baseline-compiler/
benchmarks/output/json-arm64-20261130/artifacts/
benchmarks/output/json-arm64-20261130/profiling/
benchmarks/output/json-arm64-20261130/screen{,2,3}.json
benchmarks/output/json-arm64-20261130/validation/
benchmarks/output/json-arm64-20261130/final/
benchmarks/output/json-arm64-20261130/confirmation/
```
