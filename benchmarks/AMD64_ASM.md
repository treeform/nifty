# Windows AMD64 assembly references

All eight benchmark families now have an AMD64 assembly entry. The five
application cores use the Win64 ABI and PE/COFF unwind metadata. They require
only the baseline x86-64/SSE2 instruction set, with no AVX or CPU-specific
extensions. Linux and macOS AMD64 use different ABIs and are not supported by
these five files. The existing Apple ARM64 references remain available.

Normal runs select the correct saved assembly automatically:

```sh
python benchmarks/run_all.py
python benchmarks/run.py --backend hand-asm,hand-c,c,amd64
python benchmarks/run_json.py --model both --backend hand-asm,hand-c,c,amd64
python benchmarks/run_path_fill.py --backend hand-asm,hand-c,c,amd64
python benchmarks/run_snappy.py --backend hand-asm,hand-c,c,amd64
```

`hand-asm` remains the CLI identifier for compatibility. Reports call these
entries **ASM reference (AMD64, GCC -O3)**. They are compiler-derived
optimization references, not claims that all five algorithms were handwritten.
They also are not guaranteed to be the fastest implementation of every input.
The ordinary Hand C and Nifty C columns retain their existing `-O2` settings.

| Core | Frozen entry | Origin and manual changes |
| --- | --- | --- |
| Raytracing | [raytracer_hand.S](amd64/raytracer_hand.S) | GCC -O3 from Hand C; full float64 behavior, no fast-math or fused multiply-add |
| JSON tree | [json_parser_hand.S](amd64/json_parser_hand.S) | GCC -O3 from Hand C; parse, ordered digest, and release |
| JSON document | [json_document_hand.S](amd64/json_document_hand.S) | GCC -O3 from the same frozen Nifty-generated C and ABI adapter used by the current ARM64 reference |
| Snappy | [snappy_hand.S](amd64/snappy_hand.S) | GCC -O3 from Hand C; complete raw compression and decompression |
| Path filling | [path_fill_hand.S](amd64/path_fill_hand.S) | GCC -O3 core with handwritten grouped span updates and SSE2 weighted checksum |
| Arithmetic/memory kernels | [kernels_hand.S](amd64/kernels_hand.S) | Existing handwritten dot product, histogram, and indexed chain |

Each new core has an adjacent `*_gcc.s` untouched compiler listing and
`*_manifest.json` with compiler version, flags, commands, source hashes,
assembly hashes, and manual changes. The baseline listings make instruction
selection, inlining, register allocation, and addressing decisions directly
inspectable alongside Nifty's output. The JSON document source snapshot and
its original Nifty provenance remain under `arm64/`; the C code is shared.

The path-fill edits are kept separately in
[path_spans_win64.inc](amd64/path_spans_win64.inc) and
[path_digest_win64.inc](amd64/path_digest_win64.inc), then inserted into the
saved entry during explicit regeneration. The span loop combines up to four
consecutive subsamples that hit the same pixel. It preserves the original
partial writes when overlapping edges overflow coverage. Clipped crossings
and bounded rows prove pixel addresses are in range. The digest masks values
above 16, sums sixteen bytes with SSE2, and handles short tails without
overreading. Its maximum sum is `8*n*(n+1)`, within the original `16*n*n`
limit for `n = size*size >= 1`.

Regeneration is a developer action, never part of running benchmarks:

```sh
python benchmarks/regenerate_amd64_asm.py
python benchmarks/regenerate_amd64_asm.py --check
python benchmarks/test_amd64_asm.py
```

The saved files were produced by MinGW-w64 GCC 11.1.0. Reproduction requires
that toolchain. The manual span insertion checks the original loop's hash
before using its register allocation and labels; a changed compiler listing
requires review instead of silently applying a potentially incorrect patch.

The Windows tests reuse the ARM64 conformance corpora, replacing only page
allocation/protection and ABI probes. They check exact RGB goldens and random
ray math; varied path sizes, all phases, malformed edges, partial writes and
arbitrary digest bytes; 100,000 random JSON tree parses; 657 Python-oracle
document cases and 21,971 comparisons with two C references; moving
allocations and thousands of injected allocation failures; and 8,668 Snappy
cases with exact C encoding and independent Python decoding. Guard pages and
canaries check assembly memory accesses. Win64 probes check every preserved
integer register, all 128 bits of XMM6 through XMM15, and stack restoration.
ASan/UBSan are unavailable in this MinGW toolchain and are not claimed here.

See [the measured comparison](COMPARISON.md) for the fixed-scale results.
