# Scripts reference

| Script | Purpose | Common invocations |
|--------|---------|---------------------|
| `manifest.sh` | Parse a harness manifest (sourced) | `manifest_get <file> <key>`, `manifest_keys <file>` |
| `validate-manifest.sh` | Static-check harness manifests | `validate-manifest.sh [<file>]` (exit 1 on ERROR) |
| `payload-slices.py` | Shared line-boundary payload slicer (stdlib-only); `emit_hook_chunk` in `hooks/lib.sh` calls it for chunked delivery | `AI_MEMORY_CHUNK_INDEX=<i> AI_MEMORY_CHUNK_TOTAL=<n> payload-slices.py < payload` (emit mode), `payload-slices.py --count < payload` (prints slice count) |
| `build-context-md.sh` | Build the md context (AGENTS.md-style) from the memory tree | `build-context-md.sh <out> <label> [overlay]` — generic `refresh=launch` builder; no registered consumer since the codex SessionStart flip |
| `drivers/{hook,file}.sh` | Archetype install drivers (sourced by install.sh) | `driver_install`, `driver_notes` |
| `link-command-skills.sh` | Deliver command bodies AS skills (`commands=skill`) | `link-command-skills.sh <commands-src> [skills-dir]` |
| `resolve-skills.sh` | Materialize remote skills from `skills.toml` into `.skill-cache/` (pinned by `skills.lock`). An optional `projects = ["a","b"]` scopes a skill; an entry without `url` is an authored skill from `skills/<name>` that declares scope only (needs `projects` and an existing `skills/<name>` dir, never fetched or locked). Rewrites `.skill-cache/skills.scope` (`name<TAB>project` rows) on every resolve | `resolve-skills.sh [--update] [--dry-run] [--list]` |
| `link-skills.sh` | Link skills into a harness skills dir; creates no global link for a name in `skills.scope` and removes a live global link it owns for one | `link-skills.sh [--dry-run] [TARGET_DIR]` |
| `sync-project-skills.sh` | Link project-scoped skills into each project's repo (`.claude/skills`, `.agents/skills`), from `projects/<p>/skills/` and from `skills.scope`. An unknown project or one with no resolvable repo warns and is skipped (exit 0). In link mode it removes per-repo links it owns that are no longer scoped (target directly in a skill root, the cache or `projects/<p>/skills/`); real dirs, copies and foreign links are never touched. Run by `install.sh` and `sync-system.sh` after the global link; a failure there warns and does not abort | `sync-project-skills.sh [--harness claude\|codex\|all] [--mode link\|copy] [--dry-run] [--list] [<project>...]` |
| `gen-commands-doc.sh` | Render a "Memory Commands" reference (`commands=doc`) | `gen-commands-doc.sh <commands-src> <out-file>` |
| `apply-partial.sh` | Inject or re-sync a managed partial block in a skill or markdown carrier | `apply-partial.sh --skill <name> [--partial <name>] [--force]`; `apply-partial.sh --file <path> [--partial <name>] [--force]`; `apply-partial.sh --all [--partial <name>]` |
| `codex-mem.sh` | Run codex (executor sandbox/network flags; memory injects via the SessionStart hook, no file build) | `codex-mem.sh`, `codex-mem.sh exec --sandbox read-only "..."` |
| `codex-mem-checkpoint.sh` | Emit checkpoint scaffold | TTY → opens `$EDITOR`; `--for-codex` → stdout for Codex to consume |
| `agy.sh` | Antigravity launch wrapper (build context + `exec agy`) | `agy.sh [agy args...]` (alias `agy` to it) |
| `executor.sh` | Resolve + dispatch the configured executor/validator (manifest-driven) | `executor.sh [--role task\|explore\|validate] --which \| --run [--clean] [--brief <name>] "<prompt>" \| --show`; `--clean` emits only the final agent message (needs the harness's `exec_last_message`); `--brief <name>` (validate role only, `^[a-z0-9][a-z0-9-]*$`) prepends `agents/<name>.md` instead of `agents/validator.md` |
| `regenerate-index.sh` | Rebuild `index.md` AUTOGEN block | `regenerate-index.sh` (idempotent) |
| `regenerate-state.sh` | Derive the on-demand **In Flight** snapshot (`/state`), grouped by category | `regenerate-state.sh [--stdout]`, `regenerate-state.sh <category> --stdout` → `state.md` (gitignored) |
| `regenerate-activity.sh` | **Activity report** (`/activity`) — plans created in a window, grouped by category | `regenerate-activity.sh (<category>\|--all) [--since <N>[d]] [--stdout]` → `activity.md` (gitignored) |
| `initiative-status.sh` | Derive one initiative's local Target readiness table; `--tsv` prints one tab-separated line per Target (id, stage, deps-satisfied yes/no, next, blocked_by, unsatisfied edges with reasons, authored state; absent values `-`) and nothing else, read-only | `initiative-status.sh [--ack\|--list-proposed\|--tsv] <slug>` |
| `initiative-render.sh` | Render an initiative's derived views (Now, Environment matrix, Current rules) into `<!-- BEGIN/END AUTOGEN initiative-render:<now\|matrix\|rules> -->` fences; no date in the output, bytes outside fences untouched; refuses a symlinked file | `initiative-render.sh <slug>` (print), `initiative-render.sh <slug> --write` (in place; inserts missing sections), `initiative-render.sh <slug> --check` (exit 0 fresh, 1 stale/missing/orphan); a matrix fence left after `envs:` is removed is an orphan and `--write` deletes it |
| `lint-memory.sh` | Mechanical lint | exit 0 if clean, 1 if any WARN/ERROR |
| `archive-cleanup.sh` | Prune old `archive/` files | `archive-cleanup.sh [--all-projects] [--days N]` (dry-run, then confirm) |
| `sync-system.sh` | Sync an instance to its configured channel, run pending migrations, resolve skills (cached; `--update` re-fetches), then re-run `install.sh` | `sync-system.sh`, `sync-system.sh --to <ref>`, `sync-system.sh --to=<ref>`, `sync-system.sh --dry-run`, `sync-system.sh --no-pull`, `sync-system.sh --update`; `--to` with `--no-pull` is a usage error (exit 2) |
| `release.sh` | Orchestrator-only release cut; refuses when `AI_MEMORY_ROLE` is set. Consumes `changelog.d/` fragments when present (assembles the section + deletes them in the release commit) and computes the version from them when `<version>` is omitted. Also drives the CI release: `--prepare` assembles on a `release/*` branch (no tag/push, refuses on main) and `--publish` tags the merged release commit + creates the GitHub Release (idempotent) | `release.sh [<version>] [--ci] [--dry-run] [--no-push]`; CI-split: `release.sh [<version>] --prepare`, `release.sh <version> --publish` |
| `worktree-retire.sh` | Retire a `/start` worktree at plan close-out. Check mode (default) is read-only: prints worktree, branch, PR state (via `gh`/`bkt`, from the `origin` URL), clean state and overlay, then `verdict: retirable` (exit 0) or `verdict: blocked — <reason>` (exit 1). `--apply` removes the worktree, runs `git branch -D`, and moves `working.<key>.md` to `archive/working/<date>-<key>.md` (never overwrites, never touches the remote). Blocks on an unmerged or unknown PR, a dirty tree, unpushed work, or a cwd inside the worktree. A gone worktree with a surviving overlay retires the overlay alone | `worktree-retire.sh <project> <worktree-name> [--apply]` (exit 2 on usage error) |
| `assemble-changelog.sh` | Turn `changelog.d/<id>.<kind>.md` news fragments into a CHANGELOG section, and compute the next version from the fragment kinds. Pure (no tree mutation); `release.sh` calls it | `assemble-changelog.sh [--dir <changelog.d>] assemble\|--bump\|--check` (exit 0 ok, 1 invalid fragments, 2 none) |
| `migrations/` | Forward-only instance migrations; see [Migrations](../migrations/README.md) | `migrations/<semver>-<slug>.sh` |
| `new-project.sh` | Scaffold a new project from `_template`, filling in the name (`[A-Za-z0-9._-]`, no leading `.`); pin a repo with `memory-pin.sh` → `.agents/memory-project` to activate | `new-project.sh <name>` |
| `memory-pin.sh` | Pin a checkout ↔ project (forward `.agents/memory-project` marker + reverse `repo`/`repo_path`); `--category` sets the project's category; migrates a legacy `.claude` marker | `memory-pin.sh <name> [--category <client>]` (run from inside the checkout) |
| `migrate-marker.sh` | Migrate pinned checkouts `.claude/memory-project` → `.agents/memory-project` (walks each project's reverse map) | `migrate-marker.sh` (dry-run), `migrate-marker.sh --apply` |
| `_lib.sh` | Shared helpers (sourced) | `detect_active_project`, `extract_fm_field`, `projects_root`, `resolve_repo_path` |
| `taskctl` | Bash wrapper for the task-provider CLI (used by `/task`, `/start`) | `taskctl <capture\|list\|get\|update\|set-status\|ping> ...` |
| `taskprovider/` | Python (stdlib-only) task-provider CLI — see [Task-provider layer](task-provider.md) | `PYTHONPATH=$MEMORY_DIR/scripts python3 -m taskprovider <verb>`; tests: `cd scripts && python3 -m unittest discover -s taskprovider/tests -t .` |
| `check-memory-size.sh` | Byte/line budget on a `memory.md` (`--file`), and session-payload chunk-cap overflow (`--payload`, shells out to `hooks/render-session-payload.sh` + `payload-slices.py --count`) | `check-memory-size.sh --file <memory.md> [<file>...]`; `check-memory-size.sh --payload <project> [<project>...] [--working <path>]` (`--working` needs exactly one project) (exit 0 clean, 1 findings, 2 usage) |
| `check-plan-drift.sh` | Plan scope-drift gate: changed files in a range vs the union of the plan's `Files touched` globs (`--phase N` narrows; `projects/<plan-project>/**` ignored when `--repo` shares the memory root or is a memory tree; `dir/` = whole dir, `*` crosses `/`, fenced blocks skipped; cutover `PLAN_CONTRACT_SINCE` in `_lib.sh`) | `check-plan-drift.sh <plan> --repo <path> --range <a...b> [--phase N]` (exit 0 clean, 1 drift, 3 pre-cutover plan, 2 anything else) |
| `check-docs.sh` | Assert the env-var table below matches the code (forward + strict-consumer axes) | `check-docs.sh [root]` (exit 0 clean, 1 findings, 2 setup error) |
| `run-tests.sh` | Suite runner: shell tests → python tests → lint → skills → doc-vs-code → shellcheck. Gates on all six. Shell test files run in parallel (`AI_MEMORY_TEST_JOBS`); results still print in file order | `run-tests.sh [--no-lint] [--tests-only] [--only PAT] [--changed [REF]] [-v]` (exit 0 clean, 1 otherwise) |
| `tests/*` | Dependency-free shell tests (bash 3.2) | `for t in scripts/tests/test_*.sh; do bash "$t"; done` |

### Selecting a subset locally

A full run is ~179s, and it is heavily skewed — `test_install_harness.sh` alone is 67s (40%),
the top three files are 60%, and the median test is 0.24s. `--only PAT` (repeatable) and
`--changed [REF]` cut that to seconds for a typical edit; `--changed` maps a changed file to
tests by naming convention (`foo-bar.sh` → `test_foo_bar.sh`) unioned with a basename grep
across the suite, which is what catches shared libs like `hooks/lib.sh`.

**Selection is a local fast path, never a gate.** CI (`.github/workflows/tests.yml`) runs the
full suite on ubuntu **and** macos for every PR and push to `main`, and that is what gates
merges. A selecting run prints a `SELECTED RUN` banner and a closing `*** NOT A FULL RUN ***`
line so a partial pass cannot be misread as green, and a changed shell script that maps to no
test at all is reported as `UNMAPPED` and **exits non-zero** — an edit no test covers is a
finding, not a pass.

`--tests-only` skips lint/skills/doc-vs-code/shellcheck, but those total only ~12s; `--no-lint`
saves ~1.1s and is a correctness toggle, not a speed control.

All scripts target macOS `bash` 3.2 (no `mapfile`, no associative arrays) and resolve the memory tree via `MEMORY_DIR`. Each test sets `MEMORY_DIR` to a `mktemp -d` sandbox so the suite never touches real memory; the hook's state dir derives from it (`$MEMORY_DIR/.sessions`).

## Static analysis (shellcheck)

`run-tests.sh` ends with a `== shellcheck ==` stage that gates the suite's exit code.
It runs **two invocations against the single root `.shellcheckrc`**:

| Scope | Floor | Why |
|-------|-------|-----|
| `scripts/` + `harnesses/` (excluding `scripts/tests/`) | `-S info` | `SC2086` (unquoted expansion → word-split/glob) is **`info`-level**. A `warning` floor could never fire on the most consequential shell bug class. |
| `scripts/tests/` | `-S warning` | Their info-level hits are test idioms: `SC2015` (`[ c ] && _ok … \|\| _bad …`, where `_ok` always returns 0) and `SC2030`/`SC2031` (deliberate subshell isolation). |

Do **not** add a `scripts/tests/.shellcheckrc`. The nearest rc **replaces** the root one
rather than merging with it, so a disable added at the root later would silently stop
applying to tests. The two floors come from two invocations, not two rc files.

### The four repo-wide disables

`.shellcheckrc` silences exactly four codes, each with a comment saying why:

- **`SC1091`, `SC1090`** — "source not followed". The `. "$SCRIPT_DIR/_lib.sh"` idiom is
  resolved at runtime and is unanalysable by design (76 hits).
- **`SC2016`** — single quotes intentionally suppress expansion (heredocs, `awk`/`perl` bodies).
- **`SC2034`** — variables set for a sourced `_lib.sh`, or captures that exist only to
  swallow stdout while an exit code is asserted.

Everything else fires. Site-specific exemptions are **inline**, never added to the rc:

```sh
# shellcheck disable=SC2086  # deliberate word-split, IFS=: scoped
set -- $roots
```

An inline disable must carry a justification and must be true. We deliberately rejected a
`.shellcheck-baseline` of accepted findings: a baseline rots, gets regenerated on autopilot,
and becomes an artefact that *records* a verification instead of performing one.

### Two things this gate is not

**It is not a substitute for a test.** shellcheck cannot see the `set -e` last-statement
class — `[ -n "$x" ] && cmd` as a function's trailing statement returns 1 and, under
`set -euo pipefail`, kills the caller. That bug shipped in `drivers/hook.sh` and is invisible
at every severity, including `-o all` with `check-set-e-suppressed`. The control for it is a
behavioural test (`test_install_harness.sh`, the `noguard` harness).

**A finding is a question, not an instruction.** `SC2155` on
`export AI_MEMORY_PROJECT="$(detect_active_project)"` in `agy.sh` is correct that the exit
status is masked — and the masking is deliberate, because `agy.sh` runs `set -euo pipefail`
and the launcher must start with no project pinned. "Fixing" it would introduce exactly the
abort class above. It carries an inline disable stating that reason.

### Dev-only dependency

shellcheck is **dev/CI-only**; the runtime bet is zero dependencies. When the binary is
absent the stage prints a notice and **skips without gating**, so a fresh machine or a
consumer instance running the suite never fails for lacking a linter.

## Doc-vs-code consistency (check-docs.sh)

`run-tests.sh` has a `== doc-vs-code ==` stage that gates the suite's exit code. Nothing else
tests a doc against the code it describes, and doc rot here is a recorded, recurring gotcha.

The **Environment overrides** table below is the input. Being structured
(`Var | Default | Used by`), it yields two mechanical assertions:

| Axis | Assertion | Catches |
|------|-----------|---------|
| **forward** | every documented var appears somewhere in the code roots | a var renamed or deleted but left documented |
| **strict** | every documented var appears in the script its `Used by` names — **or in any file that script sources, transitively** | a var documented against the wrong consumer |

Source-following is required, not a nicety. `lint-memory.sh` never mentions
`AI_MEMORY_PROJECTS_ROOT`; it calls `projects_root()` in `_lib.sh`. "Used by" means *whose
behaviour the var affects*, not *which file holds the string*. One hop is not enough either:
`scripts/hooks/inject.sh` → `scripts/hooks/lib.sh` → `_lib.sh` is depth 2. The closure
carries a visited-set cycle guard; a runaway graph (`CLOSURE_MAX`)
aborts with exit 2 rather than reporting a verdict from a traversal that never terminated.

**A `Used by` cell that names no script fails**, unless it is listed in `.docscheck-exempt` with a
reason. Five entries today (`MEMORY_DIR`, `MEMORY_TASK_PROVIDER`, three `NOTION_*`). That keeps
prose from silently creeping back into a machine-checked column. Every exemption is a deliberate
hole — before adding one, ask what it now fails to catch.

Write **one full var name per row**. The old shorthand row
`` `AI_MEMORY_EXECUTOR_TASK` / `_EXPLORE` `` was split into two rows rather than taught to a
parser: fix the data, not the reader.

### What it does not catch

Deliberate, and stated so nobody mistakes a green stage for a stronger claim:

- **Semantic prose promises.** `/sync-system --dry-run` once documented "mutates nothing" while
  running `git fetch --tags`. The flag *exists*, so no symbol check can see it.
- **Counts.** A hand-written "27 test files" is drift by construction. Delete the count; don't pin it.
- **Anything outside this table.** Both axes iterate table *rows*, so a var that was never added
  is unreachable by construction — it cannot fail a check that never enumerates it. `0 findings`
  is a statement about the table's accuracy, not about the code's coverage. Closing that needs a
  third, reverse (code → docs) axis, which does not exist yet.
  Note the trap this bullet itself fell into: it previously cited `AI_MEMORY_SKILL_DATA` as the
  worked example of an unchecked var, and stayed that way after the var gained a row in #83.
  Prefer naming the *mechanism* over any specific var here — this section is prose no axis reads,
  so a citation in it rots silently.
- **Cross-repo contradictions.** A remote skill in `.skill-cache/` is *referenced, not forked*; its
  `SKILL.md` cannot be seen from this tree.
- **Comments count as matches.** `AI_MEMORY_EXECUTOR_CMD_<key>` passes the forward axis only because
  `executor.sh` names the placeholder in a comment (the code builds the name dynamically).

The checker excludes **itself** from the code roots. Its comments cite real var names as worked
examples; without the exclusion a deleted var could be re-documented and pass forever on the
strength of a comment inside the control written to catch it.

### Dev-only, and enumerated with `find`

No dependency beyond coreutils, `grep`, `awk`, `sed`, `find`. It never uses `ls`: a wrapper that
degrades `ls` to empty output would turn the check into a silent pass — the exact fail-open class
it exists to prevent.

## Environment overrides

Checked by [`check-docs.sh`](#doc-vs-code-consistency-check-docssh). One full var name per row; a
`Used by` cell naming no script must be exempted in `.docscheck-exempt`.

| Var | Default | Used by |
|-----|---------|---------|
| `MEMORY_DIR` | repo root (self-locating); `~/.claude-memory` when installed | All scripts |
| `AI_MEMORY_PROJECTS_ROOT` | `$HOME/Projects` | `memory-pin.sh`, `resolve_repo_path`, `lint-memory.sh` |
| `config.local.sh` (file, not a var) | unset — copy from `.example` | Sourced by `_lib.sh` + `taskctl` for per-env overrides |
| `CODEX_INSTRUCTIONS_FILE` | `~/.codex/AGENTS.md` | `1.4.0-codex-agents-handoff.sh` |
| `CODEX_OVERLAY_FILE` | `~/.codex/AGENTS.local.md` | `1.4.0-codex-agents-handoff.sh` |
| `CODEX_HISTORY_FILE` | `~/.codex/history.jsonl` | `codex-mem-checkpoint.sh` |
| `CODEX_HISTORY_LINES` | `20` | `codex-mem-checkpoint.sh` |
| `MEMORY_STALE_DAYS` | `30` | `lint-memory.sh` |
| `MEMORY_ARCHIVE_RETAIN_DAYS` | `30` | `archive-cleanup.sh` |
| `MEMORY_STATE_DIR` | `$MEMORY_DIR/.sessions` | `lib.sh` (per-session `<session_id>.recompact` sentinels and `<session_id>.project` pins) |
| `AI_MEMORY_PIN_RETAIN_DAYS` | `7` | `lib.sh` — age after which a session project pin is swept. Longer than the `.recompact` sweep on purpose: a sentinel is consumed on the next prompt, a pin must outlive a multi-day session |
| `MEMORY_RELOAD_TRIGGER` | `@memory` | `inject.sh` — the prompt token that forces a full re-injection |
| `AI_MEMORY_SKIP_INJECT` | unset | `inject.sh`, `session_start_memory.sh` — set to any non-empty value to suppress **all** memory injection: no startup base, no breadcrumb, no re-injection. The escape hatch when injection itself is misbehaving |
| `MEMORY_ROOT` | unset — falls back to `MEMORY_DIR` | `sync-project-skills.sh` — **deprecated** alias for `MEMORY_DIR`. Still honoured (it takes precedence, and warns on stderr) so setting it never silently switches trees; removed at the next major. Use `MEMORY_DIR`. |
| `AI_MEMORY_CHANNEL` | `release` | `sync-system.sh` channel selection: `release` checks out the latest stable `v*` tag; `dev` ff-pulls the tracking branch |
| `AI_MEMORY_MIGRATIONS_DIR` | `$REPO_ROOT/migrations` | `sync-system.sh`, `test_upgrading_doc.sh` (migration directory override) |
| `AI_MEMORY_APPLIED_VERSION_FILE` | `$REPO_ROOT/.applied-version` | `sync-system.sh` (migration high-water marker override) |
| `AI_MEMORY_TEST_JOBS` | CPU count (`hw.ncpu` / `nproc`, else `4`) | `run-tests.sh` — how many shell test files run at once; `1` = sequential. Anything but a positive integer exits 2 |
| `AI_MEMORY_TEST_NO_SORT_V` | unset | Test seam, not for production use; `_lib.sh:sort_v_supported` override that forces the portable semver sorter |
| `AI_MEMORY_UPGRADING_DOC` | `$REPO_ROOT/UPGRADING.md` | Test seam, not for production use; `test_upgrading_doc.sh` doc path override |
| `AI_MEMORY_SKILL_ROOTS` | `skills:.skill-cache` | `_lib.sh:skill_roots` → all skills tools (enumeration roots, colon-separated) |
| `AI_MEMORY_SKILL_CACHE` | `$MEMORY_DIR/.skill-cache` | `_lib.sh:skill_cache_dir`, `resolve-skills.sh`, `list-skills.sh` (remote-skill cache) |
| `AI_MEMORY_SKILL_DATA` | `$MEMORY_DIR/.skill-data` | `_lib.sh:skill_data_root` — per-skill local data root (gitignored); stateful skills store instance-local data here |
| `MEMORY_TASK_PROVIDER` | `local` | task-provider factory (`local`/`notion`) — see [Task-provider layer](task-provider.md) |
| `NOTION_TOKEN` | — | `NotionProvider` (integration secret; set in `~/.zshenv`) |
| `NOTION_DATA_SOURCE_ID` | — | `NotionProvider` (the data-source id, not the database id) |
| `NOTION_STATUS_KIND` | `status` | `NotionProvider` — set `select` if the board's `Status` is a select property |
| `AI_MEMORY_EXECUTOR_TASK` | (legacy `AI_MEMORY_EXECUTOR` → `subagent`) | `executor.sh` — write-capable executor role — see [Workflow › Executor selection](workflow.md#executor-selection) |
| `AI_MEMORY_EXECUTOR_EXPLORE` | (legacy `AI_MEMORY_EXECUTOR` → `subagent`) | `executor.sh` — read-only executor role — see [Workflow › Executor selection](workflow.md#executor-selection) |
| `AI_MEMORY_EXECUTOR_VALIDATE` | `subagent` | `executor.sh` — read-only validator role; defaults to the orchestrator plane (does **not** chain to the legacy var) → cross-model validation by default |
| `AI_MEMORY_ORCHESTRATOR` | *(unset)* | `executor.sh` — harness running the main session; names the subagent plane's family for the same-family `--which` warning. Unset: `codex` when `CODEX_THREAD_ID` is set, `claude` when `CLAUDECODE=1`, else `subagent` |
| `AI_MEMORY_EXECUTOR` | `subagent` | `executor.sh` — legacy single var; fallback for `task`/`explore` only. `subagent` = the orchestrator's own subagent plane (`claude-subagent` accepted as legacy alias) |
| `AI_MEMORY_EXECUTOR_CMD_<key>` | — | `executor.sh` — command template for a generic CLI executor |
| `AI_MEMORY_EXECUTOR_FALLBACK` | `subagent` | `executor.sh` — used when the preferred CLI binary is absent |
| `AI_MEMORY_EXECUTOR_GH_TOKEN` | `0` | `codex-mem.sh` — `1` fetches `gh auth token` at launch and exports `GH_TOKEN` + a `gh` git credential helper into the executor run. The codex sandbox cannot read the macOS keychain, so `gh` 401s and HTTPS pushes find no credential without it. Opt-in: a credential-free executor is the default |
| `AI_MEMORY_GUARD_SCOPE` | `executor` | `hook.sh` (baked into Claude's guard command at install; validated, anything but `executor`/`all` fails the install), `guard.sh` — `executor` guards only executor roles (`AI_MEMORY_ROLE` set); `all` also guards role-less Claude calls: subagents (`agent_id` present) are denied, the main session gets an `ask` confirmation. The opencode plugin passes `process.env` through, so `all` set when starting opencode (or its service) guards interactive calls too, but opencode has no ask path: deny-listed commands are denied outright. Codex/Copilot/Antigravity are never given it |
| `AI_MEMORY_GUARD_OUTPUT` | unset | `guard.sh` — output envelope selector; `copilot-json` emits Copilot `permissionDecision` JSON instead of legacy exit-2 deny; `opencode` reads an `execute.before` event and always exits 0 with `{"decision":"allow"\|"deny","reason"?}` on stdout (the plugin fails closed on anything else) |
| `AI_MEMORY_PLUGIN_TIMEOUT_MS` | `15000` | `harnesses/opencode/plugin/ai-memory.ts` — timeout for the context and guard scripts; integer 1..120000, anything else is ignored with a log line. Guard timeout denies; context timeout skips injection. Set by whoever launches opencode (tests) |
| `AI_MEMORY_HARNESSES_DIR` | `$REPO_ROOT/harnesses` | Manifest-directory override. Test seam for `executor.sh`; `check-memory-size.sh --payload` also reads it (production use there: harnesses are part of the engine install, resolved from the script's own location, independent of the `MEMORY_DIR` tree being inspected) |
| `AI_MEMORY_WORKING_OVERRIDE` | unset | `content-core.sh` (`content_sections`'s `working` case) — pins the exact working file to render into a session payload, bypassing cwd/session-key resolution (`resolve_working_file`). Set by `check-memory-size.sh --payload` so one project's payload can be checked against every existing working file (shared `working.md` plus each `working.<key>.md` overlay) regardless of the checker's own cwd |
| `AI_MEMORY_SLICER_OVERRIDE` | `$REPO_ROOT/scripts/payload-slices.py` | `check-memory-size.sh` — test seam, same reasoning as `AI_MEMORY_HARNESSES_DIR`: lets a test prove the byte pre-filter skipped the render \| slice pipe entirely (a fake slicer records whether it ran) |
| `AI_MEMORY_PRECOMPUTED_ALERT_SET` | unset | `lib.sh` (`render_initiative_alert`) — when non-empty, skip the per-call initiative-status scan and use `AI_MEMORY_PRECOMPUTED_ALERT` verbatim instead. Set by `check-memory-size.sh` (`render_slice_count`), which computes the alert ONCE per distinct list of targeting initiatives via `render-session-payload.sh --alert-lines` and reuses it across every project sharing that list and every harness/working-file combination — the fix for `--payload` having measured ~91s across 19 real projects before this existed |
| `AI_MEMORY_PRECOMPUTED_ALERT` | unset | `lib.sh` (`render_initiative_alert`) — the precomputed alert text used when `AI_MEMORY_PRECOMPUTED_ALERT_SET` is non-empty; see that row |
| `AI_MEMORY_ROLE` | unset | Set **by** `executor.sh` to the resolved role, read by `release.sh` — a release cut refuses while it is set, so an executor can never publish. Documented to make that refusal diagnosable; not a knob to set by hand |

`REPO_ROOT` is the checkout root. In a normal install it is the same directory as
`MEMORY_DIR`, but they diverge if `MEMORY_DIR` is overridden.
