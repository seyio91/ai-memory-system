---
plan: agent-model-guard
status: done
completed: 2026-12-01
created: 2026-11-30
owner: claude (orchestrator)
task_provider: local
task_ref: guard-the-agent-tool-s-model-against-the-configured-executor-role
---

# Plan — Guard the Agent tool's model against the configured executor role

## Goal
Make the configured executor model binding on the Claude subagent plane: a `PreToolUse:Agent` hook denies an `Agent` call whose `model` is missing or does not match `executor.sh --role <role> --which` for the role its `subagent_type` implies.

**Before:** an `Agent` call with no `model` (e.g. an `Explore` scout during research) runs on the harness default model; the doctrine's `--which` step is prose only and was skipped in practice.
**After:** such a call is blocked with exit 2 and a stderr message naming the role, the expected model and the `--which` command; a call with the configured model passes unchanged.

## Non-goals
- Doctrine wording change (option 1) — user chose the guard only.
- Other harnesses (codex, copilot, antigravity, opencode) — their subagent planes have no `Agent` tool with a `model` field.
- A per-harness or per-agent-type config matrix; the role map is fixed in the script.
- Enforcing `cli:` executors (routing to `executor.sh --run`) — the `EXECUTOR_USE_SUBAGENT` fallback makes an `Agent` call legitimate there.

## Success criteria
- R1 [acceptance] With `--which` resolving `subagent:sonnet`, the hook exits 2 for `{"tool_name":"Agent","tool_input":{"subagent_type":"Explore"}}` (no model) and for `model: "opus"` on `Explore`; stderr names role `explore`, expected `sonnet`, and `scripts/executor.sh --role explore --which`.
- R2 [acceptance] Exit 0 for `model: "sonnet"` on `Explore`, on `general-purpose` (role task), and on an absent `subagent_type` (role task).
- R3 [acceptance] Role map: `Explore` → explore; `validator`, `plan-feasibility`, `auditor` → validate (the repo dispatches all three via `--role validate`); `fork`, `claude-code-guide`, `statusline-setup` → exempt (exit 0 with any or no model); everything else → task.
- R4 [acceptance] The validate role requires a `model` to be present but accepts any value — the `scope: final` pass deliberately runs a different model.
- R5 [acceptance] `--which` printing bare `subagent` expects `sonnet` (the doctrine's default); printing `cli:<name>` → exit 0; `executor.sh` missing or failing, or `python3` absent → exit 0 (fail open); a configured full model id (e.g. `subagent:claude-sonnet-5-5`) is normalised to its family alias (`opus|sonnet|haiku|fable`) before comparison, and a value with no recognisable family → exit 0 — each covered by a test.
- R6 [acceptance] `install.sh` for claude registers `PreToolUse` matcher `Agent` → `env MEMORY_DIR=… bash …/agent_model_guard.sh` in `~/.claude/settings.json`; re-install is idempotent and the stale-entry sweep knows the script name; `test_install_harness.sh` and `test_hook_mapping.sh` assert it.
- R7 [acceptance] `bash scripts/run-tests.sh` (signing off) passes in full, including shellcheck, doc-vs-code and the new suite under `PATH="/usr/bin:/bin:$PATH" /bin/bash`.
- R8 [acceptance] `docs/harnesses/claude.md` hook table and `docs/workflows.md` troubleshooting list the guard; `changelog.d/agent-model-guard.feature.md` exists.
- R9 [parity] No other hook registration changes — vs `7f2ea36` (diff of the generated `settings.json` hook entries adds only the `Agent` matcher).

## Design
- New script `harnesses/claude/hooks/agent_model_guard.sh` (Claude-only, sits beside `block_task_tools.sh`). Reads stdin JSON, extracts `tool_input.subagent_type` and `tool_input.model` with its own inline `python3 -c` nested read (`lib.sh`'s `json_field` reads top-level keys only; no `lib.sh` change, no `jq`); `python3` absent → fail open. Maps type → role, runs `bash "$MEMORY_DIR/scripts/executor.sh" --role <role> --which` capturing stdout only (fallback notices and `warn_if_same_family` go to stderr; `config.local.sh` is sourced via `_lib.sh` when `MEMORY_DIR` is set), normalises the model suffix to its family alias, compares.
- New manifest hook role `agent_model_guard = PreToolUse:Agent` with key `agent_guard_script`, wired through `_hook_register_native_json` in `scripts/drivers/hook.sh` with the `write_guard_cmd` form (`env MEMORY_DIR=$MEMORY_DIR bash $script`). The sweep marker goes in the Claude-only extension of `ours`, not the shared tuple.
- Alternative: extend `guard.sh` (infra guard) with an Agent branch → rejected: `guard.sh` is a shared cross-harness deny-list guard scoped by `AI_MEMORY_GUARD_SCOPE`; this rule is Claude-only and orchestrator-scoped.
- Alternative: warn instead of deny → rejected: PreToolUse stderr on exit 0 is not shown to the model, so a warning is invisible.
- Alternative: fail closed when `executor.sh` errors → rejected: it would block every subagent on a broken install.

**Builds on:** `harnesses/claude/hooks/block_task_tools.sh`, `scripts/drivers/hook.sh` hook-role plumbing, `scripts/executor.sh --which`.

## Decisions (locked)
- base: `7f2ea36`.
- User chose the guard (option 2) only, 2026-11-30.
- Deny = exit 2 with stderr, matching `block_task_tools.sh`.
- Phases are sequential (P2 wires the script P1 creates).

## Phases
### Phase 1 — Guard script and its tests
- Write `agent_model_guard.sh` per Design; bash 3.2 compatible; `return 0` on helper functions.
- Hermetic test suite: stub `executor.sh` via a temp `MEMORY_DIR` to return `subagent:sonnet`, `subagent`, `cli:codex`, and a failing exit; cover every row of R1–R5.

**Files touched:** `harnesses/claude/hooks/agent_model_guard.sh` (new), `scripts/tests/test_agent_model_guard.sh` (new)
**Risk:** medium
**Depends:** none
**Verify:** R1, R2, R3, R4, R5 — `PATH="/usr/bin:/bin:$PATH" /bin/bash scripts/tests/test_agent_model_guard.sh` passes; `/bin/bash -n` and shellcheck clean on the script.

### Phase 2 — Install wiring, docs, changelog
- Manifest: `agent_guard_script` key and `agent_model_guard = PreToolUse:Agent` role (placed after `infra_guard`); add the key to `KNOWN_KEYS` in `scripts/validate-manifest.sh`.
- `scripts/drivers/hook.sh` `_hook_register_native_json`, every touch point: local `agent_event/matcher/cmd` vars; role→key `case`; cmd-building `case`; python env `AIM_AGENT_EVENT/MATCHER/CMD`; the `for prefix in (…)` emission tuple (append `AGENT` last, so PreToolUse group order is block, guard, agent); the "registered …" info line; the no-python event loop and its `_hook_native_print_cmds` line; `agent_model_guard.sh` in the Claude-only `ours` extension.
- Tests, in matching order: `test_hook_mapping.sh` claude exact-string expectation; `test_install_harness.sh` script/matcher `assert_contains`, the python ordered `expected` tuples, the "exactly one entry" script loop, the no-python PreToolUse `want` list and pair count, and the sweep/updated-entry counts.
- Reference `settings.hooks.json`; docs: `docs/harnesses/claude.md` (hook table, JSON block, script-naming sentence), `docs/workflows.md` troubleshooting row, `docs/install.md` hook lists; changelog fragment.

**Files touched:** `harnesses/claude/manifest`, `harnesses/claude/settings.hooks.json`, `scripts/drivers/hook.sh`, `scripts/validate-manifest.sh`, `scripts/tests/test_install_harness.sh`, `scripts/tests/test_hook_mapping.sh`, `docs/harnesses/claude.md`, `docs/workflows.md`, `docs/install.md`, `changelog.d/agent-model-guard.feature.md` (new)
**Risk:** medium
**Depends:** Phase 1
**Verify:** R6, R7, R8, R9 — the install/mapping/validate-manifest suites pass; a claude install with `HOME` set to a temp dir shows the `Agent` matcher entry and no other hook change vs the same install at base; full `run-tests.sh` (signing off) green.

### Checkpoint
- Full gate (R7) with signing off.
- Live exercise (real write to `~/.claude/settings.json`, user approval first): re-run `install.sh` on this instance, new session, `Agent` with `Explore` and no model → denied; with `model: sonnet` → runs.
- Validator `scope: final` on Opus, then `git-cli ship --intent`; user merges.

## Risks / open questions
- Feasibility READY (base 7f2ea36). Ordering must agree in three places: the manifest `[hooks]` order vs the exact string in `test_hook_mapping.sh`; the python `for prefix` tuple; and the no-python `for ev` / `_hook_native_print_cmds` order vs the `want` list (block, guard, agent).
- Model comparison is by family alias; an `AI_MEMORY_EXECUTOR_*` value naming a model outside `opus|sonnet|haiku|fable` is not enforced (fail open).
- `validate-manifest.sh` only warns on unknown keys; check `test_validate_manifest.sh` and `test_copilot_hooks.sh` for warning-sensitive assertions after adding the key.
- The hook runs `executor.sh` plus `python3` on every `Agent` call — measured ~150–500 ms idle (final pass, 2026-11-30); accepted next to a subagent run. No explicit hook timeout in the Claude JSON, same as the infra guard.
- Subagents that themselves spawn agents (e.g. `kyverno-policy-writer`) are also subject to the guard; intended.
- If Claude Code renames the tool or the `model` field, the guard silently passes (matcher no longer fires) — same exposure as `block_task_tools.sh`.
