# Should Nifty have deterministic float types?

**Keep `float32` and `float64` and make reproducible results their default
contract.** The largest opportunity we measured was parallel work on
independent values. It preserved every result. For reductions, offer explicit
algorithms with a fixed operation order. Consider a relaxed operation or a
separate type only if an application needs faster, incompatible semantics and
the checker needs to keep those values out of replay state.

This branch tests that recommendation. It changes no language rules or default
optimizations. It refreshes the two embedded WASM runtimes because the source
stamp at `39be08f` prevented WASM compilation.

## What the contract should cover

For the same program version, input bits, and sequence of effects, require
the same branch decisions and **identical packed output bytes**, including
signed zero, infinities and subnormals. Require these properties of the
compiler, constant folder, interpreter, embedded scripts and native workers.

- Round each basic operation to its declared width, nearest with ties to even.
  Keep the specified behavior of functions such as `round` (ties away from
  zero), `min`, `max`, and saturating `.toInt`. Never silently replace
  `a * b + c` with a single-rounding FMA. An explicit fused operation could
  itself be deterministic given a correctly rounded implementation everywhere.
- Vectorize independent iterations while preserving the operations in each
  lane. Preserve the source order of a sum. A reduction with eight explicit
  accumulators and a fixed final tree can run on any vector width, including
  scalar. Changing the grouping changes the program.
- Keep using the shared [math implementation](../src/nifty/maths.nifty).
  The [specification](../spec.md) already promises equal bits for built-in
  math. The [C backend](../src/nifty/ctoolchains.nim) already disables
  contraction. Foreign libm calls, external inputs, shaders and thread
  scheduling need separate contracts.
- Use one quiet NaN per width when bits become observable. Nifty's
  [packer](../src/nifty/checker_packing.nim) already does this. Raw arithmetic
  NaN signs and payloads may differ, as allowed by the
  [WebAssembly numeric rules](https://webassembly.github.io/spec/core/exec/numerics.html#nan-propagation).
  Audit raw host callbacks, global reads and FFI before extending the promise
  to those interfaces. A packed snapshot test cannot prove raw NaN equality.

## Measured cost

Windows AMD64, Ryzen 9 5900X, Nim 2.2.10, GCC 11.1.0. Median milliseconds
over nine runs after one warmup, rotating variant order. Lower is faster.
Each row covers 16,384 steps over 2,048 values. The runner measures the loop
only and compares every packed output word after timing.
[Raw samples and difference counts](float-determinism-amd64.json)

| Workload | Scalar | Strict SIMD | Allow FMA | Allow reordering | Native Nifty |
| --- | ---: | ---: | ---: | ---: | ---: |
| float32 springs | 28.251 | 3.042 | 2.428 | 2.959 | 33.584 |
| float64 springs | 28.574 | 6.235 | 4.573 | 5.793 | 29.048 |
| float32 ordered dot | 24.618 | 22.896 | 22.965 | 2.558 | 24.026 |
| float64 ordered dot | 24.217 | 23.439 | 22.999 | 5.535 | 24.040 |
| float32 fixed eight-way dot | 8.252 | 2.641 | 2.753 | 2.648 | 8.999 |
| float64 fixed eight-way dot | 8.680 | 3.138 | 3.709 | 5.388 | 8.408 |

The first four columns use the same Nifty-generated C per width, compiled
with GCC `-O3 -march=native`. Scalar disables tree vectorization. Strict SIMD
allows it with `-ffp-contract=off`. Allow FMA changes only contraction to
`fast`. Allow reordering keeps contraction off and sets
`-fassociative-math -fno-signed-zeros -fno-trapping-math`
([GCC options](https://gcc.gnu.org/onlinedocs/gcc/Optimize-Options.html)).
The final column uses Nifty's direct AMD64 backend with `--opt:speed`.
Comparing GCC variants isolates optimization choices. The native column
indicates current compiler performance, including unrelated code generation.

- **Independent springs** ran 9.3× faster for float32 and 4.6× for float64
  with strict SIMD versus scalar. Assembly showed 256-bit packed multiplies
  and adds. Allowing FMA cut another 20% and 27% of strict time but changed
  4,068 and 4,062 of 4,096 final position and velocity words respectively.
- **Ordered dot** used packed multiplication and sequential additions. Allowing
  reordering made it 9.0× and 4.2× faster than strict SIMD but changed 15,942
  and 15,817 of 16,384 results.
- **Fixed eight-way dot** matched its own scalar reference everywhere tested
  under strict settings. It differed from left-to-right dot in 15,867 float32
  and 15,778 float64 results. Choose the grouping explicitly when starting a
  simulation and version it with the replay format.

Both strict SIMD and direct native matched scalar on **all 73,728 output
words** across the two widths. These are small, cache-resident workloads.
There is no single percentage cost for determinism, and the GCC speedups
are opportunities for the native backend.

## Correctness evidence and remaining work

The [new fixture](../tests/scripts/float_determinism.nifty) has 64 outputs.
The first 24 per width cover rounding, exceptional arithmetic, signed zero,
underflow and conversions. The last 16 are position and velocity after steps
1, 16, 256 and 1,024. The reference used known IEEE bit patterns and a
separate rational simulation rounding to 24 or 53 significant bits after
each operation. The fixture reads packed floats as integers so decimal
printing cannot hide a one-bit discrepancy.

Eight fixtures passed in both `none` and `speed` on direct AMD64, the IR
interpreter, C, Node 24.22.3 and Wasmtime 51.0.0 (via its Python API).
An additional local check ran the emitted ARM64 instructions in Unicorn
2.1.4 with emulated host calls for buffers and output. All eight passed
there too. This checks instruction behavior under emulation. Real ARM64
hardware, operating system integration and ARM performance remain unverified.

**The host FP environment broke replay.** With the same compiled fixture on
this AMD64 host, enabling flush-to-zero changed four outputs in both embedded
modes. Rounding upward changed 18 interpreter and 19 native outputs.
The [test-only prototype](../tests/test_float_environment.nim) saved the
host control register, selected nearest rounding and gradual underflow
around compilation and execution, then restored the register. All scoped
runs matched. The production runtime still inherits the caller's environment.
See the [MXCSR controls](https://cdrdv2-public.intel.com/789574/253665-sdm-vol-1.pdf#page=286)
and [ARM FPCR controls](https://support.arm.com/documentation/ddi0601/2023-12/AArch64-Registers/FPCR--Floating-point-Control-Register).

Before making the full promise, isolate FP state at compilation and worker
entry, restore caller state on every exit, and handle callbacks that change
it mid-execution. Verify this on physical ARM64 and AMD64 with two WASM
engines. Add seeded bit-pattern tests against an independent IEEE oracle,
including signaling NaNs, conversion boundaries, subnormals and vector tails.
Finally replay real game inputs, compare every tick's packed state, and
measure frame times on both architectures before adding relaxed semantics.

## Reproduce

From the project root, build with `nim r tools/build.nim`. The focused
matrix uses the host CPU, interpreter, C, Node with memory64, and the Wasmtime
CLI when available. Run it on each CPU. The benchmark requires GCC and
acquires the shared lock separately for each process.

```powershell
$d = (New-Item -ItemType Directory -Path ('tmp/runway-build.' + [guid]::NewGuid().ToString('N')) -ErrorAction Stop).FullName
nim r tests/test_float_matrix.nim "$d/matrix"
nim r -d:release tests/test_float_environment.nim
nim r benchmarks/run_float_determinism.nim "$d/bench"
```

The benchmark writes `float-results.json`, compiler logs and GCC assembly.
A changed strict result or any variation between repetitions fails the run.
The experimental relaxed variants report their differences.
