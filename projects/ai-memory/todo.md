# Todo — ai-memory

> Single source of truth for executable work on this project.
> Large items link to a plan under `plans/`.
> Tick boxes in place when done. When all items here are checked (or the orchestrator decides to roll), snapshot this file to `archive/todos/YYYY-MM-DD-<slug>.md` and reset.
> A phase that depends on another carries `(needs: Pn)`, mirrored from the plan's `**Depends:**` line — this file is what gets read on resume, so order must be legible here and not only in the plan. No annotation means independent and safe to run in parallel.

## Active

### Trim the always-loaded doctrine → [plan](archive/plans/trim-the-always-loaded-doctrine.md)
- [x] P1 — Trim cross-project section and self-rating bullet — PR #171 (Opus final PR-READY), CI pending

### Retire /start worktrees and their working overlays at plan close-out → [plan](archive/plans/retire-start-worktrees-at-plan-close-out.md)
- [x] P1 — worktree-retire.sh and its tests — b2a6592+b1bcda5, fix-round PR-READY (2 rounds)
- [x] P2 — wire into /start, /plan-archive and docs (needs: P1) — 17d7937+6cce408, Opus final PR-READY (round 5), +ff4f45b SIGPIPE fix — PR #173 merged (9756412), CI green; worktree retired

### Give the auditor sibling-repo paths for cross-repo-read claims → [plan](archive/plans/give-the-auditor-sibling-repo-paths.md)
- [x] P1 — Pass related_repos through the audit — 0e8898c+fix, Opus final PR-READY, fix-round PR-READY — PR #175, CI pending

## Done
_(checked items stay above until the file is rolled)_
