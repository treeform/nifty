# Hand ASM JSON document benchmark

The JSON document benchmark has a persisted ARM64 assembly core for
Apple Silicon Macs. It uses the same C driver, node pool, byte pool,
allocator, input, checksum, and cleanup as Hand C. The benchmark does not
regenerate assembly or invoke Nifty for this entry.

```sh
python3 benchmarks/run_json.py --backend hand-asm,hand-c,c,arm64 --records 128 --repeat 100 --samples 7
python3 benchmarks/test_json_document_hand_asm.py
python3 benchmarks/test_json_document_hand_asm.py --assembly benchmarks/arm64/json_document_clang.s
```

## Origin

[json_document_clang.s](arm64/json_document_clang.s) is the unchanged
Apple Clang 21 `-O2` listing. [json_document_hand.S](arm64/json_document_hand.S)
adds focused manual edits. [json_document_manifest.json](arm64/json_document_manifest.json)
records the source and assembly hashes, included source, compiler command,
ABI offsets, and edits. The C parser is unchanged when compiled normally.

Regenerate the untuned baseline with the recorded compiler:

```sh
cc -O2 -pthread -fno-strict-aliasing -ffp-contract=off \
  -DJSON_DOCUMENT_NO_MAIN -S benchmarks/json_document_hand.c \
  -o /tmp/json_document_clang.s
diff -u benchmarks/arm64/json_document_clang.s benchmarks/arm64/json_document_hand.S
```

Compile the shared driver against either listing with
`-DJSON_DOCUMENT_HAND_ASM`. The C include also supplies the original tree
parser and helpers; the frozen compiler listing retains that unused tree
code. Document timing invokes only the document parser, traversal, and
cleanup. The tuned listing sets its deployment marker to macOS 11 and
uses baseline ARM64 instructions. Validation uses the current host.

## Manual changes

- `docString` appends consecutive ordinary ASCII bytes directly while the
  current byte pool has capacity. Reads and writes are bounded. Quotes,
  escapes, controls, UTF-8, exhausted input, and capacity boundaries return
  to the original paths. Allocation sizes and allocation-failure positions
  remain unchanged; there are no speculative or over-wide input reads.
- `docVisit` combines four string or key bytes before reducing the checksum
  modulo `1000000007`. Tail bytes and structural delimiters retain their
  original order. The recurrence is `h = (h * 257 + byte) % 1000000007`.
  Starting with a reduced hash, four bytes at most 255 produce an
  intermediate at most `4362470431520251906`, below `2^63`. One exact
  unsigned reciprocal-multiply reduction therefore replaces four.

All remaining parser, number, UTF-8, surrogate, depth, and cleanup paths
retain the compiler output. This is compiler-derived assembly with manual
tuning, not a parser written entirely in assembly. The checksum change
contributes to the complete-cycle result, so measurements are not a
parsing-only speedup.

## Validation

The differential test builds a separate C reference and compares every
document node field, byte-pool byte, checksum, and failure offset/message.
Its corpus includes valid and malformed JSON, embedded NULs, Unicode,
number spelling, nesting limits, long strings, truncation, and random
mutations. Input buffers touch guarded page boundaries. Moving allocation
and allocation-failure tests exercise cleanup and stable node IDs. An ABI
probe checks preserved integer/SIMD registers and stack restoration.

The C reference and harness use AddressSanitizer and UBSan. Raw assembly
accesses are additionally checked by explicit page guards and allocation
canaries. The benchmark independently validates each checksum against
Python's JSON oracle before publishing any timing. See [JSON.md](JSON.md)
for the workload and timer scope.

## Paired tuning measurement

On the Apple M4 Pro, November 30, 2026, a rotated comparison used 128
records, 1,000 complete cycles per process, one warmup, and nine measured
processes per variant. Median milliseconds per parse/checksum/drop cycle:

| Implementation | Median ms |
| --- | ---: |
| Hand C | 0.109327 |
| Untuned Clang assembly | 0.108702 |
| Tuned Hand ASM | 0.071274 |

The tuned assembly took about 35 percent less time than the untouched
assembly, a 1.53 times speedup on this fixture. Every checksum matched.
The untuned and tuned variants linked the same C driver. Raw local
screening results are retained in
`benchmarks/output/hand-asm-additions-20261130/screen/comparison.json`.
This longer tuning run is separate from the standard benchmark table.
