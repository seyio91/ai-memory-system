---
topic: ai-memory
scope: project
summary: This markdown memory system — hooks, commands, scripts, schema/wiki/scratchpad tree (source copy)
repo_path: $MEMORY_DIR
repo: https://github.com/seyio91/ai-memory-system.git
---

## What It Is
The markdown-only memory system: files + hooks + macOS-`bash`-3.2 scripts, no DB, daemon or MCP server. A **meta-project** — the tracked project *is* the tooling, and this checkout is the public source copy. Spec: `README.md` + `docs/` (`docs/harnesses/<name>.md` per harness). Single owner.

Three layers: **schema** (`identity.md`, doctrine — outranks everything), **wiki** (`domain/*.md`, `projects/*/memory.md`), **scratchpad** (`projects/*/working.md`, matured via `/promote-memory`). The engine is harness-agnostic (manifest-driven `install.sh`; claude, codex, copilot, antigravity, opencode) and versioned: consumers sync to `v*` tags, never a moving `main`.

## Commands
- `bash scripts/run-tests.sh` — the gate. Never gate on `--only` / `--changed` / `--tests-only`; `--tests-only` prints no partial-run banner.
- Locally, run the suite with signing off or the release/sync fixtures fail spuriously: `GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false GIT_CONFIG_KEY_1=tag.gpgsign GIT_CONFIG_VALUE_1=false`.
- **Full suite runs on CI only, never locally** (user rule 2026-12-02): locally run just the test files for what changed (`--only PAT`). Endpoint security makes each process start ~70ms here — the full suite takes hours locally vs ~5 min on the macOS runner.

## Conventions
- **Personal memory is gitignored — never commit it or flag it as uncommitted** (user rule). Tracked exceptions: `projects/ai-memory/` (minus `working*.md`), domain `_template`/`agent-tooling`/`codex`, skills `design-brainstorm`/`project-scan`/`skill-audit`. `.gitignore` is the authority.
- **`git-cli commit --all` skips untracked files** — `git add` new files explicitly first.
- Conventional commits with a scope: `feat(lint):`, `fix(guard):`, `docs(codex):`; housekeeping is `chore(ai-memory):`.

## Architecture Decisions
- **Hook-injected, not retrieved** — full payload on `SessionStart`, `@memory` and the first post-compaction prompt; breadcrumbs otherwise; domain files lazy-load. `SessionStart` is the once-per-session guarantee; only compaction uses a sentinel.
- **`index.md` is generated from frontmatter** inside the AUTOGEN fence and lists names + summaries only — frontmatter is the contract for catalog, lint and regeneration.
- **Decomposition rules live inline in `/new-plan`**, not by reference to `superpowers:writing-plans` — that would bind us to an ungated plugin version, and its TDD loop doesn't fit Terraform/GitOps work.
- **Task providers are a push-dominant projection** (local or Notion). Long-form lives in a named investigation, not the task. Notion refs are always the full page UUID — 8-char prefixes collide across live tasks.
- **Both plan entry points share one task-linking partial** (`scripts/partials/task-link.md`) with a byte-for-byte drift gate. Lint rule 12 flags plans with no `task_ref`; `task_ref: none` marks deliberate plan-only work.
- **The drift gate's carrier count is a hardcoded literal on purpose** — marker discovery fails open when a carrier loses its block. Bump it when adding a carrier; never make it dynamic.
- **`design-brainstorm` is the Tier-3 gate**, renamed from `brainstorming` to stop colliding with the `superpowers:brainstorming` plugin (which writes plans outside the memory tree). The *activity* is still "brainstorming".
- **An investigation is an artifact; a brainstorm is an activity.** Investigations archive with their task.
- **Durable memory names artifacts, never paths** — paths rot on archive; only live machine-consumed fields hold paths.
- **Hook layer: share the isomorphic, special-case the divergent** — no universal adapter over a bounded harness set. Codex gets a static base + chunked live injection; Antigravity a static base + whole-payload live injection.
- **Release = a git tag; no build step.** Changelog fragments are written per PR while the *why* is live — a model is kept off the CI critical path, because drafting notes at release time reconstructs intent from commit subjects.
- **Initiatives are root-level `initiatives/<slug>.md`, and the decision stream is the record (stream-first).** Plans, runbooks and memory cite stream ids. Staleness alerts persist until a stream append or `--ack` — a self-silencing warning recreates the omission it exists to catch.
- **The staleness alert covers `software_adw` Targets only — accepted.** `interactive`/`runbook` Targets have no derivable stage, and the one observed miss came from non-Target work after closure, which no stage alert can see; that gap is covered by `/checkpoint` Step 3a and accurate initiative `status:`.
- **Instance config never lives in tracked memory** — channel, provider and executor choices go in gitignored `config.local.sh`, and tracked memory ships to every consumer.
- **Executor config is keyed on role, never on harness — a `case` on `AI_MEMORY_ORCHESTRATOR` in `config.local.sh` is the per-harness override.** `subagent` is orchestrator-relative, so the harness axis is a preference, not a capability; availability is already the fallback chain.
- **An `AI_MEMORY_EXECUTOR_<ROLE>_<HARNESS>` matrix is rejected** — it buys nothing a `case` can't, and costs doc-gated rows, `--show` provenance, a test per precedence level, plus a silent fail-open: an override that never fires because a marker is missing is worse than none. Promote only if ≥3 real harness branches accumulate; task `412f6850-c619-81b6-b283-eef1797c415c`.
- **Open-sourcing removed content going forward, never by scrubbing history.**

## Known Constraints / Gotchas
- **A green suite does not prove bash 3.2** — most tests call `bash` on PATH (Homebrew 5 here); only a few suites force `/usr/bin:/bin` first. A heredoc inside `$(...)` with quotes/parens fails to parse on `/bin/bash` 3.2 (`test_memory_write_guard.sh` caught it). Run touched suites with `PATH="/usr/bin:/bin:$PATH" /bin/bash` and `/bin/bash -n` changed scripts.
- **A branch switch here is a live downgrade of the running harness.** Use `git switch -C main origin/main` or `merge --ff-only origin/main`; local `main` has been 182 commits stale. Check the channel before authoring — `release`-pinned instances get yanked back by `/sync-system`. Re-run `install.sh` after a version hop.
- **Housekeeping created on a feature branch rides that branch** — `main` has never seen branch-born files, and most of `projects/*` and `initiatives/*` is gitignored with no commit route at all. Check `git check-ignore --no-index` first.
- **A worktree forks the memory tree but `MEMORY_DIR` stays pinned to the main checkout.** Keep plan/todo bookkeeping in main.
- **For a deny-list/guard change, a green suite is where validation starts** — probe for bypasses, and check every false-positive fix for a new false negative.
- **`task_ref: none` is valid for rule 12, rejected by rule 9** — a new frontmatter value widens every rule reading it ([[preventing-drift]]).
- **`ls`/glob output is not evidence for counts or absence** — corroborate with `find` or `git ls-files`.
- **Don't baseline lint warning counts** — they move with the tree. Diff warning *sets* before/after a change. Leave stale-`working.md` and `task_ref`-less initiative WARNs (deliberate signals).
- **Copilot and antigravity take the payload whole; Claude caps it (`docs/harnesses/claude.md`).** Verify the payload's tail (`working` renders last), not just presence.
- **`config.local.sh` overrides process env** — change instance settings there, not in the shell.
- **`sync-system.sh --to <branch>` checks out the ref as-is** without fast-forwarding.
- **A tracked user-editable file bricks the release channel**, and anything tracked ships in every tag — `export-ignore` doesn't affect clone or checkout.
- **Removing a workflow's push trigger freezes its badge** — the tests badge needs `?event=pull_request`.
- **`domain/<topic>-cache/` subdirs are invisible to the catalog and to git** (`-maxdepth 1`, gitignored) — look them up by path and never reindex for them.
- **Plan-mode artifacts go to `projects/<active>/plans/`**, not the harness default plan directory.

## Pointers
- memory.md content contract (what belongs, budgets, enforcement): `wikis/memory-md-content-contract.md`.
- Env-var doc gate (what `check-docs.sh` can and cannot catch): `wikis/env-var-doc-gate.md`.
- AI-native SDLC playbook comparison (gaps, plan vs PRD, tasks each gap became): `wikis/sdlc-playbook-comparison.md`.

## Related Projects

| Project | When it's involved | It owns / entry point |
|---------|--------------------|------------------------|
| `agent-skills` | Any change to a remote-referenced skill's own content (`SKILL.md`, process, frontmatter). | The authored source of every remote skill, e.g. `renovate-manager/SKILL.md`. Not `design-brainstorm` — that is in-engine under `skills/`. |

> **This tree can only reference remote skills, never fix them** — edits under `.skill-cache/` are discarded on the next resolve. A content change is a delegated PR against `agent-skills`, and contradictions across the repo boundary are invisible to every check here.
