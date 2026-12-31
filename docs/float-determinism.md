# Deterministic floating point in Nifty

**Keep `float32` and `float64` and make reproducible results their default
contract.** The largest opportunity we measured was parallel work on
independent values. It preserved every result. For reductions, offer explicit
algorithms with a fixed operation order. Consider a relaxed operation or a
separate type only if an application needs faster, incompatible semantics and
the checker needs to keep those values out of replay state.

This branch implements that policy for ordinary floats. It also refreshes
both embedded WASM runtimes. The reference for the paired timings is
`fc36aac`, with working WASM runtimes and the original float behavior.

## Contract and implementation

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
- Use one positive quiet NaN per width at observations. Private intermediates
  may have different signs and payloads, as allowed by the
  [WebAssembly numeric rules](https://webassembly.github.io/spec/core/exec/numerics.html#nan-propagation).
  The [shared lowering](../src/nifty/lowering.nim) uses an ordered self-compare
  and a typed select. WASM64 needs no engine switch. Packing, byte input,
  math bit inspection, script globals, host callbacks and foreign scalar
  arguments and results all have canonical NaNs.

The [FP environment](../src/nifty/floatenv.nim) is thread-local. Compiler
and runtime entry points save the caller's controls, select nearest rounding
and gradual underflow with traps masked, then restore on return or failure.
The emitted AMD64 and ARM64 code reestablishes this mode after returns from
foreign functions and embedding callbacks, preserving the return registers.
The C backend and interpreter do the same. See the [MXCSR controls](https://cdrdv2-public.intel.com/789574/253665-sdm-vol-1.pdf#page=286)
and [ARM FPCR controls](https://support.arm.com/documentation/ddi0601/2023-12/AArch64-Registers/FPCR--Floating-point-Control-Register).

Foreign calls can examine bytes without using the packer. Flat float arrays
are normalized in one pass at the call. Writable arrays and scalar references
retain their addresses. A read-only array gets a temporary snapshot with
space for its full declared length. This costs memory and time proportional
to that length, even for a shorter `boundedBy` prefix. Programs exposing
nested float storage such as a struct to C use conservative checks throughout
the module. Those checks can be expensive and need more precise analysis.
Foreign code must honor its declarations and supply the same inputs on
each target. Raw private memory and arbitrary writes by C are outside the
language guarantee.

## Cost of enabling the policy

Windows AMD64, Ryzen 9 5900X, GCC 11.1.0 and Node 24.22.3. Each cell is
the change in median loop time relative to the earlier compiler on that
same backend. Positive numbers mean slower. There was one warmup followed by
nine timed runs, rotating the order. Each loop does 33,554,432 updates or
products. All 73,728 packed result words matched the reference across both
widths in each comparison. Small changes may be measurement noise.

| Loop | AMD64 | GCC strict SIMD | WASM64 in Node |
| --- | ---: | ---: | ---: |
| float32 springs | +2.4% | -0.3% | -0.9% |
| float32 ordered dot | +0.1% | +0.2% | -0.8% |
| float32 eight-way dot | +0.8% | -0.3% | +3.0% |
| float64 springs | +0.3% | +0.4% | +0.3% |
| float64 ordered dot | -3.4% | +0.1% | +2.5% |
| float64 eight-way dot | +1.6% | +1.1% | +1.3% |

[All paired samples](float-determinism-paired.json) include the two compiler
hashes. The baseline already kept separate multiply and add instructions
and retained the order of summation. This comparison isolates the added
protections on finite inputs. It does not measure the price of giving up
unsafe arithmetic optimizations.

A [second run](float-determinism-buffers.json) added one foreign comparison
of the two spring buffers **outside** the timers. This checks whether the
presence of a float buffer affects the rest of a program. An early approach
checked stores across the program and slowed direct native springs by
11–13×. With the boundary pass, all six AMD64 changes were between -2.5%
and +2.7%. Node's ordered dot changed by +9.4% and +24.6% for float32 and
float64. The cause of this code-shape sensitivity needs investigation. These
measurements exclude the buffer scan itself and the nested-storage fallback.

## Earlier experiment with relaxed arithmetic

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

The [replay fixture](../tests/scripts/float_determinism.nifty) has 64 outputs.
The first 24 per width cover rounding, exceptional arithmetic, signed zero,
underflow and conversions. The last 16 are position and velocity after steps
1, 16, 256 and 1,024. The reference used known IEEE bit patterns and a
separate rational simulation rounding to 24 or 53 significant bits after
each operation. The fixture reads packed floats as integers so decimal
printing cannot hide a one-bit discrepancy.

The [seeded corpus](../tests/scripts/float_corpus.nifty) compares 560
float results from 70 pairs, plus 16 signed integer conversion cases.
The reference decodes the seeded input words as exact fractions, rounds
each intermediate by comparing with the halfway point (ties to even),
and checks square roots against the squared halfway point. The hexadecimal
golden file keeps the full little-endian output, including zero signs.
Run `python tests/float_reference.py` to check that file with the
[independent reference](../tests/float_reference.py). Passing a fresh
output directory adds `stress.nifty` and `stress.txt` with a different seed.
All 16,432 arithmetic results in that longer run matched in both modes
on the six execution paths below.
The [raw array and scalar test](../tests/native/float_raw.nifty) and
[nested field test](../tests/native/float_fields.nifty) use C `memcmp`
directly. The original compiler failed 20 checks in the first test and
also failed the second on AMD64 with `--opt:speed`.

Eleven fixtures passed in both `none` and `speed` on direct AMD64, the IR
interpreter, C, Node 24.22.3 and Wasmtime 51.0.0 (via its Python API).
An additional local check ran the emitted ARM64 instructions in Unicorn
2.1.4 with emulated host calls for buffers and output. All eleven passed
there too. The [matrix runner](../tests/test_float_matrix.nim) also checks
both native images for width-specific add and multiply instructions and
the FP reset after a foreign call. Real ARM64 hardware, operating system
integration and ARM performance remain unverified.

**The host FP environment broke replay.** With the same compiled fixture on
this AMD64 host, enabling flush-to-zero changed four outputs in both embedded
modes. Rounding upward changed 18 interpreter and 19 native outputs.
The [environment tests](../tests/test_float_environment.nim) now verify
that the production compiler and runtime reproduce the original golden
output in all three hostile modes, restore caller state on failure and
success, and tolerate callbacks that change it mid-execution. A separate
generated C probe changes the FP mode inside a foreign function.

These checks sample the input space. They cannot establish a universal
proof. Follow up on physical ARM64, the WASM buffer-case slowdown,
frequent foreign calls and nested objects. Replay real game inputs and
compare every tick's packed state before relying on cross-machine lockstep.

## Reproduce

From the project root, build with `nim r tools/build.nim`. The focused
matrix uses the host CPU, interpreter, C, Node with memory64, and the Wasmtime
CLI when available. The interpreter needs its usual libffi support for the
raw storage fixtures. Run on each CPU. The benchmark requires GCC and
acquires the shared lock separately for each process. Use a separate
`fc36aac` build for the baseline executable. Run each command from the
project root in its own fresh directory as shown.

```powershell
function Invoke-NiftyFloatCheck($source, $folder, $extra) {
  $d = (New-Item -ItemType Directory -Path ('tmp/runway-build.' + [guid]::NewGuid().ToString('N')) -ErrorAction Stop).FullName
  $inputs = @()
  if ($folder) { $inputs += "$d/$folder" }
  if ($extra) { $inputs += $extra }
  nim r -d:release --nimcache:"$d/cache" --out:"$d/check.exe" $source @inputs
}
Invoke-NiftyFloatCheck tests/test_float_environment.nim
Invoke-NiftyFloatCheck tests/test_float_matrix.nim matrix
Invoke-NiftyFloatCheck benchmarks/run_float_determinism.nim bench
$before = 'path/to/baseline/nifty.exe'
Invoke-NiftyFloatCheck benchmarks/run_float_determinism.nim bench @(9, $before)
Invoke-NiftyFloatCheck benchmarks/run_float_determinism.nim bench @(9, $before, 'raw')
```

The benchmark writes `float-results.json`, compiler logs and GCC assembly.
A changed strict result or any variation between repetitions fails the run.
The experimental relaxed variants report their differences.
