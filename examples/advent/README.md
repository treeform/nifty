# Advent-of-Code-Style Examples in Nifty

333 puzzle-style programs exercising parsing, 2D/3D grid simulation, BFS/Dijkstra, Edmonds-Karp max flow, bipartite matching, LRU cache, N-body Verlet physics, bitmask TSP, convex hull, LZ77 & Huffman coding, Fenwick & segment trees, ray-sphere tracing, wildcard DP, generics, tagged unions, overloaded dispatch, hardware-width uints, sparse/dense maps, multi-lock transfers, channel ring pipelines & parallel merge sort, float32/float64 math, and dynamic owned structs/containers.

## Running

```sh
nim r --hints:off examples/advent/run_all.nim --backend:c
nim r --hints:off examples/advent/run_all.nim --backend:arm64
nim r --hints:off examples/advent/run_all.nim --backend:wasm64
nim r --hints:off examples/advent/run_all.nim --backend:interp
```

## Puzzles

- `day01_calorie_counting.nifty` — Multi-line group parsing & top-3 tracking
- `day02_interval_merge.nifty` — Sorting & merging inclusive intervals
- `day03_maze_shortest_path.nifty` — 2D grid BFS maze shortest path
- `day04_stack_vm.nifty` — Tagged-union (`union`) stack bytecode VM
- `day05_falling_sand.nifty` — 2D cellular falling sand simulation
- `day06_word_frequency.nifty` — Sparse string-keyed `table[32, string[16], 0 .. 100]`
- `day07_expression_eval.nifty` — Multi-digit arithmetic expression parser & evaluator
- `day08_robot_grid.nifty` — 2D robot navigation with visited `set[0 .. 1023]`
- `day09_parallel_hash_search.nifty` — Two-thread parallel bitwise hash prefix search via `channel`
- `day10_hex_grid_distance.nifty` — Cube-coordinate hex grid walk & max distance
