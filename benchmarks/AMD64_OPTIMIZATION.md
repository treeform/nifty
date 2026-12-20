# AMD64 constant shifts

This experiment starts from `bd40146` in the `codex/performance` worktree.
Only AMD64 instruction selection changes. Benchmark sources, inputs,
algorithms, C compiler flags, and correctness requirements are unchanged.

## Reference implementations

The suite supplies three useful references for Nifty's native code:

| Workload | Handwritten C | Nifty source | Persisted assembly |
| --- | --- | --- | --- |
| Raytracing | `raytracer_straight.c` | `raytracer.nifty` | `arm64/raytracer_hand.S` |
| JSONdoc | `json_document_hand.c` | `json_document.nifty` | `arm64/json_document_hand.S` |
| Snappy | `snappy_straight.c` | `snappy.nifty` | `arm64/snappy_hand.S` |
| Path filling | `path_fill_hand.c` | `path_fill.nifty` | `arm64/path_fill_hand.S` |

Each runner also retains the C emitted from Nifty under its output build
directory. That comparison holds the Nifty algorithm fixed while comparing
the C toolchain's optimizations with our native instruction selection.
Hand C can expose algorithm and representation differences as well.
JSONtree remains available separately; JSONdoc is the main JSON workload.

The checked-in assembly uses the Apple ARM64 ABI. Most entries start from
compiler output and include manual tuning. The current JSONdoc entry instead
freezes Clang output from Nifty-generated C, without manual instruction edits.
See the workload-specific `*_HAND_ASM.md` documents for provenance. These
assembly references were inspected, but cannot be executed on this Windows
AMD64 host; their historical timings are not mixed into this comparison.

## Code-generation change

AMD64 previously loaded constant shift counts into RCX and used the variable
`CL` shift encoding. It also moved the shifted value through RAX even when
the register allocator had assigned the result elsewhere. The emitter now
uses an immediate count directly in the result register (or RAX for a spill).
This removes the count-copy dependency and unnecessary result transfers.

The operation keeps the original six-bit AMD64 count masking, Boolean count
normalization, signed extension, and declared-width wrapping. Signed narrow
logical right shifts still remove their sign-extension bits before shifting.
Variable counts keep the existing path. Constants with other uses still have
their ordinary materialization and lifetime; this change does not rewrite
register allocation or remove those definitions.

## Validation and measurement

`tests/test_amdshifts.nim` executes constant and variable left, logical right,
and arithmetic right shifts for Boolean, character, and signed/unsigned
8/16/32/64-bit values, count boundaries, and independently calculated output.
It retains multiple results and inputs to exercise live values and spills.
The same cases also run with register allocation disabled.

Local commands:

```text
nim r -d:release tests/test_amdshifts.nim
nim r -d:release -d:nimkeyNoIrAllocation tests/test_amdshifts.nim
nim r -d:release tests/test_narrowshifts.nim
nim r -d:release tests/test_amdconstantdiv.nim
nim r -d:release tests/test_backend_engine.nim
nim r -d:release tests/test_native.nim C:/p/nifty-performance/nifty.exe --opt:speed
```

The local comparison script is saved at
`benchmarks/output/amd64-shifts/confirm.py`. It uses the existing workload
builders and independent validators, builds old AMD64, new AMD64, Nifty C,
and Hand C once, then rotates their order in every round. Two warmups precede
fifteen samples. Each process performs 1,024 fills at 128x128 or 500 JSONdoc
cycles over 128 records. Each workload's builds finish before sampling starts.
Compilation and process startup are outside the workload timers.

The old release compiler is preserved at `benchmarks/output/baseline/nifty.exe`.
`benchmarks/output/amd64-shifts/comparison.json` records all raw samples,
commands, compiler/source/executable hashes, machine details, and paired
before/after ratios. Generated Nifty source hashes must match between old
and new compiler variants, and inputs must remain unchanged during the run.
These output artifacts are local and ignored by Git.

## Results, December 20, 2026

Windows AMD64, AMD Ryzen 9 5900X. Both compiler builds use Nim release mode;
Nifty uses `speed` and the C entries retain `-O2`. Median microseconds per
complete operation, lower is better:

| Workload | Hand C | Nifty C | AMD64 before | AMD64 after |
| --- | ---: | ---: | ---: | ---: |
| Path fill, 128x128 | 112.491 | 38.535 | 103.851 | 100.175 |
| JSONdoc, 128 records | 171.539 | 174.022 | 312.827 | 310.576 |

Path filling takes 3.5% less time in this comparison, with the new compiler
ahead in 14 of 15 paired rounds. JSONdoc's 0.7% median difference does not
establish an improvement: the new compiler was ahead in only 7 of 15 rounds.
This is a small local instruction-selection gain, not evidence that AMD64
now matches the C backend. Its remaining path-fill gap is about 2.6x.

Every timed path fill matched its phase checksum, and every coverage byte
in all sixteen phases matched the independent point-in-polygon oracle.
Every JSONdoc cycle matched the independent Python checksum, `25086498`.
This task's compiler builds and correctness suites finished before sampling.

Validation passed locally:

- 7,680 constant/variable shift cases with allocation enabled and 7,680
  with forced stack spills.
- 42 narrow-shift checks and 76,818 division/remainder/multiply-high checks.
- Native IR emission and ABI execution checks.
- 923 native regression checks in `speed` mode, zero failures, 150 native
  executables inspected, and 150 ARM64 cross-target images inspected.
  There were 27 explicit platform skips; ARM64 execution was not tested.

The broader suite log is retained in
`benchmarks/output/amd64-shifts/native-validation.log`.
