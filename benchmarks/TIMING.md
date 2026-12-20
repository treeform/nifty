# Fixed benchmark scales and minimum timing

Run the complete compiled comparison suite with:

```sh
python benchmarks/run_all.py
```

The sizes and repetition counts below are fixed. A normal run compiles each
variant once, runs the benchmark, validates its output, and reports timing.
There is no automatic calibration, rebuild-until-fast-enough loop, or minimum
duration threshold. Explicit `--size`, `--repeat`, and `--samples` overrides
remain available in the individual runners.

| Workload | Input per operation | Operations per timed batch | Measured batches per variant |
| --- | --- | ---: | ---: |
| Raytracing | 64 x 64 pixels | 8 frames | 20 |
| JSON document | 128 records / 26,753 bytes | 32 parse/consume/cleanup cycles | 100 |
| JSON tree | 128 records / 26,753 bytes | 10 parse/consume/cleanup cycles | 20 |
| Path filling | 128 x 128 pixels | 32 fills, cycling 16 positions | 100 |
| Snappy | 256 KiB, each of three input distributions | 100 compressions, separately 100 decompressions | 10 |
| Dot product | 65,536 signed int16 pairs | 512 dot products | 100 |
| Byte histogram | 1,048,576 bytes / 256 counters | 8 histograms | 100 |
| Indexed chain | 65,536 uint32 links | 8 traversals of 65,553 links | 100 |

Each variant also gets one discarded warmup. Variant order rotates between
measured batches. Long workloads get fewer samples to keep the suite quick.
The default comparisons use handwritten C, Nifty C, and executable native
backends, plus assembly where available. Interpretation and WASM remain
explicit opt-in choices in individual runners.

## Reading the results

**Best batch** is the minimum measured workload interval. **Best per operation**
is that same interval divided by the batch's fixed operation count. For example,
a 1,900 us batch containing 512 dot products reports 3.71 us per dot product.
The small per-operation value does not mean the clock surrounded a 3.71 us run.
There is no averaging across measured runs to produce the headline result.
Raw samples, medians, and ranges remain available to inspect variation.

This is a best-observed performance measurement, not typical latency. Keep the
sample count fixed between comparisons: collecting more samples can itself
produce a lower minimum. A minimum does not prove the absence of scheduling,
clock-frequency, or cache effects.

Process startup, input creation, output, and Python validation are outside the
workload timer. JSON deliberately includes allocation and cleanup for each
parsed document. Path filling includes clearing and consuming its result.
Every reported batch must pass the existing correctness checks.

Snappy uses two clock intervals per sample: a batch of compressions and a batch
of decompressions. Every call's success is checked; the final bytes of each
batch are validated. The roundtrip headline is the minimum *paired* sum, not
the sum of compression and decompression minima from different samples.

## Scale selection

These choices were made once while writing the benchmarks. The initial AMD64
assembly measurements put the dot and histogram batches near 2 ms and the
indexed chain near 1.5 ms. Histogram uses a larger input and fewer repetitions
to avoid spending most of the suite printing counter tables outside the timer.
Historical Apple ARM64 measurements suggest about 2.1 ms for 32 JSON document
cycles and 1.2 ms for 32 path fills. Those are estimates for that machine, not
new ARM64 measurements. Run duration will naturally vary with backend and CPU.

The histogram input is larger than the initial `KERNELS.md` baseline, so its new
times must not be compared directly with that older 65,536-byte workload.

`run_all.py` writes `benchmarks/output/suite/suite.json` with the actual elapsed
time of each runner and the entire suite. This includes benchmark compilation,
warmups, measured processes, correctness checks, and reporting. Building the
Nifty compiler itself is excluded. Each workload's directory preserves its
usual source snapshots, binaries, raw samples, and results.

## Local full-suite run

Windows AMD64, Ryzen 9 5900X, compiler `d02c7e6`, GCC `-O2`:

| Runner | Total seconds, including builds and validation |
| --- | ---: |
| Raytracing | 5.25 |
| JSON document | 10.06 |
| JSON tree | 7.81 |
| Path filling | 8.33 |
| Snappy, all three inputs | 14.67 |
| Dot, histogram, indexed chain | 30.82 |
| **Entire suite** | **76.95** |

About 25.18 seconds were benchmark compilation and 19.66 seconds were measured
workload execution. The remainder includes startup, setup, warmups, validation,
and reporting. All correctness checks passed. This machine runs AMD64 assembly
for the three new kernels; the five application assembly baselines require
Apple ARM64 and were not executed. Raw reports are preserved locally under
`benchmarks/output/fixed-minimum-suite/`, including `suite.json`.
