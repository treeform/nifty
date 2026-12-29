# Branch naming

Source and other text files must be UTF-8 without a BOM, with LF line endings.
Run `nim r tools/check_source_format.nim` to check them. The tracked
`.githooks/pre-commit` also checks staged content and its working files.

Use `main` as the default development branch. When the user says `master`,
they mean `main`; use that branch for commits, pushes, and pull requests.

# Completing changes

This worktree is the user's SIMD exploration branch, `Nifty-Vectorization`.
Keep experiments and commits on this branch. Explore execution coverage even
when a prototype is slower than scalar code. Mainline integration is a later,
separate decision; do not merge or push these experiments to `main`.

After each substantial code change, run the relevant checks, then commit
and push the completed work to `main`. This is the user's standing
preference unless they request otherwise. Keep unrelated local changes
out of those commits.

# Performance validation

Use this computer for benchmark measurements and relevant correctness checks.
Do not wait for or monitor CI as part of this work; the user prefers local
validation.

# Shared benchmark lock

On this computer, every project/worktree shares `C:\p\benchmark`. Atomically
create that directory before benchmarking; if it already exists, wait. Only
the owner removes it, immediately after its command has finished. Keep holds
short and release between processes so other worktrees can take turns.

The Pure Nim benchmark runners (`benchmarks/run_all.nim`, `benchmarks/run_snappy.nim`,
`benchmarks/run_kernels.nim`, `benchmarks/run_path_fill.nim`, `benchmarks/run_json.nim`,
`benchmarks/run.nim`) acquire this lock automatically around each build, warmup,
and measured process. Do not wrap a lock-aware runner in a second lock. Ordinary builds
and tests do not take the lock, even while a benchmark runs. For ad hoc
benchmark commands, use
`nim r benchmarks/benchmark_lock.nim -- COMMAND ...`, one command at a time.
Prefer Pure Nim scripts over Python, Bash, or PowerShell.
Never clear an existing lock merely because it is old; inspect `owner.json`
and confirm that its owner and child processes have stopped before recovery.
See `benchmarks/LOCKING.md` for the shared protocol and configuration.
