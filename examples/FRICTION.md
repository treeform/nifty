# Compiler & Language Friction Log (for Human Review)

Friction points observed while porting Project Euler (`examples/euler/`) and Advent-of-Code-style (`examples/advent/`) examples to Nifty. None of these caused backend or miscompilation bugs; all are checker or syntax ergonomics items for design review.

1. **`for amt in coin .. Target:` does not record `amt >= coin` (`amt - coin >= 0`)**
   - Observed in: `examples/euler/p031_coin_sums.nifty`
   - Inside `for amt in coin .. Target:`, indexing `ways[amt - coin]` fails (`index is -199 .. 199`) because the `for` loop does not attach the relational `@diff@` fact `amt >= coin`, forcing a redundant `if amt >= coin:` guard.

2. ~~**`while i < s.len:` does not tighten `i.hi` to `s.len.hi - 1`**~~ *(FIXED: two-variable endpoint bound propagation in `addCondFacts`)*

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

7. ~~**Two-variable comparisons (`cur < target`) do not narrow endpoint bounds (`cur.hi <= target.hi - 1`)**~~ *(FIXED: two-variable endpoint bound propagation in `addCondFacts`)*

8. **Multiplication overflow guard (`if a <= MAX / b: a = a * b`) is not proven**
   - Observed in: `examples/euler/p012_triangular_number.nifty`
   - Analogous to `a <= MAX - b` for `+`, checking `total <= 10000 / mult` does not prove `total * mult <= 10000`, forcing `let prod = total * mult; if prod <= 10000: total = prod`.

9. **No `;` statement separator** *(array literal syntax `[e0, e1, ...]` is now implemented!)*
   - Observed in: `examples/euler/p018_maximum_path_sum.nifty`, `examples/rosetta/numeric/discrete_fourier.nifty`
   - Statements are strictly one per line.

10. **`bitor` upper bound rounds up to the next `2^k - 1` even when operands are disjoint**
    - Observed in: `examples/advent/day12_packet_parser.nifty`
    - `(value shl 4) bitor grp` with `value <= 62500000` (`value shl 4 <= 1000000000`) gets upper bound `bitMask(1000000000) = 1073741823`, slightly exceeding a decimal range bound like `0 .. 1000000000`.

11. **Chaining fallible `.add()` / `.addByte()` calls in `if not a.add(x) or not a.add(y):` is rejected**
    - Observed in: `examples/advent/day18_owned_records.nifty`
    - Mutating methods are disallowed on the RHS of short-circuit `or`/`and` (`this position may not run exactly once`), requiring separate `if not a.add(...): return none` blocks for each insertion.

12. ~~**No `swap(a, b)` builtin for in-place element swaps**~~ *(FIXED: `swap(a, b)` builtin implemented across all backends)*

13. **No countdown / reverse `for` loop (`countdown(hi, lo)`)**
    - Observed in: `examples/euler/p013_large_sum.nifty`, `examples/euler/p018_maximum_path_sum.nifty`, `examples/rosetta/algorithms/fisher_yates_shuffle.nifty`, `examples/rosetta/numeric/horner_polynomial.nifty`
    - Reverse iteration requires a manual `var i = N - 1; while true max N: ...; if i == 0: break; i = i - 1` loop.

14. **No `seq.delete(idx)` for ordered removal**
    - Observed in: `examples/euler/p024_lexicographic_permutations.nifty`
    - Removing an element at index `pick` while preserving order requires a manual shift loop plus `pop()`.

15. **Binding `let m = s.len` loses the `i < s.len` index predicate in `for i in 0 ..< m:`**
    - Observed in: `examples/rosetta/strings/rabin_karp.nifty`
    - Caching `let m = pat.len` and looping `for i in 0 ..< m:` fails to prove `pat[i]` is in-bounds (`index is 0 .. 63, length is at least 0`), requiring `for i in 0 ..< pat.len:` directly.

16. **Successful `h.push(val)` / `h.add(val)` does not narrow `h.len >= 1` on the true branch**
    - Observed in: `examples/advent/day39_generic_min_heap.nifty`
    - After `if not h.push(val): return false`, `h.len - 1` still has lower bound `-1`, requiring a redundant `if h.len == 0: return false` before indexing the newly pushed tail element.

17. **Self-referential container append `s.addByte(s[idx])` loses `idx < s.len` proof**
    - Observed in: `examples/advent/day38_lz77_compress.nifty`
    - Even inside `if idx >= 0 and idx < outStr.len:`, calling `outStr.addByte(outStr[idx])` fails because the mutating method invalidates `outStr` index facts before checking its argument, requiring `let ch = outStr[idx]; outStr.addByte(ch)`.

18. **`for j in 1 .. s.len:` does not record `j - 1 < s.len` for `s[j - 1]`**
    - Observed in: `examples/advent/day43_regexp_nfa.nifty`
    - 1-based DP loops (`for i in 1 .. text.len: ... text[i - 1]`) fail to prove `i - 1 < text.len`, requiring rewriting as `for i in 0 ..< text.len: ... dp[i + 1]`.

19. **No generic `object` definitions (`object RingBuf[$N, $T] =`)**
    - Observed in: `examples/advent/day57_generic_ring_buffer.nifty`
    - Size/type parameters (`$N`, `$T`) work on `proc`/`func` over built-in containers (`array[$N, $T]`, `seq[$N, $T]`), but user-defined generic structs fail to parse (`expected '='`), forcing callers to pass fields (e.g. `buf`, `head`, `count`) as separate parameters.

20. **Generic size `$N` cannot appear in parameter range types (`0 ..< $N`, `0 .. $N`)**
    - Observed in: `examples/advent/day57_generic_ring_buffer.nifty`
    - Declaring `proc ringPush(buf: var array[$N, $T], head: 0 ..< $N, count: var 0 .. $N, ...)` fails to parse (`expression expected`), forcing wider concrete range types plus redundant `if head >= $N:` guards inside the proc.

21. **Integer literals do not unify with bounded range `$T` in generic calls**
    - Observed in: `examples/advent/day57_generic_ring_buffer.nifty`
    - Calling `ringPush(ibuf, ihead, icount, 10)` where `ibuf: array[4, 0 .. 100]` fails with `generic 'ringPush': $T is bound to both 0 .. 100 and int` because the literal `10` binds `$T` to `int` rather than checking if `10` fits the `0 .. 100` bound from `ibuf`.

22. **`for x in [1, 2, 3]:` cannot iterate directly over an array literal**
    - Observed in: `examples/advent/day63_set_algebra.nifty`
    - Iterating directly over an array literal (`for p in [0, 1, 2, 3]:`) fails with `iterate a container through a variable path`, requiring binding it to a temporary `let` variable first.

23. **Lower-bound subtraction guard `if acc >= MIN + term:` does not prove `acc - term >= MIN`**
    - Observed in: `examples/euler/p073_counting_fractions_in_a_range.nifty`, `examples/euler/p078_coin_partitions.nifty`
    - While `if acc <= MAX - term:` proves `acc + term <= MAX`, the symmetric subtraction form `if acc >= MIN + term:` fails to prove `acc - term >= MIN`, forcing `let next = acc - term; if next >= MIN: acc = next`.

24. **No scientific notation for float literals (`1e-12`, `1.5e6`)**
    - Observed in: `examples/rosetta/numeric/secant_method.nifty`
    - Writing `1e-12` fails to parse (`expected ':'`) because the lexer does not recognize exponent syntax on numeric literals, requiring decimal expansion (`0.000000000001`).

25. **`for i in 0 ..< s.len - 1:` does not prove `i < s.len`**
    - Observed in: `examples/rosetta/strings/boyer_moore_horspool.nifty`
    - While `for i in 0 ..< s.len:` proves `s[i]` is in-bounds, subtracting 1 from the upper bound (`0 ..< pat.len - 1`) loses the `pat@index@i` predicate, requiring a redundant `if i < pat.len:` guard inside the loop.

26. **Squaring a signed variable (`x * x`) does not prove `>= 0`**
    - Observed in: `examples/advent/day86_overloaded_math_dispatch.nifty`
    - Interval multiplication treats `x * x` for `x: -1000 .. 1000` as two independent operands (`-1000000 .. 1000000`), so `return x * x + y * y` fails to fit a non-negative return range `0 .. 2000000` without widening the return range or adding a redundant `>= 0` guard.

27. **Plain `array[N, T]` cannot be used directly as a `channel` element type**
    - Observed in: `examples/advent/day99_concurrent_histogram.nifty`
    - `var histCh: channel[4, array[8, 0 .. 100]]` is rejected (`a channel element cannot be a plain array; wrap it in an object`), requiring a single-field wrapper `object Hist = bins: array[8, 0 .. 100]`.

28. **Optional floats (`float32?`, `float64?`) are not supported**
    - Observed in: `examples/advent/day106_rpn_float_calc.nifty`
    - Declaring `func evalRpn(...): float64?` fails with `only ints, objects, unions, strings, seqs, and opaque handles can be optional`, requiring a single-field wrapper `object FloatVal = val: float64` to return `FloatVal?`.

29. **UFCS is shadowed by `builtinMethods` names (e.g. `add`) even on user-defined `object` types**
    - Observed in: `examples/advent/day120_ufcs_vec_pipeline.nifty`
    - Calling `a.add(b)` on an immutable `let a = Vec3(...)` where `func add(a: Vec3, b: Vec3): Vec3` is defined fails with `cannot mutate immutable 'a'` because `add` is in `builtinMethods` and UFCS dispatch checks `e.sval notin builtinMethods` by name alone before inspecting the receiver type.

30. **`if f.pos < s.len:` on a struct field does not prove `s[f.pos]` is in-bounds**
    - Observed in: `examples/advent/day139_aho_trie_wildcard.nifty`
    - Guarding `if f.pos < pat.len:` and indexing `pat[f.pos]` fails (`cannot prove index is below the length`), requiring binding the field to a local `let pos = f.pos; if pos < pat.len: ... pat[pos]`.

31. **Inline optional range type syntax `(lo .. hi)?` fails to parse**
    - Observed in: `examples/advent/day153_optional_chain_parser.nifty`
    - Writing `proc parseUInt(...): (0 .. 1000000)?` fails to parse (`expected ')'`), requiring a named `type UInt = 0 .. 1000000` alias before writing `UInt?`.

32. **Caching `.len` in a `let` (`let n = s.len; for i in 0 ..< n:`) loses the `i < s.len` bounds proof**
    - Observed in: `examples/euler/p060_prime_pair_sets.nifty`, `examples/euler/p068_magic_5gon_ring.nifty`
    - Binding `let n = s.len` and looping `0 ..< n` or `while i < n:` does not carry the `s@index@i` relation, requiring `s.len` directly in the loop bound or a redundant `if i < s.len:` check.

33. **Two's-complement `x bitand (-x)` lowbit idiom is rejected by `bitand`'s non-negative operand check**
    - Observed in: `examples/rosetta/data_structures/fenwick_tree.nifty`
    - For `x: 1 .. N`, `x bitand (-x)` fails (`'bitand' requires non-negative operands, got 1 .. 16 and -16 .. -1`), requiring the non-negative equivalent `x bitand (x bitxor (x - 1))`.

34. **Nested `for _ in ...:` discard loops are rejected as variable shadowing**
    - Observed in: `examples/rosetta/graphs/max_flow_dinic_mini.nifty`
    - Nesting `for _ in 0 ..< 20:` inside an outer `for _ in 0 ..< 20:` fails with `'_' is already declared (shadowing is not allowed)`, requiring distinct dummy loop names (`for augIter in ...:`).

35. **Variable-divisor multiplication guard `if a <= MAX / b:` does not prove `a * b <= MAX` or non-overflow**
    - Observed in: `examples/euler/p110_diophantine_reciprocals_ii.nifty`, `examples/euler/p240_top_dice.nifty`, `examples/euler/p329_prime_frog.nifty`
    - Unlike `if a <= MAX - b:` for addition, guarding `if a <= MAX / b:` when `b` is a runtime variable does not prove `a * b` fits `MAX` or stays within `int64`, forcing a narrower constant type bound or a shift-and-add multiplication helper.

36. **Comparing against a bounded array element (`if x < dist[i][j]:`) does not narrow `x`'s upper bound to `dist`'s element max**
    - Observed in: `examples/rosetta/graphs/floyd_warshall_path.nifty`
    - Even though `dist[i][j]` has declared range `0 .. INF`, guarding `if through < dist[i][j]:` does not prove `through <= INF` for `dist[i][j] = through`, requiring a redundant `and through <= INF`.

37. **Guarding an array element indexed by an expression (`if a[n - 1] <= K:`) does not narrow `a[n - 1]`**
    - Observed in: `examples/euler/p220_heighway_dragon.nifty`, `examples/rosetta/combinatorics/next_combination.nifty`
    - `if pow2[n - 1] <= 1000000000000000: pow2[n] = pow2[n - 1] * 2` fails because `pow2[n - 1]` is not a fact-eligible path, requiring binding `let prev = pow2[n - 1]` before the `if`.

38. **Tagged unions cannot directly include another union type (`union members must be nominal objects`)**
    - Observed in: `examples/advent/day179_union_of_unions_dispatch.nifty`
    - Writing `type Leaf = IntLeaf or StrLeaf; type Expr = Leaf or PairExpr` is rejected (`union members must be nominal objects`), requiring either flattening all variants into one union or wrapping the sub-union in a single-field `object LeafNode = leaf: Leaf`.

39. **`none` cannot be passed directly to an object constructor's optional field**
    - Observed in: `examples/advent/day198_optional_struct_field_chain.nifty`
    - Calling `Config(none, none, none)` where `Config`'s fields are optional (`1 .. 65535?`, `RetryCfg?`) fails with `none needs an optional destination`, requiring pre-declaring typed `let noPort: 1 .. 65535? = none` locals first.

40. **Index-assigning a `map` field inside an object (`m.buckets[k] = v`) is rejected**
    - Observed in: `examples/advent/day202_nested_map_in_object.nifty`
    - Writing `m.buckets[k] = v` on a dense `map` field inside a `var` struct fails with `write a map through a plain variable name`, whereas `m.buckets.put(k, v)` works on the same field.

41. **Strings (`string[N]` / `string`) do not support lexicographic `<`/`>` ordering operators**
    - Observed in: `examples/advent/day213_generic_with_swap_sort.nifty`
    - Instantiating a generic `selectionSort(xs: var array[$N, $T])` that compares `xs[j] < xs[best]` on `string[8]` fails with `'<' needs int operands, got string[8] and string[8]` (even though `==`/`!=` and sorted `map[N, string[K], V]` keys are supported).

42. **`set[lo .. hi]` has no binary set operators (`+`, `*`, `-`, `==`) or `in` membership syntax**
    - Observed in: `examples/advent/day247_set_bitset_algebra_laws.nifty`
    - Writing `a + b`, `a * b`, `a - b`, or `i in s` on `set[0 .. 63]` is rejected (`'+' needs int operands, got set[0 .. 63] and set[0 .. 63]`, `expected ':'`), requiring `.contains(i)` and manual `for x in a:` loops for union, intersection, difference, and equality.

43. **`const` declarations are only allowed at module top level, not inside `proc`/`func`/`thread` bodies**
    - Observed in: `examples/rosetta/data_structures/monotonic_queue_min.nifty`
    - Declaring `const K = 4` inside `thread main()` fails to parse (`end of line expected`), requiring either hoisting `const` to module scope or using `let` instead.

44. **`with` resource protocol hooks (`start` / `end`) cannot be overloaded across multiple resource types in one module**
    - Observed in: `examples/advent/day262_generic_with_resource_counter.nifty`
    - Declaring `proc start(g: var DepthGuard)` and `proc start(a: var AuditGuard)` in the same file fails with `duplicate name: 'start'` because `start` and `end` are excluded from overload resolution, limiting a module to at most one user-defined `with` resource type.

45. **Object constructors reject local owning `string`/`seq` arguments in non-`return` positions (`cannot copy owning field`)**
    - Observed in: `examples/advent/day309_union_json_token_stream.nifty`, `examples/advent/day311_option_binary_tree_search.nifty`
    - While `return TextMsg(s)` moves a local owned `string` into a newly constructed object, passing a local owned `string` or `seq` to a constructor inside a statement or call (`discard outToks.push(TokStr(s))`, `var tree = Bst(ns, -1)`) fails with `cannot copy owning field`, requiring default-initializing `var tok: TokStr` and populating it via `copyFrom` or mutating fields in place.
