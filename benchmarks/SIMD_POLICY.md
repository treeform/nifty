# Automatic SIMD selection on unchanged workloads

The existing heuristic produced **no reproducible speedup** on this test set.
Eight of nine benchmark variants generated identical binaries with it on or
off. The float32 ray tracer was essentially tied. Only GotA received SIMD
changes among 30 games, and its apparent initial gain reversed in the longer
confirmation. Keep this pass experimental. Integer/fixed-point and float64
support are useful next coverage goals, followed by real loop-level cost tests.

This experiment tests the native compiler's existing two-float32 expression
packing pass. It is **not automatic four/eight-iteration loop vectorization**.
The separate SSE/AVX2 packet experiments still require an explicit kernel
boundary. A profitability rule cannot extend the operations that a transform
knows how to implement.

The experimental hook is enabled only in compiler/engine builds made with
`-d:niftySimdExperiment`. Ordinary builds retain their existing pipelines.

## Policies

`NIFTY_SIMD_POLICY` is a host compiler setting:

| Policy | Selection |
|---|---|
| `off` | Keep scalar IR; the normal default |
| `auto` | Require at least one estimated saved cost unit per connected component |
| `strict` | Require at least three |
| `all` | Accept every legal candidate, even if its estimated cost is worse |

The existing model counts paired arithmetic/load/store savings against packing
and extraction. It checks legality and memory barriers before profitability.
It does not model actual instruction latency, register allocation, dynamic
execution frequency, or CPU-specific throughput. These are cost units, not
predicted cycles. Division and reassociation are not enabled by these policies.

`NIFTY_SIMD_AUDIT` appends a JSON record for each compiled module. Auditing is
disabled during timed game runs. With `off` plus auditing, selection statistics
describe what `auto` would select; `changedFunctions` remains zero.

## Original benchmarks

All tracked benchmark sources stayed unchanged. Temporary copies use the
suite's standard Windows performance-counter shim instead of POSIX
`clock_gettime`. Kernel Workload values select the existing dot, histogram,
and chase cases. Algorithms, sizes, repetition counts, and output remain the
original defaults. Libraries are copied without changes.

AMD64 release compiler, Ryzen 9 5900X, Windows; one warmup and 15 measured
processes per variant, interleaved policies. Times below are median milliseconds
per workload iteration, excluding compilation and process startup. Snappy is
the sum of compression and decompression for its three input kinds, normalized
by its existing batch count.

| Workload | Off ms | Auto ms | Generated EXE identical? |
|---|---:|---:|---|
| Original float64 ray tracer | 1.0580 | 1.0814 | Yes |
| Float32 ray tracer | 0.9887 | 0.9797 | No |
| JSON document | 0.2788 | 0.2799 | Yes |
| JSON tree | 0.9111 | 0.9697 | Yes |
| Path fill | 0.0594 | 0.0582 | Yes |
| Snappy | 0.7435 | 0.7338 | Yes |
| Integer dot product | 0.4920 | 0.4898 | Yes |
| Histogram | 0.5097 | 0.5012 | Yes |
| Pointer chase | 11.7890 | 12.0051 | Yes |

All compared outputs matched exactly, including the emitted ray-tracer RGB
bytes and Snappy compressed data. The eight identical binaries are useful
negative controls: their timing differences are noise, not SIMD effects.

For the float32 ray tracer, `auto` selects 40 pairs in four functions, `strict`
selects 39 in three, and `all` selects 210 in fourteen. Median times are 0.9797,
0.9901, and 1.0784 ms respectively, against 0.9887 ms with SIMD off. The roughly
0.9% apparent auto gain is not persuasive given the observed variation. Taking
all pairs is about 9.1% slower in this run. This supports rejecting costly
packing, but does not establish a reliable speedup from the simple cost model.

Raw samples, executable hashes, and input hashes:
[`original.json`](../docs/vectorization-policy/original.json).

## Game coverage

All 30 games under `D:\polygames\active\treeform` compiled and stepped through
the Polyworld sandbox. Their `.nifty` and `.json` hashes were unchanged across
the audit. CPU IR, rather than text in shader source files, was inspected.

* 27 games had no float32 arithmetic in the compiled CPU modules.
* LVD had 12 float32 arithmetic instructions and TA had 440; neither yielded
  a selected pair.
* GotA had 1,606 float32 arithmetic instructions. The heuristic selected 839
  pairs across 107 functions, including geometry and arena-building helpers.

These counts are static and include inlined copies; they are not dynamic
execution counts or a profile of where frame time goes. Host engine code and
GPU shaders are outside this compiler pass.

No float32 does **not** mean integer-only. Many games also contain substantial
float64 CPU arithmetic: Afterglow's simulation/mesh helpers explicitly use
float64, and Runout, Crossrange, Skyprop, and FX have many such IR operations.
Dragons, Heartleaf, and Starlane420 had integer arithmetic but no float32 or
float64 arithmetic in the audited modules. Integer and float64 SIMD are both
coverage gaps; a runtime profile should determine their priority per game.

Per-game counts and source hashes:
[`game-audit.json`](../docs/vectorization-policy/game-audit.json).

### Game measurement boundaries

The broad survey uses two fresh processes per policy per game, reversing
off/auto order on the second trial. Each process has 60 warmup steps and 180
measured steps at a fixed 16 ms game-clock interval. Enter, movement, and jump
inputs are identical in both modes. This is a reproducible launch/activity
scenario, not a guarantee of reaching gameplay in every game's different menu.

Startup means VM load/compile/assets plus the first CPU step, not the time
until a rendered playable screen appears. CPU-frame timing surrounds `vm.step`,
including its host work. It excludes GPU rendering, presentation, audio
playback, and validation hashing. No FPS improvement can be inferred directly
from these CPU-only measurements.

GotA additionally uses five processes per policy, all four policies, and an
unchanged-menu path through local setup, bot-seat filling, hero-selection
timeout, preparation, and the match. It warms up for 4,000 steps (64 simulated
seconds), then measures 600 steps. `initialScriptNs` in the results sums the
warmup CPU work; it is not exclusively arena generation and includes guest-bot
compilation and early simulation.

The comparison unit is the process: summaries use each process's mean CPU
frame time and take the median across processes. Frames within a process are
not treated as hundreds of independent trials. The output trace includes
scene commands, image placements, overlay text, and canvas commands/text.
Matching this trace is a useful correctness check, not pixel comparison or a
complete game-state proof.

All 120 final survey processes passed: 30 games, two policies, two trials.
Their source hashes were stable within each comparison and matched the
corresponding audit. All compared traces matched. Per-game startup, CPU-frame
statistics, process samples, and source hashes are in
[`games.json`](../docs/vectorization-policy/games.json).

Four projects changed between the first audit and their timed survey. They
were re-audited and retested. Crossrange and Sanctum continued changing, so
their final comparisons use temporary copies of their unchanged game folders.
An intermediate Sanctum version failed with a duplicate `garden` declaration
in both modes; a later source version supplied outside this experiment fixed
that error. No game source was modified by this work. Rejected/intermediate
runs remain in their original temporary directories.

The other 29 games receive no SIMD transformation, so their timing differences
cannot establish a SIMD runtime benefit. They also show substantial timing
variation despite unchanged runtime code. The survey's two trials are a
coverage check, not a precise calibration of sub-percent performance.

### GotA first match measurement

The apparent gain below did not survive the longer confirmation immediately
following it. It should not be advertised as an optimization win.

| Policy | Startup ms | CPU frame ms |
|---|---:|---:|
| Off | 5954.92 | 0.8362 |
| Auto | 5923.60 | 0.7736 |
| Strict | 6160.38 | 0.8284 |
| All legal pairs | 6363.95 | 0.8196 |

Auto's median CPU frame is 7.5% lower. Four of five paired trials favor auto,
but one is effectively tied; the paired changes range from 8.7% lower to 4.6%
higher. Its process means span 0.756-0.898 ms, versus scalar's 0.774-0.927 ms.
This is promising evidence, not a dependable 7.5% guarantee. The roughly 0.5%
startup difference is too small relative to the observed variation to call a
startup win. Every policy produces the same trace, and game source hashes
remain unchanged. See [`gota-match.json`](../docs/vectorization-policy/gota-match.json).

### GotA longer confirmation

Five additional processes per mode retain the same 4,000-step warmup but
measure 2,000 steps (32 simulated seconds), comparing only off and auto.
The command-trace prefix matches the first experiment, all ten complete
traces match each other, and game sources remain unchanged.

| Policy | Startup ms | CPU frame ms |
|---|---:|---:|
| Off | 5988.92 | 0.8849 |
| Auto | 6459.19 | 0.9247 |

Auto is 4.5% slower by the median CPU-frame statistic and loses all five
paired comparisons (2.4%-21.5% slower). Startup is also worse in this batch,
by 7.9% at the median. These data establish no reproducible startup or frame
win for GotA with this heuristic. The first experiment's favorable median
was not a sufficient basis for enabling it.

[`gota-confirmation.json`](../docs/vectorization-policy/gota-confirmation.json)
preserves the process samples. The conclusion is limited to this compiler
pass, CPU, game version, and scenario; it is not evidence that a purpose-built
four/eight-lane geometry loop cannot win.

## Integer SIMD implications

Integer SIMD is needed to expand this optimization's coverage of these games.
It is not the only missing path: float64 SIMD is also a substantial opportunity.
It should preserve integer and fixed-point semantics exactly. For example,
Polyworld's Q16.16 `fxMul` multiplies two bounded integers, adds a rounding
offset, handles negative rounding, and clamps the result. Widened intermediate
arithmetic and saturation are part of the operation, not optional overhead.

AVX2 holds eight 32-bit integers or four 64-bit integers per 256-bit vector.
That capacity is not a promise of eight complete operations per instruction:
some arithmetic needs widening, multiple instructions, or scalar handling.
Nifty's range information may permit narrower lanes, but only with proof that
the intermediate values and observable overflow behavior remain correct.

Prioritize independent array updates, integer comparisons and masks, and
well-defined fixed-point multiply/round/clamp kernels. Keep host calls,
dependent memory operations, and sparse or heavily divergent work scalar
unless a measured specialized transformation pays for itself.

The unchanged integer dot benchmark is an attractive initial reduction target.
The histogram requires handling multiple lanes updating the same bin. A single
pointer-chasing chain is serial because each address depends on the preceding
load. Integer support alone does not remove either dependency.

## Reproducing

Create a fresh output directory under the project root's `tmp` for each run.
The runner acquires the shared benchmark lock around each measured child
process and releases it between runs. Ordinary builds do not take that lock.

Build `src/nifty.nim` with `-d:release -d:niftySimdExperiment`, then:

```text
run_simd_policy.exe original COMPILER OUTPUT 15
run_simd_policy.exe games PROBE OUTPUT GAMES_ROOT 1 2 audit
run_simd_policy.exe games PROBE OUTPUT GAMES_ROOT 2 180 activity
```

Build `polyworld_simd_probe.nim` with Polyworld's dependency configuration and
`NIFTY_PATH` pointing at this branch. The probe needs the engine's normal
runtime DLLs alongside its executable. It executes scripts only through
Polyworld's sandbox. File-store output is isolated under each run directory;
no room transport, audio playback, or paid voice-service pumping is installed.

`NIFTY_SIMD_GAME_FILTER=gota` selects GotA for the additional `gota-match`
scenario. That scenario uses the unchanged menus to fill bot seats and start a
local match. No game state or source is patched to enter gameplay.
`NIFTY_SIMD_POLICIES=off,auto` restricts a confirmation run to those two modes.

## Validation and provenance

The policy unit test checks selection/rejection, preservation of input IR,
both native emitters, and bit-exact scalar/SIMD execution on this AMD64 CPU.
Native script guard tests and the native scripting differential suite pass
with the experimental hook enabled and the automatic policy selected.
Source-format and whitespace checks pass. The engine's tracked sources and
all original benchmark/game sources were left untouched.

Build and raw-run locations are recorded in
[`provenance.json`](../docs/vectorization-policy/provenance.json).
