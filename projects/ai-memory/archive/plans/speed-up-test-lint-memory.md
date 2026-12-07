---
plan: speed-up-test-lint-memory
status: done
created: 2026-12-02
completed: 2026-12-07
owner: claude (orchestrator)
task_provider: local
task_ref: speed-up-test-lint-memory-sh
---

# Plan — Speed up test_lint_memory.sh

## Goal
Cut `scripts/tests/test_lint_memory.sh` runtime by building the clean fixture tree once and copying it per case, and by reducing process spawns in `scripts/lint-memory.sh`. On this machine each exec costs ~70ms (endpoint security), so spawn count is the runtime.

**Before:** the test calls `build_clean` ~99 times (each runs `initiative-render.sh --write` + `regenerate-index.sh`) and `run_lint` 121 times at ~7s per lint run on a near-empty tree; the test takes ~25–30 min and stalls whole suite runs.
**After:** the full clean build runs once per test run and cases get a copy; `lint-memory.sh` spawns ≥30% fewer external commands per run; same test results and byte-identical lint output; test wall time at least halved.

## Non-goals
- Speeding up other test files, or scripts `lint-memory.sh` does not call (e.g. `regenerate-index.sh`). Scripts it does call are in scope for Phase 3 (user decision 2026-12-02, after Phase 2 gave only ~10%).
- Changing any lint rule's behaviour, messages or exit codes.
- Defender exclusions (IT-side).
- Parallelising the suite.

## Success criteria
- R1 [acceptance] With the exec shim on PATH, one `test_lint_memory.sh` run logs a total of 2 `regenerate-index.sh` invocations (one template build + the line-2084 call); base is 104 dynamic (99 `build_clean` sites + loop iterations at lines 666/698 + the line-2084 call; counted statically in Phase 1).
- R2 [parity] `test_lint_memory.sh` emits the same ordered `ok`/`FAIL` lines and exit code — baseline `plans/speed-up-test-lint-memory.baseline/test-lines.txt`.
- R3 [parity] Side-by-side parity: for every `lint-memory.sh` invocation in `test_lint_memory.sh`, and for one run on a frozen copy of the live memory tree, the base linter (`0f8432d`) and the new linter run on the same tree in the same process produce identical stdout, stderr and exit code (the only substitution allowed is the base scripts dir → the new scripts dir); the shim's mismatch log is empty — vs `0f8432d`.
- R4 [acceptance] On the same fresh `build_clean` fixture, top-level external-command execs by the new `lint-memory.sh` are ≤70% of those by the base linter, counted by the shim in one side-by-side run (execs inside any script the linter starts — `initiative-*.sh`, `check-*.sh` — are excluded; the `bash` call that starts each one counts as one exec) — vs `0f8432d`.
- R7 [acceptance] Total execs per `lint-memory.sh` run on the same fresh `build_clean` fixture (top-level + nested, shim count) drop ≥40% vs `0f8432d` (base: 153).
- R5 [acceptance] `test_lint_memory.sh` wall time drops ≥50% vs baseline `plans/speed-up-test-lint-memory.baseline/wall-time.txt`, measured with no other suite running.
- R6 [acceptance] Full suite passes on CI (`tests.yml`, ubuntu + macos bash 3.2) for the PR — never run locally (user rule 2026-12-02); touched scripts pass `/bin/bash -n`; `test_lint_memory.sh` passes under `PATH="/usr/bin:/bin:$PATH" /bin/bash`.

## Design
- **Exec shim (measurement only, never committed to `scripts/`):** lives in `plans/speed-up-test-lint-memory.baseline/shim/`. One wrapper per external command the linter and test use (`awk grep sed head tail tr cut stat date dirname basename find sort wc cat cp mv rm mkdir mktemp bash`), each appending `<cmd> <argv>` to a log and `exec`ing the real binary by absolute path (`bash` → `/bin/bash` path resolved once, to avoid recursion). Nesting rule: when the `bash` wrapper starts any script other than `lint-memory.sh`, it logs that one exec and exports `SHIM_NESTED=1`; every wrapper logs nested execs to a separate file, so top-level counts exclude them. The test is launched with the real `/bin/bash` (shim only on `PATH`), and the wrapper clears `SHIM_NESTED` and sets `SHIM_SIDE=base|new` when it starts each linter; every log line carries `SHIM_SIDE`, so base and new counts are separable. Scripts started by shebang (`#!/usr/bin/env bash`, e.g. `check-*.sh`) reach the shim as one `bash` exec — that is the one exec counted for them; `env` itself is unshimmed on both sides. Side-by-side mode: when the `bash` wrapper sees `lint-memory.sh`, it first runs the base linter from `BASE_SCRIPTS` (`git archive 0f8432d scripts harnesses | tar -x` into a temp dir, so base `_lib.sh`, siblings and the `harnesses/` manifests that `check-memory-size.sh` reads via its engine root come with it) on the same env/cwd, then the new one, capturing stdout/stderr/rc of each; it substitutes `BASE_SCRIPTS` → the new scripts dir in the base output, appends any difference to `mismatch.log`, and returns the new linter's output and rc to the caller. Same tree and same sandbox paths for both runs, so no path normalisation beyond the scripts dir. Before relying on it, Phase 1 confirms `lint-memory.sh` does not write into `MEMORY_DIR` (tree hash before/after a run), since the base run goes first on the same tree.
- **Phase 2 (fixture):** `build_clean <memdir>` builds into a template dir on first call (`mktemp -d`), then every call does `cp -R "$tmpl/." "$m/"` (target exists — `new_sandbox` is `mktemp -d`; this form works on BSD and GNU `cp`). Template cleanup is added to the existing line-90 `trap 'rm -rf "$MEM"' EXIT`, not a second trap. Nothing generated embeds `MEMORY_DIR` (feasibility check at base); `AI_MEMORY_PROJECTS_ROOT` is unset at the first build and the clean `memory.md` has no `repo_path`, so later call sites that export it get an identical tree.
- **Phase 3 (linter):** targets chosen from the Phase 1 breakdown (user decision 2026-12-02: widen targets, keep R4 at 30%): the 16 per-file `extract_fm_field` awk calls (in `require_fm` and the per-file checks) → batch through the existing `fm_field_each` or one awk pass per file returning all needed fields; the 8 section/index `grep -qF`/`-qxF` checks → bash pattern matching on content read once with `$(<file)` / `while read`; the 2 `$(cat …awk)` → `$(<file)`; `$(dirname …)` for `SCRIPT_DIR` → `${BASH_SOURCE[0]%/*}` with the same fallback semantics; the `stat -c`/`stat -f` fallback per working file → pick the variant once at startup (not on the clean-fixture path, but cheap). Expected cut ~18–22 of 45. No rule logic changes; `date` already runs once.
  - **Child scripts (scope added 2026-12-02):** per lint run on the clean fixture the scripts `lint-memory.sh` starts (`initiative-render.sh`, `initiative-status.sh`, `check-changelog-drift.sh`, `check-memory-size.sh`, and whatever they source, e.g. `_lib.sh`) start 108 more processes — per side: awk 40, dirname 34, cat 7, basename 7, grep 5, bash 5, others. Replace `dirname`/`basename`/`$(cat file)` with parameter expansion and `$(<file)` wherever output is unchanged; awk merges only where trivially safe. Shared helpers (`_lib.sh`) are used by many scripts, so the full suite (R6) is the guard for callers outside the linter path.
- Rejected: caching lint output between cases → cases mutate the tree. Rewriting the linter in Go/Python → breaks the bash-only stack. `read -r` for the `head -n1 | tr` at the `repo_path` branch → not on the clean fixture path and has no-trailing-newline/stderr parity traps; leave it.

**Builds on:** `scripts/tests/_assert.sh` (`new_sandbox`, `seed_min_tree`), `fm_field_each` in `scripts/lint-memory.sh`, `scripts/run-tests.sh --only`.

## Decisions (locked)
- base: `0f8432d81457106fe8e7fa58136b03f4f5ad937f` (origin/main at plan time).
- Phase 1 runs first, once; its wall-time and test-line baselines are captured and reused. Parity and exec counts are side-by-side against `0f8432d`, so they need no stored baseline.
- Phases 2 and 3 are independent (different files) and can run in parallel after Phase 1; both ship as one PR via `git-cli ship --intent` with a `changelog.d/<id>.fix.md` fragment.
- bash 3.2 compatibility is mandatory for every edit.
- Phase 2 result (2026-12-02): `68f978b` (commit type `test:` — `git-cli` rejects `perf`); R1 = 2, R2 identical, wall 2861s (−10%).
- Phase 1 result (2026-12-02): base wall time 3183s, 370 ok / 0 FAIL; base top-level execs per lint run on the clean fixture = 45 (awk 22 of which 16 `extract_fm_field`, grep 8 section/index `-qF`/`-qxF`, bash 6 child scripts, sed 3, cat 2, dirname 2, tr 1, date 1). `stat` fallback and per-working-file grep run 0 times on the clean fixture. Frozen live tree: pass `MEMORY_DIR=<frozen>` explicitly — its `config.local.sh` otherwise points at the live tree.
- If the base top-level exec breakdown (from the Phase 1 smoke run) shows the Phase 3 targets cannot reach R4's 30%, stop and revise R4 with the user before Phase 3.

## Phases
### Phase 1 — Baseline and shim
- Build the exec shim per Design; smoke-test it on a single `run_lint`-equivalent call (one fixture, both linters) before any long run.
- Confirm `lint-memory.sh` at base leaves `MEMORY_DIR` unchanged (tree hash before/after).
- At base, with only this suite running: run `test_lint_memory.sh` without the shim for `wall-time.txt` and `test-lines.txt` (ordered `ok`/`FAIL` lines + exit); then a shortened base-vs-base harness self-check under the shim: stop after the first 20 side-by-side `lint-memory.sh` calls (user decision 2026-12-02, to save ~1h+) and confirm `mismatch.log` is empty for those. The base `regenerate-index.sh` count is taken statically (`build_clean` call sites + the line-2084 call), not from a full shim run.
- Freeze a copy of the live memory tree with `cp -Rp` (mtimes preserved, so stale-file checks match) into a temp dir for the R3 live-tree comparison; record its path in the baseline dir.

**Files touched:** `projects/ai-memory/plans/speed-up-test-lint-memory.baseline/*` (new)
**Risk:** low
**Depends:** none
**Verify:** R2, R5 — `wall-time.txt` and `test-lines.txt` exist and are non-empty; the 20-call base-vs-base shim sample and the live-tree base-vs-base run leave `mismatch.log` empty; the smoke run's log shows top-level and nested execs in separate files.

### Phase 2 — Build the clean fixture once in test_lint_memory.sh
- Implement the template + `cp -R "$tmpl/." "$m/"` per Design; extend the existing EXIT trap.
- Re-run under the shim; compare to baseline.

**Files touched:** `scripts/tests/test_lint_memory.sh`
**Risk:** low
**Depends:** Phase 1
**Verify:** R1, R2 — shim log shows 2 `regenerate-index.sh` calls in total; `ok`/`FAIL` lines + exit identical to `test-lines.txt`.

### Phase 3 — Cut process spawns in lint-memory.sh
- Implement the Design's Phase 3 targets.
- Run the shim in side-by-side mode over the whole test and over the frozen live-tree copy; run it once on a fresh `build_clean` fixture for the R4 top-level exec counts (base vs new).

**Files touched:** `scripts/lint-memory.sh`, `scripts/initiative-render.sh`, `scripts/initiative-status.sh`, `scripts/check-changelog-drift.sh`, `scripts/check-memory-size.sh`, `scripts/_lib.sh`, `scripts/content-core.sh`
**Risk:** medium
**Depends:** Phase 1
**Verify:** R3, R4, R6, R7 — `mismatch.log` empty after the full test and the live-tree run; new top-level exec count ≤70% of base and total (top-level + nested) ≤60% of base on the same fixture; `/bin/bash -n scripts/lint-memory.sh` clean.

### Checkpoint
- Push the branch / open the PR; full suite green on CI (both OSes); bash 3.2 run of `test_lint_memory.sh` green; R5 wall time measured and recorded in the PR body.
- Validator `scope: final` (Opus, `decorrelated: no`) against R1–R6.
- Human review, then `git-cli ship --intent`.

## Risks / open questions
- R4's 30% is set before the breakdown exists; Phase 1 decides whether it is reachable (see Decisions).
- Side-by-side relies on the linter being read-only on `MEMORY_DIR`; Phase 1 checks it. If it writes, run each linter on its own `cp -R` copy and substitute the copy path.
- Linter messages may embed `SCRIPT_DIR`; the shim substitutes only the base scripts dir, so any other difference is a real mismatch.
- Merging awk passes can reorder or reformat output; R3 byte-parity catches it.
- Wall-time numbers are noisy under Defender; compare with only one suite running.
- A per-file awk that returns several fields must handle missing frontmatter exactly like `extract_fm_field` (empty, not error).
