# Why the AMD64 assembly references are fast

Inspection and measurements on December 20, 2026, starting from compiler
`1a4f3b2` and benchmark sources `0435719`. The comparison examines the actual
timed, inlined native loops, rather than just unused standalone functions.

These measurements retain the then-current 16M-pair dot workload. The default
has since changed to 1,048,576 pairs; see [current kernel results](KERNELS.md).

The `hand-asm` column contains two kinds of reference. The three kernels are
handwritten SSE2 assembly. The application cores are mostly frozen GCC -O3
output, with manual path-fill span and checksum loops. Hand C and Nifty C
use -O2. See [assembly provenance](AMD64_ASM.md).

## Dot product: SIMD and unnecessary native argument copies

The handwritten loop processes eight signed int16 pairs per iteration:

```asm
movdqu xmm1, [rcx + r9*2]
movdqu xmm2, [rdx + r9*2]
pmaddwd xmm1, xmm2
paddd xmm0, xmm1
add r9, 8
```

It reduces the four packed sums into int64 once per chunk, with a bounded
scalar tail. Before this change, Nifty emits scalar signed loads, two separate
address calculations, one multiplication and one addition per pair. The current
16,777,216-pair, one-repetition native loop already keeps its base pointers in registers;
spilled base pointers seen in older, smaller diagnostic runs do not explain
this particular loop.

Before the scalar loop, native lowering also emitted **two 32 MiB copies
inside the timed interval**. These came from plain-array argument packets,
even though the semantic plan already classifies array parameters as readonly
borrows. The C backend already passes those arrays by pointer.

The fix makes native argument storage follow the existing borrow mode. It
removes those copies without changing benchmark sources, arithmetic, guards,
or timing boundaries. The checker already prevents a readonly array borrow
from overlapping a mutable argument, conflicting global writes, or later
argument effects. Explicit array assignment and initialization still copy.
The same native lowering serves AMD64 and ARM64.
The resulting dot loop also reuses one computed address for both loads,
expressing the second array as a fixed displacement. Thus the measured compiler
gain includes this secondary address simplification as well as copy removal.

A diagnostic run isolates the assembly's vector loop by setting its vector
element count to zero, so its existing scalar tail handles the entire input.
All other assembly and driver source is unchanged. These are **minimum
milliseconds per dot product**, from 100 fresh-process samples per variant,
one discarded warmup, rotated variant order, and the independent Python
oracle checking every result:

| Variant | Minimum ms |
| --- | ---: |
| Handwritten assembly, SSE2 | 2.7587 |
| Hand C, -O2 | 6.5004 |
| Nifty C, -O2 | 7.1722 |
| Native before | 14.4219 |
| Assembly using its scalar tail | 8.9940 |
| Native with readonly array borrows | 9.1514 |

The compiler change reduces native time by **36.5%** in this run. The new
native result is within **1.8%** of the scalar assembly control, while the
original vector assembly is **3.26x** faster than that control. SIMD explains
most of the remaining native-versus-assembly dot gap. Hand C still beats both
scalar loops; instruction scheduling and loop structure remain useful targets.
This is a controlled implementation comparison, not a hardware-counter
breakdown assigning every saved cycle to a single instruction.

The assembly exploits the benchmark's [-31,31] input bounds and chunks of at
most 1,048,576 elements. A general compiler cannot blindly use its packed
32-bit accumulation for unrestricted int16 inputs: products and partial sums
can overflow those lanes. Integer vectorization needs range proofs or wider
accumulation that preserves the language's arithmetic.

## Default performance table

The full-suite follow-up uses the unchanged default scales and repetition
counts in [TIMING.md](TIMING.md), with one discarded warmup. Sample counts are
20 for raytracer and JSON tree, 10 for Snappy, and 100 for JSON document, path
fill, and each kernel. Each round rotates the old native binary, new native
binary, and the three C/assembly controls. Controls reuse the previously
validated binaries but are measured again alongside the candidate.

Windows 11, AMD Ryzen 9 5900X; native `--opt:speed`, MinGW-w64 GCC 11.1.0.
Values are **minimum microseconds per operation**, computed from fixed timed
batches. Snappy uses the minimum paired compression/decompression sum.
Process startup, input generation, validation, and compilation are excluded.
Every result passed the existing independent oracle, including exact rendered
pixels, all path phases, and Snappy compressed-byte identities.

| Name | Assembly | Hand C | Nifty C | Nifty native |
| --- | ---: | ---: | ---: | ---: |
| Raytracer | 949.675 | 1,602.287 | 2,225.662 | 971.850 |
| JSON document | 138.750 | 170.584 | 171.153 | 264.406 |
| JSON tree | 402.500 | 426.740 | 500.370 | 1,288.210 |
| Path fill | 47.244 | 111.891 | 37.847 | 74.484 |
| Snappy repetitive | 54.235 | 46.469 | 422.403 | 695.819 |
| Snappy mixed | 222.213 | 233.783 | 799.202 | 1,232.343 |
| Snappy random | 18.185 | 17.984 | 411.684 | 978.699 |
| Dot product, 16M pairs | 3,283.700 | 6,733.800 | 7,484.100 | 9,494.900 |
| Histogram, 1 MiB | 253.575 | 465.900 | 464.225 | 739.538 |
| Indexed chain | 173.675 | 173.600 | 171.925 | 185.662 |

The separate dot-control experiment above has its own samples and run window;
its minima are not mixed into this table.

| Changed native workload | Before, us | After, us | Less time | Faster paired rounds |
| --- | ---: | ---: | ---: | ---: |
| Dot product | 15,277.300 | 9,494.900 | 37.8% | 100/100 |
| Histogram | 772.300 | 739.538 | 4.2% | 97/100 |
| Indexed chain | 193.850 | 185.662 | 4.2% | 75/100 |
| Path fill | 74.669 | 74.484 | 0.2% | 59/100 |

The dot, histogram, and chain gains also have paired median speedups of
1.758x, 1.057x, and 1.067x respectively. The histogram no longer copies its
1 MiB input per call, and the chain no longer copies its 256 KiB link array.
Path fill's smaller readonly argument copies make little difference here.

Raytracer, both JSON models, and Snappy have byte-identical native images,
including metadata and machine code. Their newly built outer executable
wrappers differ, and observed timing changes are retained in the data rather
than credited to optimized native code. For example, raytracer's minimum is
0.8% slower and mixed Snappy's is 0.9% slower; JSON tree's minimum is 0.9%
faster but its paired median is about 3.5% slower. These results do not support
an application speedup claim for this change.

## Other concrete differences

| Workload | What the assembly does | What to improve in Nifty |
| --- | --- | --- |
| Byte histogram | Four input bytes per iteration; scaled memory increments; vectorized bin clearing | Fold indexed memory operands, reuse computed bin addresses, and unroll profitable loops. Nifty's explicit count guard needs a proof before removal. |
| Indexed chain | Five-instruction dependent-load loop, including the invalid-index guard; one `mov eax,[base+rax*4]` both addresses and zero-extends | Fuse scale/address/load, avoid redundant zero-extension, and keep the array base in a register. SIMD cannot parallelize a single dependent chain. |
| Snappy | Bulk literal copies via `memcpy`, a guarded 16-byte fast path, and eight-byte match comparisons with XOR/bit scan | Recognize proven literal-copy loops and wider contiguous loads; remove checks only after proving their conditions. |
| Path fill | Combines up to four subsamples into one pixel update; SSE2 checksum processes sixteen coverage bytes | Reduce repeated span work and vectorize checksum/reduction loops with correct overflow and tail handling. |

Snappy's advantages are already visible in its handwritten C source. They
are not all native instruction-selection problems: in the prior fixed-scale
run, random Snappy took about 18 us in Hand C, 404 us in Nifty C, and 970 us
in native Nifty. The byte loops and checks survive the C backend too. These
observations identify opportunities; they do not quantify each loop's share
of total time. Overlapping decompression matches must retain forward-copy
semantics and cannot simply be replaced with `memcpy` or `memmove`.

Assembly is not universally fastest. The earlier fixed-scale path-fill run
had Nifty C ahead of its assembly reference; native raytracing was already
close to assembly. The remaining JSON gaps need a separate hot-path analysis.

## Local evidence

Disassembly, current IR, diagnostic source, hashes, commands, and raw samples
are preserved under the ignored directory `benchmarks/output/amd64-operands/`:

```text
dot-current.ir                    # baseline, current 16M source
runDot-current.asm                # actual timed baseline loop and copies
runHistogram-current.asm
runChase-current.asm
analyze_dot.py                    # build and measure diagnostic controls
asm-analysis/dot-scalar.S
asm-analysis/dot-borrow.ir
asm-analysis/runDot-borrow.asm
asm-analysis/build.json
asm-analysis/results.json
borrow/                          # public runner builds and oracle checks
borrow-paired.json               # full default-count comparison and raw samples
borrow-table.md
native-image-comparison.json     # image equality and SHA-256 evidence
```

Earlier direct-operand, extra-register, and loop-weighted spill experiments
regressed the benchmark suite and were discarded. Only the borrow-storage
change is retained here.

## Correctness validation

- 925 regression checks passed with zero failures in each of `--opt:none`
  and `--opt:speed`. Each run inspected 151 native executables and 151 ARM64
  cross-target images, with 27 platform skips. ARM64 execution was not tested.
- Shared semantic-plan checks and 137 language fixtures through native
  lowering and emission for both AMD64 and ARM64 passed.
- Native resource-report checks passed with the smaller argument packets.
- New lowering assertions require readonly array calls to avoid bulk copies
  before inlining while retaining explicit value initialization copies.
- The new runtime fixture covers readonly aliases, forwarding, mutation
  between calls, globals, object fields, indexed nested arrays evaluated once,
  literals, returned arrays stored in locals, and independent snapshots.
  Readonly foreign array calls also passed fresh C, native unoptimized, and
  native optimized executions.

Logs are saved beside the diagnostic artifacts. Correctness builds and tests
were completed before the full-suite timing runs; no CI was used.
