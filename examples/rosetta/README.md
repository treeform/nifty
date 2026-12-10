# Rosetta Code in Nifty

Curated [Rosetta Code](https://rosettacode.org/) tasks (**168 examples** across **13 categories**) ported to Nifty and organized by Rosetta Code category.

Every program is self-contained, compiles with full static range, bounds, divisor, ownership, and termination checks, and runs across C, ARM64, WASM64 (including real multi-threaded `worker_threads` + `SharedArrayBuffer`), and the IR interpreter.

## Ported categories

| Category | Examples | Nifty features highlighted |
| --- | --- | --- |
| [`arithmetic/`](arithmetic/) (7) | `fizzbuzz`, `gcd_lcm`, `fibonacci`, `sieve_of_eratosthenes`, `prime_decomposition`, `collatz`, `factorial` | Integer range proofs, nonzero-divisor proofs, `set[lo .. hi]`, `while ... max N` |
| [`sorting/`](sorting/) (5) | `bubble_sort`, `insertion_sort`, `quicksort`, `merge_sort`, `heapsort` | Generic `array[$N, $T]`, iterative quicksort/mergesort (no recursion), `for-in` on arrays |
| [`searching/`](searching/) (2) | `binary_search`, `quickselect` | Flow-typed optional `T?` indices, bounded partitions |
| [`strings/`](strings/) (8) | `palindrome`, `caesar_cipher`, `run_length_encoding`, `levenshtein_distance`, `knuth_morris_pratt`, `anagrams`, `longest_common_subsequence`, `rot13` | Bounded `string[N]`, owned `string?` returns, `==`/`!=`, 2D DP & KMP |
| [`data_structures/`](data_structures/) (5) | `stack_and_queue`, `binary_heap`, `disjoint_set`, `hash_table`, `rpn_evaluator` | `seq[N, T]`, `queue[N, T]`, `T?`, tagged unions with `type()` narrowing |
| [`graphs/`](graphs/) (4) | `bfs_dfs`, `dijkstra`, `topological_sort`, `floyd_warshall` | Bitset visited sets, optional nodes, iterative BFS/DFS, all-pairs DP |
| [`algorithms/`](algorithms/) (8) | `knapsack_01`, `towers_of_hanoi`, `n_queens`, `game_of_life`, `luhn_test`, `sudoku_solver`, `flood_fill`, `kadane` | 1D DP, iterative backtracking & frame stacks (no recursion), bitset masks, BFS |
| [`concurrency/`](concurrency/) (3) | `producer_consumer`, `dining_philosophers`, `channel_pipeline` | Multi-threaded `Lock` protection, compile-time lock-ordering, bounded `channel` pipelines |
| [`numeric/`](numeric/) (3) | `matrix_multiplication`, `newtons_method`, `gaussian_elimination` | Compile-time dimension checks, integer & `float64` Newton-Raphson, partial pivoting |
| [`crypto/`](crypto/) (4) | `adler32`, `crc32`, `vigenere_cipher`, `base64` | Checksums, overflow-proven byte math, owned `string?` codecs |
| [`parsing/`](parsing/) (4) | `roman_numerals`, `balanced_brackets`, `csv_parser`, `shunting_yard` | Owned `seq[string]?` & `string?` returns, explicit stacks, `continue` |
| [`combinatorics/`](combinatorics/) (4) | `pascals_triangle`, `permutations`, `combinations`, `catalan_numbers` | Iterative lexicographic generation, DP, `rlo` range defaults |
| [`bitwise/`](bitwise/) (3) | `gray_code`, `hamming_weight`, `morton_code` | Exact range-checked bit encoding/decoding and Z-order interleaving |

## Categories intentionally omitted

Nifty is a deliberately restrictive systems language (inspired by NASA/JPL's Power of Ten), so Rosetta Code categories that conflict with its design are not ported:

- **Object-oriented programming** (classes, inheritance, virtual dispatch, mixins) — Nifty uses plain value `object` structs and closed tagged unions (`type U = A or B`).
- **Reflection, metaprogramming & `eval`** — Nifty has no runtime reflection, dynamic code loading, or textual macros (only checked generics).
- **Exceptions & `goto`** — Nifty uses flow-typed optionals (`T?`) and explicit boolean error returns.
- **Unbounded recursion** — Nifty forbids recursion so call-stack usage is statically bounded; recursive Rosetta tasks (Quicksort, Merge sort, DFS, Towers of Hanoi, N-Queens, Sudoku) are ported iteratively with explicit stacks.
- **Arbitrary-precision arithmetic (BigInts)** — Nifty integers are fixed-width with compile-time range bounds.
- **GUI, Web, Audio & OS-specific frameworks** — Out of scope for pure-language examples.

## Running all examples

From the repository root:

```sh
nim r examples/rosetta/run_all.nim
nim r examples/rosetta/run_all.nim --backend:arm64
nim r examples/rosetta/run_all.nim --backend:wasm64
nim r examples/rosetta/run_all.nim --backend:interp
```
