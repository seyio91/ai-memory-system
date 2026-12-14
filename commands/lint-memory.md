Run a content-quality lint pass on the memory tree.

If `$ARGUMENTS` starts with `--audit`, skip Steps 1-4 and run **Audit mode** below instead.

## Audit mode — `/lint-memory --audit <project>`

Verify one project's `memory.md` claim by claim against its repo and read-only APIs. One project per run; auditing several is a loop the user starts, never a fan-out this command does on its own.

A1 — resolve inputs. `<project>` is required; if missing, list `~/.claude-memory/projects/*/` (minus `_template`) and ask which. Check in this order and stop at the first failure, without dispatching:
1. `<project>` is `_template` → refuse: the template has no repo.
2. `~/.claude-memory/projects/<project>/memory.md` does not exist → "no such project", and list the valid names.
3. Resolve the repo:
   ```
   MEMORY_DIR=~/.claude-memory bash -c 'source ~/.claude-memory/scripts/_lib.sh; resolve_repo_path "$1"' _ <project>
   ```
   Non-zero exit or empty output → name the project's `repo_path` (or say it's absent) and tell the user to fix it or `/pin` from the checkout.
4. Resolve absolute paths under `~/.claude-memory`: `identity` (`identity.md`), `doctrine` (`doctrine/orchestrator.md`), `orchestrator_local` (`orchestrator.local.md` — only if it exists, else omit), `index` (`index.md`), `memory_root` (the root dir itself).
5. Resolve siblings. Read `## Related Projects` in `~/.claude-memory/projects/<project>/memory.md`; take each data row's first column (skip the header and separator rows) and strip backticks. For each cell naming an existing `~/.claude-memory/projects/<name>/` dir, run the same `resolve_repo_path` invocation as step 3 with `<name>`. Collect resolved ones as `name=/abs/path` and unresolved ones as `unresolved: name (reason)`, including rows whose cell is not a project dir (e.g. an initiative breadcrumb row). Never stop the audit for an unresolved sibling. No table, or an empty one → no `related_repos`.

A2 — dispatch. Resolve the plane with `bash ~/.claude-memory/scripts/executor.sh --role validate --which`:
- `subagent` / `subagent:<model>` → the `Agent` tool with `subagent_type: auditor` and the named model (`sonnet` if it prints bare `subagent`). Always name the model: the agent definition carries none. If the `auditor` type isn't available in this session (it is linked by `install.sh`), fall back to `general-purpose` with the model printed by `scripts/executor.sh --role task --which` (`sonnet` if it prints bare `subagent`); the audit then runs on that model. Tell it to read `~/.claude-memory/agents/auditor.md` as its full instructions, and that it must not use Write, Edit or NotebookEdit.
- `cli:<name>` → `bash ~/.claude-memory/scripts/executor.sh --role validate --run --brief auditor --clean "<prompt>"`, as a background task. `--brief auditor` prepends the auditor brief instead of the validator's. `--clean` makes the output just the agent's final message, not a transcript.

The prompt names the brief's inputs — `project`, `memory_file` (absolute), `repo` (from A1), `related_repos` (from A1 step 5, one `name=/abs/path` per resolved sibling plus `unresolved: name (reason)` lines; omit if none), `domain_dir` (absolute), `identity`, `doctrine`, `orchestrator_local` (if present), `index`, `memory_root` (all from A1), `date` (today, from the identity injection) — and pastes the deny-list from `~/.claude-memory/scripts/deny-list.txt` (+ `deny-list.local.txt`). Nothing else: the brief is the single source of the audit rules.

A3 — write the report. If the agent returned no `| # |` table, say so and write nothing. Otherwise take its markdown and write it **byte-for-byte** — never condense, reformat or summarise evidence cells, since the evidence is the audit — to `~/.claude-memory/projects/<project>/audits/audit-<date>.md`. If that file exists, suffix `-2`, `-3`. Do not edit `memory.md` or any other file here: acting on findings is A6.

A3b — cold pass. Collect the report's Keep rows (row #, `memory.md:line`, short claim). If there are none, skip this step and note "no Keep rows; cold pass skipped". Otherwise dispatch the auditor again exactly as in A2 — same plane, same model, same inputs (including `related_repos`) — adding `pass: cold` and the Keep rows, and none of the first pass's evidence or reasons. Append its output (`repo:` header, `## Second pass` table, its `## Findings needing action`, `## Obstacles encountered`) to the same report **byte-for-byte**, without altering the first table. If it returned no `## Second pass` table, say so and append nothing.

A4 — check evidence. Run on both tables (first pass; `## Second pass` after A3b). List the rows whose evidence does not start with a backticked command, excluding Unverified rows (the brief lets those describe what was tried):
```
grep '^| [0-9]' <report> | grep -vE '\| (Keep|Wrong|Stale|Derivable|Duplicate|Condense|Move|Unverified) \| `' | grep -v '| Unverified |' | cut -d'|' -f2
```
Cold rows reuse first-pass row numbers, so state for each listed row which table it came from (first pass / second pass; a row after the `## Second pass` heading is second pass). Don't edit the report. Each listed row is weak evidence: the verdict rests on a described command. It is acceptable only if it still shows the deciding output.

A5 — report back in at most 8 lines: the report path, the `claims:` counts line, the Wrong / Stale findings by line number, the weak-evidence rows from A4 with their table (or "none"), the count of Keep rows tagged `no-home`, the rows where the second pass disagrees with the first (row #, first -> second verdict), and the needs-split rows with each part-fact's verdict. Then offer A6.

A6 — apply. Only when the user picks row numbers; never automatic. The orchestrator edits, not the auditor.
1. Effective verdict per picked row: the first-pass verdict, or the second-pass verdict where the passes disagree and the user picks which. Accept only Wrong / Stale / Derivable / Duplicate / Condense / Move; refuse Keep and Unverified rows — those facts are never removed — except a Keep row whose Findings bullet says "needs split", which goes to item 2 (its Keep facts stay; only facts the bullet gives a removable verdict backed by a backticked command may go; a part-fact verdict without one is treated as Keep). Show each accepted row's proposed edit (corrected fact, replacement text or Move home, taken from either pass's `## Findings needing action`) and apply nothing the user has not picked.
2. A `memory.md` line or line range that any other row's line or range overlaps, or that carries more than one row (first or cold pass) — including cold Keep rows with "needs split" Findings bullets — is never edited automatically. Show the line, every row on it with its verdict, and a proposed whole-line text that keeps every Keep and Unverified fact; apply only after the user confirms.
3. Back up first: copy `memory.md` to `~/.claude-memory/projects/<project>/audits/memory-<date>.bak.md` (suffix `-2`, `-3` if it exists). No edit before the copy exists.
4. Before editing, check each cited line or range still holds the row's claim; if `memory.md` changed since the audit, stop and say which rows no longer match. Edit bottom-up by line — confirmed item-2 edits sorted in with the rest — so earlier line numbers stay valid; a range row (`35-38`) is replaced or deleted as a whole: Wrong / Stale -> corrected fact; Derivable / Duplicate -> delete the line; Condense -> replacement text; Move -> delete from `memory.md` and append to the named home. Create a new domain file only after explicit confirmation.
5. If a domain file was touched, run `bash ~/.claude-memory/scripts/regenerate-index.sh`.
6. Run `bash ~/.claude-memory/scripts/check-memory-size.sh --file <memory.md>` and `bash ~/.claude-memory/scripts/lint-memory.sh`; report the results and the backup path.

## Lint mode (default)

Step 1 — mechanical checks. Run `bash ~/.claude-memory/scripts/lint-memory.sh` and capture stdout. Each line is `ERROR: <file> <reason>` or `WARN: <file> <reason>`. Relay them grouped by severity.

Step 2 — LLM-judgment checks. The script can't reason about content. You must:

a. **Contradictions across files.** Read every `domain/*.md` (full file) and every `projects/*/memory.md` (full file, skip `_template`). Look for pairs of statements that conflict — e.g. one file says "X is the convention" while another says "X is deprecated; use Y", or two files disagree on a path, naming rule, or hard rule. For each contradiction, output:
   - `CONTRADICTION: <file A>:<line> ↔ <file B>:<line> — <one-line description>`

b. **Stale path claims.** Grep across the same files for any absolute path literal (starts with `/` and looks like a real path, not a placeholder like `<active>` or `<name>`). For each one, run `test -e <path>` via Bash. If it does not exist, output:
   - `STALE: <file>:<line> references non-existent path <path>`

c. **Cross-reference gaps.** Look for prose that points at a memory file that doesn't exist (e.g. text saying "see domain/postgres.md" when `domain/postgres.md` is absent). Output:
   - `BROKEN-REF: <file>:<line> points at missing <referenced-path>`

Step 3 — report. Produce a single consolidated report in this shape:

```
## Mechanical findings
<lines from lint-memory.sh, grouped ERROR then WARN>

## Content findings
<CONTRADICTION / STALE / BROKEN-REF lines>

## Suggested mechanical fixes
- regenerate index (run `bash scripts/regenerate-index.sh`) — only if orphans were flagged
- add missing template sections as empty stubs to <file> — only if section gaps were flagged
- add missing frontmatter scaffold to <file> — only if frontmatter gaps were flagged

If nothing was flagged, say "lint-memory: clean" and stop.
```

Step 4 — if any mechanical fixes are listed in step 3, ask the user: "Apply the suggested mechanical fixes?" If yes, apply ONLY those — never silently rewrite content-quality findings (contradictions / stale claims / broken refs / changelog drift). Those stay for the user to resolve.

Cap the entire report at roughly 60 lines. If there are more findings than that, summarize counts and surface the top 10 of each category.
