# Embedding Nifty in Nim

Import `nifty` (the complete compiler facade) or `nifty/scripting` (the scripting
API). Add the repository's `src` directory to your Nim import path. No `nifty`
executable, C compiler at runtime, or libffi installation is needed for ordinary
host callbacks.

The API follows [Bassy](https://github.com/treeform/bassy)'s host, program, and
runtime model. These are different languages; Basic source does not run as
Nifty source. See [examples/embedding.nim](../examples/embedding.nim) for a
complete Nim application.

```nim
import nifty/scripting

var host = initHost()
host.addData("score", 21)
host.addFunction("double", 1,
  proc(args: openArray[int64]): int64 = args[0] * 2)

let program = compile("""
var answer: int
thread main() =
  answer = double(score)
  echo answer
""", host)

let context = initRuntime(program)
discard context.run(proc(text: string) = stdout.write(text))
doAssert context.getGlobal("answer").asInt() == 42

context.setData("score", 30)
context.restart()
discard context.run() # No output callback: output is discarded, still charged.
doAssert context.getGlobal("answer").asInt() == 60
```

`newContext(source, host, limits)` combines compilation and runtime creation.
Compilation still applies Nifty's normal type checks, integer range proofs,
ownership rules, and loop checks. One `thread main()` supplies the entry point;
it executes synchronously on the calling Nim thread and creates no OS worker.
Counted/multiple workers, locks, and channels are unavailable in scripting mode.

## Capabilities

Scripts have no automatic file, network, process, environment, or native-library
access. A fresh host exposes no application functions. The synthetic `host`
module contains exactly the registered functions and data and is implicitly
imported by the main script. Normal module qualification and aliasing work:
`host.double(score)`. Supplied modules can explicitly `import host`.

`addData` registers a copied integer, float, bool, or string input. Script code
can read it but cannot assign it, mutate it through a method, or pass it to a
mutable parameter. The host changes an existing input with `setData`. Neither
callback arguments nor results expose VM addresses: strings are copied in both
directions. Safe callback names are unique within a host.

The integer convenience overload above accepts `openArray[int64]` and returns
`int64`. `addInt32Function` accepts `openArray[int32]` and returns `int32` for
hosts with 32-bit integer APIs. Its Nifty signature uses `int`, and arguments
outside the `int32` range raise `ScriptError` before entering the callback.
The following example uses `Value` for typed callbacks.

```nim
host.addQuery("greet", [StringValue], StringValue,
  proc(args: openArray[Value]): Value =
    value("Hello " & args[0].asString()))

host.addFunction("record", [StringValue, IntValue], VoidValue,
  proc(args: openArray[Value]): Value =
    saveScore(args[0].asString(), args[1].asInt()) # Your Nim implementation.
    Value(), workUnits = 100)
```

Supported kinds are `IntValue`, `FloatValue`, `BoolValue`, `StringValue`, and
`VoidValue` for a procedure without a result. Use `value(x)`, `asInt`, `asFloat`,
`asBool`, and `asString` at the boundary. `addQuery` declares a trusted pure Nifty
`func`; `addFunction` declares a side-effecting `proc`. The host is responsible
for honoring a query's purity and validating script-controlled arguments before
performing application operations. String results construct a fresh owner and must
be stored in a variable before use, following Nifty's large-result rule.

Console output is also host-controlled. `echo` uses internal value callbacks
and the optional `run(print = ...)` callback. It does not import the filesystem
standard library, load a DLL, or touch process stdout automatically. Applications
can expose selected file reads, HTTP requests, or graphics operations as normal
host functions; the Nim implementation decides what names, paths, or objects
the script may access.

## Imports

Imports are disabled by default. Any `import` in a script fails, and
`addModule` raises. Create the host with `initHost(allowImports = true)` to
enable virtual modules.

`host.addModule("maths", source)` provides a virtual `maths.nifty` module.
`host.addModule("game/helpers.nifty", source)` provides a virtual path. Imports
use only this map and the script library below: no current-directory search,
environment lookup, download, cache, or `nifty.lock` write occurs. A supplied
URL can be used as an exact virtual module identity; it is never downloaded.
Virtual relative paths are normalized, so `shared.nifty` and
`./shared.nifty` import one module. Existing cascading imports, ambiguity rules,
and aliases apply. Bare imports prefer a supplied module beside the importing
module, then a supplied module at the virtual root. The `host.nifty` identity is
reserved for the host prelude.

Scripts with imports enabled can also import the standard library: write
`import math` or `import core/math`. A supplied module with the same bare name
wins. The sources are embedded in the host application. No list says which
modules are safe. A module that contains an `extern` block, or imports one that
does, is rejected at that block like an `extern` in the script itself. So
`math`, `strings` or `json` work, while `io`, `net` or `time` do not. A host
that wants such services offers callbacks.

## Programs and persistent state

`compile` snapshots the host schema, callbacks, input defaults, and supplied
source. A `Program` keeps its checked IR private. Only source compilation creates
one; this API does not execute arbitrary serialized IR or native images.

`compile(..., backend = AutoScript)` and `newContext(..., backend = AutoScript)`
enable native execution for eligible scripts. The current host CPU selects
`Arm64Script` or `Amd64Script`. Native scripts support every type that the
interpreter does: `seq`, `queue`, `set`, `table`, fixed and growable strings,
objects, optionals and unions. Text inputs, text callbacks and `echo` work too.
Scalar `float32` and `float64` operations are supported. The host's
`FloatValue` parameters and results use `float64`. Check finiteness and range
before narrowing a callback value for a device interface. Enabled `extern`
routines are called directly, without libffi. `AutoScript` uses the interpreter
only in builds without a supported native backend, or for a run whose thread
lacks the stack that a very large script needs.
`InterpretScript` is the default.
Request `Arm64Script` or `Amd64Script` explicitly to require that backend and
receive a compile error if the host or script cannot use it. An explicit
native backend raises `ExecutionLimitError` when the thread's stack is too small. `backend()` on a
program or runtime reports the selected backend.

Native scripts run on the calling thread and charge the same logical work at
callback boundaries. When work runs out or a callback raises, generated code
returns through its call frames before the runtime raises in Nim. A script whose
deepest calls could exceed the call-depth or memory limit checks both as it
enters each routine, and stops where the interpreter would. Other scripts
reserve their deepest call chain up front, so their peak memory statistics
include a conservative bound on call frames.

`initRuntime(program)` creates independent globals and owned allocations.
`initRuntime(program, otherHost)` permits different callbacks and input defaults
with the same function/data schema. Closures can deliberately capture shared
Nim state, so their side effects are as independent as the host makes them.
Do not execute one runtime concurrently or reenter it from its callbacks. A
callback may run a different runtime. Serialize compilation, which uses the
compiler's shared diagnostic state.

`run` executes once. `restart` replenishes budgets and keeps globals and host
inputs; `reset` clears script globals and owned allocations while retaining the
latest host inputs and callbacks. `getGlobal` returns a copied scalar/string
`Value`; `setGlobal` checks its declared type, range, and fixed string capacity.
Aggregates and optional globals should be exposed through script accessors or
copied into scalar globals. Host input names use `setData`, not `setGlobal`.
When a script global shadows an input name, `getGlobal("host.name")` explicitly
reads the input; `setData("name", value)` always targets the host input.
For repeated updates, resolve `program.inputId("name")` once and pass that ID
to `setData`. IDs follow host registration order and work in any runtime
created from the compiled program, including with a schema-compatible host.

Compilation errors raise `ScriptError`. Its `msg` holds up to 20 different
errors on lines of their own, style errors last:
`script.nifty:12:9: message`. A message can continue on an indented line. Hosts
that need the parts, such as an editor, read `error.diagnostics`: a sequence of
`Diagnostic` objects with `file`, `line`, `column`, and `message`. `also` lists
other places with the same error and `more` counts those beyond its limit;
`style` marks a broken style rule in otherwise clear code. `error.hidden` counts
the errors beyond the first 20. Lines and
columns start at 1, columns count characters, and column 0 means that only the
line is known. The sequence is empty when the failure has no place in the
source, for example an exceeded limit. `describe(error)` returns the errors
with their source lines and carets; call it before the next compilation.
A failed hot reload raises the same errors and keeps the last good program.

Resource exhaustion raises
`ExecutionLimitError`; other runtime errors and Nim callback exceptions return
to the caller. After a failed invocation, call `reset` before executing again.
Reset frees allocations abandoned by interrupted local scopes. Completed host
side effects are not rolled back.

## Resource limits

Pass a modified `defaultLimits()` to `compile` or `newContext`:

| Limit | Default |
| --- | ---: |
| Total source, including imported modules and host declarations | 1 MiB |
| VM work per invocation | 10,000,000 units |
| Logical VM memory | 64 MiB |
| Output per invocation, including discarded output | 1 MiB |
| Call depth | 64 |
| Live owned allocations | 4,096 |
| Syntax/type depth | 64 |
| Generated IR instructions and blocks | 200,000 |
| Tokens (`maxTokens`) | 250,000 |
| Globals (`maxGlobals`) | 10,000 |
| Routines, including generic instances (`maxRoutines`) | 10,000 |
| Types: objects, aliases, unions (`maxTypes`) | 10,000 |
| Consts (`maxConsts`) | 10,000 |

Source also has limits on expression size, source lines, and imported module
count. Token, global, routine, type and const counts are checked before the
checker runs, so an oversized script is rejected before it can use much
compiler time or memory. They cover the script and its imported modules.
Functions and data added by the host do not count against them. The routine
count is checked again after generic instances are made. The compiler itself
stops at 1,024 instances, 32 nested ones, or 4,000,000 tokens copied into
them. Each of these may be
raised up to 100,000 (tokens up to 4,000,000). Work counts IR instructions and terminators, byte operations, bridge
string copies, allocations, the bytes that each container operation touches, and each
callback's declared `workUnits`. Callback work is charged before entering Nim.
Callbacks can also call `runtime.chargeWork(amount)` before variable-cost work.
These charges count toward the same work limit as script instructions. A charge
that exceeds the remaining budget raises `ExecutionLimitError` immediately.
Use `runtime.workUsed()` to read the billed work during or after an invocation.
Memory includes globals, the arena, interpreter frames, allocation records,
owned payloads, and copied callback string inputs. `run` returns `RunStats` with
work, peak logical memory, and output bytes.

Compilation time has no built-in limit. Set `stopCompiling` to a callback to
end a long one: every compiler stage calls it on the compiling thread, usually
within milliseconds, and returning true raises `ScriptError`. The callback may
also keep a window responsive. Set it back to nil afterwards.

Each `ShaderSource` has `longestLoop`, the most iterations of any single loop,
and `loopSteps`, the most that one invocation can run in total. Both are known
before anything reaches the GPU. They ignore early exits, so a shader that
usually leaves its loops early can have a very large total and still be fast.

These are VM resource limits, not a timer that can interrupt arbitrary Nim or
native code. The compiler's own allocations, callback implementation's memory,
and callback duration remain the host's responsibility. Nifty uses native
floating-point values; it does not promise Bassy's fixed-point determinism.
This is an in-process capability model, not OS process isolation.

## Explicitly unsafe FFI

Every script `extern` declaration is rejected by default, including unused
declarations and declarations inside supplied modules. Registering a safe Nim
callback never enables FFI.

Externs are disabled by default. Any `extern` block fails, and
`allowUnsafeFfi` raises. An application that intentionally trusts native code
creates the host with `initHost(allowExterns = true)` and then calls
`allowUnsafeFfi(library, symbol, address, parameters, returns)` on its host. The
host supplies a non-null resolved address and its exact IR ABI, for example
`[Int64Type]` parameters and `[Int64Type]` results. Both the library/symbol pair
and ABI must match. This does not let a script choose arbitrary DLL paths or
resolve additional symbols. The host must keep the address/library alive.

This escape hatch calls the address through its C ABI, using libffi in the
interpreter. It grants the native target the embedding
process's powers; it can defeat the VM's safety and resource guarantees. Prefer
copied-value callbacks for application scripting. The normal command-line
compiler/interpreter retains its existing unrestricted systems-programming FFI.
