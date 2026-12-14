---
plan: give-the-auditor-sibling-repo-paths
status: done
completed: 2026-12-14
created: 2026-12-14
owner: claude (orchestrator)
task_provider: local
task_ref: give-the-auditor-sibling-repo-paths-for-cross-repo-read-claims
---

# Plan — Give the auditor sibling-repo paths for cross-repo-read claims

## Goal
`/lint-memory --audit` resolves the checkout path of every project in the audited project's `## Related Projects` table and hands them to the auditor (first and cold pass) as a `related_repos` input, so `cross-repo-read` claims are checked against the sibling repo instead of guessed or left half-verified.

**Before:** the auditor gets only `repo`; in the k8s-addons run (2026-12-01) the cold pass couldn't find the platform-sandbox checkout, so cross-repo-read claims were half-checked.
**After:** the audit prompt carries `related_repos` (name=path per resolvable sibling, plus unresolved names), the auditor brief documents the input as read-only and uses it for `cross-repo-read` evidence, and unresolved siblings surface under Obstacles.

## Non-goals
- Auditing sibling projects' `memory.md` (one project per run stays).
- Changing verdicts, reason tags, the evidence rule or the report format.
- Parsing initiative Targets as a source of siblings — the Related Projects table only.
- A shell helper/script for the resolution — the command stays prose-driven like A1 today.

## Success criteria
- R1 [acceptance] `commands/lint-memory.md` A1 has a step that reads the project's `## Related Projects` table, runs `resolve_repo_path` per listed project, and builds `related_repos`; an unresolvable sibling (no project / no `repo_path` / missing checkout) never aborts the audit — it is passed as unresolved.
- R2 [acceptance] A2's prompt input list names `related_repos` (omitted when the table is absent/empty), and A3b's "same inputs" therefore carries it to the cold pass — stated explicitly.
- R3 [acceptance] `agents/auditor.md` lists `related_repos` under `## Inputs` (optional; read-only under the same Role rules as `repo`: no checkout/switch/pull/fetch), the frontmatter `description` input list includes it, the `cross-repo-read` reason says to cite a command run against a `related_repos` path, and an unresolved or absent sibling is reported under `## Obstacles encountered` rather than guessed.
- R4 [acceptance] A sibling not in `related_repos` is not hunted for on disk — the brief says so (claims needing it go Unverified with the reason).
- R5 [acceptance] `changelog.d/` carries a fragment for the change; `bash scripts/run-tests.sh --only check_docs` and `--only executor` pass under `/bin/bash` 3.2 PATH.
- R6 [parity] `executor.sh --brief auditor` behaviour unchanged — vs `e2c0673`.

## Design
- Resolution lives in the command (orchestrator side), not the agent: A1 already resolves `repo` with `resolve_repo_path`; add step 5 doing the same per Related Projects row. Pass `related_repos` as `name=/abs/path` lines plus `unresolved: name (reason)`.
- Unresolved siblings degrade, not fail — the main repo is still auditable; the auditor records the gap under Obstacles.
- Rejected: let the auditor resolve paths itself via `_lib.sh` → moves path discovery into a read-only agent that then searches the disk, the exact failure mode seen.
- Rejected: derive siblings from initiative Targets too → wider scope; Related Projects is the documented relationship source.

**Builds on:** `commands/lint-memory.md` A1–A3b, `agents/auditor.md`, `resolve_repo_path` in `scripts/_lib.sh`, Related Projects format in `docs/file-formats.md`.

## Decisions (locked)
- Base: `e2c0673` (origin/main at start).
- Unresolved sibling → passed as unresolved, auditor notes under Obstacles; audit proceeds.
- Doctrine "delegate, don't load" is respected: the auditor is a subagent and reads siblings read-only.

## Phases
### Phase 1 — Pass related_repos through the audit
- `commands/lint-memory.md`: add A1 step 5 (parse `## Related Projects` first column, strip backticks, `resolve_repo_path` each, collect resolved + unresolved); add `related_repos` to A2's input list; note A3b carries it.
- `agents/auditor.md`: frontmatter `description` input list, `## Inputs` entry, `cross-repo-read` reason wording, Obstacles handling for unresolved/absent siblings (both `## Obstacles encountered` report templates — first pass and cold pass), no disk hunting.
- `docs/file-formats.md` Audits paragraph: one clause naming sibling checkouts if it enumerates inputs (skip if not).
- `changelog.d/give-the-auditor-sibling-repo-paths.feature.md`.

**Files touched:** `commands/lint-memory.md`, `agents/auditor.md`, `docs/file-formats.md`, `changelog.d/give-the-auditor-sibling-repo-paths.feature.md` (new)
**Risk:** low
**Depends:** none
**Verify:** R1, R2, R3, R4, R5, R6 — `grep -n related_repos commands/lint-memory.md agents/auditor.md` shows A1 step 5, A2 input list, A3b note, Inputs entry, description, cross-repo-read and Obstacles lines; `PATH="/usr/bin:/bin:$PATH" /bin/bash scripts/run-tests.sh --only check_docs` and `--only executor` pass; `git diff e2c0673 -- scripts/executor.sh` empty.

## Risks / open questions
- Related Projects first-column cells may hold prose or initiative breadcrumb rows (`docs/initiatives.md` breadcrumb row) rather than a project name — step 5 must skip rows whose cell isn't a `projects/<name>/` dir, listing them as unresolved, not erroring.
- Live proof needs a real audit run (e.g. k8s-addons) — out of plan; offer after merge.
