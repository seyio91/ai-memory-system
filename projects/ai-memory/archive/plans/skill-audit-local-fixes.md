---
plan: skill-audit-local-fixes
status: done
completed: 2026-12-01
created: 2026-12-01
owner: claude (orchestrator)
task_ref: none
---

# Plan — Apply skill-audit fixes 1–17 to local skills

## Goal
Apply the user-approved skill-audit fixes 1–17 (audit of 2026-12-01) to the 19 local skills under `skills/`. Evals (fix 18) and remote skills (fixes 19–31) are out of scope.

## Success criteria
- `python3 skills/skill-audit/scripts/lint_skill.py ~/.claude/skills` reports, for the touched local skills: no rule 2 fail, no rule 5 fail, no rule 9 fail; rule 10/13 candidates for skill-audit itself drop to those in non-heading, non-rules.md lines.
- Each new frontmatter hook script exits 2 on a sample blocked command and 0 on an allowed one (shown by a test invocation per hook).
- kyverno-mutating-policy and kyverno-policy-writer agree on whether `kyverno test` executes mutations, backed by a run of kyverno 1.18.0.
- No edit touches a file outside the approved fix list.
- Tracked skills (design-brainstorm, skill-audit) land via `git-cli ship` with a changelog fragment; the full suite passes.

## Design
Fixes are grouped by skill so parallel executors touch disjoint folders. Hooks follow the existing pattern in `jira-story-creator` (frontmatter `hooks.PreToolUse`, a python3 guard script in the skill's `scripts/`, exit 2 with a reason on block).

### Phase 1 — kyverno skills (fixes 1, 4, 6, 7, 9, 10, 11, 12, 13)
**Verify:** the lint shows no rule 5/9 fails and no rule 2 fail for the kyverno skills; the annotation hook blocks a policy that lacks the annotations; the mutation claim matches a kyverno 1.18.0 run.

### Phase 2 — review/okta/scan skills (fixes 2, 3a, 3b, 3c, 3e, 6, 8, 9, 10, 12, 17)
**Verify:** each hook blocks its sample and allows a read; pr-review-release names the exact script commands; no `~/Projects/ai-memory` remains in review-terraform-pr or tpe-legacy-app-onboarding.

### Phase 3 — dashboard/scrape/orchestration skills (fixes 3d, 5, 9, 10, 11, 12, 14, 15, 17)
**Verify:** must-not-miss rules sit within the first 30 body lines; the hooks behave as in Phase 2; jira-story-creator's links resolve (no rule 1 fail).

### Phase 4 — tracked skills via PR (fixes 5, 12 for design-brainstorm; 16 for skill-audit)
**Verify:** `bash scripts/run-tests.sh` passes; PR open via `git-cli ship`.

## Risks
- A frontmatter hook that is too broad blocks legitimate reads; each hook gets a negative test.
- Global deny-list guard already covers terraform/kubectl apply and merges; skill hooks add only skill-specific limits.
