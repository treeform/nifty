# Branch naming

Use `main` as the default development branch. When the user says `master`,
they mean `main`; use that branch for commits, pushes, and pull requests.

# Completing changes

After each substantial code change, run the relevant checks, then commit
and push the completed work to `main`. This is the user's standing
preference unless they request otherwise. Keep unrelated local changes
out of those commits.

# Performance validation

Use this computer for benchmark measurements and relevant correctness checks.
Do not wait for or monitor CI as part of this work; the user prefers local
validation.
