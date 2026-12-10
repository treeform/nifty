# Compiler & Language Friction Log (for Human Review)

Friction points observed while porting Project Euler (`examples/euler/`) and Advent-of-Code-style (`examples/advent/`) examples to Nifty. None of these caused backend or miscompilation bugs; all are checker or syntax ergonomics items for design review.

1. **`for amt in coin .. Target:` does not record `amt >= coin` (`amt - coin >= 0`)**
   - Observed in: `examples/euler/p031_coin_sums.nifty`
   - Inside `for amt in coin .. Target:`, indexing `ways[amt - coin]` fails (`index is -199 .. 199`) because the `for` loop does not attach the relational `@diff@` fact `amt >= coin`, forcing a redundant `if amt >= coin:` guard.

2. **`while i < s.len:` does not tighten `i.hi` to `s.len.hi - 1`**
   - Observed in: `examples/advent/day07_expression_eval.nifty`
   - When `expr: string[64]` and `i: 0 .. 64`, `while i < expr.len:` records the index predicate `expr@index@i` (allowing `expr[i]`), but does not narrow `i.hi` to `63`, so `i = i + 1` fails (`cannot prove value (1 .. 65) fits 0 .. 64`) and requires an extra `if i < 64:` guard.

3. **Element assignment `seq[j] = v` invalidates `seq.len` and `i < seq.len` inside `for i in 1 ..< seq.len:`**
   - Observed in: `examples/advent/day02_interval_merge.nifty`
   - In-place sorting (`spans[j] = prev` inside `for i in 1 ..< spans.len:`) marks `spans` as modified in `collectAssigned`, clearing `spans.len` and `spans@index@i` even though element replacement cannot change `.len`, forcing redundant `if i < spans.len:` / `if j < spans.len:` guards.

4. **Short-circuit `or` does not narrow the RHS when LHS is `i == s.len`**
   - Observed in: `examples/advent/day06_word_frequency.nifty`, `examples/advent/day10_hex_grid_distance.nifty`
   - In `for i in 0 .. s.len: let sep = i == s.len or s[i] == 32`, the RHS only runs when `i != s.len` (which implies `i < s.len`), but the checker does not apply the negated LHS fact to the RHS of `or`, forcing loop duplication after `0 ..< s.len`.

5. **No conditional expression (`if cond: a else: b`)**
   - Observed in: `examples/advent/day02_interval_merge.nifty`, `examples/advent/day09_parallel_hash_search.nifty`
   - Writing `let best = if a < b: a else: b` fails with `end of line expected`, forcing a `var best = a; if b < best: best = b` pattern.

6. **Large single-thread tables (`array[100000, ...]`, `set[0 .. 200000]`) forced onto `main`'s stack**
   - Observed in: `examples/euler/p010_summation_of_primes.nifty`, `examples/euler/p014_longest_collatz.nifty`
   - `global 'memo' is only used by thread 'main'; declare it inside the thread` prevents placing large static scratch buffers in BSS/globals when only `main` uses them. (Worked fine for 800 KB here, but could overflow smaller thread stacks for multi-megabyte tables.)

7. **Two-variable comparisons (`cur < target`) do not narrow endpoint bounds (`cur.hi <= target.hi - 1`)**
   - Observed in: `examples/advent/day15_rope_bridge.nifty` (same root cause as #2)
   - With `cur, target: 0 .. 63`, `if cur < target: return cur + 1` fails (`1 .. 64` doesn't fit `0 .. 63`) because `addCondFacts` records `target - cur >= 1` (`@diff@`) without propagating `cur.hi = min(cur.hi, target.hi - 1)` and `target.lo = max(target.lo, cur.lo + 1)`.

8. **Multiplication overflow guard (`if a <= MAX / b: a = a * b`) is not proven**
   - Observed in: `examples/euler/p012_triangular_number.nifty`
   - Analogous to `a <= MAX - b` for `+`, checking `total <= 10000 / mult` does not prove `total * mult <= 10000`, forcing `let prod = total * mult; if prod <= 10000: total = prod`.

9. **No array literal syntax (`[1, 2, 3]`) or `;` statement separator**
   - Observed in: `examples/euler/p018_maximum_path_sum.nifty`, `examples/rosetta/numeric/discrete_fourier.nifty`, `examples/rosetta/data_structures/generic_array_stats.nifty`
   - Initializing fixed lookup tables (trig tables, DP triangles, test vectors) requires one assignment line per element or a string-parsing helper.

10. **`bitor` upper bound rounds up to the next `2^k - 1` even when operands are disjoint**
    - Observed in: `examples/advent/day12_packet_parser.nifty`
    - `(value shl 4) bitor grp` with `value <= 62500000` (`value shl 4 <= 1000000000`) gets upper bound `bitMask(1000000000) = 1073741823`, slightly exceeding a decimal range bound like `0 .. 1000000000`.

11. **Chaining fallible `.add()` / `.addByte()` calls in `if not a.add(x) or not a.add(y):` is rejected**
    - Observed in: `examples/advent/day18_owned_records.nifty`
    - Mutating methods are disallowed on the RHS of short-circuit `or`/`and` (`this position may not run exactly once`), requiring separate `if not a.add(...): return none` blocks for each insertion.

12. **No `swap(a, b)` builtin for in-place element swaps**
    - Observed in: `examples/rosetta/algorithms/dutch_national_flag.nifty` (and sorting examples)
    - Swapping two array/seq elements always requires a 3-line `tmp` dance.
