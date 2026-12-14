# Phase 1 baseline (speed-up-test-lint-memory)

Base commit 0f8432d81457106fe8e7fa58136b03f4f5ad937f. Copy this dir to plans/speed-up-test-lint-memory.baseline/.
Real bash used (no shim): /bin/bash (3.2). Real binaries resolved once by make-shim.sh into shim/real-paths.sh (BSD userland in /usr/bin, /bin).

## Files
- shim/: wrappers (awk grep sed head tail tr cut stat date dirname basename find sort wc cat cp mv rm mkdir mktemp bash), _common.sh, real-paths.sh, make-shim.sh (regenerate wrappers), setup-base.sh (git archive scripts+harnesses of base into a dir).
- wall-time.txt, test-lines.txt (ordered ok/FAIL lines + exit=0; 370 ok, 0 FAIL), base-noshim.raw (full output).
- smoke.sh, smoke-logs/: single-fixture side-by-side smoke run; run-timed.sh: unshimmed timed run.
- run-shim-partial.sh, logs-shim20/: base-vs-base under shim, killed after 20 lint calls (mismatch.log empty).
- logs-live/: base-vs-base on the frozen live tree; live-tree-path.txt: the frozen copy.
- base-tree/: git archive of base scripts/ harnesses/ (regenerate with setup-base.sh).

## Using the shim
    shim/setup-base.sh <repo> 0f8432d... <BASE_DIR>        # once
    export SHIM_LOG_DIR=<dir> SHIM_BASE_DIR=<BASE_DIR> SHIM_SIDE_BY_SIDE=1
    PATH="<abs>/shim:$PATH" /bin/bash scripts/tests/test_lint_memory.sh   # real bash runs the test; shim only on PATH
Env: SHIM_LOG_DIR (exec.log = top-level, nested.log = nested, mismatch.log, lint-done.log), SHIM_BASE_DIR, SHIM_SIDE_BY_SIDE=1,
SHIM_NEW_LINT=<path to lint-memory.sh> (override the "new" linter; set to base for the base-vs-base self-check; default: the script path the caller passed),
SHIM_MISMATCH_LOG. Log line: SIDE<TAB>cmd<TAB> argv (SIDE = harness|base|new; newlines escaped; args capped at 300 chars).
Nesting: bash wrapper starting any script other than lint-memory.sh logs it, then exports SHIM_NESTED=1 (descendants log to nested.log). Each linter is started with SHIM_NESTED cleared and SHIM_SIDE=base|new.
Side-by-side: base then new on same env/cwd, base scripts dir substituted -> new scripts dir in base output; stdout and stderr compared separately plus rc; diffs appended to mismatch.log; the caller receives new stdout then new stderr (separately replayed, so 2>&1 interleaving order may differ from unshimmed) and new rc. The base run gets stdin from /dev/null.
Note: wrapper-internal helpers (real cat/diff/rm) are unlogged.

## Scope change (from user): step 5
The full test under the shim was NOT run. It was run side-by-side base-vs-base and killed (process group TERM/KILL) after 20 completed lint-memory.sh calls: mismatch.log empty. The base regenerate-index.sh count is static: see report (99 build_clean call sites outside the definition/comments + 1 direct call at line 2084 = 100 site count; loops at 666 (4 iter) and 698 (2 iter) each contain a build_clean, so dynamic = 99+3+1+1 = 104).
The frozen live tree was copied with tar (excluding .git, .claude/worktrees; -p preserves mtimes) instead of cp -Rp.
Frozen tree note: its config.local.sh exports MEMORY_DIR=<live path>, which silently redirected the first live-tree run to the live tree. Line 51 of the frozen copy's config.local.sh was commented out (mtime restored) and the run repeated; results in logs-live/ are from the frozen copy. Always pass MEMORY_DIR=<frozen> explicitly.
