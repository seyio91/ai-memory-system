Move a completed plan from `plans/` to `archive/plans/` in the active project, and its linked
investigation (if any) from `investigations/` to `archive/investigations/` in the same step.

Argument: `$ARGUMENTS` — the plan slug (filename without `.md` extension).

Step 1 — resolve the active project from the injected memory context: the `<memory:active project="...">` breadcrumb (present every prompt) or the `<memory:project name="...">` block. If neither is present, no project is pinned to this repo — abort and tell the user to pin it (`/pin <project>` from inside the repo, or add `.agents/memory-project`).

Step 2 — verify the plan exists at `~/.claude-memory/projects/<active>/plans/$ARGUMENTS.md`. If not, abort with the path and a hint to check `ls plans/`.

Step 3 — sanity check the plan's status. Read the file's frontmatter — note its `task_ref` value too (empty if absent); it is needed for Step 6. Also note its `worktree:` value (empty if absent); it is needed for Step 5b. If `status:` is not `done`, `complete`, or `closed`, ask the user explicitly: "Plan status is `<current>`, not `done`. Archive anyway?" Don't proceed without a yes.

Step 4 — sanity check the todo. Grep `~/.claude-memory/projects/<active>/todo.md` for references to the plan (`plans/$ARGUMENTS.md`). If any unchecked checkboxes are in the same section, surface them to the user and ask: "Plan has N open todos referencing it. Archive anyway?" Don't proceed without a yes.

Step 5 — move the plan's baseline, if any. A plan with a verification contract may have a baseline directory at `~/.claude-memory/projects/<active>/plans/$ARGUMENTS.baseline/`. This step runs before the investigation steps on purpose: the no-investigation branch of Step 6 jumps ahead, so a baseline step placed after it would be skipped.
- If `plans/$ARGUMENTS.baseline/` doesn't exist, there is no baseline — do nothing and report "no baseline" in Step 9.
- If `~/.claude-memory/projects/<active>/archive/plans/$ARGUMENTS.baseline` **already exists**, do NOT move the baseline and do NOT overwrite anything. Remember this as a collision to report in Step 9. This never blocks the plan's own archival — continue to Step 6 regardless.
- Otherwise, create the destination parent if needed and move the directory:
  ```
  mkdir -p ~/.claude-memory/projects/<active>/archive/plans
  mv ~/.claude-memory/projects/<active>/plans/$ARGUMENTS.baseline \
     ~/.claude-memory/projects/<active>/archive/plans/$ARGUMENTS.baseline
  ```
  Remember source and destination to report in Step 9.

Step 5b — retire the plan's `/start` worktree, if it recorded one. This also runs before Step 6 on purpose: Step 6's no-investigation branch jumps ahead and would skip it. It never blocks the plan's own archival — whatever happens here, continue to Step 6.
- If the `worktree:` value from Step 3 is empty, do nothing and report "no worktree" in Step 9.
- Otherwise run the script in check mode (read-only) and show its output to the user:
  ```
  bash ~/.claude-memory/scripts/worktree-retire.sh <active> <worktree>
  ```
  The script resolves the repo from the project's `repo_path` itself.
- `verdict: blocked — <reason>` (exit 1): report the reason in Step 9 and continue. If the reason says the current directory is inside the worktree, tell the user to leave it first with `ExitWorktree` (or a new session elsewhere), then re-run Step 5b from the top (check, ask, and `--apply` only on an explicit yes). `--apply` never runs without that yes.
- `verdict: retirable` (exit 0): ask the user a y/N question that states exactly what `--apply` will do, chosen from the check output:
  - Worktree present: "Retire worktree `<worktree>`? This removes the worktree, deletes its local branch `<branch>` (the remote is never touched)[, and archives its overlay to `archive/working/`]. [y/N]" Include the bracketed overlay clause only when the check shows an overlay path, not `overlay: none`. When the check shows `ignored: <n> path(s)`, add that removal permanently deletes those gitignored files and list them (the check prints up to 10, then `… (+k more)`); say so even when the list is truncated.
  - Output says the worktree folder is missing: "Retire `<worktree>`? The folder is already gone, so this runs `git worktree prune`, deletes local branch `<branch>` (the remote is never touched)[, and archives its overlay] (bracketed clause only when the check shows an overlay path). `git worktree prune` clears every prunable entry in that repo, not only this one, because git has no per-entry prune; it only drops admin entries whose folders are gone and never touches branches or commits. [y/N]"
  - Output says `worktree: gone` (overlay-only): "Archive overlay `<overlay path>` to `archive/working/`? The worktree is already gone, so no worktree or branch is removed. The branch is unknown (worktree entry pruned; check local branches by hand). [y/N]"
  - Don't proceed without a yes.
  - On yes, run the same command with `--apply` and remember its output and exit code for Step 9. A non-zero exit is a failure: never report it as success.
  - On no, leave everything in place and report that in Step 9.
- Exit 2 (usage error) or any unexpected failure: report it and continue.

Step 6 — resolve the linked investigation, if any. There is no index to consult — check candidates directly:
- If `~/.claude-memory/projects/<active>/investigations/` doesn't exist, or is empty, there is nothing to
  resolve — skip Step 7 and continue at Step 8 (the plan is still archived), reporting "no investigation
  linked" in Step 9.
- **`task_ref` match first.** If the plan's frontmatter carried a non-empty `task_ref` (from Step 3), read
  the frontmatter of every file in `~/.claude-memory/projects/<active>/investigations/*.md` and look for
  one whose own `task_ref` field equals the plan's. At most one should match; if you find one, that file
  is the resolved investigation — go to Step 7.
- **Same-slug fallback.** If the plan had no `task_ref`, or no investigation's `task_ref` matched it, check
  whether `~/.claude-memory/projects/<active>/investigations/$ARGUMENTS.md` exists (same filename as the
  plan). If it does, that file is the resolved investigation — go to Step 7.
- If neither step resolves a file, there is no linked investigation — skip Step 7 and continue at Step 8
  (the plan is still archived), reporting "no investigation linked" in Step 9 (no error, no noise beyond
  that one line).

Step 7 — move the resolved investigation, handling a destination collision:
- Let `<inv-file>` be the resolved file's name (e.g. `$ARGUMENTS.md`, or a different name if resolved by
  `task_ref`).
- If `~/.claude-memory/projects/<active>/archive/investigations/<inv-file>` **already exists**, do NOT
  move the investigation and do NOT overwrite anything. Remember this as a collision to report in Step 9.
  This never blocks the plan's own archival — continue to Step 8 regardless.
- Otherwise, create the destination directory if needed and move the file:
  ```
  mkdir -p ~/.claude-memory/projects/<active>/archive/investigations
  mv ~/.claude-memory/projects/<active>/investigations/<inv-file> \
     ~/.claude-memory/projects/<active>/archive/investigations/<inv-file>
  ```
  Remember source and destination to report in Step 9.

Step 8 — move the plan file:
```
mv ~/.claude-memory/projects/<active>/plans/$ARGUMENTS.md \
   ~/.claude-memory/projects/<active>/archive/plans/$ARGUMENTS.md
```

Step 8b — relink the **live** `todo.md`. Moving the plan leaves every reference to it pointing at a file that no longer exists. In `~/.claude-memory/projects/<active>/todo.md`, rewrite each link target `plans/$ARGUMENTS.md` to `archive/plans/$ARGUMENTS.md`, leaving the link text and surrounding line intact:

```
### Session-scoped project pin → [plan](plans/session-project-pin.md)
### Session-scoped project pin → [plan](archive/plans/session-project-pin.md)
```

Only the live `todo.md`. **Never rewrite links inside `archive/todos/*.md`** — those are point-in-time snapshots of what `todo.md` said the day it was rolled, and editing one to reflect a later event falsifies an audit record. A dangling link in a snapshot is correct; a dangling link in the live file is the bug. If `todo.md` contains no reference to the plan, do nothing and say so in Step 9.

Step 9 — report back:
- The plan's source → destination paths.
- The `todo.md` relink: how many link targets were rewritten, or "no todo reference" if none.
- The investigation outcome, exactly one of:
  - source → destination paths, if one was moved;
  - which file was found and why it was left in place, if a destination collision blocked the move
    (name the existing `archive/investigations/<inv-file>`);
  - "no investigation linked," if Step 6 resolved nothing.
- The baseline outcome, exactly one of:
  - source → destination paths, if the baseline directory was moved;
  - which baseline was found and why it was left in place, if a destination collision blocked the move
    (name the existing `archive/plans/$ARGUMENTS.baseline`);
  - "no baseline," if there was none.
- The worktree outcome, exactly one of:
  - removed worktree and branch, and where the overlay was archived (or that the overlay was left because the archive name already exists);
  - overlay archived only; branch unknown — check local branches by hand (worktree already gone);
  - apply failed partway (exit <n>): <stderr, verbatim>; state left as-is. Use this only for a failure other than an apply-time `verdict: blocked — <reason>` (exit 1, reason on stdout); that one is reported as "blocked: <reason>" below;
  - retirable but declined by the user;
  - blocked, with the script's reason;
  - "no worktree," if the plan carried no `worktree:` field.
- A reminder that the archive is not read on future sessions unless the user explicitly asks.
