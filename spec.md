# Nifty — language spec (v0 draft)

Nifty is nimmy's super-static brother. nimmy is a dynamic scripting language;
nifty is a small systems language with statically checked memory access,
threads, stack depth, control flow, and evaluation order. Fixed-capacity
storage remains the default; growable strings and sequences add explicit,
fallible heap allocation with scoped ownership. Nifty compiles to portable C
or native ARM64 and AMD64 code; see [BACKENDS.md](BACKENDS.md).

The design goal is *provability through simplicity*: the compiler proves
access safety and reports static storage, stack depth, and operation bounds
where available. Growable payloads and their operation costs are reported as
runtime-dependent rather than disguised as fixed resource requirements.
Unproven direct access does not compile; allocation failure is a value.

## Source format

Source uses UTF-8 without a byte-order mark (BOM) and LF line endings.
CRLF, bare CR, invalid UTF-8 and raw NUL bytes are rejected, including in
imported modules and embedded scripts. Unicode text in strings and comments
is allowed. String escapes such as `\r`, `\n` and `\0` describe runtime data
and do not change the source-file format.

## Core model

- **Static storage plus scoped owners.** Fixed-capacity values keep their
  existing storage and, when they contain no owners, copy semantics.
  `string` and `seq[T]` own growable
  heap storage and begin empty without allocating. Locals release owned
  storage on scope exit; globals release it after all threads finish.
  There is no public `alloc` or `free`. Growth is explicit and fallible.
- **Threads are declared, not created.** Every `thread name() =` declaration
  is one OS thread — and `thread 4 name() =` is four of them running the
  same body: a thread pool is one declaration. All threads start at
  program start. There is no `createThread` or user thread teardown; a program
  is "start once, run until done (or forever)". The program exits when
  every thread returns. Every worker waits for all thread creation and
  startup resources to succeed before entering its body. If startup fails,
  waiting workers exit without running user code, and the process reports
  a startup error after joining them. If a join fails, the process exits
  with an error before releasing storage that a worker might still use.
- **No recursion.** Declare-before-use with no forward declarations makes
  the call graph a DAG by construction; a routine calling itself is
  rejected. Stack use is therefore statically bounded — and big locals
  don't even use the C stack (see Big locals). (Planned: allow self and
  mutual recursion when every call in the cycle is a provable tail call,
  compiled to loops.)
- **No exceptions or implicit traps.** Division by zero, out-of-
  bounds indexing, integer overflow, non-termination of `while` loops, and
  data races are all proven impossible at compile time (see Static proofs).
  Proven direct indexing and arithmetic need no runtime checks. Growable
  operations check allocation requests and report failure without trapping.
  There is no exception unwinding.
- **Fallibility is explicit.** Internal `func` code is total: a
  `func` provably terminates and cannot fail. Fallibility exists only
  where the outside world can say no (sensors, input, hardware, allocation),
  expressed as flow-typed optionals `T?` or a `bool` success result from
  growable operations. No exceptions or implicit termination on failure.
- **Evaluation order is strictly left to right, as written — effects
  included.** C leaves subexpression order unspecified; nifty does not
  inherit that (see Evaluation order).
- **No user pointers.** `var` parameters cover mutable arguments. Owned
  values are borrowed during calls, with exclusive mutable access and no
  escaping references. Long-lived references are array indices.

## Imports

Imports precede declarations, with exactly one import per line:

```nifty
import io
import "graphics/window.nifty"
import "https://example.com/1.0.3/http.nifty" as http
```

The filename supplies the module name: the second import binds `window`.
`as name` changes that binding without creating another module instance.
A bare name searches beside the importing file, then the standard library.
Quoted file paths resolve relative to the importing file. Existing local
files take precedence. Modules cascade both declarations and module names:
if `a` imports `b`, and `b` imports `c`, callers of `a` can use `c.foo`,
`b.c.foo`, and unambiguous bare names exported by those modules.

Each resolved source location is loaded once, even through diamonds or aliases.
Local identity is its absolute, normalized path (case-insensitive on Windows);
different files, including identical copies, remain distinct. URL identity is
the requested URL; different URLs remain different modules even if their bytes
match. Shared instances share globals, nominal types, and thread declarations.
Import cycles are rejected.

Each file resolves names in its own scope. Its declarations take precedence
over imported declarations. Distinguishable routine overloads combine; a local
overload replaces imported candidates that no call could tell apart from it.
Two imported candidates with the same dispatch key remain ambiguous. Import
order never selects a winner. Qualify an ambiguous name or select it explicitly:

```nifty
type List = collections.List
combineText = text.combine
```

These top-level aliases bind the original symbol, with no new storage, wrapper
routine, or nominal type. Bare aliases may select constants, globals, routines,
types, or modules. An alias names a symbol rather than a runtime expression.
Import module names are reserved against declarations in that scope; rename
the import when necessary. Qualification selects a unique module binding even
when a cascaded value shares its basename.

All names cascade, including underscore-prefixed names and modules. Underscores
have no compiler visibility semantics. Calls inside an imported file stay bound
to that file's scope when a caller shadows a name. After resolution, the complete
program is checked and compiled together; aliases preserve global ownership,
lock protection, and type identity. Errors retain their original source locations.

HTTP(S) imports cache source locally, with SHA-256 content pins in `nifty.lock`
beside the entry file. Commit the lockfile for reproducible dependency contents.
Cached imports need no network access. `--offline` rejects uncached URLs;
`--update-imports` explicitly downloads fresh contents and updates the pins.
Relative imports in remote files resolve against the original URL after local
file lookup. Scheme-free host/path URLs are also accepted when no local file
matches. See [modules.md](docs/modules.md) for cache and distribution details.

## Program structure

A module is a sequence of declarations. There is no top-level executable
code and no special `main`:

```nim
const MaxItems = 10        # compile-time constant

var total: 0 .. 1000       # globals: static storage, zero unless given a value
var items: array[MaxItems, int]
var itemsLock: Lock

func double(x: 0 .. 100): 0 .. 200 =  # pure: params in, value out
  return x * 2

proc addItem(i: 0 ..< MaxItems, v: int) =  # may touch globals
  with itemsLock:
    items[i] = v

thread filler() =          # one OS thread, starts at program start
  for i in 0 ..< MaxItems:
    addItem(i, double(i))

thread main() =            # another one
  with itemsLock:
    let first = items[0]   # locals: `let` never changes, `var` must
    echo "first item: ", first
```

### Constants and starting values

```nim
const Pi = 3.14159
const Tau = Pi * 2.0                  # constant arithmetic, earlier consts
const Half: float32 = 0.5             # a declared type is optional
const Title = "Atlas"
const Debug = false

object Town =
  name: string[12]
  size: 1 .. 9

const Speeds: array[3, 0 .. 99] = [10, 20, 30]
const Towns = [
  Town("Aber", 3),
  Town(name: "Brae", size: 5),
]

var hp: 1 .. 100 = 100
var table: array[3, int] = [1, 2, 3]
```

An int, float, bool, or string `const` acts exactly like the literal it
names. Every other `const` is a read-only table: an array, an object, a
union, or a string with a declared `string[N]` type. Tables live in static
storage once per program, cost nothing at startup, need no lock, and can be
read from every routine, including `func` and generics. Reading one uses the
ordinary index proof, and a constant index is known to have that element's
exact value. A table that no routine reads takes no storage.

A `const` inside a routine is scoped like a local and is stored the same way.
Constants cannot be optional or hold growable storage.

A global `var` may have a starting value, which must fit the declared type.
Without one it starts at zero, or at the lower bound of a range that excludes
0. Growable strings, locks, and channels have none; a growable field left out
of a constructor starts empty.

Constant expressions contain literals, earlier constants, enum members, `pi` and
`tau`, array literals, and object constructors. Two ints combine with
`+ - * / %` and `bitand bitor bitxor shl shr`, two floats with `+ - * /`. They cannot call
routines, read variables, or select from a table.

In an embedded script, `reset()` restores the starting values and `restart()`
keeps the current ones. Hot reload applies an edited table at once and keeps
live globals; an edited starting value applies from the next `reset()`.

Integer literals are decimal, hexadecimal (`0xFF`), or binary (`0b101`), and
accept `_` between digits (`1_000`). A character literal such as `'A'` is an
integer too.

### Conditional compilation

`when` selects declarations or statements before anything is checked:

```nim
when defined(windows):
  const PathSeparator = '\\'
elif defined(linux) or defined(macosx):
  const PathSeparator = '/'
else:
  const PathSeparator = '/'
```

A condition combines `defined(name)`, `true`, and `false` with `not`, `and`,
`or`, and parentheses. The branches that are not taken must still tokenize, but
nothing else about them is checked. The compiler defines `windows`; `linux` and
`posix`; or `macosx`, `macos`, and `posix` for the operating system that runs
it. The WASM backend defines `wasm` and `wasm64` instead. `-d:name` on the
command line and `initHost(defines = ...)` when embedding add more names.

## Routines: `func`, `proc`, `thread`

Three kinds of routines, in increasing order of rights:

|                       | `func` | `proc` | `thread` |
| --------------------- | ------ | ------ | -------- |
| read/write globals    | no     | yes    | yes      |
| `var` parameters      | no     | yes    | (no params) |
| call `func`s          | yes    | yes    | yes      |
| call `proc`s          | no     | yes    | yes      |
| `echo`                | no     | yes    | yes      |
| `with`                | no     | yes    | yes      |
| allocate/grow storage  | no     | yes    | yes      |
| return value          | required | optional | none |
| callable              | yes    | yes    | never    |

A `func` is strict: the only things that go in are its parameters, the
only thing that comes out is its return value. Parameters are read-only
(no `var` params, no assignment to params, not even to their fields or
elements). A `func` may only call other `func`s — otherwise it could
reach globals through a `proc`. This makes every `func` referentially
transparent — and, with the termination proof, *total*: same arguments,
same result, always returns, never fails.

A read-only parameter containing growable storage borrows the value for
the call rather than copying its ownership. `var` parameters borrow it
exclusively, including permission to grow or replace its storage. A helper
may forward that borrow to a child call. The original owner keeps its
allocation when the helper returns. Allocation and growth are unavailable
in `func`; pure routines may inspect borrowed growable values.

A `thread` takes no parameters, returns nothing, and cannot be called.
Its body is the life of one OS thread. A count before the name —
`thread 4 worker() =`, an int literal or a `const`, at least 1 —
declares that many identical threads: the whole thread pool in one
line. The instances are honest separate threads: each gets its own
arena, a global used only by a counted thread is still *shared*
between its instances (the ordinary lock rules apply, and the
single-thread scope errors do not fire), and the report prints
`worker x4` with per-instance numbers.

Recursion is rejected in all three: routines must be declared before use,
there are no forward declarations, and a routine may not call itself.

Routines can return values of any size — scalars, arrays, bounded strings,
objects, unions, optionals, and (from a `proc`) growable `string` and `seq[T]`
owners or aggregates containing them (`cstring` remains scoped-local-only).
Returning an owning value transfers ownership to the caller at compile time
with no reference counts or runtime drop flags: a returned local owner is
omitted from callee cleanup on that return path and cleaned up by the caller
that ultimately retains it (or at the end of the statement if the returned
temporary is not stored). Borrowed parameters, `for`-loop borrows, global
owners, string literals, and interior fields or elements cannot be returned
as owners, and an owner cannot be used again after its ownership transfers.
C cannot return arrays (and returning a big struct by value
would land a copy on the C stack), so any return of an array or of a
value over the arena threshold compiles to **destination passing**: the
signature becomes `void f(params..., T *ret)` and the caller passes
where the result goes; the callee fills it in place. `return inner(x)`
forwards the destination straight through — a call chain builds the
result exactly once, with zero copies. The one rule: a big-returning
call must be stored straight into a variable (`var x = f(...)`,
`let x = f(...)`, or `x = f(...)`) — it cannot sit inside a larger
expression, because there would be nowhere for the result to live.
Assigning one straight into a global the callee itself accesses is
rejected (the callee would be writing its own input); store to a local
first.

## Uniform call syntax and overloading

Three spellings of the same call, chosen for the reader:

```nim
close(clientSocket)        # classic
clientSocket.close()       # uniform: the first argument moves out front
close clientSocket         # command: parens optional as a statement
```

- **Uniform call syntax.** `b.a(c, d)` is `a(b, c, d)` for any
  routine `a` — funcs, procs, generics, and externs alike. The
  receiver is checked once. Builtin methods keep their meaning on
  containers and optional values. An object or object union can use
  those same names for visible routines. For example, `node.add(child)`
  calls `add(node, child)` while `items.add(child)` on a seq still
  appends an element with the usual mutability and capacity checks. Chains
  read left to right (`x.double().half()`), and a big return through
  a dot call still compiles to destination passing. A method call
  requires parentheses. A bare `b.a` reads a field or property.
- **Command syntax.** When a call is the entire statement, parens are
  optional: `bump counter` is `bump(counter)`. The token after the
  name must begin an argument (a name or a literal), so operators
  keep their meaning: `a - 1` is arithmetic, not a call.
- **Overloading.** Routines may share a name when each can be told
  apart by the *kind* of its first parameter: `close(file: File)` and
  `close(socket: Socket)` are two routines with one good name, and
  `file.close()` picks by what `file` is. Kinds are coarse on
  purpose — int, float, bool, string, array, seq, queue, set, table, or
  a specific object type; ranges, capacities, and widths never take
  part. Overloads that share the first kind must differ in the kind of
  their second parameter, such as `mul(a: Vec3, b: Vec3)` and
  `mul(a: Vec3, s: float64)`; anything closer is an error at the
  declaration. An integer literal picks a float overload when no int
  overload matches. Resolution happens once at the call site from the
  checked argument types, the call is rewritten to the one
  routine picked, and every proof (purity, ownership, locks,
  recursion, declare-before-use) runs on that routine. The ownership
  pre-pass, which runs before types are known, soundly
  over-approximates an overloaded call as "any of them". Threads,
  `start`, and `end` cannot be overloaded. A generic routine takes part
  by the kind of its first parameter; one whose first parameter is a
  bare `$T` is used only when no other overload matches.

The point is names: without this, every routine drags its type into
its name (`closeSocket`, `closeFile`); with it, the type stays in the
argument where it belongs and the good short word is enough.

## Operators on objects

Arithmetic with an object operand is a call of a visible func, just as
an object property is a call of `getX` or `setX`.

| Source | Checked call |
| --- | --- |
| `a + b`, `a - b`, `a * b`, `a / b` | `add(a, b)`, `sub(a, b)`, `mul(a, b)`, `div(a, b)` |
| `-a` | `neg(a)` |
| `a += b`, and `-=`, `*=`, `/=` | `a = add(a, b)`, with `a` located once |

```nim
func add(a: Vec3, b: Vec3): Vec3 = ...
func mul(a: Vec3, b: Vec3): Vec3 = ...
func mul(a: Vec3, scale: float32): Vec3 = ...

position += velocity * 0.5 + push * drag
```

There are no other operators: without the routine the operator is an
error that names it. It must be a `func`, so an operator never has a side
effect. Operands keep their order: `2 * v` calls `mul(2, v)` and needs its
own overload. The big-return rule above applies: a result over 256 bytes
cannot be an operand of another operator. `a = a + b` is an error; write
`a += b`.
## Default and named arguments

```nim
proc button(label: string, x: int, y: int,
    wide: 1 .. 900 = 120, active: bool = true) =

button("Play", 10, 20)
button("Play", 10, 20, active: false)
"Play".button(y: 20, x: 10)
```

- Only trailing parameters may have a default. It is a constant: a number,
  bool, string, `none`, named constants and arithmetic on them, or an object
  or array of these. It is proven once against the parameter's type, where it
  is declared. A `var` parameter cannot have one.
- `name: value` names a parameter, as in object constructors. No positional
  argument may follow a named one. Unknown, repeated and missing names are
  errors.
- Arguments run left to right as written, whatever order the parameters have.
- An overloaded call passes its first argument by position, because that
  argument picks the overload. A call dispatched on a union value passes every
  argument.
- Extern parameters may be named but have no defaults. Builtin methods and
  conversions take no names. The command form without parentheses is
  positional.

## Object properties

A declared field takes precedence. For an object without that field,
Nifty looks for visible routines named `get` or `set` followed by the
property name with its first letter capitalized. An unknown union receiver
uses the same overload and dispatch rules as an explicit call.

| Source | Checked operation |
| --- | --- |
| `let p = node.position` | `let p = getPosition(node)` |
| `node.scale = Vec3(1, 1, 1)` | `setScale(node, Vec3(1, 1, 1))` |
| `node.visible = true` | `setVisible(node, true)` |
| `node.rotation.y = angle` | Read the rotation once, update its local copy, then call `setRotation` with the full value. |

A getter returns a value. A setter takes the receiver and one new value
and returns nothing. A `var` receiver changes the original variable.
A by-value receiver can be a `let` handle whose setter updates external
state. A getter alone makes a property read-only. A setter alone permits
whole-value writes. A computed result cannot be borrowed as a `var`.

For a component assignment, Nifty evaluates the receiver once, calls the
getter, evaluates the right-hand side, then calls the setter. It saves
computed indices for mutable locations and rechecks the location's safety
at write-back. A whole-value assignment skips the getter.

The checker expands these forms before IR generation. Normal range,
mutability, purity, and ownership rules apply. The generated code needs
no property name lookup or property storage. See the
[complete example](tests/scripts/properties.nifty).

## FFI: binary bindings

`extern "lib":` declares C functions the binary way: you write the
shapes yourself in plain sized types, nifty emits its own prototypes,
and the linker resolves the symbols — no headers are ever read, no
vendor type zoo, no unbuildable includes.

```nim
extern "libc":
  proc pipe(fds: var array[2, int32] boundedBy 2): int32
  proc writeFd "write" (fd: int32, buf: string[64] boundedBy n, n: int64): int64
  proc readFd "read" (fd: int32, buf: var string[64] boundedBy cap, cap: int64): int64
```

- The optional string after the name is the C symbol (`writeFd` calls
  `write`). `"libc"` links for free; any other name adds `-lname`.
- `boundedBy` names a count parameter, constant, or literal. At each
  call the checker proves the count fits the writable buffer capacity
  or the readable string length. A mutable string or array extern
  requires this contract. See [foreign buffer contracts](docs/ffi.md).
- **Arguments are proven, returns are not.** Passing into an `int32`
  parameter is the ordinary range-fit proof (a lossy narrowing does
  not compile). A return is trusted only as far as its C type
  physically constrains it — `readFd`'s `int64` comes back full-range,
  so the checker forces the guard before it can become a length:
  `if got >= 0 and got <= 64: buf.setLen(got)`. `setLen` proves the
  new length fits the capacity; any byte C wrote is a valid string
  byte, so nothing unsound can enter.
- A foreign return or writable integer field cannot claim a range
  narrower than its ABI storage permits. In particular, `uint64`
  results cannot be received as nifty `uint64`, because the C value
  may exceed `int64.high`; receive the bits as `int64` if that signed
  interpretation is appropriate for the API.
- Pointers exist only at the boundary: `var` passes the address
  (scalars, objects), strings and arrays pass their data pointers
  (`var` = writable, otherwise `const`). A read-only float array may use
  a temporary snapshot with canonical NaNs. `type File = opaque` declares a
  distinct C pointer type that can only be passed on, compared, and
  tested with `.isNull`; see [docs/ffi.md](docs/ffi.md). Nifty strings are
  length-exact, not NUL-terminated — byte-count APIs (read, write,
  sockets) fit directly; NUL-expecting APIs need a 0 byte kept in the
  buffer by the caller.
- Extern routines are proc-like (a `func` cannot call them), cannot be
  variadic, and only sized ints, floats, strings, array buffers,
  and `var` objects cross the boundary. Growable strings pass their byte
  pointer just like bounded strings. Other owner-containing values,
  optionals, and sequence descriptors cannot cross the boundary.
- **Growable FFI buffers reserve before reading.** Check `buf.reserve(n)`
  or `buf.resize(n)` before passing a `var string` to an extern that may
  write `n` bytes. The requested write size must fit `buf.cap`. After
  validating the returned byte count, check `buf.setLen(got)` to expose
  the bytes C wrote. `setLen` preserves those bytes; it does not allocate.
  Externs must respect the provided size and must not retain a borrowed
  address after the call. The compiler cannot verify those foreign-code
  promises.
- The honest asterisk: "what compiles cannot trap" now reads "assuming
  externs honor their declared shapes." The declaration file is the
  contract; everything on nifty's side of it stays proven.

### NUL-terminated input: `cstring`

An extern `cstring` parameter passes a borrowed pointer to NUL-terminated
bytes, never the Nifty owner descriptor. The foreign routine must read only
through the first NUL and must neither modify nor retain the address.
Foreign `cstring` returns and writable `var cstring` parameters are rejected.
Bindings must not expose aliases into a scoped C-string owner's bytes through
opaque results, output parameters, or retained global pointers. Use an
offset/copy adapter for APIs returning views until borrowed lifetimes can be
expressed. This non-escape promise is part of the trusted foreign contract.
NUL-free literals can be passed directly to an extern or ordinary `cstring`
parameter with no heap allocation, including the empty literal.

```nifty
extern "libc":
  proc cLength "strlen"(text: cstring): int64

proc inspect(path: string) =
  let converted = path.toCString()
  if converted.ok:
    echo cLength(converted)

thread main() =
  echo cLength("literal")
```

`string.toCString()` returns `cstring?`: it copies into an independent owned
allocation and adds its terminator, or returns `none` for an embedded zero,
allocation failure, or an unrepresentable allocation size. The empty string
also receives a valid one-byte allocation. Changing the source after conversion
does not change the resulting bytes.

A conversion must directly initialize a scoped local in a proc or thread.
The owner is released on scope exit, return, or break. The optional must be
checked before passing it as `cstring`. A cstring cannot be copied, assigned,
returned, stored inside a container or object, indexed, compared, printed,
or changed through string methods. Ordinary parameters borrow it for the
call. These restrictions also prevent an allocating conversion temporary
from escaping cleanup.

## Generics: `$` substitution variables

A routine becomes generic by using `$name` variables in its parameter
types: `$N` in a size position binds a compile-time integer, `$T` in an
element position binds a type — including its exact range, which is the
point: nifty's "element types" are the whole space of ranges, so
`sort(data: var array[$N, $T])` accepts an `array[8, 0 .. 9]` exactly
(a `var` parameter demands the precise range; only a bound `$T` can
supply it).

The rules are few and mechanical:

- A `$name` **binds** at its first occurrence in the parameter list,
  left to right. Every later occurrence — another parameter, the return
  type, the body — **references** that binding and must agree:
  `func dot(a: array[$N, int], b: array[$N, int])` states in the
  signature that both arrays are the same size, and a mismatched call
  fails with `$N is bound to both 3 and 4`.
- In the body, a size `$N` is a `const`: usable in ranges
  (`var i: 1 .. $N`), expressions (`while i < $N`), and local types
  (`var copy: seq[$N, $T]`). A type `$T` is a type, and exposes its
  bounds as constants: `$T.lo`, `$T.hi`.
- A bare `$T` parameter takes any scalar, string, array, seq, or named
  type: `func biggest(a: $T, b: $T): $T`. Both arguments must have
  exactly the same type, ranges included; a literal must fit the type
  that the other arguments bind. A `set[$T]` or `table[$N, $K, $V]` pattern is not supported.
- An `object` can have parameters as well. `object Pair[$A, $B] =`
  declares it, `Pair[int, bool]` names one instance, and
  `Pair[int, bool](4, true)` constructs it. A generic routine binds the
  parameters with a `Pair[$A, $B]` pattern. A size parameter is one
  that its fields use as a capacity or range bound.
- Return types are expressions over the bindings — sizes are already
  const-expressions, so arithmetic falls out:
  `func merge(a: seq[$N, $T], b: seq[$M, $T]): seq[$N + $M, $T]`, or the
  proof-carrying `func sum(data: array[$N, $T]): $N * $T.lo .. $N * $T.hi`.

**Instantiation is splice-and-prove.** A generic is kept as its token
slice (the same mechanism as imports). Each call binds the `$names`
from the argument types, substitutes them into the tokens, reparses,
and then checks and **proves** the result as an ordinary routine — with
concrete constants, once per distinct binding (later identical calls
reuse the instance). There is no separate generic type system: the
body's proof obligations, evaluated per instance, are the constraint
language, exactly as strict as the body requires. Proof failures name
the binding: `... while instantiating 'sum' with $N = 4, $T = int
at main.nifty:10`.

Each instance monomorphizes to one C function and one report entry
(`sort__5_0_9`). Threads cannot be generic, and a generic may not call
itself, even at another binding. A program may hold 1,024 instances, nested
at most 64 deep, made from at most 4,000,000 copied tokens.

**Globals.** A generic may use globals and locks like any routine. The
ownership and lock proofs run before types are known, so they read the
generic's unbound body and count every overload it might pick, just as they do
for an overloaded call. Every caller inherits that footprint, and all rules
apply to it: common locks, lock order, no blocking under a lock, and no `var`
argument that aliases a global the routine also touches. For the smallest-scope
rules, all instances of one generic count as one routine.

**Routine arguments.** A parameter may ask for a routine by its shape:

```nim
proc each(items: var seq[$N, $T], act: proc(item: var $T)) =
  for i in 0 ..< items.len:
    act(items[i])

each(units, heal)
```

This is a compile-time argument, not a value. Each distinct routine makes its
own instance with a direct call, so nothing is called through a pointer and
the call graph stays free of cycles. The argument must be the name of a
concrete routine that is already declared. There are no anonymous functions,
and inside the generic the name can only be called or passed on. Parameter and
return types must match exactly, and an overloaded name must have exactly one
match. `func` parameters accept only funcs; `proc` parameters accept both. A
routine can bind new names, as `$U` in `change: func(item: $T): $U`.

**Generic objects** use the same variables and must be declared before use:

```nim
object Pool[$N, $T] =
  items: seq[$N, $T]

var shots: Pool[64, Shot]

proc spawn(pool: var Pool[$N, $T], item: $T): bool =
  if pool.items.len >= $N:
    return false
  pool.items.add(item)
  return true
```

A `$name` used as a capacity, range bound or in arithmetic is a size, and
otherwise a type. Declare a type alias before using it as an argument, so that
`Pool[4, Score]` and `Pool[4, 0 .. 9]` are the same type.

## Types

- `int` — 64-bit signed integer (the full range).
- `lo .. hi` / `lo ..< hi` — a range-restricted int, Pascal-subrange
  style: `var head: 0 ..< QueueSize`, `func double(x: 0 .. 100): 0 .. 200`.
  Bounds are constant expressions. A declared range is an *invariant*:
  every store into the variable/field/element must prove the value fits.
  That makes reads known-bounded — even reads of globals shared between
  threads, because no write anywhere can violate the invariant. Ranges
  feed the index and overflow proofs. Globals, fields, and locals
  without a value start at 0, or at the lower bound if 0 is outside.
- `type Digit = 0 .. 9` names a range. `type` also names any other
  type, such as `type Row = array[3, Digit]`. The name is an alias: it
  adds no new type of its own.
  `Digit(n)` converts with the same proof, `clamp(n, Digit)` always fits,
  and both give a `Digit`; `Digit.lo` and `Digit.hi` are constants.
  Hardware integer names work the same way.
- `bool` — `true` / `false`.
- **Hardware integers** `int8 uint8 int16 uint16 int32 uint32 int64
  uint64` — ordinary ranges (`uint8` *is* `0 .. 255`) that also fix the
  storage width: object fields, container elements, and globals hold
  the hardware size, so structs are byte-compatible with C and the
  report tells the truth. Arithmetic still runs in the one int64 proof
  engine (no C promotion rules, no width-dependent overflow: the
  generated C widens operands to 64 bits, so `int32 * int32` is exact).
  `uint64` is stored as 8 unsigned bytes for binary compatibility, but
  nifty values stay within `0 .. int64.high`; raw foreign `uint64`
  returns are rejected because C may return a larger value. There is no wraparound
  anywhere: exceeding a range is the ordinary overflow error.
- `char` — one byte, always: a UTF-8 code unit (same range and storage
  as `uint8`). A Unicode code point may span several chars; strings are
  always UTF-8 bytes. There is no Unicode-codepoint char type.
- `float32` / `float64` — IEEE floats, **outside the proof engine**:
  data values for graphics, DSP, and FFI. They carry no ranges and no
  proof obligations, and they cannot trap: `1.0 / 0.0` is `inf`,
  `0.0 / 0.0` is NaN — values, not exits. Structural safety holds
  because indices, loop bounds, and termination counters are ints, so
  floats can never reach a proof. No implicit conversions: mixing
  int and float values (or float32 and float64) is a compile error; convert
  with `float64(x)` / `float32(x)`, and come back through `.toInt` —
  the one float-to-int door, saturating and NaN-safe (NaN becomes 0;
  a bare C cast of an out-of-range float is undefined behavior, so
  nifty never emits one). Its result is a full-range int: guard before
  use. Float literals (`1.5`, `2.5e3`) are widthless and slot into
  either float type, like int literals slot into ranges. An integer
  literal beside a float, or stored into one, is that float: `x * 2`.
  This holds only for literals that the float type represents exactly.
  `%` is not defined for floats; `==` is IEEE equality (NaN never equals).
- With the same inputs and order of effects, Nifty targets bit-identical
  float results across AMD64, ARM64 and WASM64. Each basic operation
  rounds to the declared width, nearest with ties to even, preserving
  signed zeros and gradual underflow. A multiply followed by an add has
  two rounding steps. Optimizations preserve the grouping of sums.
  Observable NaNs use `7FC00000` or `7FF8000000000000`. These rules cover
  Nifty operations, packing and scalar host interfaces. Foreign algorithms,
  data written by foreign code, shader arithmetic and the order in which
  threads run remain external inputs. See the [tests and measured
  limits](docs/float-determinism.md).
- Float maths needs no import and works in `func`, as `sqrt(x)` or
  `x.sqrt()`: `sqrt`, `sin`, `cos`, `tan`, `asin`, `acos`, `atan`,
  `atan2(y, x)`, `exp`, `log`, `log2`, `log10`, `pow`, `floor`, `ceil`,
  `trunc`, `round` (halves away from zero), `fract` (`x - floor(x)`) and
  `hypot`. The result has the width of the argument, and float32 is
  computed as float64 and rounded. `pi` and `tau` are literals. **Results
  are the same bits on every backend and machine**, embedded scripts
  included: the functions are Nifty source (`src/nifty/maths.nifty`) that
  uses only `+ - * /` and exact IEEE square roots, never libm. A script
  pays for them as for its own code. Measured errors stay below 1 ulp for
  float64, and below 1.5 ulp for `atan2`. Invalid arguments, such as
  `sqrt(-1.0)`, `log(-1.0)`, `asin(2.0)` or `sin` of an infinity, give the
  positive quiet NaN; `log(0.0)` is `-inf`, and overflow is `inf`. A visible
  user routine, extern or variable with one of these names replaces the
  builtin.
- `array[N, T]` — fixed length `N` (an integer literal or `const`),
  element type `T`. Indexing `a[i]` is proven in bounds at compile time.
  Arrays without owned elements have value semantics: whole-array
  assignment and initialization copy (a `memcpy` in the generated C), and
  a copy from a differently-ranged source must prove the element ranges
  fit. Arrays containing growable storage inherit its ownership rules.
  `[1, 2, 3]` is an array literal: it takes the type of its
  destination, or infers its length and range from its elements.
  `x in a`, `a.contains(x)`, `a.find(x)`, `==`, and `!=` compare
  elements that are ints, bools, floats, or strings. An array has no
  `.len`; its length is part of its type.
- `object` — a static struct, exactly like C:

  ```nim
  object Vec2 =
    x: -1000 .. 1000
    y: -1000 .. 1000
  ```

  The struct layout is fixed. Fields may own growable storage. A type can
  refer to a later named type when recursion passes through a growable
  sequence. Inline recursive layouts remain invalid: every object and
  union must have a finite statically known size.
  Objects without owned fields have C value semantics: assignment and
  non-`var` parameters copy (a fixed, compile-time-known cost), `var`
  parameters pass by pointer. Objects with owned fields cannot be implicitly
  copied, are borrowed by parameters, and transfer ownership when returned
  from a `proc`. Field access `a.b` nests
  freely with indexing (`particles[i].pos.x`). `Vec2(x, y)` initializes
  fields in declaration order; `Vec2()` uses their defaults. Owned fields
  begin empty, and union fields select their first declared member.
  Named constructors such as `Vec2(y: 20, x: 10)` accept fields in any order.
  Values are checked and evaluated left to right in the written order,
  including calls and ownership transfers. Omitted fields use the same
  defaults as `Vec2()`; fields without a valid default must be supplied.
  Unknown or duplicate names and mixing named with positional values are
  errors. Routine calls follow similar rules, see
  [default and named arguments](#default-and-named-arguments). Parenthesized calls and constructors may span multiple lines
  and allow a trailing comma:

  ```nim
  let point = Vec2(
    x: 10,
    y: 20,
  )
  ```
- `Lock` — a mutex. Only allowed as a global; only usable via `with`.
- String literals appear as `echo` arguments and anywhere a `string[N]`
  is expected (they must fit, checked at compile time). They can also be
  borrowed by read-only `string` parameters and passed to growable string
  methods. A growable local starts empty; fill it with a checked operation
  instead of an allocating literal initializer.

### Enums

```
enum Side =
  Neutral
  French
  Russian
```

An enum is a nominal type with ordinals `0 .. n-1` in declaration order.
Members are bare names, one per line, and `Neutral`, the first, is the
default value. It is stored in one byte (two above 256 members).

- Write a member bare (`French`) or qualified (`Side.French`). When two enums
  share a name, a known destination type decides (`let n: Nation = French`, the
  right side of a comparison, an argument, a `case` label); anywhere else the
  bare name is an error and must be qualified. Members otherwise follow the
  rules for `const` names: imported like them, and never shadowed.
- Enums never mix with ints or with each other. `side == Cavalry`, `side = 1`,
  `side + 1`, and passing or indexing with the wrong type are compile errors.
  `== != < <= > >=` compare members of one enum by declaration order.
- `int(side)` is a `0 .. n-1` int. `Side(n)` needs the ordinary range proof.
  Facts about the number carry over in both directions.
- `array[Side, T]` has one element per member and accepts only a `Side` index,
  which is always in bounds. It is a different type from `array[3, T]`.
  `set[Side]`, `table[Side, V]` (dense) and `table[N, Side, V]` work like their
  range forms.
- `for side in Side:` visits every member. `for side, x in hp:`
  and `for side, var x in hp:` over an `array[Side, T]` give its `Side` index. `echo side` prints its name.
- For overloading, each enum is its own kind of first parameter.
- A hot reload that adds, removes, renames or reorders members resets globals
  that hold the enum, because stored ordinals would change meaning.

### Tagged unions

Declare a union from distinct nominal object types:

```nim
object NumNode =
  value: int
object StrNode =
  value: string
object ArrNode =
  items: seq[JsonNode]
type JsonNode = NumNode or StrNode or ArrNode
```

A union stores one active member inline. Its hidden 64-bit discriminator
identifies the concrete object type across the entire program, independent
of the order of members in a union declaration. The payload has room and
alignment for the largest member. `type(value)` reads that discriminator;
for an ordinary object it identifies its nominal type. Inferred scalar
values can also be inspected, for example `type(17) == int`. Type
expressions are comparable with `==` and `!=` in either operand order;
they do not expose a numeric tag API.

A union may be optional (`JsonLeaf?`, `JsonNode?`). Prove presence with
`.ok` before inspecting its active member with `type()`.

Member values convert to their declared union at initialization,
assignment, argument, return, and container element boundaries. An
uninitialized union selects the first declared member with its default
payload, including inside objects, arrays, and resized sequences. Choose
member order deliberately when that default matters.

Field access requires a concrete active member proven by assignment or
control flow. For example, `if type(node) == NumNode:` permits
`node.value` within that branch. An `else` excludes the tested member;
after all other members are excluded, the remaining member is concrete.
A write or a call that can replace a union invalidates prior facts.
Identical field names on different members do not make access safe
without a proof of the active member.

Overloads use the proven concrete member when available. For an unknown
union, an explicitly declared union overload takes precedence. Otherwise,
the compiler synthesizes a dispatcher on the first parameter only when
every member has a matching overload with consistent remaining parameters
and result type. Missing coverage or incompatible signatures is a compile
error; dispatch never silently drops an alternative.

Unions inherit ownership from their members. Replacing an owned member
releases its active payload, and scope exit releases the active member
recursively. Borrowing a union follows the ordinary exclusive mutable
borrow rules. Growable sequences make recursive trees possible without
inline recursive storage. Ordinary assignment and initialization do not
copy owned trees. Explicit container insertion and `copyFrom` follow their
existing deep-copy rules. Borrowed references cannot escape their scope.

### Containers

Containers are zero-init-is-empty and sealed builtins (the compiler owns
their representation, so it can prove their contracts and optimize
freely). Bounded containers without owned elements retain value semantics;
growable containers and aggregates containing them have scoped ownership.
Only the live part of a container
is ever readable, so dead slots are free — a `seq` of `1 .. 5` ints is
fine zero-initialized. `.len` reads create flow facts exactly like ints
(`if s.len < N:`), invalidated when the container changes.

- `seq[N, T]` — a bounded dynamic array: storage for `N` elements plus a
  length `0 .. N`.
  - `s.add(x)` — requires proof of room; `s.push(x)` returns `false`
    when full instead (backpressure style, usable in helpers).
  - `s.pop()` — from the *end* (stack style); requires nonempty proof.
  - `s.insert(i, x)` and `s.delete(i)` shift the elements behind `i`;
    they require a proven position, and `insert` proven room.
  - `s.contains(x)` and `s.find(x)` (the first index or `none`) compare
    int, bool, float, or string elements; `==` compares whole seqs.
  - `s[i]` — requires proof `i < s.len` (pin or test the length first).
  - `s.clear()`; `for x in s:` — safe by construction, bounded by `N`.
- `string[N]` — a `seq` of bytes (`0 .. 255`, stored one byte each) with
  literal syntax: `var s: string[40] = "hello"`, `echo s`, `s[i]`,
  `for b in s:`. Strings are length-exact, never NUL-terminated. The
  method set splits three ways by how each one can fail:

  *Writes — capacity is proven at compile time:* `add(lit or string)`,
  `addByte(b)` (one byte, proven `0 .. 255`), `addNum(v)` (a decimal
  int, priced at its 20-byte worst case), `insert(i, byte)`,
  `delete(i)`, `popByte()`, `clear()`, and `setLen(n)`
  (proven `0 .. N` — the FFI's "C filled my buffer" door).

  *Tests and slices — total, no proof needed:* `startsWith(x)`,
  `endsWith(x)`, `contains(x)` (a needle longer than the haystack is
  simply false) and `copyRange(src, lo, hi)`, which clamps its bounds,
  so any indices give a defined (possibly empty) result. Totality is
  what makes parsing hostile input pleasant: no guard per slice.

  *Searches and parses — optional-returning:* `find(x)`, `findByte(b)`
  give the index or `none`; `.toInt` gives the number or `none`. The
  optional forces the caller to consult the answer, and a parsed
  number arrives full-range — untrusted until guarded, like any
  outside value.
- `char` — one byte of text. It is `uint8` with a name and two extra
  affordances: char literals (`'A'`, `'\n'`, `'\0'`) and `echo`
  printing it as a character rather than a number. Everything else is
  ordinary ranged-int behavior, so classification needs no library:
  `if b >= '0' and b <= '9':`.
- `set[T]` — a set over a *range type*; no capacity parameter, the range
  IS the capacity (`set[0 .. 63]` is one 64-bit word plus a cardinality
  field). Every operation is total: `incl`/`excl` (the value proves it
  fits the range, like any store), `contains` (any int; out-of-range is
  simply false), `len`, `clear`, `for x in s:`. Two sets over the same
  range combine with `a + b` (union), `a * b` (intersection), and
  `a - b` (difference), and compare with `==` and `!=`.
- `queue[N, T]` — a FIFO ring buffer (internal head, invisible wrap).
  `q.push(x)` returns `false` when full — the bounded capacity IS the
  backpressure. `q.pop()` takes from the *front* behind a nonempty
  proof, and `q.peek()` reads it without removing it; `q.add(x)` is the
  strict push; `for x in q:` runs front to back. No `q[i]` — queues are
  streams, not tables.
- `table[lo .. hi, V]` (dense) — when the key is a range, the range IS the
  capacity: one value slot per possible key plus a presence bitset.
  Every operation is total: `put` always has room, `get(k, fallback)`,
  `contains` (out-of-range is false), `remove` (absent is a no-op).
- `table[N, K, V]` (sparse) — sorted entries with binary search; keys are
  ints/ranges or `string[N]` (bytewise lexicographic, shorter-first on
  prefix ties). `m.put(k, v): bool` inserts-or-updates, `false` when
  full-and-absent; `m[k] = v` is the strict write — prove
  `m.contains(k)` (update) or `m.len < N` (insert) first. Vacated slots
  are zeroed, so a table's bytes are a canonical function of its contents.
- **Table reading rule** (both shapes): `m[k]` requires a **proven
  containment** — established by `if m.contains(k):`, a strict write, a
  total dense `put`, or iteration (`for k, v in m:` proves the loop key
  by construction). `m.get(k, fallback)` is the total escape hatch.
  Table elements are values, not places: `m[k]` cannot be a `var` argument
  or an iteration base.
- **Membership**: `x in c` is `c.contains(x)` and `x notin c` is its
  opposite, for a set, seq, array, table (by key), or string (by
  substring).
- **One iteration law**: `set` and both tables iterate **ascending by
  key** — iteration order is a function of contents, never of insertion
  history. Seq/string/queue iterate in element order.
- `channel[N, T]` — a bounded *blocking* queue for handing work
  between threads: `send` blocks while full, `recv` blocks while
  empty, at OS level. Not a container in the value sense (global-only,
  never copied, no iteration) — see Channels below.

### Bit operators

`bitand`, `bitor`, `bitxor`, `shl`, and `shr` work on nonnegative ints;
`bitnot x` flips every bit, which is `-1 - x`. Named constants read better
than division and remainder:

```nim
const Seen = 1
const Fired = 4
if flags bitand Fired != 0:
  flags = flags bitand bitnot Fired
```

Every result carries a range: `x bitand 15` is `0 .. 15`, `x shr 4` divides
the bounds by 16, and `bitor` and `bitxor` stay below the next power of two.
`bitand` alone also accepts one negative operand, so a `bitnot` mask clears
bits without widening the other operand's range. `shl` must prove that no bit
is lost, and shift amounts must be proven in range.

### Growable strings and sequences

Omitting the capacity selects scoped heap ownership: `string` and
`seq[T]`. Both begin with length and capacity zero, without an allocation.
Their descriptor has a fixed size; its backing storage is chosen at run
time. `string[N]` and `seq[N, T]` keep their existing bounded behavior.

```nim
proc greeting(output: var string): bool =
  return output.add("hello")

thread main() =
  block:
    var text: string
    if greeting(text):
      echo text
  # The block releases text's allocation.
```

The caller owns `text`; the callee may allocate or grow its storage through
the mutable parameter. No sizing pass or returned pointer is required.
Growth can relocate the payload, but the caller's owner remains the same.

- `.len` gives the live element count; `.cap` gives the allocated capacity.
  Both properties are read-only, including through mutable parameters.
  `reserve(n): bool` ensures capacity for at least `n` elements without
  changing the length. Newly allocated spare storage is zeroed.
- `resize(n): bool` changes the live length, allocating if necessary and
  zero-initializing newly live elements.
- `setLen(n): bool` changes the live length only if `n <= cap`; it does
  not allocate or overwrite newly exposed bytes. This preserves FFI data
  written after `reserve`. Both length-changing methods require an
  element type with a valid zero initial value. Shrinking destroys and
  zeroes removed owned elements. A sequence of a nonzero range can still
  start empty and accept supplied values through `add` or `push`.
- `add(x): bool` and `push(x): bool` append a sequence element, growing as
  necessary. Freshly constructed, popped, or returned owned rvalues move
  into the sequence without copying (releasing the value if sequence growth
  fails); existing borrowed owners are copied into independent owned
  storage, and allocation failure leaves the destination unchanged.
- On growable strings, `add(text): bool`, `addByte(byte): bool`, and
  `addNum(integer): bool` append, while `copyRange(src, lo, hi): bool`
  replaces the contents with the clamped source range.
- `copyFrom(source): bool` explicitly copies into the receiving growable
  container. String sources may be literals, bounded strings, or growable
  strings; sequence sources may be bounded or growable with compatible
  element types. There is no implicit allocating assignment or shallow
  owner copy.
- `insert(index, x): bool` shifts the elements behind a proven index and
  grows as necessary; it is not available for owned elements. `delete(index)`
  removes one element, and `popByte()` the last byte of a string.
- `clear()` destroys live owned elements and sets length to zero while
  retaining capacity for reuse. It does not allocate.
- `pop()` requires proven nonempty storage and returns the last element
  for any element type whose value size is at most 256 bytes. On a growable
  sequence of owned elements, `pop()` transfers ownership of the removed
  element to the caller and zeroes the vacated slot.
- `get(index)` returns an optional copied element, or `none` if out of
  range; it is available only for nonoptional element types without owned
  storage. Large results use destination passing, with the same direct
  initialization, assignment, and return rules as large routine results.
  Use guarded indexing and child procedures to access owned values.
  Direct `s[index]` still requires a proof that the index is in the live
  range. `.len` and read-only string searches do not allocate.

Size arguments to `reserve`, `resize`, and `setLen` must be proven
nonnegative. Allocating operations check request arithmetic and allocation
results.
A `false` result leaves the receiving container's length and contents
unchanged. The caller must consult or explicitly discard the result, as
with every other returned value. No growth failure implicitly exits the
program. Allocating operations are available in `proc` and `thread`, not
in `func`.

Ownership follows the containing value. `seq[string]`, objects with
growable fields, optionals and unions containing them, and arrays of those
objects release their contents recursively. Locals clean up on normal scope
exit, including `return` and `break`, except on a `return` path that
transfers the local owner to the caller; a loop-local owner is cleaned up
each iteration, and an unconsumed owned call or `pop()` temporary is
released at the end of its statement. A global owner is cleaned up after
all threads join. Existing restrictions against escaping a `with` block
still apply. A nested `block:` is the way to request earlier cleanup
without a public `free` operation.

Owned values cannot be initialized or assigned by copying an existing
owner variable, or sent through a channel; initialization and assignment
accept only fresh constructors, `none`, `seq.pop()`, or ownership-transferring
calls, while explicit deep copies use `copyFrom`. The restriction applies
recursively to values containing owners. Owned values remain excluded from
queues and tables. Fixed sequences can contain owners, but their copying
`add`, `push`, and `pop` operations cannot be used on owned elements. Use
dynamic sequences for collections of dynamically allocated values.

Read-only parameters borrow owned values for the duration of the call.
Mutable parameters borrow exclusively: while the borrow is active, the
container and its elements are accessible only through it or a temporary
borrow forwarded to a child call. Two read-only borrows may coexist.
Exclusivity applies to every `var` parameter, including scalars and fixed
arrays. Read-only fixed arrays also participate in borrow conflict checks.
Overlapping arguments are rejected when either permits mutation, including
passing a container alongside a reference to one of its elements. Calls
cannot bypass a borrow of owned storage through a global alias, and borrowed references
cannot escape into stored values. Iteration cannot mutate its source;
an iteration element containing owned storage is borrowed through a
read-only pointer.

Shared global owners use the ordinary lock rules for all access, reads
included. The caller keeps the lock across the complete borrowed call.
Borrowed access ends before releasing that lock; releasing the lock does
not destroy the global owner's storage.

### Packing values into bytes

`pack` appends a value to a string and `unpack` reads it back, for network
messages, saves, and data that crosses between a script and its host:

```nim
object Move =
  unit: 0 .. 499
  x: 0 .. 2499000
  running: bool

const MoveSize = packedSize(Move)   # 2 + 3 + 1 bytes

proc send(move: Move) =
  var message: string[MoveSize]
  if message.pack(move):
    ...

proc receive(message: string) =
  var position = 0
  var move: Move
  if message.unpack(position, move) and position == message.len:
    ...                             # every field is inside its range
```

- `pack(buffer, value): bool` works on `var string[N]` and growable
  `var string`. It returns `false` and leaves the buffer unchanged when the
  value does not fit or cannot be allocated.
- `unpack(data, position, value): bool` starts at `position`, a `var` int,
  and advances it past the value. It returns `false` and changes neither
  `position` nor `value` when the bytes are not a value of that type. Bytes
  after the value are left alone, so compare `position` with `data.len` when
  a message must end there.
- Both are calls or methods, `pack(buffer, value)` or `buffer.pack(value)`.
  They need a `proc` or `thread`. A routine you name `pack` or `unpack`
  replaces the builtin.
- The declared type alone decides the format. A proven optional still packs as
  an optional, and a proven union member as its union. Literals and arithmetic
  have no declared type, so store them in a typed variable first.
- Packable: ints, `bool`, `char`, floats, `array`, `seq`, `string`, `set`,
  `queue`, `table`, optionals, objects, and unions, in any nesting. Handles,
  locks, channels, `cstring`, and types that contain themselves are errors.
- `packedSize(T)` is the largest size in bytes, an int constant usable in
  types. Types with growable storage have no largest size. `typeHash(T)` is a
  32-bit constant that changes with the format: ranges, capacities, field
  names, and union member names. Exchange it to refuse a mismatched build.
  Named types must be declared above either constant.

**Untrusted input is safe.** Both calls expand into ordinary Nifty code, so the
checker proves that every stored value fits its range. `unpack` refuses early
ends, numbers outside their range, lengths above capacity, unknown tags, unused
flag or set bits, and table keys that repeat or are out of order. Every value
has exactly one encoding, except that a NaN may have any bits. A growable
length is checked against the remaining bytes before anything is allocated,
yet one byte can still ask for one whole element in memory. Prefer bounded
types for data from strangers. `unpack` builds the value in a local first, so it
needs room for a second copy.

The format has no padding and is the same on every backend:

| Type | Bytes |
|------|-------|
| `lo .. hi`, sized ints, `char` | `value - lo`, little-endian, in the fewest whole bytes that hold `hi - lo` (at least 1). If that takes 8 bytes, the plain two's complement value instead |
| `bool` | 1 byte, 0 or 1. Up to 8 consecutive `bool` fields of an object share a byte, first field in the lowest bit |
| `float32`, `float64` | IEEE bits, 4 or 8 bytes. NaN packs as `7FC00000` or `7FF8000000000000` |
| `string[N]`, `seq[N, T]`, `queue[N, T]` | length packed as `0 .. N`, then the elements |
| growable `string`, `seq[T]` | length in 4 bytes, then the elements |
| `array[N, T]` | the elements |
| `set[lo .. hi]` | one bit per possible value, lowest value in the lowest bit of the first byte |
| `table[lo .. hi, V]` | for each group of 8 keys, a byte of presence bits, then the values present |
| `table[N, K, V]` | length packed as `0 .. N`, then key and value pairs in ascending key order |
| `T?` | 1 byte, 0 for `none`, or 1 followed by the value |
| object | the fields in order; an object without data takes no bytes |
| union | the member's position in the declaration, packed as an int, then the member |

### Optionals

`T?` is a flow-typed optional: a value that may be absent. Usable
anywhere a regular type is — variables, params, returns, object fields,
container elements and table values (including growable `string?`, `seq[T]?`,
and optional owning objects or unions; `cstring?` remains restricted to
scoped `.toCString()` locals, and `.or(fallback)` requires a non-owning
type); only `set` elements and table *keys* stay non-optional (domains, not
values).

- `none` is the absent value — for *missing*, not for failure. A plain
  value converts implicitly (it is self-evidently present). Zero-init is
  `none`.
- Reading requires **proven presence**: `if r.ok:` grants it, and then
  `r` simply *is* its base type — no unwrap, no projection:
  `lastFix.lat`, not `lastFix.value.lat`. Guard style
  (`if not r.ok: return`) and definite assignment grant too; assigning
  `none` or an unproven optional, `var` arguments, lock release, and
  loops kill the fact.
- Field paths carry facts (`if p.fix.ok:` proves `p.fix`). Container
  elements have no stable name — bind first (`let r = s[i]; if r.ok:`)
  or read totally with `.or(fallback)`, which works on any optional
  expression.
- Using an unproven optional is a compile error — the same proof
  obligation family as division, indexing, and table reads. The discard
  rule forces returned optionals to be consulted.

Planned types: typed indices (`index arr` — a range plus provenance),
absence *reasons* (`T ? codeRange` with a provable `.error`),
fixed-point (`fixed[lo .. hi, step]` — a scaled ranged int).

## Statements

- `var name: T` / `var name = expr` / `let name = expr` — locals. `let`
  is immutable. Shadowing is not allowed. Mutability is strategic, not
  cosmetic: a `var` that is never modified is a compile error ("declare
  it with let instead of var"), and so is a `var` parameter the routine
  never writes. Reading a declaration tells you the truth: `let` never
  changes, `var` definitely does. (`start`/`end` are exempt from the
  `var`-parameter rule — the `with` protocol imposes their signature.)
- `block:` — a bare scope inside a routine. Locals declared in a block
  die with it; sibling blocks may reuse names. Big locals in sibling
  blocks share the same arena bytes (the frame is the high-water mark,
  not the sum), so blocks are also a RAM tool: scoped scratch sections
  inside one long, readable routine. Owned growable payloads are freed
  when their block exits.
- `name = expr`, `a[i] = expr`, `o.f = expr`, `m[k] = expr` — assignment.
- `target += expr`, `-=`, `*=`, `/=`, `%=` — numeric update. Integers support
  all five; floats support all except `%=`, and objects follow Operators on
  objects. The target must be mutable and
  readable. Its location is evaluated once, then its current value, then the
  right-hand operand, followed by the write. Integer overflow, destination
  ranges, nonzero divisors, indexing, ownership, and locking use the same
  checks as ordinary arithmetic and assignment. A table update requires a
  proven existing key; a property update uses its getter and setter once.
  Compound operators also allow an indented continuation after the operator.
  Numeric `target = target + expr` (and the other four operators) is a
  compile error when the repeated target is syntactically the same stable
  location: write `target += expr`. This rule does not commute or reassociate
  expressions, so `x = 1 + x` and `x = x * 2 + 1` remain valid. Repeated
  effectful targets, such as `a[next()] = a[next()] + 1`, are not rewritten
  or rejected by this style rule because the two calls may select different
  locations. Set union, difference, and intersection continue to use `=`.
- `if cond: ... elif cond: ... else: ...`. The same words form an
  expression: `let s = if x > 3: 1 else: 0`. It needs an `else`, all its
  branches must have the same type, and none may be an owned value. Put
  it in parentheses inside a larger expression.
- `swap(a, b)` — exchange two mutable variables, fields, or elements
  with the same type and range. It works on owned values too.
- `case value` with one or more `of` arms, lined up with `case`:

  ```
  case side
  of French: advance()
  of Russian, Neutral:
    hold()
  ```

  The value is an enum, int, char, bool or tagged union, and is evaluated
  once. Labels are constants or constant ranges (`of 1 .. 3, 9:`); for a union
  they are member types (`of NumNode:`). The arms must cover every value that
  is still possible, or end in `else:`; the error lists what is missing.
  Repeated labels, labels outside the value's type and an `else` that can
  never run are errors too (the last two are allowed inside a generic, where
  another binding may need them). Each arm narrows the value like a matching
  `if`, and facts join after the last arm. Long cases compile to a balanced
  tree of comparisons.
  As an expression: `(case side of French: 1 of Russian: 2 else: 0)`. Its
  subject must be a plain variable, field or arithmetic, without calls, and it
  has at most 64 arms.
- `for i in lo ..< hi:` / `for i in lo .. hi:` — bounded by construction;
  `i` is immutable; bounds are evaluated once. `for i in hi downto lo:`,
  or `for i in countdown(hi, lo):`, runs down and includes both ends.
  `_` discards a loop variable.
- `for x in c:` — iterate an array, seq, string, set, or queue;
  `for k, v in m:` (or `for k in m:`) iterates a table. Loop variables are immutable
  copies, except elements containing owned storage, which are borrowed
  read-only. Modifying the container inside is a compile error. An
  indexed loop names elements instead of copying them:
  `for i, x in xs:` over an array, seq, or string gives `i` its proven
  index range and reads `x` in place, `for var x in xs:` changes the
  elements, and `for i, var x in xs:` does both. Bounded
  containers have a static trip bound; growable containers terminate at
  their runtime length and are reported as runtime-dependent work.
- `var unit = var units[i]` — a second name for one element or field, until
  its block ends. The index is evaluated once, no copy is made, and
  `unit.hp -= 1` changes the array. `let unit = let units[i]` is the
  read-only form. The name is a place, not a pointer value: it cannot be
  stored or returned, and proofs work through it as through `units[i]`.
  While it lives, nothing may change the length of a sequence it goes
  through, directly or in a called routine, and `units[i]` itself must be
  written `unit`. Other indexes stay usable; one that may be the same
  element drops the proofs its write can affect. A `var` name (or loop
  `var`) that never changes anything is an error. Map entries and queue
  elements have no fixed place and cannot be named.
- `while cond:` — must be provably bounded. The compiler looks for a
  measure that every path back to the condition moves by a proven step;
  a path that leaves by `break` or `return` needs none, and a path that
  ends in `continue` is checked like the end of the body. Accepted:
  - a comparison of integers that closes: `while i < n:` with `i += 1`,
    `while lo < hi:` moving either end, `while i < items.len:`. The
    sides may add and subtract variables, fields, and lengths. Steps may
    be any size with a proven positive range. One closing conjunct of an
    `and` is enough. The far side must not change in the loop, or must
    have a fixed maximum: `while head < pending.len:` ends even when a
    fixed-capacity `pending` grows inside.
  - a container that only drains: `while q.len > 0:` when every path
    takes out more than it adds;
  - a local whose declared range is finite and which always steps the
    same way, whatever the condition is;
  - halving, `x /= 2` or `x = x shr 1`, when the condition excludes 0,
    and remainders, `r = a % b`, `b = r` while `b != 0`.

  A step inside a nested loop may help but never counts as progress. A
  call that may write a variable ends its proof. The error names the
  variable and what stopped it.
- `while cond max N:` — a loop without a proof needs an explicit cap.
  **It stops early:** after N passes it ends silently even when the
  condition is still true, and the condition is not evaluated again. `N`
  is any int expression, evaluated once before the condition; it may not
  change variables. A run-time `N` below 1 means no passes. Add an
  `else:` whenever stopping early would be a mistake:

  ```nim
  while n != 0 max 60:
    n = chain[n]
  else:
    echo "chain too long"
  ```

  With an `else:` the condition is evaluated before every pass and once
  more after the Nth. The `else:` body runs only when that last answer is
  true: not after `break`, and not when the condition became false. A
  `break` or `continue` in it belongs to the loop around the `while`. A
  `while` without `max` cannot have an `else:`.

  Facts from the negated condition apply after the loop when it cannot
  end another way: there is no `break`, and no `max` or a `max` with an
  `else:` that always leaves.
- `loop:` — infinite loop, allowed **only at the top level of a `thread`
  body**. The event/server loop; everything inside must be bounded.
  `break` is allowed.
- `with x:` — a scoped resource block; desugars to `start(x)`, the body,
  then `end(x)`. For a `Lock`, `start`/`end` are the builtin mutex
  acquire/release — and `with` is the only way to touch shared globals
  (see Static proofs). For any other type `T`, the program defines
  `proc start(v: var T)` and `proc end(v: var T)`. `return` and `break`
  may not jump out of a `with` block — `end` would never run. Not
  allowed in `func`.
- `return expr` / `return` / `break` / `continue`.
- A `;` separates several simple statements on one line.
- `echo a, b, c` — writes a line to stdout, with nothing between the
  arguments. Accepts ints, enums, bools, floats, strings, and string literals.
  Arguments are evaluated left to right (hoisted to temporaries in the generated C). If a write or the
  final buffered flush fails, the process prints
  `nifty: stdout write failed` to stderr and exits nonzero. A closed
  POSIX pipe uses this path instead of terminating through SIGPIPE.
- `discard expr` — explicitly drop a value. Silently ignoring a returned
  value is an error.

## Errors

An error names its file, line, and column. The command line shows the source
line under it:

```text
game.nifty:12:9: unknown identifier: 'scroe'
    echo scroe
         ^
```

One compilation reports separate mistakes together. Checking goes on behind a
statement or declaration that failed, and behind one that does not parse. Two
rules keep one mistake from causing many errors:

- What follows from a reported error is not shown. A name whose declaration
  failed stays quiet wherever it is used, and so does a proof that needed the
  failed statement. When in doubt, the compiler stays silent: the error appears
  in the next compilation if it is real.
- The same error at several places is shown once, with the other places below.
  Up to 20 places are listed.

```text
game.nifty:47:20: 'average' expects 3 argument(s), got 2
    echo average(score, count)
         ^
  also at 58:8, menu.nifty:12:15
```

Up to 20 different errors are shown, style errors last. The final line tells
how many were left out. Unused globals and routines wait until every routine
was understood, since one of the others may use them. Only a missing file, an
import cycle, an unreadable token, a type without a finite size, or an exceeded
limit ends the compilation at once.

The style rules are errors, not warnings: a `var` that never changes, a
declaration wider than its use, an unused name, `x = x + 1`.

## Smallest scope (Power of 10, rule 6)

Scope is strategic, like mutability: a declaration's placement must
tell the truth about its lifetime. Where the truth is provable, wider
than needed is a compile error:

- A global used by **nothing** is an error: remove it.
- A local that no later statement in its block mentions is an error. Loop
  variables and local `const` values are exempt.
- A parameter that its routine never mentions is an error. When callers must
  still pass it, `discard x` in the body says so. Overloads, routines passed as
  arguments, and the `start` and `end` hooks are exempt because their signature
  is fixed elsewhere. So is a parameter whose type binds a `$` variable.
- A routine that nothing mentions is an error in the program's own file.
  Imported modules may offer routines that this program does not call.
- A global used by exactly **one thread** is an error: threads run
  once, so a local of the thread has identical semantics (same
  zero-init, same persistence across `loop` iterations, arena for the
  big ones). Same for a **lock** used by a single thread — it protects
  nothing.
- A global used by exactly **one proc** that provably overwrites it
  before every read is an error: cross-call persistence is
  unobservable, so it is a local (a scratch buffer masquerading as
  state). If any path reads first, it is honest cross-call state and
  stays a global — `seen += 1` counters are untouched.
- A local (with a zero or literal initializer — timing-independent by
  construction) whose every use sits inside one block, one `with`, or
  one `if` branch must be declared there. Inside one **loop** body it
  must move only when it provably never carries a value across
  iterations — accumulators stay outside.

The nifty scorecard for the rest of the Power of 10: rules 1, 2, 3, 8,
9 motivated the original static subset (no goto/recursion, proven loop
bounds, no allocation, no preprocessor, no pointers). Explicit growable
storage now relaxes the no-allocation rule and static operation bounds,
while preserving scoped ownership and checked access. Rule 5's assertions
became compile-time proof obligations on every division, index, store, and
loop; rule 7 is the discard rule plus ranged parameters; rule 10 has no
warning tier to negotiate with. Rule 4 (short functions) is rejected
deliberately: verification here is the checker's job, not the
reviewer's eyeball span, and `block:` gives scoped sections inside one
long readable routine.

## Locks: order and honesty

Data-race freedom was already proven (every access to a shared global
must hold its one common lock). Two more lock rules close the story:

- **Deadlock freedom by total order.** Locks may only be acquired in
  declaration order: `with second:` while `first` is held is fine only
  if `first` is declared first. The rule is checked lexically and
  across calls (a proc's whole transitive lock set must sort after
  every lock held at the call site), and re-acquiring a held lock is an
  error outright (pthread mutexes are not recursive). A waits-for cycle
  needs two threads acquiring two locks in opposite orders; a total
  order makes that unrepresentable, so deadlock is impossible — the
  same shape of argument as no-recursion, one level up.
- **Pointless locks are errors.** A lock used by one thread protects
  nothing. A lock under which nothing shared is ever touched (and no
  output is serialized — `echo` under a lock counts as intentional
  serialization) only costs cycles: remove it.

`nifty report` prints the lock story it proved: each lock, what it
protects, and which routines take it
(`qLock: protects q; used by consumer, producer`).

## Channels: the semaphore system

`var jobs: channel[N, T]` is a bounded blocking queue — nifty's
wakeup primitive. `jobs.send(v)` blocks while the channel is full;
`jobs.recv()` blocks while it is empty. Blocking is a real OS-level
sleep on a condition variable (the generated C embeds a mutex and two
condvars in the channel struct), not a spin: a waiting thread costs
zero CPU until the other side hands it work.

A channel *is* a counting semaphore — but fused with the data it
counts, so the token and the payload cannot drift apart: you cannot
signal without an item, the counter is bounded by `N` (the capacity
IS the backpressure), and `recv` returns the element type with its
declared range intact, feeding the ordinary proofs.

Channels mirror `Lock`'s discipline: only a global, never copied,
never a parameter, field, or element; `send` and `recv` are the whole
interface (no `len`, no iteration — any peek would race). They
synchronize themselves, so they are exempt from the shared-global
lock rule and need no `with`; being internally locked, they work from
the first instruction of every thread — no startup handshake. Two
static rules keep the story provable:

- **Both sides must exist.** Some thread must send and some thread
  must (transitively) receive — a counted thread's instances count
  separately. A channel with one side missing waits forever: compile
  error.
- **Never block while holding a lock.** `send`/`recv` while any lock
  is held — lexically or through any call chain — is a compile error:
  a blocked holder would keep every signaler out of the lock. This
  closes the lock/channel deadlock the same way declaration order
  closes the lock/lock one.

The checker also explores all channel interleavings for closed protocols
whose communication order is independent of data. It models queue capacity,
counted threads, finite constant-count loops, procedure calls, and repeating
thread loops. A reachable state with unfinished threads blocked on empty or
full channels is a compile error. This catches receive-before-send cycles,
send cycles that fill their buffers, and mismatched send/receive counts.

Data-dependent communication, foreign calls, and analyses exceeding the
compiler's state or trace limits are reported as `not proven`. Acceptance
in those cases does not imply channel progress. Reports on every backend
state the result; even a completed protocol analysis assumes runnable
threads eventually execute and establishes no wall-clock deadline.

Foreign routines have unknown blocking behavior. Calling one while a Nifty
lock is held, including through a helper routine, is rejected. Move the
foreign call outside the lock and copy the required state while protected.
This restriction does not make allocator or output latency bounded.

## Evaluation order

**Strictly left to right, as written — effects included.** Whenever a
statement contains an effectful call (a proc call or a container
mutation), the compiler lowers it to temporaries in source order: reads
are captured at the moment the program text reaches them, effectful
calls become their own sequence points, and `and`/`or` keep their
short-circuit via branches. So `arr[g] = bump()` indexes with the value
`g` had *before* `bump` ran, `a() + b()` calls `a` first, and
`s.pop() - s.pop()` pops left then right — one exact meaning each, at
zero runtime cost (the C optimizer erases the temporaries). The
checker's fact tracking follows the same order, so proofs and execution
always agree.

Condition side effects are tracked precisely: the first `if` condition
always runs and its effects persist into every branch and the code
after; `elif` conditions and `and`/`or` right sides may only invalidate
facts (their calls' write-effects are forgotten conservatively). A
container mutation may only appear where it runs exactly once: not in
`while` conditions (re-run every iteration), not in `elif` conditions or
`and`/`or` right sides (may be skipped). The first condition of an `if`
is fine — `if q.push(x):` — and multiple mutations in one statement are
fine: the order is defined.

## Static proofs

Nifty proves direct access and arithmetic safety at compile time instead
of inserting checks that trap. What cannot be proven does not compile,
and the user adds a test the prover can see. Explicit fallible operations
such as growable allocation and optional `get` perform runtime checks and
return an ordinary result.

The engine is interval analysis: every int expression carries a proven
`[lo, hi]` range (plus a nonzero bit, since an interval cannot express
"anything but zero"), and a second kind of fact — **predicates** — for
containment (`m@k`), presence (`r@ok`), and dynamic index/length relations.

**Where facts come from:**

- literals and consts: `4` is `[4, 4]`;
- declared range types: reading `var head: 0 ..< QueueSize` gives
  `[0, QueueSize-1]` anywhere, even across threads — the range is an
  invariant every write must prove;
- `for i in a ..< b:` — the loop variable is `[a.lo, b.hi - 1]`;
- flow tests: `if i < 5:` clamps the then-branch, the else branch gets
  the negation, `elif` chains accumulate negations, guards
  (`if x > 100: return`) clamp everything after, `and` is
  short-circuit-aware, and branches rejoin by interval hull (predicates
  join all-or-nothing: kept only if proven on every path) — so clamping
  works:

  ```nim
  var nx = pos + vel        # may be out of range
  if nx > 1000: nx = 1000   # after the if: proven <= 1000
  ```

- container tests: `if s.len < N:`, `if m.contains(k):`, `if r.ok:`;
- dynamic bounds tests: `if i >= 0 and i < s.len:` prove a direct index
  until either the index or the owning container changes. A loop over a
  stable `0 ..< s.len` range supplies the same relationship;
- arithmetic: conservative bounds combine through `+ - * / %`; an
  unrepresentable intermediate bound cannot establish a narrower range.

- range tests: `if n in 0 .. 9:` (also `..<`, `Slot`, and `notin`) proves
  exactly what `n >= 0 and n <= 9` does, evaluating each part once;
- range builtins, below.

**Range builtins** need no import, work in a `func`, and evaluate every
argument once, left to right. A visible declaration with the same name
replaces the builtin completely, whatever its parameters are.

| Call | Int result |
| --- | --- |
| `min(a, b)`, `max(a, b)` | the interval minimum or maximum |
| `clamp(x, lo, hi)`, `clamp(x, lo .. hi)`, `clamp(x, Slot)` | `min(max(x, lo), hi)` |
| `abs(x)` | needs a proof that `x` is not the smallest int64 |
| `wrap(x, size)` | floor modulo, `0 .. size - 1`; needs a proof that `size > 0` |

```nim
let slot: 0 .. 9 = clamp(n, 0, 9)            # any int n
timer = max(timer - dt, 0)                   # fits timer: 0 .. 6000
let last = min(i, xs.len - 1)                # xs[last] needs only last >= 0
```

`clamp` is total: if a runtime `lo` is above `hi`, the result is `hi`, and
its proven range allows for that. Bounds that are always reversed are an
error. `min`, `max`, `clamp` and `abs` also take floats of one width: a NaN
argument loses to the other one (so `clamp(nan, lo, hi)` is `lo`), equal
values give the first argument, and `abs(-0.0)` is `0.0`.

**What invalidates a fact:** assigning something wider, passing the
variable as a `var` argument, using it as a `with` target, mutating it
through a method, calling a routine that may write it (including a
`with` block's `start`/`end`), releasing the lock that protected it, or
entering a loop whose body modifies it (the loop condition re-proves
what it can on every entry). A write reaches its own place, everything
inside it, and every index that may be equal; the containers around it and
their lengths keep their facts. Ordinary `var` parameters conservatively use
their declared ranges rather than carrying flow facts. Exclusive borrows
of owned storage support the facts needed for growable access. Aliasing
itself is restricted: a whole global
cannot be passed as a `var` argument to a routine that also touches that global
directly. One element or field of it can, when its type has no unions or
owned storage and the routine never changes the length of a sequence the
element lives in. The routine is then checked knowing both names, so a write
through either drops the facts of the other.
All mutable parameters reject overlapping borrows, including aliases
introduced by argument evaluation. For owned storage, this also prevents
accessing an element while another argument reallocates its container.

**Accumulator induction** — the one loop exception: in any loop with a
proven trip bound, a local updated *only* as `v += e` / `v -= e`
(with `e` independent of `v`, outside nested loops) keeps a widened
fact: its entry value plus `tripCount ×` the per-iteration delta,
clamped to its declared range. So this proves with zero annotations:

```nim
var sum = 0
for i in 0 ..< 5:
  sum += i     # proven: sum stays within 0 .. 20
echo sum
```

The widened fact survives the loop. Accumulators inside `loop` (infinite
by design) still need a guard — there is no trip count to widen by.

**Globals and threads.** The checker computes, from the static call
graph, which threads touch each global:

- **Thread-owned** (accessed by at most one thread): proven exactly like
  a local — tests refine it, stores update it.
- **Shared** (accessed by two or more threads, written by at least one):
  every access — *reads too*, since an unlocked read can be torn or
  disagree with the next one — must be inside `with` blocks holding one
  common lock, which the checker infers from the access sites. Inside
  the lock block the global proves like a local (no other thread can
  slip in); the facts die when the lock is released. Outside the lock
  the global cannot be touched at all. Programs are data-race-free by
  construction.

```nim
with queueLock:
  if count < QueueSize:
    queue[tail] = v
    count += 1   # proven: count is ours while we hold the lock
```

### The proof obligations

1. **Division**: every `/` and `%` divisor must be proven nonzero
   (`if b != 0:`, `b > 0`, a positive range type). The `int64.min / -1`
   case must also be excluded.
2. **Indexing**: every `a[i]` must prove `i` inside the valid range —
   `0 ..< N` for arrays, `0 ..< len` (the live part) for seq/string. A
   provably-bad index (`a[6]` on `array[5, T]`) is reported as always
   out of bounds; an unprovable one demands a test. `for` loops prove
   for free; ranged index variables make even cross-thread indexing
   check-free.
3. **Overflow**: every `+ - * /` (and unary `-`) must prove its result
   fits int64. Full-range `int + int` does not compile — narrow a range
   or guard first. Ranges cannot silently wrap.
4. **Termination**: every `while` must be provably bounded — proven
   progress or an explicit `max` cap. `loop` at the top of a thread is the only
   infinite control flow in the language.
5. **Containment / presence**: `m[k]` requires proven containment;
   using a `T?` requires proven presence; `pop` requires proven
   nonempty; bounded `add` requires proven room (or use the
   `bool`-returning `push`/`put`). Growable `add` instead returns a
   `bool` allocation result.

Stores complete the system: assigning to (or initializing, returning
into, or passing as an argument for) a ranged location must prove the
value fits its declared range. `var` parameters require the exact same
range on both sides, since writes flow both ways.

**The payoff:** proven direct indexing and arithmetic compile without
bounds, division, or overflow checks. `queue[tail]` compiles to
`g_queue[g_tail]`. Growable helpers check sizes and allocation failure,
and optional accessors check membership, without trap-and-exit paths.

## Big locals: per-thread arenas

Locals larger than 256 bytes do not live on the C stack — they live on a
**per-thread arena**: a global byte array sized to that thread's proven
worst-case call path (the no-recursion DAG walk), bumped by a constant
on entry to each frame-owning routine and restored on every return. The
bump pointer is one thread-local; every offset is a compile-time
constant; and since capacity equals the proof, **arena overflow is
impossible** — no check, no trap. The C stack carries only scalars and
small frames, safely inside any OS default (macOS pthreads: 512 KB).

Consequences: declare 10 MB of scratch arrays in a proc freely —
allocation is a pointer bump, deallocation is the return; successive
calls reuse the same bytes (different types in the same place is fine —
zero-init at declaration means stale bytes are never observable, and
there are no pointers to alias them); untouched arena pages cost address
space, not RAM. Returns of big values never touch the C stack either —
they compile to destination passing (see Routines). Big *by-value
object parameters* and big foreach element copies still use the C
stack — keep those small or pass by `var`. The report prints both
numbers.

Growable owners do not reserve their payload in these arenas. Their fixed
descriptors contribute to local storage, while heap payloads are tracked
separately in the report. Aggregates with owned fields can themselves use
the arena; their owned payloads are still destroyed before that storage is
reused.

## Compilation model

The C backend compiles one module to one portable C file (C99 + pthreads).
Native backends lower the same checked module into typed IR and machine code,
with the same ownership, borrowing, and allocation-failure rules.
Checking produces a backend-independent semantic plan with binding identities,
value and borrow modes, lock proofs, and ordered destruction lists for normal
scope exit, return, break, and program exit. Return expressions are evaluated
before their destruction list runs. Generators consume this plan; type,
borrow, range, and other source-language checks finish before backend entry.
Backend validation checks generated IR, target layouts, and serialized images.
The C mapping is:

| nifty                  | C                                          |
| ---------------------- | ------------------------------------------ |
| global `var`           | `static` global, with an initializer if it has a starting value |
| int `const`            | `static const int64_t`                     |
| other `const`          | a literal at each use, or a `static` table |
| `func` / `proc`        | `static` function                          |
| `thread foo`           | `static void *t_foo(void*)` + `pthread_create`/`join` in generated `main` |
| `object Name =`        | `typedef struct`                           |
| seq/string/set/queue/table | `typedef struct` + tiny `static` op functions per instantiated type |
| growable seq/string | length, capacity, and data pointer; checked allocation helpers |
| `T?`                   | `struct { T m_val; bool m_ok; }` (niche packing planned) |
| `with` on a `Lock`     | `pthread_mutex_t` lock–unlock pair         |
| `with` on other types  | `start(x)` / `end(x)` calls around the block |
| `a[i]`                 | bare C indexing (proven safe, no checks)   |
| `/`, `%`               | bare C `/` and `%` (proven safe, no checks) |
| `lo .. hi` range types | `int64_t` (ranges exist only at compile time) |
| big locals (> 256 B)   | typed pointers into the per-thread arena   |
| effectful statements   | temporaries in source order (defined evaluation) |
| `var` param (scalar/struct) | pointer parameter                     |
| array param            | decayed pointer, `const` in C unless `var` |
| owner-containing param | borrowed descriptor/aggregate; no ownership copy |
| owner scope exit       | recursive cleanup calls, including normal return/break paths |

Because declare-before-use is required in nifty, the generated C needs
no forward prototypes — definitions appear in call order. The host
compiles; the target only executes. The runtime is libc + pthreads —
growable allocation helpers return failure rather than calling trap helpers.

## The undefined-behavior ledger

C is the compilation target, and C's undefined behavior is a contract:
"the compiler may assume X never happens." A language suffers when its
semantics *need* X to happen; nifty instead **proves** X never happens,
so every assumption C's optimizer makes is a theorem we already hold.
The ledger, clause by clause:

| C undefined behavior | Discharged by |
| --- | --- |
| signed overflow | the overflow proofs |
| division by zero, `INT64_MIN / -1` | the division proofs (both cases) |
| out-of-bounds access | the index proofs |
| unsequenced side effects | strict left-to-right lowering |
| integer promotion traps | operands cast-widened to int64 |
| uninitialized reads | zero or a declared starting value everywhere |
| null / dangling pointers | checked allocation, scoped ownership, and nonescaping borrows |
| data races (C11) | the ownership and lock proofs; mutexes are the barriers |
| float-to-int overflow / NaN casts | the saturating `ni_ftoi`, the only cast emitted |
| strict aliasing at the arena | compiled with `-fno-strict-aliasing` (the kernel's choice) |
| FP contraction nondeterminism | compiled with `-ffp-contract=off` |
| effect-free infinite loops assumed to terminate | `while` is proven terminating; `loop` bodies have effects |
| mismatched extern prototypes | the binary FFI's explicit trust boundary — the one asterisk |

Alternatives considered: LLVM IR does not remove undefined behavior
(it has more, explicitly - poison, undef, nsw/nuw); C keeps the three
things nifty needs - a compiler for every microcontroller ever made, a
single readable auditable output file, and cc everywhere.

## The report

`nifty report file.nifty` prints the program's resource footprint, separating
statically known storage from runtime-dependent payloads and work:

- **globals** — byte-exact static storage per global (C layout, with
  struct padding), plus the lock count. Growable descriptors are included;
  their heap payloads are not part of this static byte count.
- **stack** — worst case per thread: the call DAG's deepest chain of
  frames, printed with the chain (`consumer -> tryPop`). Small by
  construction: big locals are on the arena. This language-level estimate
  excludes allocator and runtime-helper frames.
- **arena** — exact bytes per thread for big locals, allocated up front;
  overflow impossible because the allocation equals the proof.
- **ops** — worst-case abstract operation count per thread pass, from
  the proven loop trip bounds. Container ops priced honestly:
  sparse-table searches ⌈log₂N⌉, table writes and string appends N.
  Runtime-sized work and allocation are reported as runtime-dependent,
  including through calls, rather than assigned a false constant bound.
  Allocator latency is not a statically proven time bound.
- **heap** — the `heap (runtime-sized; separate from static storage)`
  section lists owners and their lifetimes. Payload and spare-capacity
  storage have no static upper bound in this mode. A payload byte count
  would not include allocator metadata, fragmentation, or temporary
  growth/copy peaks, so static totals must not
  be read as an exact process-memory bound for a growable program.

## Grammar (v0, informal)

```
program     = { importDecl } module
importDecl  = "import" (modulePath | STRING) ["as" ident] NL
modulePath  = ident { "/" ident }
module      = { constDecl | globalDecl | typeDecl | aliasDecl | objectDecl
              | enumDecl | routineDecl | externDecl | exportDecl | whenDecl | shaderDecl }
typeDecl    = "type" ident "=" ("opaque" | type { "or" type }) NL
aliasDecl   = ident "=" symbolPath NL
exportDecl  = "export" symbolPath { "," symbolPath } NL
symbolPath  = ident { "." ident }
constDecl   = "const" ident [":" type] "=" constExpr NL
globalDecl  = "var" ident ":" type ["=" constExpr] NL
objectDecl  = "object" ident [ "[" "$" ident { "," "$" ident } "]" ] "=" NL
              INDENT ("discard" NL | { fieldDecl }) DEDENT
enumDecl    = "enum" ident "=" NL INDENT { ident NL } DEDENT
fieldDecl   = ident { "," ident } ":" type NL
routineDecl = ("func" | "proc" | "thread" [count]) ident "(" [params] ")" [":" type] "=" body
count       = int | constIdent
params      = param { "," param } [","]
param       = ident { "," ident } ":" ["var"] type ["boundedBy" (ident | int)]
externDecl  = "extern" STRING ":" NL INDENT { externProc } DEDENT
externProc  = "proc" ident [STRING] "(" [params] ")" [":" type] NL
whenDecl    = "when" whenCond ":" block { "elif" whenCond ":" block } ["else" ":" block]
whenCond    = "defined" "(" ident ")" | "true" | "false" | "not" whenCond
            | whenCond ("and" | "or") whenCond | "(" whenCond ")"
type        = baseType ["?"]
baseType    = "int" | "bool" | "char" | "Lock" | "cstring"
            | "int8" | "uint8" | "int16" | "uint16" | "int32" | "uint32"
            | "int64" | "uint64" | "float32" | "float64"
            | "array" "[" (size | enumName) "," type "]"
            | "seq" "[" [size ","] type "]"
            | "queue" "[" size "," type "]"
            | "channel" "[" size "," type "]"
            | "string" ["[" size "]"]
            | "set" "[" type "]"
            | "table" "[" rangeType "," type "]"
            | "table" "[" size "," type "," type "]"
            | typeName | genericName "[" (type | size) { "," (type | size) } "]"
            | rangeType | "(" rangeType ")" | "$" ident
rangeType   = constExpr (".." | "..<") constExpr
size        = constExpr | "$" ident
body        = simpleStmts NL | NL INDENT { stmt } DEDENT
stmt        = simpleStmts NL | ifStmt | caseStmt | whileStmt | forStmt | loopStmt
            | blockStmt | withStmt | whenStmt
simpleStmts = simpleStmt { ";" simpleStmt } [";"]
ifStmt      = "if" expr ":" body { "elif" expr ":" body } ["else" ":" body]
caseStmt    = "case" expr NL { "of" labels ":" body } ["else" ":" body]
labels      = label { "," label }
label       = constExpr [(".." | "..<") constExpr]
whileStmt   = "while" expr ["max" expr] ":" body ["else" ":" body]   (else only with max)
forStmt     = "for" forNames "in"
              (expr (".." | "..<" | "downto") expr | expr) ":" body
forNames    = ["var"] ident | ident "," ["var"] ident
loopStmt    = "loop" ":" body
blockStmt   = "block" ":" body
withStmt    = "with" ident ":" body
simpleStmt  = varDecl | borrowDecl | constDecl | assign | callStmt | commandStmt
            | "return" [expr] | "break" | "continue"
            | "echo" expr { "," expr } | "discard" expr
varDecl     = ("var" | "let") ident [":" type] ["=" expr]
borrowDecl  = "var" ident "=" "var" expr | "let" ident "=" "let" expr
assign      = expr ("=" | "+=" | "-=" | "*=" | "/=" | "%=") expr
commandStmt = ident expr { "," expr }   (next token is a name or a literal)
expr        = orExpr; precedence, loosest first:
              or, and, not, (== != < <= > >= in notin), bitor, bitxor, bitand,
              (+ -), (* / % shl shr), unary (- bitnot), postfix
              (comparisons do not chain)
postfix     = atom { "[" expr "]" | "." ident | "." ident "(" [args] ")" | "(" [args] ")" }
args        = arg { "," arg } [","]
arg         = [ident ":"] expr          (a name selects a field or parameter)
atom        = int | float | char | string | "true" | "false" | "none" | ident
            | "(" expr ")" | "[" expr { "," expr } [","] "]"
            | genericName "[" (type | size) { "," (type | size) } "]"
            | "case" expr { "of" labels ":" expr } ["else" ":" expr]
            | "if" expr ":" expr { "elif" expr ":" expr } "else" ":" expr
```

Comments run from `#` to end of line. Indentation is spaces only. A line
continues inside brackets and behind a binary operator or a comma. See
[shaders.md](docs/shaders.md) for `shader` and `shaderlib` blocks.

## v0 implementation status

Implemented: `const` values and tables; `var` globals with starting
values; range, enum, object, union, opaque, and optional types, which may be used before their declaration; the containers
(`array`, `seq`, `string`, `set`, `queue`, dense and sorted-sparse `table`)
with their proof contracts; `func`/`proc`/`thread` with the full rights table;
no-recursion; `if`/`while max`/`for`/`for-in`/`loop`/`with` (Lock and
start/end protocol), `break`/`continue`, `if` expressions, and `when`; the five proof-obligation families (division,
indexing, overflow, termination, containment/presence) on one interval-
and-predicate engine; thread ownership and lock inference (data-race
freedom); defined left-to-right evaluation with effects; accumulator
induction; per-thread arenas for big locals; whole-array/container
copies of non-owning values with element-range fit proofs; ownership
transfer by return, and owned values inside optionals, objects, and unions; strategic
`var`/`let` (unmodified `var` is an error); any-size returns via
destination passing; generic routines and objects via `$` substitution variables
(splice-per-instantiation, proven per binding, `$T.lo`/`$T.hi`, computed
return ranges);
smallest-scope enforcement (unused names, one-thread/scratch globals,
narrowable locals) and `block:` with sibling-block arena overlay;
lock order (deadlock freedom, lexical + cross-call), pointless-lock
errors, and the report's locks section; hardware types (sized ints
with real storage widths, char, IEEE float32/float64 sealed off from
the proofs, saturating .toInt); binary FFI (extern "lib" blocks,
symbol aliases, proven arguments / untrusted returns, string buffers
with setLen, link flags);
`echo`/`discard`; counted threads (`thread 4 worker()` — per-instance
arenas, instance-aware sharing and scope rules, `x4` report lines);
channels (`channel[N, T]` with blocking `send`/`recv` on embedded
condvars; both-sides and no-block-under-lock proofs);
uniform call syntax, command statements, overloading by the kinds of the
first two parameters, and arithmetic operators on objects; portable
bit-exact float maths;
C output with check-free proven indexing and arithmetic; growable `string`
and `seq[T]` with checked allocation, caller-owned growth, exclusive mutable
borrowing, and recursive scope cleanup; generated `main` with thread
spawn/join and global owner cleanup;
`nifty report` (globals / stack / arena / ops / dynamic heap); imports with
per-file namespaces and cycle rejection; several errors per compilation, each
with its file, line, and column; native ARM64, AMD64, and WASM64 backends and
an IR interpreter; embedding in Nim; gold-master test suite.

Not yet implemented: generic `set`/`table` patterns, `index` types, absence
reasons (`T ? codeRange` with a provable `.error` — `none` is deliberately
mute), a `Result`-returning `table.get` (needs absence reasons;
`get(k, fallback)` and proven `m[k]` cover today), tail-call recursion,
automatic int width from ranges (named hardware types size storage today; bare
ranges are still 8 bytes), `fixed[lo .. hi, step]`, volatile registers and interrupt handlers,
optional niche packing, shared ownership, and owned values inside queues,
tables, or channels.
