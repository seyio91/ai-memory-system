# Common workflows & troubleshooting

## Start a new engagement

One slash command in Claude does the whole thing:

```
/new-project acme-migration
```

`/new-project` scaffolds `projects/acme-migration/` from `_template`, **asks for the repo's absolute path and places the `.agents/memory-project` marker there itself** (so the project is pinned — no separate `/pin` step), then interviews you section-by-section to fill `memory.md`. Leave the path blank to skip pinning and scaffold only.

**Manual equivalent (Two-Path).** The raw script is scaffold-only; do the marker by hand:

```bash
~/.claude-memory/scripts/new-project.sh acme-migration
cd ~/code/acme-migration && mkdir -p .agents && echo acme-migration > .agents/memory-project
```

## Re-pin when the checkout moves

`/new-project` already pins the project at creation, so you rarely touch `/pin`. Use it **when the project's location changes** — the checkout moved to a new path, or you're pinning an already-scaffolded project to its repo. Run from inside the checkout:

```
/pin acme-migration
```

`/pin` (`memory-pin.sh`) writes **both directions**: the forward `.agents/memory-project` marker *and* the reverse `repo`/`repo_path` frontmatter in `memory.md` (which powers cross-project code resolution — see [Reverse map](install.md#reverse-map-project--checkout)). That reverse half is why `/pin` — not just the plain marker — is the right tool when a location changes.

Manual equivalent:

```bash
cd /new/path/to/repo && ~/.claude-memory/scripts/memory-pin.sh acme-migration
```

There is no global active-project fallback. An unpinned cwd loads no project, so multiple sessions in different repos run concurrently without colliding on a shared default.

## Group projects by client, and report a client's work

Tag each project with a **category** (a client/group), then view or report work per client. Category is **personal** — it lives only in the gitignored project `memory.md`.

```
# tag an existing project's checkout with its client:
/pin acme-eks --category acme-corp
# (new projects: /new-project asks for a category; or hand-edit the `category:` frontmatter)

# see live work grouped by client, or one client's in-flight work:
/state                     # every project, grouped by category
/state acme-corp           # just this client's live work

# report the plans created for a client in the last month (reviewing / invoicing):
/activity acme-corp --since 30d
/activity --all --since 30d   # every category
```

`/activity` counts **plans by their `created` date** within the window (scanning live and archived plans), grouped by category — a plan is one unit of work. It's independent of the task backend, and its output (`activity.md`) is gitignored/personal.

## Capture a learning mid-session

- **Claude**: just say "remember that X" — maintenance rules route it.
- **Codex**: `/checkpoint` (captures plus pulls cross-project learnings out into the right section).

## Promote a learning

```
/promote-memory
```

Asks: domain or project? If "new" domain, prompts for triggers + summary, seeds a properly frontmatter'd file. Archives `working.md` and regenerates `index.md`.

## Periodic maintenance

Run when memory feels dusty (monthly, or before a long break):

```
/lint-memory       # Content quality: contradictions, stale paths, orphans, template gaps
/reindex           # Rebuild the index from frontmatter (also runs after /promote-memory)
```

For deeper cleanup (dedup, merge, split files): tell Claude "reorganize memory" — see the procedure in [`docs/knowledge-lifecycle.md`](knowledge-lifecycle.md#reorganizing-memory).

---

## Cutting a release

Release notes are built from **news fragments**, not a hand-edited `## [Unreleased]` section.

1. **Per PR that changes behavior**, drop one fragment: `changelog.d/<id>.<kind>.md`, where
   `<kind>` is `breaking | feature | fix | upgrade` and the body is the CHANGELOG entry. Write
   it in the PR that makes the change, while the reasoning is live. Format details:
   [`changelog.d/README.md`](../changelog.d/README.md).
2. **Preview** anytime: `scripts/assemble-changelog.sh assemble` (the section) and
   `scripts/assemble-changelog.sh --bump` (the version the fragment kinds imply).
3. **Cut** it. Two ways:
   - **Automated (GitHub Actions).** When fragments land on `main`, `release-pr.yml` opens a
     "Release vX.Y.Z" PR carrying the assembled CHANGELOG (via `release.sh --prepare`). You
     review and **merge** it — that human merge is the authorization — and `release-publish.yml`
     runs `release.sh --publish` to tag, push, and create the GitHub Release. The version is
     computed from the fragment kinds. (Needs the `RELEASE_PAT` secret so the auto-opened PR
     gets CI.)
   - **Manual, from a clean `main`:** `scripts/release.sh` (version computed from fragments; pass
     one to override) — assembles into `CHANGELOG.md`, deletes the fragments in the release
     commit, tags, and pushes. Add `--ci` to also publish the GitHub Release.

An `upgrade` fragment may only **describe an existing** `migrations/<semver>-<slug>.sh` — the
suite enforces that every migration has an `UPGRADING.md` section. Never invent upgrade steps.

---

## Troubleshooting

| Symptom | Cause / Fix |
|---------|-------------|
| Memory not injected in Claude session | Hook didn't fire. Check `~/.claude/settings.json` registers `scripts/hooks/inject.sh`. Confirm output is `hookSpecificOutput.additionalContext` JSON. Working memory only injects when non-empty. |
| Identity re-injected every prompt | The post-compaction sentinel isn't being cleared, so every prompt takes the full-payload branch. Confirm `$MEMORY_DIR/.sessions/` is writable (the hook `rm -f`s the sentinel after consuming it) and that the hook can parse `session_id` from stdin. Also check the prompt isn't carrying the `@memory` trigger (`MEMORY_RELOAD_TRIGGER`). |
| Codex doesn't see project memory | The `SessionStart` hook couldn't resolve the project, or the hooks aren't installed/trusted (see [harnesses/codex.md](harnesses/codex.md)). Pin the repo with `.agents/memory-project` and launch from inside the repo tree. |
| Cross-project delegate (Codex) sees the wrong project | A Codex executor injects memory for the project resolved from its cwd. Pin the sibling repo before launching, or pass the sibling `memory.md` path in the prompt. |
| Local Codex instructions vanished | Pre-1.4.0 instance: `~/.codex/AGENTS.md` was generated and overwritten. Upgrade (`/sync-system`); migration `1.4.0-codex-agents-handoff.sh` makes it hand-owned. |
| `index.md` doesn't reflect a new file | Frontmatter missing or malformed. Run `lint-memory.sh`. Then `regenerate-index.sh`. |
| Bash heredoc fails under Codex `read-only` sandbox | Heredocs need writable `/tmp`. Use `printf` + double-quoted strings in any script that may run under restrictive sandboxes. |
| Slash command not autocompleting | Restart the Claude session — slash commands in `~/.claude/commands/` are indexed at session start. |
| `TaskCreate`/`TaskUpdate` not blocked | `block_task_tools.sh` missing from `settings.json` `PreToolUse`, not executable, or matcher typo. The matcher must be `TaskCreate\|TaskUpdate`. |
| `Agent` call with a wrong or missing `model` not denied | `agent_model_guard.sh` missing from `settings.json` `PreToolUse` (matcher `Agent`), not executable, or the guard failed open (several cases, for example a `cli:` executor; see the full list in [Claude harness](harnesses/claude.md)). Check `scripts/executor.sh --role <role> --which`; re-run `install.sh` to register it. |
