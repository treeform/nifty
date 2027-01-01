# Shared benchmark lock

All worktrees on this computer coordinate through **`C:\p\benchmark`**.
Creating the directory with atomic `mkdir` acquires the lock. An existing
directory means wait, including a directory without metadata. The creator
removes its own directory when its work ends. Never force-remove another
runner's lock or expire it solely by age.

The common `run.runCommand` launcher acquires the lock around **one process**:
compilation, warmup, or measured execution. This covers raytracer, both JSON
models, path fill, Snappy, kernels, and their `run_all.py` orchestration.
It releases between processes, with a short handoff pause so waiting runners
can take a turn. No entire-suite lock is held. Small commands are preferred;
an individual long process still needs exclusive access until it stops.

Acquisition waits and the handoff pause are excluded from command/build wall
times and workload timers. End-to-end suite wall time includes waiting.
Validation and report formatting run outside the lock. Heavy unrelated work
can still affect measurements; agents should also use the helper for builds
or tests that would compete with another benchmark.

For an ad hoc foreground command:

```text
nim r benchmarks/benchmark_lock.nim -- .\program.exe
nim r benchmarks/benchmark_lock.nim --timeout 60 -- nim c --define:release src/nifty.nim
```

Do not wrap the lock-aware benchmark runners in this helper: they acquire
their own locks, so an outer lock would deadlock. Existing older worktrees
must adopt this launcher or manually follow the protocol before benchmarking.

`owner.json` records a unique ownership token, PID, hostname, start time,
working directory, and executable name. Normal completion, command failure,
and handled interruption/timeout release the lock after stopping the command.
On Windows the Python launcher assigns the command to a job object so it
can stop the group without waiting for a helper to start. It falls back
to `taskkill /T /F` if the job is unavailable or termination fails.
A forcibly killed runner can leave a lock behind. In that case, inspect the
owner and verify that its process and descendants have stopped, then remove
the metadata and empty directory manually. Automatic stale-lock stealing is
deliberately unsupported.

`NIFTY_BENCHMARK_LOCK` overrides the directory when all participants need a
different shared location. On other machines the default is the repository's
parent directory plus `benchmark`; on Windows with `C:\p` present it is always
`C:\p\benchmark`. The CLI also offers `--lock-path` and `--wait-timeout`.
Tests use isolated temporary lock directories.
