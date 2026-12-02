---
plan: cut-session-start-context
status: done
completed: 2026-12-02
created: 2026-12-01
owner: claude (orchestrator)
task_provider: local
task_ref: cut-session-start-context-mcp-connectors-unused-tools-skill-listing-memory-payload
---

# Plan — Cut session-start context

## Goal
Cut the fixed context a main Claude session starts with from a median of about 82k tokens to 60k or less. Four changes: turn off the claude.ai connectors and the harness auto-memory, uninstall superpowers, scope repo-specific skills to their projects through `skills.toml`, and slim the injected memory payload.

**Before:** every session carries 8 unused claude.ai connectors (~13k), the superpowers plugin (hook plus skills), all 85 skills globally, the harness `MEMORY.md`, the full `working.md` checkpoints and the full index with Triggers.
**After:** connectors and auto-memory are off and superpowers is gone (systematic-debugging comes back as a pinned remote). A skill with `projects = [...]` in `skills.toml` loads only inside those repos. The payload injects only the latest checkpoint's Resume line and an index without Triggers. Median first-call context is 60k or less.

## Non-goals
- Denying built-in tools through `permissions.deny` (deferred by the user on 2026-12-01).
- Lever 5, main-thread discipline (split out to the context-cap tasks).
- Measuring or cutting subagent prefixes.
- Changing `index.md` on disk: only the injected copy is slimmed.

## Success criteria
- R1 [acceptance] `~/.claude/settings.json` has `disableClaudeAiConnectors: true` and auto-memory disabled. A fresh session's `context-breakdown.py --session <id>` shows no `mcp__claude_ai_*` tools and no harness `MEMORY.md`.
- R2 [acceptance] The superpowers plugin is uninstalled. `systematic-debugging` resolves from a pinned `skills.toml` remote entry and appears in `list-skills.sh`.
- R3 [acceptance] A `skills.toml` entry with `projects = ["a","b"]` and no `url` (authored) or with a `url` (remote) is recorded in the scope file (`skills.scope`), and `skills.lock` is untouched. `link-skills.sh` creates no global link for it and removes a stale global link it owns. `sync-project-skills.sh` symlinks it into `<repo>/.claude/skills/<name>` and `<repo>/.agents/skills/<name>` for each listed project. Covered by new cases in `test_resolve_skills.sh`, `test_link_skills.sh` and `test_sync_project_skills.sh`.
- R4 [acceptance] A scoped entry naming an unknown project, or a project with no resolvable repo, prints a WARN and is skipped (exit 0). A url-less entry naming no `skills/<name>` dir is an error. Each case has a test.
- R5 [acceptance] `sync-system.sh` and `install.sh` run the project-skill sync after resolve/link. `docs/` describes the `projects` field (the doc gate is green).
- R6 [acceptance] The injected `working` chunk carries only the latest checkpoint's heading, its `Resume` line and a pointer to `working.md`. The injected index has no Triggers column. Chunk ordering (`<memory:chunk index of>`) and the ~10k-char per-chunk cap hold. Covered in `test_render_working.sh`, `test_session_start_memory.sh` and `test_payload_slices.sh`.
- R7 [parity] Payloads for codex, copilot and antigravity keep their structure, apart from the two intended cuts — vs `ba0fe55`.
- R8 [acceptance] The full `bash scripts/run-tests.sh` passes (signing off), and touched scripts pass `/bin/bash -n`. Each engine PR carries a `changelog.d/` fragment.
- R9 [acceptance] The median first-call context of at least 5 fresh main sessions after all phases is 60k or less (`context-breakdown.py`), with the numbers recorded in the investigation.

## Design
- **Instance settings (no PR):** set `disableClaudeAiConnectors: true` in `~/.claude/settings.json` (durable, unlike `ENABLE_CLAUDEAI_MCP_SERVERS=false`), run `/plugin uninstall` for superpowers, and disable harness auto-memory after moving any fact not already in ai-memory. The settings stay out of tracked memory (instance config rule).
- **Project-scoped skills (engine PR A):**
  - `[[skills]]` gains an optional `projects = [...]`. An entry without `url` is an authored skill from `skills/` and declares scope only.
  - `resolve-skills.sh` (python, tomllib) writes the scope map to a separate file beside `skills.lock` (e.g. `.skill-cache/skills.scope`, one `name<TAB>project` row per pair). Bash scripts never parse TOML, and the lock helpers keyed on columns 1–6 stay untouched.
  - `link-skills.sh` skips scoped names and removes the global links it owns for them.
  - `sync-project-skills.sh` takes a second source, the scope map, alongside `projects/<p>/skills/`. It resolves each project's repo with `resolve_repo_path` and links in link mode. `sync-system`/`install` invoke it.
- **Payload slimming (engine PR B):** `render_working` (`scripts/formatters/working.sh`) emits only the latest checkpoint's heading, `**Resume:**` line and a pointer. The index is injected as a verbatim `cat` in `formatters/xml.sh` and `formatters/md.sh`. A shared awk filter there drops the Triggers column from the Domain table at injection, and the same goes for the separate Domain Index table in `md.sh`. `index.md` and `regenerate-index.sh` are unchanged.
- Rejected:
  - copy mode for scoped skills: copies drift from the source;
  - leaving authored skills global: no saving;
  - moving authored skills to agent-skills: a bigger migration for the same result;
  - injecting checkpoints only on plan resume: no reliable resume signal;
  - a smaller checkpoint window: still pays for history;
  - the env var for connectors: not durable.

**Builds on:** `scripts/sync-project-skills.sh` (link mode, `resolve_repo_path`), `scripts/resolve-skills.sh` + `skills.lock`, `scripts/link-skills.sh` owned-link detection, `scripts/content-core.sh` content selection, investigation `session-start-context-reduction`.

## Decisions (locked)
- base: `ba0fe5598b857768d518e74d9f82aadf74077172` (origin/main, 2026-12-01).
- Scope: levers 1–4 and 6; lever 5 split out; built-in tool denies deferred.
- systematic-debugging returns as a pinned remote `skills.toml` entry from the superpowers repo.
- Scoped skills are symlinked, never copied. Unknown projects warn and are skipped.
- Target: ≤60k median (revised from 45k because tool denies are deferred).

## Phases
### Phase 1 — Baseline measurement
- Run `~/.claude/context-breakdown.py` over the last 10 main sessions and record the median and per-component numbers in the investigation, as the before-figure for R9.

**Files touched:** `projects/ai-memory/investigations/session-start-context-reduction.md` (new)
**Risk:** low
**Depends:** none
**Verify:** R9 — the investigation has a dated baseline row with the median and the component table, taken from sessions started before any change.

### Phase 2 — Instance settings: connectors, superpowers, auto-memory
- Confirm the auto-memory settings key from the Claude Code docs. Move unique facts from every `~/.claude/projects/*/memory/MEMORY.md` into the owning project's ai-memory files (with the user's approval per project), then disable auto-memory.
- Set `disableClaudeAiConnectors: true` in `~/.claude/settings.json`.
- The user runs `/plugin uninstall superpowers`. Add the systematic-debugging remote entry to root `skills.toml`, run `resolve-skills.sh` and `link-skills.sh`.

**Files touched:** `~/.claude/settings.json` (instance), `skills.toml` (instance, gitignored), `projects/*/memory.md` (per-project fact migration)
**Risk:** medium
**Depends:** Phase 1
**Verify:** R1, R2 — on a fresh session, `context-breakdown.py` lists no `mcp__claude_ai_*` tools, no superpowers hook or skills, and no harness `MEMORY.md`, and `list-skills.sh` shows `systematic-debugging` from `.skill-cache`.

### Phase 3 — Engine PR A: project-scoped skills in skills.toml
- `resolve-skills.sh`: add a `projects` column to the manifest rows, accept url-less entries (validate `skills/<name>` exists), and write the separate scope file.
- `link-skills.sh`: skip scoped names, and add a scope-map-based rule that removes the live global links it owns for them (the existing dangling-link prune doesn't cover this).
- `sync-project-skills.sh`: read the scope map as a second source, link per project and harness, WARN and skip unknown projects or repos.
- Wire it into `sync-system.sh` and `install.sh`. Update `templates/skills.toml.example`, `docs/`, and add a `changelog.d/` feature fragment.
- Tests for R3 and R4 in the three skill suites. Ship with `git-cli ship --intent`.

**Files touched:** `scripts/resolve-skills.sh`, `scripts/link-skills.sh`, `scripts/sync-project-skills.sh`, `scripts/sync-system.sh`, `install.sh`, `templates/skills.toml.example`, `docs/scripts.md`, `docs/install.md`, `scripts/tests/test_resolve_skills.sh`, `scripts/tests/test_link_skills.sh`, `scripts/tests/test_sync_project_skills.sh`, `changelog.d/project-scoped-skills.feature.md` (new)
**Risk:** medium
**Depends:** none
**Verify:** R3, R4, R5, R8 — the named test cases pass, the full suite is green, and a dry run against the live tree lists each scoped skill's per-repo targets.

### Phase 4 — Engine PR B: slim the injected payload
- `render_working`: latest checkpoint heading + `Resume` line + pointer only.
- Index injection: an awk filter in the formatters drops the Triggers column (xml and md, including the `md.sh` Domain Index table); `index.md` on disk is unchanged.
- Check the Claude per-chunk cap and chunk ordering; check the codex, copilot and antigravity renderers for parity.
- Tests in the payload suites, a `changelog.d/` fragment, ship with `git-cli ship --intent`.

**Files touched:** `scripts/formatters/working.sh`, `scripts/formatters/xml.sh`, `scripts/formatters/md.sh`, `scripts/tests/test_render_working.sh`, `scripts/tests/test_session_start_memory.sh`, `scripts/tests/test_payload_slices.sh`, `docs/file-formats.md`, `changelog.d/slim-session-payload.feature.md` (new)
**Risk:** medium
**Depends:** none
**Verify:** R6, R7, R8 — the payload tests assert the Resume-only working chunk and the Triggers-free index, the per-harness payload diff against `ba0fe55` shows only those two changes, and the full suite is green.

### Phase 5 — Apply scopes to the live instance
- After PR A merges and the instance syncs, add `projects = [...]` to `skills.toml` for the repo-specific skills: kyverno ×6, okta ×2, tpe-legacy-app-onboarding, pr-review-release, vm-scrape-enablement, platform-drilldown-dashboard, grafana ×3, prometheus, datadog ×3, terraform-example-gen. The user confirms the project list per skill.
- Run sync and check the global links are gone and the per-repo links exist.

**Files touched:** `skills.toml` (instance, gitignored)
**Risk:** low
**Depends:** Phase 2, Phase 3
**Verify:** R3 — `ls ~/.claude/skills` no longer lists the scoped skills, and each listed repo's `.claude/skills/` has the links.

### Phase 6 — Measure
- Rerun `context-breakdown.py` over 5+ fresh main sessions and record the after-figures beside the baseline.

**Files touched:** `projects/ai-memory/investigations/session-start-context-reduction.md`
**Risk:** low
**Depends:** Phase 2, Phase 4, Phase 5
**Verify:** R9 — the investigation shows a median of 60k or less, with the component table.

## Risks / open questions
- Built-in tool denies (~27k) are deferred. If they are taken up later, note that with tool search on, the definitions may stay in the request even when denied; measure before claiming the saving.
- Dropping Triggers from the injected index may weaken lazy-loading of domain files, since Triggers are the recall keys. If domain files stop loading when relevant, inject a compact Triggers form.
- The auto-memory settings key name is not yet verified (Phase 2 confirms it from the docs).
- Scoped skills symlinked into repos need gitignore entries; `sync-project-skills.sh` only prints a reminder, so the user adds them per repo.
- Subagent prefixes (35% of spend) are not measured here.
- The python 3.11 `tomllib` requirement now also gates skill scoping (see task `don-t-seed-skills-toml-when-python3-lacks-tomllib`).
