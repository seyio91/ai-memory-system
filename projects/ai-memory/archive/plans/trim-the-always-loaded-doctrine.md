---
plan: trim-the-always-loaded-doctrine
status: done
completed: 2026-12-07
created: 2026-12-07
owner: claude (orchestrator)
task_provider: local
task_ref: trim-the-always-loaded-doctrine
---

# Plan — Trim the always-loaded doctrine (post-#168 leftovers)

## Goal
Finish the doctrine trim that PR #168 started: tighten the cross-project section of `doctrine/orchestrator.md` (drop repetition, merge the two decision-stream rules, name both section triggers) and cut the self-rating path detail now carried by the skill partial, without losing any rule. Investigation: `doctrine-trim`.

**Before:** The cross-project section repeats the deny-list and prompt-contract rules, splits one decision-stream rule across two bullets, and its intro names only the Related Projects trigger although the decision-stream rule fires on owning an initiative Target. The self-rating bullet restates the path the `self-rating` partial already gives each skill.
**After:** The cross-project section states each rule once, names both triggers, and every rule present at `ad96e85` is still stated; the self-rating bullet keeps only "on request, never automatic"; the delegation test pins the partial; the doctrine is shorter and the overlay byte ceiling tracks it.

## Non-goals
- No change to the core "trivial one-line touch" exception — kept as the core default; the instance overlay keeps overriding it (user decision 2026-12-07).
- No `executor.sh --which` change — deferred to its own backlog task (its stdout is a parsed contract).
- No archive-mechanics cut — `test_doctrine_delegation.sh` pins `/plan-archive` and `/todo-archive` as names the doctrine must carry.
- No `docs/` pointers added (user decision 2026-12-02).

## Success criteria
- R1 [acceptance] In `doctrine/orchestrator.md`'s `## Cross-project relationships`: the string `(Hard rules above)` is gone; exactly one bullet covers the decision stream, carrying both phase-completion capture and stream-first (`D<n> proposed`, `unconfirmed:`, stream-id citation, close-out resolution); the section intro names both triggers (a `## Related Projects` row and owning a Target in an active initiative); Plan-set execution refers to the Delegate bullet's prompt instead of restating its contents.
- R2 [parity] Every rule in the cross-project section at `ad96e85` is still stated after the change: delegate-don't-load, self-contained prompt (identity hard rules, sibling `memory.md`, deny-list, task), plan-only default deliverable, keep only summaries / re-open plan on demand, trivial one-line touch exception, `docs/workflow.md` Codex cwd pointer, plan-set walk in documented order returning changed files + PR/apply action, consult initiative file before delegating, `depends_on` ordering, pause at human/CI gates and resume on confirmation, `docs/initiatives.md` pointer — vs `ad96e85`, checked rule by rule.
- R3 [acceptance] The self-rating bullet keeps "on-request only" and "never automatic" and no longer names `skills/<name>/self-rating.md`; `test_doctrine_delegation.sh` asserts `scripts/partials/self-rating.md` carries `Do not rate automatically` and `skills/<this-skill>/self-rating.md`, and that the doctrine still says on-request only.
- R4 [acceptance] `wc -c < doctrine/orchestrator.md` is lower than at `ad96e85` (10115) and `MAX_BYTES` in `test_orchestrator_core_overlay.sh` is lowered to within 300 bytes above the new size.
- R5 [acceptance] `test_doctrine_delegation.sh` and `test_orchestrator_core_overlay.sh` pass under `PATH="/usr/bin:/bin:$PATH" /bin/bash`, signing off; `bash scripts/check-docs.sh` clean; CI full suite green on the PR.
- R6 [acceptance] A `changelog.d/trim-doctrine-leftovers.fix.md` fragment exists.

## Design
- Edit-in-place of two doctrine regions plus test pinning; one PR. Merge "Decision stream at phase completion" and "Stream-first capture" into one bullet; replace "(Hard rules above)" with nothing (the deny-list rule already binds every executor); Plan-set execution says "delegate each with the same self-contained prompt, plus the plan file"; intro gains the initiative-Target trigger. "Pause at human/CI gates, resuming on confirmation" stays as is — already minimal after #168 (investigation finding 4 closed, no change).
- Self-rating bullet → "**Skill self-rating is on-request only** — never automatic." The partial (`scripts/partials/self-rating.md`) is in every first-party skill body on every harness, so the moved detail is loaded wherever a skill runs.
- Rejected: conditional injection of the cross-project section (18/25 projects need it); dropping the core trivial-touch exception (overlay already overrides; core default suits other instances).

**Builds on:** PR #168 (`slim-doctrine`), `scripts/tests/test_doctrine_delegation.sh`, `scripts/tests/test_orchestrator_core_overlay.sh`, `scripts/evals/doctrine-parity/`.

## Decisions (locked)
- base: `ad96e85` (origin/main, 2026-12-07).
- Keep the core trivial one-line touch exception (2026-12-07).
- `--which` lever deferred to a separate task (2026-12-07).

## Phases
### Phase 1 — Trim cross-project section and self-rating bullet
- Rewrite `## Cross-project relationships` per Design (R1), checking each `ad96e85` rule survives (R2).
- Shorten the self-rating bullet; add the partial anchors and the on-request assertion to `test_doctrine_delegation.sh` (R3).
- Lower `MAX_BYTES` in `test_orchestrator_core_overlay.sh` (R4).
- Add the changelog fragment (R6); run the two suites under bash 3.2 and `check-docs.sh` (R5).

**Files touched:** `doctrine/orchestrator.md`, `scripts/tests/test_doctrine_delegation.sh`, `scripts/tests/test_orchestrator_core_overlay.sh`, `changelog.d/trim-doctrine-leftovers.fix.md` (new)
**Risk:** low
**Depends:** none
**Verify:** R1, R2, R3, R4, R5, R6 — grep the cross-project section for the R1 strings, a rule-by-rule diff against `git show ad96e85:doctrine/orchestrator.md` for R2, both suites green under `/bin/bash` with signing off, `check-docs.sh` clean, fragment present.

## Risks / open questions
- Saving is small (~0.3–0.5k chars); value is one copy per rule and correct triggers.
- A rule cut from the doctrine fires only when its skill loads — self-rating only matters inside a skill run, so acceptable. Optional: run `scripts/evals/doctrine-parity/` (manual, needs LLM API access) for behavioural parity.
