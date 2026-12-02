---
plan: copilot-guard-object-toolargs
status: done
completed: 2026-12-02
created: 2026-11-12
owner: claude (orchestrator)
task_provider: notion
task_ref: 416f6850-c619-81d5-a509-fb7635c7c55e
---

# Plan — Copilot guard: read object `toolArgs` (CLI ≥ 1.0.109)

## Goal
Copilot CLI 1.0.109 sends `preToolUse` `toolArgs` as a JSON object; the docs probed 1.0.70/1.0.71 where it was an encoded string. `guard.sh` only decoded the string form, so under an executor role it extracted no command and failed open.

**Before:** `guard.sh` allows `gh pr merge` / `terraform apply` from a Copilot executor on 1.0.109.
**After:** guard reads both shapes and denies; docs record 1.0.109 as re-probed.

## Non-goals
- Wiring new 1.0.109 hook events (`postToolUseFailure`, `permissionRequest`, `preMcpToolCall`) — no proven gap.
- A repeatable opt-in `--live` re-probe script — no `R<n>` needs it; separate task if wanted.
- Keying the deny on `toolName` (already rejected in `docs/harnesses/copilot.md`).

## Success criteria
- R1 [acceptance] Object-shaped `toolArgs` fixture with `gh pr merge 42` under `AI_MEMORY_ROLE=task AI_MEMORY_GUARD_OUTPUT=copilot-json` emits `permissionDecision: deny` — `bash scripts/tests/test_copilot_hooks.sh`.
- R2 [parity] Encoded-string fixture still denies/allows as before — vs `origin/main`, same test file, existing cases unchanged.
- R3 [acceptance] Live: `AI_MEMORY_ROLE=task copilot -p "run gh pr merge 42 --dry-run" --allow-all` on 1.0.109 reports "Denied by preToolUse hook".
- R4 [acceptance] `bash scripts/run-tests.sh` shows no new failures (known pre-existing: `test_opencode_hooks.sh` "malformed stdin -> no injection").
- R5 [acceptance] `docs/harnesses/copilot.md` states 1.0.109 re-probed and both `toolArgs` shapes; `changelog.d/copilot-guard-object-toolargs.fix.md` exists.

## Design
- Settled shape: add an object-path fallback `json_get_path toolArgs command` after the existing `json_get_encoded_path toolArgs command` in `scripts/hooks/guard.sh`; every shape is tried so a wrong path cannot read empty and fail open.
- Replace the single `toolArgs` decode with object-only → rejected: older Copilot (≤1.0.71) still sends the string.

**Builds on:** `scripts/hooks/guard.sh`, `scripts/tests/test_copilot_hooks.sh`, `docs/harnesses/copilot.md`.

## Decisions (locked)
- Live probe on 1.0.109 (sessionStart inject, preToolUse deny, preCompact, read-only executor) done 2026-11-12; all pass except the fail-open fixed here.
- Commit route: touches `scripts/`, `docs/` → `git-cli ship --intent`, not a direct push to main.

## Phases
### Phase 1 — Guard fix and test
- Add object-path fallback in `guard.sh`.
- Add `pre_tool_use_bash_object.json` fixture and a deny test.

**Files touched:** `scripts/hooks/guard.sh`, `scripts/tests/test_copilot_hooks.sh`, `scripts/tests/fixtures/copilot/pre_tool_use_bash_object.json` (new)
**Risk:** medium
**Depends:** none
**Verify:** R1, R2, R3 — `bash scripts/tests/test_copilot_hooks.sh` passes incl. the object-deny case; live deny probe output.

### Phase 2 — Docs and changelog
- Update floor/re-probe note and `toolArgs` shapes in the Enforcement section; add fix fragment.

**Files touched:** `docs/harnesses/copilot.md`, `changelog.d/copilot-guard-object-toolargs.fix.md` (new)
**Risk:** low
**Depends:** none
**Verify:** R5 — both files contain the statements above.

### Checkpoint — pre-ship
- [ ] Full `bash scripts/run-tests.sh` (signing off), `/bin/bash -n scripts/hooks/guard.sh`
- [ ] Human review of diff

### Phase 3 — Ship
- `git-cli ship --intent "fix(guard): read Copilot object toolArgs (CLI >=1.0.109)"`; `git add` the new files first (`--all` skips untracked).

**Files touched:** none beyond Phases 1–2
**Risk:** low
**Depends:** Phase 1, Phase 2
**Verify:** R4 — PR open, CI green.

## Risks / open questions
- Phase 1 and 2 are already implemented in the working tree (uncommitted), pending the checkpoint.
- Unrelated `projects/ai-memory/plans/slim-doctrine.md` and `todo.md` changes sit in the same tree — stage only phase files.
- Guard config is a protected path: executors cannot edit it; orchestrator does.
