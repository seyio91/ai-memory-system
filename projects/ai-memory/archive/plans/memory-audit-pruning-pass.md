---
plan: memory-audit-pruning-pass
status: done
completed: 2026-12-01
created: 2026-12-01
owner: claude (orchestrator)
task_provider: local
task_ref: add-a-rediscovery-cost-pruning-pass-to-the-memory-auditor
---

# Plan — Rediscovery-cost pruning pass in the memory auditor

## Goal
Extend `/lint-memory --audit` so the auditor also judges whether each true `memory.md` entry is worth its context cost, measured by how expensive it would be to rediscover. Add Duplicate and Condense verdicts, a cold second pass on the Keep rows, and an apply step that edits only the rows the user picks.

**Before:** The audit checks only whether claims are true (Wrong/Stale/Derivable/Move/Keep/Unverified). It never flags duplication with context that is always loaded, never proposes condensed text, never challenges a Keep, and edits nothing: pruning is a separate trim done by hand (platform-sandbox, 2026-11-09, investigation `memory-pruning-pass`).
**After:** `/lint-memory --audit <project>` returns per-claim verdicts that include Duplicate and Condense. Each Keep carries a rediscovery reason, and a `## Second pass` section re-judges the Keeps cold. The user then picks row numbers and the command applies exactly those, after taking a backup, then runs the size check and lint.

## Non-goals
- Auditing `domain/*.md` files (follow-up task).
- A section-size breakdown in the report header.
- A separate pruner agent, or a `--prune` flag.
- Auto-applying any verdict without the user picking it.

## Success criteria
- R1 [acceptance] `agents/auditor.md` defines Duplicate (names the always-loaded file that holds the entry) and Condense (carries replacement text). Derivable covers "already enforced in code, an ADR or a D-entry" and changelog entries (home: that file, or `git log`). Keep must name one reason from: silent failure, source read, cross-repo read, user decision, outside the repo. Move may name a project wiki page as its home.
- R2 [acceptance] The brief's inputs include absolute paths to `identity.md`, `doctrine/orchestrator.md`, `orchestrator.local.md` (optional; skipped if absent), `index.md`, plus `memory_root`, from which the auditor runs `scripts/list-skills.sh` itself for skill-list evidence. Its `claims:` line counts Duplicate and Condense. Keep and Condense evidence cells start with the command and end with `· reason: <tag>`, where the tag comes from a closed list: `silent-failure`, `source-read`, `cross-repo-read`, `user-decision`, `outside-repo`, `no-home` (the check-3 fallback only; never on Condense).
- R3 [acceptance] The brief defines a `pass: cold` mode: input is every normal input plus the Keep rows (row #, line, short claim), with no first-pass evidence. Output is a `repo:` header, then a `## Second pass` table `| # | memory.md:line | claim (short) | second verdict | evidence |` (# is the first-pass row; the first verdict is Keep by construction) under the same evidence rule, then `## Findings needing action` (keyed by first-pass row #, holding Condense text and corrected facts), then `## Obstacles encountered`. The cold-pass `repo:` header matches the main report's, including other refs read.
- R4 [acceptance] `commands/lint-memory.md` audit mode:
  - passes the new inputs;
  - dispatches the cold pass after the first, on the same validate-role plane and model;
  - appends its output to the report without altering the first table;
  - extends the A4 weak-evidence grep to the new verdicts;
  - offers the apply step.
- R5 [acceptance] The apply step:
  - never edits a line that carries more than one row automatically: it shows the proposed whole-line text and asks;
  - accepts only row numbers whose effective verdict (the user's pick where the two passes disagree) is Wrong/Stale/Derivable/Duplicate/Condense/Move;
  - copies `memory.md` to `audits/memory-<date>.bak.md` first;
  - creates a new domain file only after explicit confirmation;
  - runs `regenerate-index.sh` when a domain file was touched;
  - runs `check-memory-size.sh --file <memory.md>` and `lint-memory.sh` afterwards.
- R6 [acceptance] `docs/file-formats.md` § Audits describes the new verdicts, the second pass and the apply step, and no longer says "An audit edits nothing". A `changelog.d/<id>.feature.md` fragment exists.
- R7 [acceptance] A live `/lint-memory --audit <project>` run on one real project yields a report where:
  - every row's verdict is from the new set;
  - A4 lists no weak-evidence rows other than Unverified;
  - every Keep names a reason;
  - a `## Second pass` section is present.
- R8 [parity] Truth-check behaviour is unchanged: the Wrong/Stale/Unverified definitions, the evidence rule and named checks 1–2 read the same, and check 3 is only extended — vs `e3e546e` (`git diff e3e546e -- agents/auditor.md` touches no line of those definitions except to add verdicts).
- R9 [acceptance] `bash scripts/run-tests.sh` passes (doc gates, lint, skills).

## Design
- **Extend `agents/auditor.md`** (chosen). One brief, one audit run gives truth and cost together. Derivable and Move already cover half of pruning. Added:
  - the Duplicate and Condense verdicts;
  - a required rediscovery reason on Keep;
  - wiki as a Move home;
  - the always-loaded-context inputs;
  - a `pass: cold` section.
- **Cold pass:** re-dispatch the same brief with `pass: cold`, all normal inputs and the Keep rows (row #, line, claim) but none of the first pass's evidence, so no anchoring on its reasons. Disagreements are shown side by side in `## Second pass` and the user picks. Driver: on platform-sandbox a cold reviewer found another 6 KB the first pass had kept.
- **Apply step** in `/lint-memory` after A5:
  - The user picks rows; the orchestrator, not the auditor, edits. Edits go bottom-up by line so earlier line numbers stay valid.
  - Wrong/Stale → corrected fact; Derivable/Duplicate → delete; Condense → replacement text; Move → append to the home, with `regenerate-index.sh` for domain files.
  - Backup first, because most of `projects/**` is gitignored.
- **Split lines are the apply step's job, not the brief's** (escalation after Phase 1 hit the 5-round cap, user decision 2026-12-01). The brief only reports each row's fact, verdict and shared line number. The apply step never edits a multi-row line without confirmation. Brief-side split rules produced a new edge case in every round.
- Rejected:
  - **separate pruner agent** → duplicates the evidence and verdict machinery in a second rules file;
  - **mode flag on the auditor** → branches the brief for a cost saving nobody asked for;
  - **collapse to REMOVE/CONDENSE/KEEP** → loses the "where it already lives" home that makes a cut checkable;
  - **cold pass wins** → trusts the second agent blindly;
  - **separate cold brief** → a second rules file that drifts;
  - **report-only** → leaves the manual trim that the task exists to remove.

**Builds on:** `agents/auditor.md`, `commands/lint-memory.md` audit mode (#129), `scripts/executor.sh --brief auditor`, `scripts/list-skills.sh`, `scripts/check-memory-size.sh`, `scripts/regenerate-index.sh`, investigation `memory-pruning-pass`.

## Decisions (locked)
- base: `e3e546e` (origin/main at plan creation).
- Pruning always runs with `--audit`; there is no new flag.
- The auditor runs `bash <memory_root>/scripts/list-skills.sh` itself, so a skill-list Duplicate has a command as evidence (changed in Phase 1 fix round 1; it was first "the list is passed into the prompt").
- Keep and Unverified rows are never applied.
- No new script tests: the change is prose (agent brief and command). Proof is R7's live run.

## Phases
### Phase 1 — Auditor brief
- Inputs: add `identity`, `doctrine`, `orchestrator_local`, `index` (absolute paths) and `memory_root`.
- Verdicts table: add Duplicate and Condense; extend Derivable and Move; Keep requires a reason tag.
- Named check 3 ("cut needs a home") also covers Duplicate (name the loaded file) and Condense (give the text).
- Add a `## Cold pass` section: inputs, no first-pass evidence, `## Second pass` table shape.
- Report: `claims:` line counts; Condense text goes under Findings needing action, keyed by row #.

**Files touched:** `agents/auditor.md`
**Risk:** medium
**Depends:** none
**Verify:** R1, R2, R3, R8 — `grep -n 'Duplicate\|Condense\|pass: cold\|Second pass' agents/auditor.md` shows each definition; `git diff e3e546e -- agents/auditor.md` leaves the Wrong/Stale/Unverified rows, the evidence rule and named checks 1–2 unchanged.

### Phase 2 — Command, docs, changelog
- A1: resolve the always-loaded paths and `memory_root`.
- A2: pass them in.
- A3b: cold-pass dispatch on the same plane and model, appended as `## Second pass` together with its `## Findings needing action`, so cold Condense text reaches the apply step.
- A4: extend the grep to the new verdicts. Cold-pass rows reuse first-pass row numbers, so A4 output must say which table a flagged row came from.
- A6: the apply step per R5. A `memory.md` line carrying more than one row (first or cold pass) is never edited automatically. The step shows the line, every row on it with its verdict, and a proposed whole-line text, and applies it only after the user confirms. Keep and Unverified facts are never removed.
- `docs/file-formats.md` § Audits; `docs/workflow.md` only if its auditor sentence goes stale; changelog fragment.
- Ship via `git-cli ship --intent`.

**Files touched:** `commands/lint-memory.md`, `docs/file-formats.md`, `docs/workflow.md`, `changelog.d/memory-audit-pruning-pass.feature.md` (new)
**Risk:** medium
**Depends:** Phase 1
**Verify:** R4, R5, R6, R9 — read the A1–A6 steps against R4/R5; `grep -n 'An audit edits' docs/file-formats.md` returns nothing (it matches at base) and `grep -n 'Second pass' docs/file-formats.md` matches; `bash scripts/run-tests.sh` is green.

### Phase 3 — Live run
- Run `/lint-memory --audit <project>` on one real, unpruned project (user picks; `k8s-addons` has a 2026-11-19 baseline to compare).
- Apply only rows the user picks; confirm the backup exists and the size check and lint pass.
- Record any brief friction as a fix round on Phase 1/2.

**Files touched:** none in the repo — the run writes only to the gitignored memory tree: the chosen project's `audits/audit-YYYY-MM-DD.md` report, its `memory.md` (picked rows only, after the `audits/memory-YYYY-MM-DD.bak.md` backup), and any Move-target domain file.
**Risk:** low
**Depends:** Phase 2
**Verify:** R7 — the A4 grep on the new report lists only Unverified rows; `grep -c '^## Second pass' <report>` = 1; every Keep row's evidence names a reason.

## Risks / open questions
- The cold pass doubles agent cost per audit (accepted by the user).
- A Condense or Wrong fix written by the orchestrator could change meaning. Mitigation: the backup, plus the user picks rows after reading the proposed text.
- Follow-up: a domain-file pruning pass (capture as a task at close-out).
- Phase 1 validator round 3 (READY) open risks. Watch for these in the Phase 3 live run:
  - (1) The `source-read` vs Derivable test is judged by an auditor that already knows the string to grep, so true facts may slide to Derivable. Fix: test "found without the memory line's hint".
  - (2) A split line with both a delete row and a replace row has no full-line replacement rule.
  - (3) `list-skills.sh` omits plugin skills (they live under `~/.claude/plugins/cache`), so their Duplicates are missed. This is conservative: content is kept, not deleted.
  - (4) The cold pass may split a row and reuse its `#`.
  - (5) `no-home` can act as a reason-free Keep. Have A5 report its count.
  - Nits: Duplicate is defined per line where splitting works per row; the frontmatter calls `orchestrator_local` required.
- Phase 1 final check (READY, 5cd4b66) carries these into Phase 2/3:
  - The A4 grep must add `Duplicate|Condense`, or R7 fails.
  - A6 must expect Findings bullets keyed to cold-pass Keep rows ("needs split").
  - Risk: the brief's line rule names only `- ` and `|` entries. Numbered items (`1.`, used in rabbitmq-pas-service and tpe-kubernetes) and prose paragraphs have no stated line. Watch for this in the P3 run; a one-word brief fix would close it.
- Feasibility CAUTION (2026-12-01): the Phase 3 Verify needs a live `/lint-memory --audit` run, which has no dry-run form. It dispatches an agent and writes to the gitignored memory tree. It is not destructive, because the backup is taken first and the user picks the rows.
