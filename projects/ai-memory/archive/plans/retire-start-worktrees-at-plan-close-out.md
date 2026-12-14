---
plan: retire-start-worktrees-at-plan-close-out
status: done
completed: 2026-12-14
created: 2026-12-14
owner: claude (orchestrator)
task_provider: local
task_ref: retire-start-worktrees-and-their-working-overlays-at-plan-close-out
worktree: retire-start-worktrees-at-plan-close-out
---

# Plan — Retire /start worktrees and their working overlays at plan close-out

## Goal
Have `/start` record in the plan the feature worktree it entered. Then `/plan-archive` can retire it through a tested script: remove the worktree and local branch and archive its `working.<key>.md` overlay once the PR is merged and the tree is clean. Otherwise the script only reports.

**Before:** A `/start` worktree, its branch and its overlay outlive the plan. `ExitWorktree` only works in the creating session, and no close-out command knows the worktree exists. The orphans observed so far: `initiative-now-view-per-env-targets` after #155, and three overlays in platform-charts and tpe-stacks.
**After:** A plan started in a worktree carries `worktree: <name>`. `/plan-archive` runs `worktree-retire.sh`, which reports the worktree's state. On the user's yes it removes the worktree and the local branch and moves the overlay to `archive/working/`, or it explains why it won't.

## Non-goals
- No sweep or backfill of today's orphans. The three existing overlays can be handled by hand outside this plan.
- `agent-*` worktrees created by Agent-tool isolation are out of scope.
- The remote branch is never deleted.
- `/plan-done` gets no worktree step.

## Success criteria
- R1 [acceptance] `scripts/worktree-retire.sh <project> <name>` (check mode) makes no changes. It prints the worktree path, branch, PR state (`merged #<n>` | `open` | `none` | `unknown`), clean state and overlay path, and ends with `verdict: retirable` (exit 0) or `verdict: blocked — <reason>` (exit 1). Usage errors exit 2.
- R2 [acceptance] `--apply` on a retirable worktree runs `git worktree remove` and `git branch -D <branch>` and moves the overlay to `archive/working/<YYYY-MM-DD>-<key>.md`. It never touches the remote. If the archive name already exists, it does not overwrite. It reports the collision and leaves the overlay.
- R3 [acceptance] `--apply` changes nothing and exits 1 in each of these cases:
  - the PR is not merged, or its state is unknown (the CLI failed, or there is no PR)
  - the worktree has uncommitted changes
  - local HEAD differs from the merged PR's head commit (unpushed work)
  - the caller's cwd is inside the worktree (the message names `ExitWorktree`)
- R4 [acceptance] Merge detection reads the provider's PR state for the branch, so a squash-merged PR counts as merged. GitHub uses `gh`; Bitbucket uses `bkt`. Remote kind comes from the repo's `origin` URL.
- R5 [acceptance] A worktree that is already gone while its overlay remains yields `verdict: retirable` with only the overlay step. The overlay key follows `resolve_session_key`'s rules. For a live worktree, call `resolve_session_key <worktree-path>`. For a gone worktree, use the recorded name as-is: validated, not lowercased, the same rule as the auto key. `_sanitize_session_key` applies only to a `.agents/memory-session` marker.
- R6 [acceptance] `scripts/tests/test_worktree_retire.sh` covers R1–R5 with stubbed `gh`/`bkt` on PATH and passes under `PATH="/usr/bin:/bin:$PATH" /bin/bash`. `/bin/bash -n` passes on the new script.
- R7 [acceptance] `commands/start.md` Step 4.5 writes `worktree: <name>` into the plan frontmatter before `EnterWorktree`, and removes it if entry fails or is skipped. `commands/plan-archive.md` reads the field. When the field is present, it runs the script in check mode, asks the user, and runs `--apply` only on yes. Plan archival proceeds whatever the outcome, and Step 9 reports it.
- R8 [acceptance] `docs/file-formats.md` documents the optional `worktree:` field and overlay retirement, including the manual route: `git worktree remove`, `git branch -D` and `mv` of the overlay (Two-Path). `docs/scripts.md` has a row for the script. `bash scripts/check-docs.sh` is clean, and a `changelog.d/*.feature.md` fragment exists.
- R9 [parity] The lint warning set on the memory tree is unchanged — vs `991ce50` — and the new frontmatter field triggers no new WARN or ERROR.

## Design
- **Record:** a `worktree: <name>` field in the plan frontmatter, written by `/start` 4.5. The repo comes from the project's `memory.md` `repo_path` (`$MEMORY_DIR` expanded). The field is optional, and its absence means no worktree.
- **Mechanism:** `scripts/worktree-retire.sh <project> <name> [--apply]`, called from `/plan-archive`.
  - The script finds the worktree through `git worktree list --porcelain` (path plus branch).
  - Merged state comes from the provider: `gh pr list --head <branch> --state merged --json number,headRefOid`, or the Bitbucket equivalent through `bkt`. "Clean" means an empty `git status --porcelain` and local HEAD equal to the merged PR's `headRefOid`.
  - The overlay key comes from `resolve_session_key <path>` while the worktree exists (it honours `.agents/memory-session`). Once the worktree is gone, it is the recorded name as-is, never lowercased: `_sanitize_session_key` is for markers only. The overlay archives to `archive/working/<date>-<key>.md`.
- **Branch:** `git branch -D`, gated on merged PR plus clean tree. `-d` refuses squash-merged branches. The remote is never touched.
- Alternatives rejected:
  - Prose in the plan body: `/plan-archive` would have to parse prose.
  - Deriving the worktree from the plan slug: breaks on truncated or hand-picked names.
  - Inline prose steps in `plan-archive.md` with no script: untested git deletes.
  - Git ancestry as the merge check: misses every squash merge.
  - Always asking the user whether the PR is merged: needless toil.
  - Deleting the overlay: loses history.
  - Folding open checkpoints into `working.md` first: more logic for a rare case.
  - `-d` only: squash-merged branches pile up.
  - A sweep mode: user chose forward-only.

**Builds on:**
- `resolve_session_key` / `resolve_working_file` in `scripts/content-core.sh`
- the `archive/working/` naming used by `scripts/checkpoint-archive.sh`
- the investigation-collision pattern already in `commands/plan-archive.md`

## Decisions (locked)
- Base: `991ce50` (origin/main, v3.0.0).
- Forward-only. Retirement runs from `/plan-archive` only.
- Removal requires an explicit user yes inside `/plan-archive`. The script's default mode is read-only.

## Phases
### Phase 1 — worktree-retire.sh and its tests
- Write `scripts/worktree-retire.sh` covering:
  - argument parsing
  - `repo_path` resolution from the project's `memory.md`
  - worktree and branch lookup through porcelain
  - provider detection from `origin`, and PR state through `gh`/`bkt`
  - the clean check against the PR head
  - the cwd-inside-worktree guard
  - overlay key and archive move with collision handling
  - check and `--apply` modes, with the exit codes from R1
- Make it bash 3.2 safe, with no heredocs inside `$(...)`.
- Write `scripts/tests/test_worktree_retire.sh`, with fixture repos, linked worktrees and stub `gh`/`bkt` on PATH.
- Add the script's row to `docs/scripts.md`.

**Files touched:** `scripts/worktree-retire.sh` (new), `scripts/tests/test_worktree_retire.sh` (new), `docs/scripts.md`
**Risk:** medium
**Depends:** none
**Verify:** R1, R2, R3, R4, R5, R6 — `PATH="/usr/bin:/bin:$PATH" /bin/bash scripts/tests/test_worktree_retire.sh` passes. `/bin/bash -n scripts/worktree-retire.sh` is clean.

### Phase 2 — wire into /start, /plan-archive and docs
- `commands/start.md` Step 4.5: add `worktree: <name>` to the plan frontmatter **before** calling `EnterWorktree` (the name is the slug, known up front). If `EnterWorktree` then fails or a guard skips it, remove the line. Writing it afterwards does not work: once the session is in a worktree, Claude's Edit tool refuses main-checkout paths (observed 2026-12-14 on this plan).
- `commands/plan-archive.md`:
  - Read `worktree:` in Step 3.
  - Add a step **before Step 6**, because Step 6's no-investigation jump would skip anything placed after it. The step runs the script in check mode. If the verdict is retirable, ask, then run `--apply`. Plan archival never blocks on the outcome.
  - Add the outcome to Step 9's report.
  - In the question the user answers, say that when the folder is already missing, `--apply` runs `git worktree prune`. That clears every prunable entry in the repo, not only this one, because git has no per-entry prune. It only drops admin entries whose folders are gone, and never touches branches or commits. Mention it in `docs/file-formats.md` too.
- `docs/file-formats.md`: add the `worktree:` field to the plan frontmatter docs, and add a retirement paragraph with the manual route under Per-worktree overlays.
- Note the field in the `scripts/partials/plan-scaffold.md` frontmatter comment, then run `scripts/apply-partial.sh` so the carriers (`commands/new-plan.md`, `commands/start.md`) stay byte-identical.
- Add a `changelog.d/retire-start-worktrees.feature.md` fragment.

**Files touched:** `commands/start.md`, `commands/plan-archive.md`, `docs/file-formats.md`, `scripts/partials/plan-scaffold.md`, `commands/new-plan.md`, `changelog.d/retire-start-worktrees.feature.md` (new)
**Risk:** low
**Depends:** Phase 1
**Verify:** R7, R8, R9 — run the partial drift test, `bash scripts/check-docs.sh` and `bash scripts/lint-memory.sh`. Compare the warning set against `991ce50`, and read the edited command steps.

## Risks / open questions
- `bkt`'s output shape for merged PRs (flags, JSON fields, head commit) is unverified. Phase 1 must check `bkt pr list --help` before coding the Bitbucket branch. If it cannot report the head commit, the clean check falls back to "no unpushed commits vs upstream", and the plan records that.
- A hand-made `.agents/memory-session` marker, or a git-dir basename that git suffixed on a collision, makes the overlay key differ from the recorded name. That key is only resolvable while the worktree exists. Once the worktree is gone, the script uses the recorded name as-is.
- Feasibility (CAUTION, 2026-12-14, base `991ce50`):
  - `scripts/apply-partial.sh` writes under `$MEMORY_DIR`, not the cwd. In Phase 2, run it with `MEMORY_DIR=<worktree>` set explicitly, or hand-edit both carriers. Either way, confirm with `bash scripts/tests/test_apply_partial.sh` (byte parity; the carrier count literal stays 2).
  - The tests use stubs only, so they cannot prove real `gh`/`bkt` output shapes. `gh pr list --json number,headRefOid` is a valid field set.
  - The script must `mkdir -p archive/working`.
  - `archive/working/<date>-<key>.md` differs from checkpoint snapshot names (`<date>-<HHMM>[-slug]`). An all-digit key could look like a snapshot name, which is acceptable.
  - Test models: `test_release.sh` (a `gh` stub on PATH) and `test_worktree_feature_process.sh` (a fixture repo with a linked worktree). The test must export a sandbox `MEMORY_DIR`, and shellcheck gates the script at `-S info`.

- Opus final review (2026-12-14, range `991ce50..17d7937`), accepted and not fixed:
  - A hand-made `.agents/memory-session` in the main checkout makes `resolve_session_key` (walk-up) return the main checkout's key for a live worktree. `--apply` would then archive the main checkout's overlay. This is inherited resolver behaviour, and no script writes markers.
  - Cross-project `/start` (plan in project A, worktree in the session's repo B): `/plan-archive` resolves A's `repo_path`, finds no entry, and leaves the worktree. If A has `working.<name>.md`, the script reports it as gone and archives that overlay while the worktree is still live in B. The overlay is moved, not deleted, so it can be recovered. A follow-up could record the repo alongside `worktree:`.
  - Bitbucket Cloud's `source.commit.hash` may be a short hash, so the HEAD comparison never matches and the result is always blocked. This is fail-safe and unverifiable without `bkt`.
  - If `EnterWorktree` succeeds under a different name than the slug, the stamped field is wrong. Low risk.
