# Hand ASM JSON document benchmark

The JSON document Hand ASM entry is persisted Apple ARM64 assembly derived
from Nifty's optimized C output. It uses the existing C benchmark driver,
input, checksum protocol, and timing boundaries. Every timed cycle parses
the complete input, hashes the decoded document and ordered keys, and
releases the document and temporary digest storage. Hand C remains an
independent, unchanged implementation.

```sh
python3 benchmarks/run_json.py --backend hand-asm,hand-c,c,arm64 --records 128 --repeat 1000 --samples 15
python3 benchmarks/test_json_document_hand_asm.py
python3 benchmarks/test_json_document_hand_asm.py --assembly benchmarks/arm64/json_document_clang.s
```

## Origin and reproduction

[json_document_nifty_generated.c](arm64/json_document_nifty_generated.c)
preserves the complete emitted Nifty C benchmark. The regeneration script
extracts its parser, runtime helpers, and digest into
[json_document_nifty_core.inc](arm64/json_document_nifty_core.inc), excluding
the generated benchmark driver. The algorithm bodies are not rewritten.
[json_document_nifty_adapter.c](arm64/json_document_nifty_adapter.c) exposes
the existing benchmark ABI, and Clang compiles that translation unit at
the same `-O2` setting used by the C entries.

[json_document_clang.s](arm64/json_document_clang.s) records the compiler
listing; [json_document_hand.S](arm64/json_document_hand.S) is the persisted
benchmark entry. The [manifest](arm64/json_document_manifest.json) records
generation commands, source provenance, compiler version, flags, and hashes.
The assembly entry currently differs from the compiler listing only by
provenance comments; no manual instruction changes are claimed. Regenerate
the persisted files, or verify them and reproduce the full C snapshot from
the recorded Nifty source/compiler, with:

```sh
python3 benchmarks/regenerate_json_document_asm.py
python3 benchmarks/regenerate_json_document_asm.py --check --verify-generated
```

Normal benchmark runs assemble this checked-in file; they do not regenerate
it from Nifty. This is compiler-derived assembly, and any measured gain
over the former entry comes from adopting the newer Nifty implementation,
not from claiming a parser written entirely by hand.

The previous version was derived from `json_document_hand.c` and manually
tuned its ASCII scan and checksum. It remains available in repository
history through `9d276e1`. Its historical timing results are not results
for the new implementation.

## Adapter and ownership

The adapter maps pool metadata between the C driver's 48-byte document and
Nifty's document structure. Both use the same 56-byte node layout; it copies
no nodes or input bytes beyond the generated parser's own work. Parsing,
digesting, allocation, and cleanup all remain inside the timed interval.
The generated parser uses its own frame stack and the digest uses a
temporary container-end stack, so its allocation sequence differs from
Hand C's recursive traversal.

The public functions remain `jsonDocumentParse`, `jsonDocumentDigest`, and
`jsonDocumentDrop`. Failed parsing releases all document storage. Repeated
drop is supported. Diagnostic text is copied into thread-local storage and
is valid until the next parse call on that thread. Digest failure returns
`UINT64_MAX`, the C representation of the generated digest's `-1` result.

## Validation

The differential harness has two C references. A separately compiled copy
of the frozen generated core and adapter checks every node field, pool byte,
capacity, checksum, diagnostic, and allocation-failure path exactly. The
unchanged Hand C parser independently checks JSON acceptance and semantic
checksums. The benchmark also checks every cycle against Python's JSON
oracle before publishing timings.

The retained corpus covers valid and malformed JSON, embedded NULs,
Unicode, number spelling, nesting limits, long strings, truncation, and
guarded random mutations. Moving allocations and injected failures cover
both parsing and the digest's temporary stack. Lifecycle tests check reuse,
failure cleanup, input ownership, and repeated drop. The ABI probe checks
preserved integer/SIMD registers and stack restoration.

The C references and harness use AddressSanitizer and UBSan. Explicit page
guards and allocation canaries check raw assembly accesses. See
[JSON.md](JSON.md) for the workload and timer scope, and
[COMPARISON.md](COMPARISON.md) for measurements.

## Local measurement

On the Apple M4 Pro, November 30, 2026, fifteen measured processes followed
one warmup, with rotating execution order, 128 records, and 1,000 complete
parse/checksum/drop cycles per process. All checksums were `25086498`.

| Implementation | Median ms |
| --- | ---: |
| Nifty-C-derived Hand ASM | 0.066694 |
| Hand C | 0.111161 |
| Nifty C | 0.067216 |
| Nifty ARM64 | 0.106139 |

An alternating comparison against the previous frozen Hand ASM executable
measured 0.070982 ms before and 0.065686 ms after, or 7.5% less time. The new
entry was faster in all fifteen paired rounds. This is a change of source
baseline, not a manual assembly-tuning claim. Both assembly versions linked
the same C driver and retained the full workload.

Raw local reports are in
`benchmarks/output/json-hand-asm-nifty-c-20261130/final/` and
`benchmarks/output/json-hand-asm-nifty-c-20261130/previous-vs-new.json`.
