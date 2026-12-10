# Rosetta Code in Nifty

Curated [Rosetta Code](https://rosettacode.org/) tasks ported to Nifty and organized by Rosetta Code category.

Every program is self-contained, compiles with full static range, bounds, divisor, ownership, and termination checks, and leaves no build artifacts when run through `run_all.nim`.

## Ported categories

| Category | Examples | Nifty features highlighted |
| --- | --- | --- |
| [`arithmetic/`](arithmetic/) | `fizzbuzz`, `gcd_lcm`, `fibonacci`, `sieve_of_eratosthenes`, `prime_decomposition`, `collatz`, `factorial` | Integer range proofs, nonzero-divisor proofs, `set[lo .. hi]`, `while ... max N` |
| [`sorting/`](sorting/) | `bubble_sort`, `insertion_sort`, `quicksort`, `merge_sort`, `heapsort` | Generic `array[$N, $T]`, iterative quicksort/mergesort (no recursion), proven indices |
| [`searching/`](searching/) | `binary_search`, `quickselect` | Flow-typed optional `T?` indices, bounded partitions |
| [`strings/`](strings/) | `palindrome`, `caesar_cipher`, `run_length_encoding`, `levenshtein_distance`, `knuth_morris_pratt` | Bounded `string[N]`, growable `string` with fallible appends, byte ranges |
| [`data_structures/`](data_structures/) | `stack_and_queue`, `binary_heap`, `disjoint_set`, `hash_table`, `rpn_evaluator` | `seq[N, T]`, `queue[N, T]`, `T?`, tagged unions with `type()` narrowing |
| [`graphs/`](graphs/) | `bfs_dfs`, `dijkstra`, `topological_sort` | Bitset adjacency & visited sets, optional distances, iterative traversal |
| [`algorithms/`](algorithms/) | `knapsack_01`, `towers_of_hanoi`, `n_queens`, `game_of_life`, `luhn_test` | 1D DP, iterative backtracking & frame stacks (no recursion), 2D arrays |
| [`concurrency/`](concurrency/) | `producer_consumer`, `dining_philosophers` | Multi-threaded `Lock` protection, compile-time lock-ordering (deadlock-free) |
| [`numeric/`](numeric/) | `matrix_multiplication`, `newtons_method` | Compile-time dimension checks, integer & `float64` Newton-Raphson |

## Categories intentionally omitted

Nifty is a deliberately restrictive systems language (inspired by NASA/JPL's Power of Ten), so Rosetta Code categories that conflict with its design are not ported:

- **Object-oriented programming** (classes, inheritance, virtual dispatch, mixins) — Nifty uses plain value `object` structs and closed tagged unions (`type U = A or B`).
- **Reflection, metaprogramming & `eval`** — Nifty has no runtime reflection, dynamic code loading, or textual macros (only checked generics).
- **Exceptions & `goto`** — Nifty uses flow-typed optionals (`T?`) and explicit boolean error returns.
- **Unbounded recursion** — Nifty forbids recursion so call-stack usage is statically bounded; recursive Rosetta tasks (Quicksort, Merge sort, DFS, Towers of Hanoi, N-Queens) are ported iteratively with explicit stacks.
- **Arbitrary-precision arithmetic (BigInts)** — Nifty integers are fixed-width with compile-time range bounds.
- **GUI, Web, Audio & OS-specific frameworks** — Out of scope for pure-language examples.

## Running all examples

From the repository root:

```sh
nim r examples/rosetta/run_all.nim
nim r examples/rosetta/run_all.nim --backend:arm64
nim r examples/rosetta/run_all.nim --backend:interp
```
