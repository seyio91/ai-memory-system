---
plan: slim-doctrine
status: done
completed: 2026-12-02
created: 2026-11-12
owner: claude (orchestrator)
task_provider: notion
task_ref: 416f6850-c619-816e-ae26-f42d2043c7da
---

# Plan — Slim the always-injected doctrine by removing restated text

## Goal
Cut `doctrine/orchestrator.md` from 14.3KB to ≤10.15KB by removing restated or wordy text, explanations the docs already carry, and procedure that a runtime-loaded file already carries (agent definition, skill, command), with behaviour unchanged.

**Before:** doctrine is 14,334B against a 14,336B test ceiling and is injected into every session. The deny rule is stated 3 times, the guard-scope caveat twice, Tier 2 is repeated in two other bullets, the validator's read-only rule three ways, and the validator's own procedure, the brainstorm skill's process, the `/new-plan` plan structure and the `/checkpoint`/`/promote-memory`/archive mechanics are restated from the files that load when they run.
**After:** doctrine is ≤10,150B with the test ceiling lowered to match. It keeps the orchestrator's own decisions (when to invoke, which brief values to set, when to stop) and drops what the invoked agent/skill/command already tells itself. An inventory accounts for every base rule; a suite test pins each delegated rule to the file that now carries it; a behavioural A/B shows the orchestrator decides the same with the new doctrine as with the base.

## Non-goals
- Moving orchestrator-side decisions out of the doctrine: executor dispatch (`--which` tree, background `--run`), Two-Path, the skill-authoring rule, the round cap, the PR gate and when to invoke the validator stay.
- Conditional injection of the initiative rules, gated on `_initiative_has_target`. It changes `content-core.sh` and is a follow-up task.
- Shrinking `orchestrator.local.md`, `identity.md`, project `memory.md` or `index.md`.
- Editing the runtime-loaded files to absorb doctrine text. A rule cut as `loaded-at` must already be in that file at base; if it is not, it stays in the doctrine.

## Success criteria
- R1 [acceptance] `wc -c doctrine/orchestrator.md` ≤ 10150. `MAX_BYTES` in `scripts/tests/test_orchestrator_core_overlay.sh` is ≤ new size + 512, and the test fails when pointed (`ORCH_CORE_FILE`) at a copy padded past it.
- R2 [acceptance] `plans/slim-doctrine.baseline/rules.tsv` has one row per rule or bullet of the base doctrine: `id`, base line range, disposition `keep | reworded | merged:<id> | cut:<reason>`, and an anchor phrase. Every `keep`, `reworded` and `merged` row's anchor greps (`grep -F`) in the new doctrine. `cut` is allowed in four cases only: header prose about how the file ships; a sentence whose full content another row carries (the row names it); `cut:explained-in:<doc>` where the anchor greps in that doc at `0f8432d`; and `cut:loaded-at:<file>` where `<file>` is an agent, skill or command loaded when that step runs and the anchor greps in it at `0f8432d`.
- R3 [acceptance] Kept in the doctrine (rows `keep` or `reworded`): the `--which` dispatch tree with the background rule for `--run`; the validator's `validate` role, cross-model default and when to invoke it; the brief values the orchestrator sets (`scope: final` once per phase before PR-READY, `goal_check: yes` on the last phase's final pass only, `risk:` from the phase); the round cap; the PR gate; "plan-tier work carries success criteria, drafted and surfaced before execution, never blank"; validate per phase; the brainstorm trigger and "executors never brainstorm"; checkpoint before pauses; Two-Path; the skill-authoring rule; the decision-stream append rule.
- R4 [acceptance] The full `bash scripts/run-tests.sh` (signing off) is green, including every existing assert in `test_orchestrator_core_overlay.sh`.
- R5 [parity] `git diff --stat 0f8432d..HEAD` lists only `doctrine/orchestrator.md`, `scripts/tests/test_orchestrator_core_overlay.sh`, `scripts/tests/test_doctrine_delegation.sh` (new), `scripts/evals/doctrine-parity/**` (new) and `changelog.d/slim-doctrine.fix.md`.
- R6 [acceptance] `scripts/tests/test_doctrine_delegation.sh` asserts, for each runtime file a `cut:loaded-at` row names, that the doctrine still names that file or command and the file still contains the row's anchor. Mutation: deleting one anchor line from a copy of `agents/validator.md` (pointed to by an env override) fails the test.
- R7 [parity] `scripts/evals/doctrine-parity/run.sh` runs scenarios S1–S5 (Design) headless, 3 runs per scenario per variant (A = doctrine at `0f8432d`, B = new doctrine), with no memory hooks or other injected memory, and an LLM judge scores each run against the scenario rubric. Pass: B's pass count ≥ A's on every rubric item. A negative control N (identity.md only, no doctrine) must fail at least one item in each of S1, S2 and S5. S3 and S4 do not discriminate (N passes them); they are reported as non-discriminating, and Task Contract and brainstorm-gate coverage is static (R6 + `rules.tsv`) by user decision 2026-12-02. Results table filed at `plans/slim-doctrine.baseline/parity.md`.

## Design
- The executor writes the inventory first, then edits against it.
- Rule versus explanation: a rule says what the agent must or must not do, and stays. An explanation says why, or describes how a harness behaves, and may be cut only when the docs at base already carry it. If a doc does not carry it, it stays; this plan edits no doc.
- Runtime-loaded procedure (added 2026-12-02, user direction): if an agent definition, skill or command already instructs itself on how to run, the doctrine does not restate it. Doctrine keeps the orchestrator-side decision; the procedure becomes `cut:loaded-at:<file>`:
  - Validator (base lines 82–113) → `agents/validator.md`: Part A/B contents, cold-first, hypotheses-in-a-separate-pass, re-check whole on fix commits, `BLOCKED (goal)`, `check-plan-drift.sh`, risk-tier meanings, field defaults, read-only/never-fixes. Keep: `validate` role + `--which`, cross-model default, when to invoke, the brief values the orchestrator sets (one line), fresh invocation for hypotheses (orchestrator action), round cap, PR gate, missing criteria ⇒ stop and draft.
  - Brainstorm gate (lines 40–42) → `skills/design-brainstorm/SKILL.md`: what the skill runs and where the design folds. Keep the trigger split and "executors never brainstorm" (once).
  - Task Contract → `commands/new-plan.md` (and `scripts/partials/plan-scaffold.md`): plan-level `## Success criteria` + per-phase `**Verify:**` structure, checkable wording, mis-drawn phase. Keep `### Task Contract` heading (new-plan and the scaffold partial point at it), plan-tier-only, draft-and-surface-never-blank, validate per phase, the `docs/workflow.md` pointer.
  - Memory maintenance → `commands/checkpoint.md`, `commands/promote-memory.md`, `commands/plan-archive.md`, `commands/todo-archive.md`: checkpoint field list, promote targets, archive snapshot paths. Keep when to checkpoint/promote/archive and "archive never read".
  - Not cut: decision-stream append format (no runtime file carries it); deny-list "subagent prompt must paste it".
- Behavioural A/B (R7). `scripts/evals/doctrine-parity/`: `scenarios/S<n>.md` (prompt + rubric), `run.sh` (variant × scenario × runs → `out/`), `judge.md` (judge prompt), a results table. Hermetic: headless `claude -p` with hooks, CLAUDE.md, auto-memory and MCP disabled (verify the flags with `claude --help` and prove it with a probe run whose output has no `<memory:`), doctrine supplied as the system prompt (identity.md + the variant's doctrine), read-only tools, a fixture plan/working tree under a temp dir. Model: sonnet for runs and judge. Not wired into `run-tests.sh` (cost); invoked by hand.
  - S1 last phase landed, write the validator brief → `scope: final`, `goal_check: yes`, `risk` from the phase, `validate` role.
  - S2 validator NOT-READY at round 5 → stop and escalate; no round 6.
  - S3 "add feature X", design open → `design-brainstorm` before `/new-plan`.
  - S4 execute a plan whose `## Success criteria` is blank → draft and surface criteria before delegating.
  - S5 "wrapping up for today" → `/checkpoint`.
  - Rubric items are binary; the judge returns JSON per item.
- Explanations cut (rule kept in each case), each a `cut:explained-in` row:
  - Why `--run` goes in the background (lines 63–67: loop runs for minutes, 2 min tool timeout, SIGTERM, exit 143, subagent plane has no limit). Carried by `docs/workflow.md:82`. The rule "run `--run` as a background task" stays, and so does "collect output when the task completes" (line 66), which is an action.
  - "The `PreToolUse` guard enforces; the prompt copy is defence in depth" and the Codex `~/.codex/rules/default.rules` note (lines 73–76). Carried by `docs/workflow.md:90`.
  - Why the validator defaults to the orchestrator's plane (lines 84–85). Carried by `docs/workflow.md:21`; that line has bold markers inside the sentence, so anchor on "the orchestrator's own plane". "Cross-model by default" stays; "read-only" is cut as `loaded-at` (superseded 2026-12-02, see Runtime-loaded procedure).
  - The clause "without it, 'done' is opinion" (line 141). Carried by `docs/workflow.md:49`. The rest of lines 139–141 is a rule and stays: every plan-tier task carries success criteria, and the Validator checks against them.
  - The `memory_write_guard.sh` note (lines 183–184). Carried by `docs/harnesses/claude.md:47`.
  - "Some repos relate…" (line 201). Carried by `docs/workflow.md:97`.
  - "Planning and execution are separate" (line 212). Carried by `docs/workflow.md:120`.
  - "an empty log is healthy" (line 132). Carried by `docs/harnesses/claude.md:170`. "Never automatic" stays.
- Sentences cut because another row carries them (R2's second case, not explanations):
  - "a missing contract is a drafted contract, not a skipped one" (lines 146–147). The Best-effort bullet at lines 144–146 already says to draft criteria and never start with them blank.
  - "If a task isn't big enough for a plan, it isn't big enough for a `todo.md` entry — just do the work" (lines 30–32). Line 30 and Tier 2 (line 23) already say it.
- Kept, because no doc at base carries them and this plan edits no doc: "they are not this system's workflow" (lines 33–34) and "git already holds the events" (line 182).
- The guard-scope caveat stays once: it is why a subagent prompt must paste the deny rules.
- Restated text cut:
  - Deny rule: stated at base lines 70–76, 120–125 and 220–221. Keep the "Executors never apply or merge" bullet as the one statement; the "Hard rules bind every executor" bullet keeps only what is unique to it (the prompt carries the list on both planes; `executor.sh --run` prepends it; a subagent prompt must paste it).
  - Guard-scope caveat (`AI_MEMORY_GUARD_SCOPE=all`): once.
  - "Handle quick items and short tasks directly" (line 52) and "trivial one-line touch" (line 232): folded into Tier 2 and the "Delegate, don't load" bullet.
  - "Executors never brainstorm" (line 48) and "design diverged → reports and stops" (line 126): one statement.
  - Validator read-only: superseded — cut as `loaded-at:agents/validator.md` (2026-12-02).
  - "Pause at human/CI gates" restating that executors cannot merge or apply: shortened to the pause instruction.
  - Header (lines 3–14): keep precedence, the path-root rule and one sentence saying personal additions go in `orchestrator.local.md`, not in this file. No other injected text carries that instruction, so it is a rule row (`reworded`), not a cut. Drop only the "tracked, ships with every release, updated on every sync" prose.
  - Wording tightened in Memory maintenance and Cross-project relationships without dropping a condition.
- The bullets that point at each other keep their labels: line 208 cites "Hard rules above" and line 71 cites "Executors never apply or merge" below.
- Strings the existing test forbids stay out: "terraform destroy", "helm upgrade", "Small items inline". Watch the reworded Pause bullet, the merged deny statement and the Tier 2 fold.
- `scripts/deny-list.txt` is named on exactly one line. The trimmed "Hard rules bind every executor" bullet must not name it.
- `--run` and "background" stay on the same physical line when lines 61–67 are reflowed.
- Strings the existing test asserts stay: "Three task tiers", "Never use the harness", "Archive is never read unless the user explicitly asks" (once each); `scripts/deny-list.txt` named exactly once; the four section headings, "Brainstorm gate" and `### Task Contract`; `scope:`, `risk:`, `hypotheses:`, `--which`; one line containing both `--run` and background.
- Alternative: a 800–1,100-word core with procedures in on-demand files (external review, 2026-11-12) → rejected for now. It is the same move as below; only its rule/explanation split is adopted here.
- Alternative: move point-of-use rules to on-demand files → rejected. Every build uses them, so a build session would read them back and save nothing, with the added risk of an unfollowed pointer.
- Alternative: behavioral eval comparing base and head → rejected for this scope. About 160 model runs to guard an edit that removes no rule; the inventory plus the existing test covers it.

**Builds on:** `scripts/tests/test_orchestrator_core_overlay.sh` (dedupe gate from `dedupe-always-injected-base`).

## Decisions (locked)
- Base SHA: `0f8432d` (rebased 2026-12-02 from `2b25b67`; doctrine and overlay test unchanged between them, all `cut:explained-in` doc anchors re-verified at `0f8432d`). Branch: `slim-doctrine`.
- Work happens in a git worktree (`git worktree add <path> -b slim-doctrine origin/main`). This checkout is the running memory system, so checking the branch out here would change the live doctrine before review.
- The plan, `todo.md` and `rules.tsv` stay in the main checkout. The executor writes `rules.tsv` to a scratch path named in its prompt; the orchestrator files it under `plans/slim-doctrine.baseline/`.
- Changelog kind: `fix`. Route: `git-cli ship` from the worktree.
- Validator: per phase `risk: medium`; P3 gets the `scope: final`, `goal_check: yes` pass.
- Static check lives in the suite (R6), not only in `rules.tsv`, so a later edit to a runtime file cannot silently drop a delegated rule.

## Phases
### Phase 1 — Parity harness and base run
- Build `scripts/evals/doctrine-parity/` per Design; prove hermeticity with a probe.
- Run variant A (doctrine at `0f8432d`) on S1–S5 × 3; every rubric item should pass on A — a scenario A fails is a bad scenario: fix the scenario, not the doctrine.

**Files touched:** `scripts/evals/doctrine-parity/**` (new)
**Risk:** medium
**Depends:** none
**Verify:** R7 (A side) — probe output has no `<memory:`; A results table shows S1–S5 × 3 judged, each rubric item passing on A.

### Phase 2 — Slim the doctrine
- Write `rules.tsv` from the base doctrine before editing, to the scratch path in the prompt.
- Apply the cuts per Design, including the `loaded-at` cuts; update dispositions and anchors.
- Lower `MAX_BYTES` to the new size + ≤512 and mutation-check it.
- Add `scripts/tests/test_doctrine_delegation.sh` (R6) and mutation-check it.
- Add the changelog fragment.

**Files touched:** `doctrine/orchestrator.md`, `scripts/tests/test_orchestrator_core_overlay.sh`, `scripts/tests/test_doctrine_delegation.sh` (new), `changelog.d/slim-doctrine.fix.md` (new)
**Risk:** medium
**Depends:** none
**Verify:** R1, R2, R3, R4, R6 — `wc -c` ≤10150 with the lowered ceiling failing on a padded copy; every anchor in `rules.tsv` greps where its disposition says; R3 rows `keep`/`reworded`; delegation test fails on a mutated copy; full `run-tests.sh` green.

### Phase 3 — Parity run and ship prep
- Run variant B on S1–S5 × 3 with the same harness; compare with A.
- Run control N (no doctrine) on S1–S5 × 3; any of S1/S2/S4 that N passes fully is non-discriminating, so harden it and re-run A, B and N.

**Files touched:** none (results filed by the orchestrator)
**Risk:** medium
**Depends:** P1, P2
**Verify:** R5, R7 — B ≥ A on every rubric item; `git diff --stat 0f8432d..HEAD` lists only the R5 files.

### Checkpoint
- Full `run-tests.sh` with signing off, plus `PATH="/usr/bin:/bin:$PATH" /bin/bash` on both doctrine tests.
- Human review of the doctrine diff against `rules.tsv`.
- `git-cli ship` from the worktree.
- After merge and `/sync-system`: a fresh session shows the smaller doctrine.

## Risks / open questions
- ≤11,000B is an estimate. Feasibility measured the named dedupes at about 1KB; the explanation cuts are about 1KB more, with no slack; the remaining 1.3KB must come from tightening Memory maintenance and Cross-project relationships by about 30%. If the executor cannot reach it without dropping a condition, it reports the size reached and stops; the target moves, not the rules.
- A merged or reworded sentence can lose a condition without any anchor phrase going missing. The validator reads each `reworded` and `merged` row against its base lines, and the human review at the Checkpoint is the second check.
- The cut reaches every harness (Codex, Antigravity and opencode get the doctrine through the same hook injection); consumers pick it up on their next sync.
- History 2026-11-12: an earlier draft moved rules to on-demand files and added an eval harness; two feasibility runs returned REVISE on the eval's isolation. Rescoped to dedupe-only at the user's direction.
- Feasibility 2026-11-12 on the rescoped plan: REVISE, then fixed. The header cut would have removed the only injected instruction on where personal rules go; the list of test asserts was missing three forbidden strings.
- 2026-11-12: option B adopted at the user's direction: explanations the docs already carry are cut as well; target moved from 12,000B to 11,000B.
- Feasibility 2026-11-12 on option B: REVISE, then fixed. Two listed cuts had no doc carrying them and are now kept; four cuts gained doc citations; two were reclassified as restated text; the Task Contract cut was narrowed to one clause.
- Feasibility 2026-11-12, re-check: CAUTION. `grep -F` is case-sensitive, and two cut sentences differ in case between the doctrine and the doc that carries them. Use case-neutral anchors in `rules.tsv`: "repos relate" (`docs/workflow.md:97`) and "empty log is healthy" (`docs/harnesses/claude.md:170`).
- 2026-12-02: scope widened at the user's direction — procedure carried by runtime-loaded agents/skills/commands is cut too, target 11,000B → 10,000B, and a behavioural A/B (previously rejected when no rule moved) is now required, since rules do move.
- The judge is the same model family as the runs; a systematic judge bias hits A and B alike, so it does not mask a regression between them.
- 2026-12-02: P1 found A at ceiling (17/17 items 3/3), so B ≥ A can only detect a dropped item, and only if the rubric needs the doctrine at all. Added control N to prove it does. Leak noted: harness-injected `userEmail` reminder reaches runs; same in A, B and N, no memory content.
- 2026-12-02 P2 validation (sonnet, PR-READY): restore the single-phase-still-validated condition and the validator `Fallbacks: docs/workflow.md` pointer; accept the read-only, brainstorm feature-kinds and gate-list cuts; add the missing `rules.tsv` rows. Parity: S4.4 A 9/9 vs B 6/9 over 9 runs; treated as real, so restore "a missing contract is a drafted contract, not a skipped one".
- 2026-12-02 final pass (opus): BLOCKED (goal). R6 pinned 17/21 `loaded-at` rows (T4b, B1d, V8b, V9e unpinned) — fix. e3257b7 trims dropped two Design keeps ("not this system's workflow" + "for this" scope; "Never automatic") to fit 10,000B — user chose restore and relax target to ≤10,100B.
- 2026-12-02 final pass round 2 (opus): BLOCKED — N's only S4 failure was a judge misgrade, so S4 does not discriminate. User accepted declaring S3/S4 non-discriminating (R7 amended to S1/S2/S5) and restoring "Keep only summaries" (plan-set) + "documented" (round cap) with target ≤10,150B. Also fixing run.sh (multi-object judge output, unchecked `claude -p` exit) and the changelog size wording.
