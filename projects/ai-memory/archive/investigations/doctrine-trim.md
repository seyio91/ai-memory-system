---
doc: doctrine-trim
status: open
created: 2026-12-02
task_ref: trim-the-always-loaded-doctrine
---

# Investigation — trim the always-loaded doctrine

Cut only text that something already **auto-loads at the point of use** (skill listing, command bodies, subagent prompts). No pointers to `docs/` — those are not loaded at startup (user decision 2026-12-02).

## Status — re-scoped 2026-12-07

PR #168 (`fix(doctrine): slim the always-injected orchestrator doctrine by ~30%`, merged 2026-12-02) landed the bulk of the original cuts: `doctrine/orchestrator.md` 14.3k → 10.1k chars. Brainstorm gate 894 → 451, Task Contract 1,365 → 854, validator/contract procedure delegated to `agents/validator.md`, the `design-brainstorm` skill and the plan commands, pinned by `scripts/tests/test_doctrine_delegation.sh`; overlay ceiling in `test_orchestrator_core_overlay.sh` lowered to 10500. No new `docs/` pointers (7 before, 7 after). This file now tracks only what #168 left.

## Remaining — cross-project section (1,780 chars)

Audit 2026-12-02, re-checked against the post-#168 text 2026-12-07; all six still apply:

1. "For a trivial one-line touch, just read the single file" vs the instance overlay — **decided 2026-12-07: keep in core**; the overlay override is the intended pattern.
2. "carry the deny-list (Hard rules above)" repeats "Hard rules bind every executor" — drop the parenthetical.
3. Plan-set execution restates the self-contained prompt contract — "same self-contained prompt".
4. "Pause at human/CI gates" — already reduced to pause + resume by #168; no change.
5. "Decision stream at phase completion" + "Stream-first capture" are one rule — merge.
6. Section intro names one trigger (Related Projects row); the decision-stream bullets trigger on owning an initiative Target — name both.

~0.5k saved. Conditional injection of this section stays rejected (18/25 projects carry `## Related Projects`).

## Remaining — small cuts

| Item | Replacement home | Keep | Saves |
|---|---|---|---|
| Self-rating path detail | `scripts/partials/self-rating.md` in each skill | "on request only, never automatic" | ~0.1k |

Dropped: archive mechanics — `test_doctrine_delegation.sh` pins `/plan-archive` and `/todo-archive` as doctrine names. Also dropped: "delivered in a fresh invocation" and "validator re-runs both parts on fix commits" — these are orchestrator-side invocation rules, absent from `agents/validator.md`; they stay in the doctrine.

## Optional engine lever — deferred to task `executor-sh-which-prints-delegation-steps` (2026-12-07)

`executor.sh --which` prints the delegation steps next to its answer (subagent vs `cli:`, background run, paste deny-list), so the doctrine keeps only "run `--which` and follow it". ~1.2k. Not done by #168.

## Expected result

~0.7k prose, ~1.9k with the `--which` lever (on a 10.1k doctrine). Main value: no core/overlay contradiction, correct cross-project triggers, one copy of each rule.

## Constraints

- Engine file → `git-cli ship --intent` PR + `changelog.d/` fragment.
- Keep `test_doctrine_delegation.sh` and `test_orchestrator_core_overlay.sh` green; extend the delegation test for any newly moved rule.
- Doctrine ships to codex/copilot/antigravity too — confirm each cut's replacement loads there (not verified by #168).
- `scripts/evals/doctrine-parity/` (from #168) is the A/B check for behavioral parity after the cuts.
