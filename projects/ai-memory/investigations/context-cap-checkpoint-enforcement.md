---
doc: context-cap-checkpoint-enforcement
kind: investigation
status: open
created: 2026-11-24
owner: claude (orchestrator)
task_ref: context-cap-enforce-checkpoint-and-clear-on-large-sessions
---

# Context cap: enforce checkpoint + /clear

## Why

30-day transcript scan (2026-11-24, `~/.claude/projects/*.jsonl`, ~22k calls):

- Cache reads ≈ 54% of cost-weighted tokens; 1h cache writes ≈ 33%; output ≈ 11%. Caching already serves 99.6% of input — the lever is context volume, not caching.
- Per-call context: median 170k, p90 340k, max 557k. Calls >150k are 58% of calls and 77% of read tokens.
- Fresh-session first call: median 76k (memory payload ≈ 15k of it).
- `platform-services-sandbox`: top 6 sessions ≈ 50% of that project's cost; 120–370 calls each at 220–310k average context.

Hooks cannot run `/clear` (slash commands are user-only), so enforcement = detect, make Claude checkpoint, refuse further prompts until the user clears.

## Split (user, 2026-11-24)

- **Task 1** `context-cap-enforce-checkpoint-and-clear-on-large-sessions` — items 1, 2, 4, 5 below: measurement, soft-cap reminder, statusline, soft-cap config. No blocking.
- **Task 2** `context-cap-hard-cap-blocks-prompts-until-checkpoint-and-clear` — item 3 and the escape-hatch requirement; builds on task 1's measurement.

## Proposed design (unvalidated — run design-brainstorm at /start)

1. **Measure** — `UserPromptSubmit` hook reads `transcript_path`, last assistant `usage`: `input + cache_read + cache_creation` = what the next call re-reads.
2. **Soft cap (~150k)** — inject: "context at N k — write /checkpoint at the next natural break and tell the user to /clear".
3. **Hard cap (~250k)** — `decision: block` with "run /checkpoint then /clear"; let `/checkpoint` and `/clear` through; explicit override (prompt prefix or `AI_MEMORY_CONTEXT_CAP=off`).
4. **Statusline** — absolute tokens (`ctx 182k`), coloured at soft/hard; today `harnesses/claude/statusline.sh` shows only `used_percentage`, which hides 300k on a large window.
5. **Config** — `AI_MEMORY_CONTEXT_SOFT` / `AI_MEMORY_CONTEXT_HARD` in `config.local.sh`, documented in `docs/scripts.md` (env-var doc gate).

## Requirement: escape hatch (user, 2026-11-24)

The hard cap must never lock the user out (mid-incident, mid-plan, long debugging run). Required:

- **Per-prompt bypass** — a prompt token (e.g. leading `!cap`) lets that one prompt through at the hard cap.
- **Per-session off** — a token (e.g. `!cap off`) disables or raises the cap for the rest of this session only, recorded in a session-keyed sentinel; a new session starts capped again.
- **Global off** — `AI_MEMORY_CONTEXT_CAP=off` in `config.local.sh`.
- Every block message names the escape hatch, so the user never has to look it up.
- A bypassed session still shows the soft-cap reminder and the statusline colour — the hatch silences the block, not the signal.

## Open questions

- Thresholds: fixed tokens vs per-model; does the hard cap fire mid-plan-execution at a bad moment (needs the override)?
- Does a blocked prompt still let a slash command like `/checkpoint` through (expanded prompt text)?
- Stop-hook variant (block stop once at cap so Claude writes the checkpoint itself) vs UserPromptSubmit only; sentinel to avoid loops.
- Harness scope: Claude first; Copilot/Antigravity statuslines read context but their hooks may not block.
- Lower auto-compact threshold as a fallback — verify the setting exists before relying on it; checkpoint+clear is preferred (compaction summary is lossy, the next session gets `working.md` injected anyway).
