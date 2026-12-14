# Archived todo — ai-memory — 2026-12-07

# Todo — ai-memory

> Single source of truth for executable work on this project.
> Large items link to a plan under `plans/`.
> Tick boxes in place when done. When all items here are checked (or the orchestrator decides to roll), snapshot this file to `archive/todos/YYYY-MM-DD-<slug>.md` and reset.
> A phase that depends on another carries `(needs: Pn)`, mirrored from the plan's `**Depends:**` line — this file is what gets read on resume, so order must be legible here and not only in the plan. No annotation means independent and safe to run in parallel.

## Active

### Speed up test_lint_memory.sh → [plan](archive/plans/speed-up-test-lint-memory.md)
- [x] P1 — Baseline and shim — 3183s, 370 ok/0 FAIL, 45 execs/lint; mismatch empty (20-call + live)
- [x] P2 — Build the clean fixture once in test_lint_memory.sh (needs: P1) — 68f978b; R1=2, R2 identical, 3183→2861s
- [x] P3 — Cut process spawns in lint-memory.sh (needs: P1) — ff002d1; execs 153→77, parity clean, 1470s (−54%); PR #170 merged f0de690, CI green both OSes

### Skill-audit fixes 1–17 on local skills → [plan](archive/plans/skill-audit-local-fixes.md)
- [x] P1 — kyverno skills (gitignored, no commit)
- [x] P2 — review/okta/scan skills (project-scan rides P4 PR)
- [x] P3 — dashboard/scrape/orchestration skills (gitignored, no commit)
- [x] P4 — tracked skills via PR (design-brainstorm, skill-audit) — 117747b; targeted tests green (full suite deferred, Defender load), PR #165

### Rediscovery-cost pruning pass in the memory auditor → [plan](archive/plans/memory-audit-pruning-pass.md)
- [x] P1 — Auditor brief — 7818d7f..5cd4b66; cap hit, scope narrowed (user), final scoped Opus check READY
- [x] P2 — Command, docs, changelog (needs: P1) — 513800e, eebf32e, 2c2ffa8; Sonnet NOT-READY → fixed, Opus final PR-READY, risk fixes re-checked READY; PR #164
- [x] P3 — Live run (needs: P2) — k8s-addons 2026-12-01 audit; 7 rows applied, backup taken, size check + lint clean; R7 verified

### Agent model comes from the role config, not agent frontmatter → [plan](archive/plans/agent-model-from-role-config.md)
- [x] P1 — Model from role config — 5bfab35, PR #162 (merged 58ba7b1)

### Guard the Agent tool's model against the configured executor role → [plan](archive/plans/agent-model-guard.md)
- [x] P1 — Guard script and its tests — a25d597, validated READY round 1
- [x] P2 — Install wiring, docs, changelog (needs: P1) — f17ed5a, 19d6fd9, c5a68a7; Opus final PR-READY round 2; nits dd6d6f3; PR #161

### Domain files: apply the 2026-11-19 audit → [plan](archive/plans/domain-files-apply-the-2026-11-19-audit.md)
- [x] P1 — Wrong-today fixes
- [x] P2 — Deprecate secrets and agent-sandboxing (needs: P1)
- [x] P3 — Trim topology files (needs: P2)
- [x] P4 — Trim Kubernetes-area files and relocate gotchas (needs: P2)
- [x] P5 — Trim tool files (needs: P2)
- [x] P6 — Tracked files PR
- [x] P7 — Whole-tree checks (needs: P3, P4, P5)

### Slim the always-injected doctrine by removing restated text → [plan](archive/plans/slim-doctrine.md)
- [x] P1 — Parity harness and base run — 330435a (slim-doctrine-eval); A 17/17 items 3/3
- [x] P2 — Slim the doctrine — 2558042 (slim-doctrine); 9,998B, suite green; inventory written post-edit (diverged)
- [x] P3 — Parity run and ship prep (needs: P1, P2) — HEAD 9590de2; B4 ≥ A all items; Opus final PR-READY round 4

### Copilot guard: read object toolArgs (CLI ≥ 1.0.109) → [plan](archive/plans/copilot-guard-object-toolargs.md)
- [x] P1 — Guard fix and test
- [x] P2 — Docs and changelog
- [x] P3 — Ship (needs: P1, P2) — PR #169 merged 77e5e64; CI never triggered on the PR

### opencode: deliver commands as native slash commands → [plan](archive/plans/opencode-native-commands.md)
- [x] P1 — Spike: opencode command loading
- [x] P2 — Manifest, frontmatter, tests, docs (needs: P1) — PR #154
- [x] P3 — Live verification (needs: P2)

### Initiative format: Now view, per-env Targets, one-line status, current-rules index, progress log → [plan](archive/plans/initiative-now-view-per-env-targets.md)
- [x] P1 — Shared Target parser, new status grammar, @env, Closed rows, --tsv — e367e3f
- [x] P2 — Decision-stream metadata: topics enum, topic:, AMENDS, forward pointers — e284702
- [x] P3 — initiative-render.sh (Now, matrix, Current rules) (needs: P1, P2) — b2c4afb
- [x] P4 — Lint rules (needs: P1, P2, P3) — 8a4c7c4
- [x] P5 — Docs, template, commands, changelog (needs: P3, P4) — b59f4ea
- [x] P6 — Migration 3.0.0 (needs: P1, P2, P3, P4) — 0798c2e + fixes; PR #155 (Phases 1–6)
- [x] P7 — vault-eks hand pass (needs: P5, P6) — applied 2026-11-18

### Initiative Now view: surface user actions and blocking decisions → [plan](archive/plans/initiative-now-view-surface-user-actions-and-blocking-decisions.md)
- [x] P1 — Renderer: Now sections, decisions, sort, wording — f8b16eb..ff26657, validated round 4
- [x] P2 — Lint WARN and docs (needs: P1) — 6f063f5, d18a07d, validated round 2; full gate green (70/71, the one failure is cwd-dependent and passes from /tmp)
- [x] P3 — vault-eks hand pass (needs: P1, P2) — applied 2026-11-19 after PR #157 merged (d2b7b71)

### Initiative orchestrator → [plan](archive/plans/initiative-orchestrator.md)
- [x] P1 — Spike: naming, registration, permission modes
- [x] P2 — spawn.sh launcher (needs: P1)
- [x] P3 — Orchestrator skill (needs: P1, P2)

### Cut session-start context: MCP connectors, unused tools, skill listing, memory payload → [plan](archive/plans/cut-session-start-context.md)
- [x] P1 — Baseline measurement
- [x] P2 — Instance settings: connectors, superpowers, auto-memory (needs: P1)
- [x] P3 — Engine PR A: project-scoped skills in skills.toml — PR #166 merged
- [x] P4 — Engine PR B: slim the injected payload — PR #167 merged
- [x] P5 — Apply scopes to the live instance (needs: P2, P3) — 16 skills scoped, 56 links, global links removed, lock unchanged
- [x] P6 — Measure (needs: P2, P4, P5) — median 54,442 over 5 fresh sessions (baseline 78,421); R9 met

## Done
_(checked items stay above until the file is rolled)_
