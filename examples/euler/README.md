# Project Euler Examples in Nifty

260 classic [Project Euler](https://projecteuler.net/) problems written in idiomatic Nifty with compile-time overflow proofs, bounded loops, array literals, and bitset sieves.

## Running

```sh
nim r --hints:off examples/euler/run_all.nim --backend:c
nim r --hints:off examples/euler/run_all.nim --backend:arm64
nim r --hints:off examples/euler/run_all.nim --backend:wasm64
nim r --hints:off examples/euler/run_all.nim --backend:interp
```

## Problems

- `p001_multiples.nifty` — Multiples of 3 or 5 (`233168`)
- `p002_even_fibonacci.nifty` — Even Fibonacci numbers (`4613732`)
- `p003_largest_prime_factor.nifty` — Largest prime factor of 600851475143 (`6857`)
- `p004_largest_palindrome_product.nifty` — Largest palindrome product of two 3-digit numbers (`906609`)
- `p005_smallest_multiple.nifty` — Smallest multiple of 1..20 (`232792560`)
- `p009_pythagorean_triplet.nifty` — Special Pythagorean triplet (`31875000`)
- `p010_summation_of_primes.nifty` — Summation of primes below 200,000 via `set[0 .. 200000]` (`1709600813`)
- `p014_longest_collatz.nifty` — Memoized longest Collatz chain under 100,000 (`77031`, len `351`)
- `p015_lattice_paths.nifty` — 20x20 grid lattice paths DP (`137846528820`)
- `p016_power_digit_sum.nifty` — Sum of digits of 2^1000 (`1366`)
- `p028_spiral_diagonals.nifty` — 1001x1001 number spiral diagonals (`669171001`)
- `p031_coin_sums.nifty` — Coin change ways to make 200p (`73682`)
