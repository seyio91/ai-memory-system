---
plan: agent-model-from-role-config
status: done
completed: 2026-12-01
created: 2026-12-01
owner: claude (orchestrator)
task_provider: local
task_ref: agent-model-guard-follow-ups-model-in-validate-role-dispatch-hook-timeout-legacy-executor-var
---

# Plan — Agent model comes from the role config, not agent frontmatter

## Goal
Subagent dispatch takes its model only from the executor role config (`scripts/executor.sh --role <role> --which`), so it is harness-agnostic and passes the Agent model guard (PR #161). Today `/new-plan` and `/start` dispatch `plan-feasibility` without a model, so the guard denies the first call, and the canonical `agents/*.md` pin Claude model names that mean nothing on other harnesses.

**Before:** the plan-feasibility step names no model and is denied by the guard on first dispatch; every `agents/*.md` carries a Claude `model:` line; `/lint-memory` passes no model for the `auditor` when `--which` prints bare `subagent`.
**After:** no `agents/*.md` carries `model:`; the plan-feasibility step in `/new-plan` and `/start` and the auditor step in `/lint-memory` resolve the model with `--which` and always name one on the `Agent` call.

## Non-goals
- Hook `"timeout"` on the Claude guard entries — split off as task `claude-guard-hooks-5s-timeout-without-noisy-upgrade-report`.
- Changing `agent_model_guard.sh` or its role mapping.
- Dropping a live `AI_MEMORY_EXECUTOR` line from `config.local.sh` — there is none (lines 27 and 30 are commented examples); that task item closes with no change.

## Success criteria
- R1 [acceptance] `grep -c '^model:' agents/*.md` prints 0 for every file.
- R2 [acceptance] `scripts/partials/plan-feasibility.md` step 2 resolves the plane with `executor.sh --role validate --which` and names a model on the `Agent` call for both `subagent:<model>` and bare `subagent` (→ `sonnet`); `cli:<name>` keeps the `--run --brief plan-feasibility` call as a background task.
- R3 [acceptance] The plan-feasibility block in `commands/new-plan.md` and `commands/start.md` is byte-identical to the partial (`apply-partial.sh --all --partial plan-feasibility` reports no further change; the drift gate passes).
- R4 [acceptance] `commands/lint-memory.md` names a model on the `auditor` Agent call when `--which` prints bare `subagent` (`sonnet`).
- R5 [acceptance] `changelog.d/<id>.fix.md` exists and describes the change.
- R6 [acceptance] `bash scripts/run-tests.sh` (signing disabled via `GIT_CONFIG_COUNT`) is green, including `test_agent_model_guard.sh`.

## Design
- Model source of truth is the role config resolved by `--which`; callers pass it on every `Agent` call. Agent definitions carry no model.
- Guard accepts a missing model when the agent frontmatter sets one → rejected: frontmatter `model:` is Claude-specific in a harness-agnostic store, and it would let `validator` run unnamed, bypassing the fix-round/final model choice.
- Exempt only `plan-feasibility`/`auditor` from the missing-model deny → rejected for the same frontmatter dependency.

**Builds on:** PR #161 (`harnesses/claude/hooks/agent_model_guard.sh`), `scripts/partials/plan-feasibility.md`, `scripts/apply-partial.sh`, `commands/lint-memory.md`.

## Decisions (locked)
- base: `9605fbd3d64df15085710c655b8d2c65df873a9c` (origin/main at plan time).
- Remove `model:` from all seven `agents/*.md`, task agents included — the guard requires every call to name a model, so the field is dead on Claude and wrong elsewhere (user, 2026-12-01).
- `apply-partial.sh --all` defaults to the `self-rating` partial; regenerate with `--partial plan-feasibility`.
- Ships as one PR via `git-cli ship --intent`, `fix` changelog fragment.

## Phases
### Phase 1 — Model from role config
- Delete the `model:` frontmatter line from every `agents/*.md`.
- Rewrite step 2 of `scripts/partials/plan-feasibility.md` per R2; run `bash scripts/apply-partial.sh --all --partial plan-feasibility`.
- Edit `commands/lint-memory.md:19` so the `auditor` call passes the `--which` model, `sonnet` on bare `subagent`.
- Add `changelog.d/agent-model-from-role.fix.md`.
- Run the full suite; ship the PR.

**Files touched:** `agents/*.md`, `scripts/partials/plan-feasibility.md`, `commands/new-plan.md`, `commands/start.md`, `commands/lint-memory.md`, `changelog.d/agent-model-from-role.fix.md` (new)
**Risk:** low
**Depends:** none
**Verify:** R1, R2, R3, R4, R5, R6 — grep shows no `model:` in `agents/*.md`; the partial and both carriers match; `run-tests.sh` green.

## Risks / open questions
- A caller with no hook installed (or a non-Claude harness reading `agents/`) that relied on the frontmatter model now gets the session/harness default — intended; the role config is the only source.
