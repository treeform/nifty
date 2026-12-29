# Nifty

**A systems programming language for AI-written code.**

Nifty is built around a division of work: an AI writes the program and the
conditions that make its operations safe; the compiler verifies those
conditions before the program runs. Precise ranges, bounds guards, explicit
failure handling, and bounded loops are part of writing the program.

The syntax is familiar to Nim and Python readers. The language is deliberately
restrictive so that generated code can be checked mechanically, while people
can concentrate on whether it does what they intended.

Source files must use UTF-8 without a BOM and LF (Unix/Linux) line endings.
The compiler rejects invalid encodings and CRLF or bare-CR endings, including
in imported modules and sandboxed scripts. Escaped string bytes such as `\r`
remain available for runtime data.

[Presentation](https://games.polyworld.gg/nifty/prez.html) ·
[Language specification](spec.md) · [Examples](examples/) ·
[Backend guide](BACKENDS.md) · [Embedded GLSL shaders](docs/shaders.md)

## A small program

```nim
func square(x: 0 .. 10): 0 .. 100 =
  return x * x

thread main() =
  for i in 0 ..< 5:
    echo square(i)
```

The compiler proves that each call meets `square`'s input range and that its
result fits `0 .. 100`. A `func` reads only its arguments, has no side effects,
and must terminate. A `proc` can mutate state and perform effects. A `thread`
declares a program worker; ordinary executable programs start their declared
threads together.

## Make the safety argument in the code

An index with type `int` is not automatically safe to use. A guard supplies
the facts needed for the access:

```nim
proc setScore(scores: var array[10, 0 .. 100], i: int, value: 0 .. 100) =
  if i >= 0 and i < 10:
    scores[i] = value

thread main() =
  var scores: array[10, 0 .. 100]
  setScore(scores, 3, 42)
  echo scores[3]
```

Inside the branch, the index is in `0 ..< 10`, and the parameter type already
constrains the stored value. Remove the guard and the compiler rejects the
assignment. Proven direct accesses need no compiler-inserted bounds trap;
the guard written in the program still decides whether to perform the write.

The intended workflow is to generate code, compile it, use diagnostics to
repair missing proofs, and test its behavior. One compilation reports separate
mistakes together, each once and without its consequences:

```text
scores.nifty:2:10: cannot prove index is inside 0 ..< 10 (index is int); test it first
    scores[i] = value
           ^
```

Passing the checker establishes
specific safety properties. It does not establish that the program meets the
user's requirements.

## Rules that make checking practical

The design draws on Gerard J. Holzmann's NASA/JPL
[Power of Ten](https://spinroot.com/gerard/pdf/P10.pdf): keep the language
simple enough for strong analysis. Nifty makes many of those restrictions
language rules, adds integer-range and ownership checks, and permits explicit
fallible allocation. It does not impose the paper's roughly 60-line limit
on functions.

| Area | What Nifty checks or restricts |
| --- | --- |
| Integer arithmetic | Every integer has a range. Arithmetic must fit the supported integer bounds; assignments must fit the destination range. Integer division and remainder need a nonzero divisor. |
| Control flow | No `goto`, recursion, or forward declarations. `for` has iteration bounds; `while` needs proven progress or an explicit `max N`. Intentional event loops use `loop:` at thread top level. |
| Scope | An unnecessarily wide declaration is rejected when moving it inward is provably equivalent. An unmodified `var` must become a `let`. |
| Results and optionals | Returned values must be used or explicitly discarded. `T?` requires a presence proof before use; tagged unions track the active variant. |
| References | No user pointer arithmetic or function pointers. Mutable arguments borrow exclusively, and borrowed references cannot escape a call. |
| Shared state | Shared mutable globals require a common lock for reads and writes; channels synchronize themselves. Locks are acquired in declaration order, including across calls. |
| Reuse and evaluation | Imports, constants, and checked generic specialization replace textual preprocessing. Expressions evaluate left to right, including effects. |

A `max N` loop stops silently when it reaches its cap; an `else:` after it runs
when the condition was still true at that point. Traversal of growable
containers depends on their runtime length. Channel progress can be proved
for supported closed protocols; other cases are reported as **not proven**.
The report distinguishes static bounds from runtime-dependent work and
identifies protocols whose progress remains unproven.

Integer proofs do not extend to floating-point NaNs or infinities. Foreign
code and host callbacks are trusted boundaries, and the guarantees depend on
the compiler and runtime implementing the checks correctly. See the
[specification](spec.md) and [FFI guide](docs/ffi.md) for their precise scope.

## Fixed storage, explicit growth

Capacities can be part of the type: `array[1024, int]`, `string[256]`,
`seq[128, int]`, and `queue[64, 0 .. 100]`. Large local values use planned
per-thread arenas instead of growing the call stack.

When runtime-sized storage is needed, `string` and `seq[T]` begin empty.
Growth returns success or failure, and the owner releases its allocation
on scope exit:

```nim
proc collect(values: var seq[int]): bool =
  for i in 0 ..< 12:
    if not values.add(i * i):
      return false
  return true

thread main() =
  block:
    var values: seq[int]
    if collect(values):
      echo values.len
  # values has released its storage
```

There is no public `alloc` or `free`, and no implicit copy of an owner.
Parameters borrow owned values (`var` borrows exclusively), while returning an
owning value from a `proc` (`proc build(): seq[int]` or `seq[int]?`) transfers
ownership to the caller at compile time with no reference counting, leaving
cleanup to the final owner's scope exit.

## Five ways to execute

All execution environments start with the same source checks.

| Environment | Execution |
| --- | --- |
| C | Emits readable C99, compiled with GCC or Clang. |
| ARM64 | Emits native machine code directly. |
| AMD64 | Emits native machine code directly. |
| WASM64 | Emits WebAssembly with memory64. |
| Interpreter | Executes the optimized typed IR directly. |

Native programs can be built and run on Windows, macOS, and Linux without
invoking an external C compiler, assembler, or linker for each program.
The native CLI builds an executable and runs it; the embedding API also
supports compiling eligible scripts to machine code in memory.
[BACKENDS.md](BACKENDS.md) covers runtime templates, cross-CPU builds, and
platform restrictions. WASM64 supports threads and channels in hosts with
WASI threads, and a limited set of foreign functions.

## Try it

Building Nifty itself requires [Nim](https://nim-lang.org/) and a C toolchain.
From a checkout:

```sh
nim c -d:release -o:nifty src/nifty.nim

./nifty examples/hello.nifty
./nifty build examples/hello.nifty -o hello
./nifty examples/hello.nifty --backend:c
./nifty interpret examples/hello.nifty
./nifty build examples/hello.nifty --backend:wasm64 -o hello.wasm
```

The default backend matches the compiler's architecture. `run` is the default
command; `build` writes the output without running it. Nifty applies source
checks before optimization. `--opt:speed` is the default; `--opt:none` disables Nifty's
optional AST and IR optimizations. The C toolchain still uses `-O2`.

Running WASM64 through the CLI requires Wasmtime with memory64 support, or
Node.js for programs with several threads.
CLI interpreter foreign calls, including console output, require libffi 3.x.
Ordinary embedded host callbacks do not require libffi. See the
[backend guide](BACKENDS.md) and [FFI setup](docs/ffi.md).

## Inspect resources before running

```sh
./nifty report examples/arena.nifty
```

The report separates exact static and arena storage, estimated language-level
stack use, and bounds on abstract operations. Heap payloads and work that
depend on runtime sizes are identified separately. Stack estimates exclude
runtime-helper and allocator frames; operation counts are not wall-clock
execution-time guarantees.

## Embed scripts with explicit capabilities

Nim applications can embed Nifty through `nifty/scripting`. The host supplies
named data and callbacks. Scripts have no automatic file, network, process,
or native-library access. Imports and externs are disabled by default;
enabled imports resolve only host-supplied virtual modules.

The default is `InterpretScript`. `AutoScript` selects in-memory ARM64 or
AMD64 execution, which runs the same language as the interpreter. Builds
without a native backend use the interpreter. Each runtime has configurable
logical-memory, output, call-depth, and allocation budgets. Execution work is
not counted or limited; scripts and trusted host callbacks run synchronously
without a timeout or thread interruption.

See the [embedding guide](docs/embedding.md) and
[complete Nim example](examples/embedding.nim) for setup, persistent state,
capabilities, limits, and native execution.

## Measure the generated code

Development includes inspecting assembly, testing candidate optimizations,
and comparing complete workloads against standalone C and persisted assembly
baselines. The current comparison on an Apple M4 Pro is below.
**Median milliseconds; lower is better.**

| Workload | Hand ASM | Hand C | Nifty C | Nifty ARM64 |
| --- | ---: | ---: | ---: | ---: |
| Raytrace | 6.1992 | 7.5985 | 7.4568 | 6.5857 |
| JSON tree | 0.1297 | 0.1637 | 0.5987 | 3.3675 |
| Snappy | 0.2155 | 0.2334 | 0.3341 | 0.8339 |
| JSON document | 0.0667 | 0.1112 | 0.0648 | 0.1054 |
| Path filling | 0.0367 | 0.1506 | 0.0423 | 0.0604 |

November 30, 2026: the Nifty columns were rerun at `c15e30f`; Hand ASM and
Hand C retain earlier measurements. C uses `-O2`. The Hand ASM baselines
are compiler-derived assembly with documented provenance; the JSON document
entry comes from Nifty's C output. Small differences across separate runs
are not established speedups. See [the full comparison](benchmarks/COMPARISON.md)
for sample counts, correctness checks, workload definitions, and commands.

## Explore and contribute

- [Language specification](spec.md): types, proofs, ownership, threads, and reports.
- [Modules](docs/modules.md): imports, aliases, URL sources, and dependency pins.
- [FFI](docs/ffi.md): foreign buffers, opaque handles, and C strings.
- [Console and file I/O](docs/io.md): ordinary library calls built on the FFI.
- [Document JSON](docs/json-document.md): the pooled parser and its API.
- [Benchmarks](benchmarks/COMPARISON.md): results and reproduction instructions.
- [Examples](examples/): small programs and larger workloads.

The golden tests pair `.nifty` programs with `.txt` expectations for output,
compile errors, runtime failures, and reports. Run them locally with:

```sh
nim r tests/tests.nim
```
