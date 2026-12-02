---
doc: session-start-context-reduction
kind: investigation
status: open
created: 2026-11-30
owner: claude (orchestrator)
task_ref: cut-session-start-context-mcp-connectors-unused-tools-skill-listing-memory-payload
---

# Investigation — session-start context: what it costs and how to cut it

Token-usage review on 2026-11-30. Two analysis scripts were written outside the repo: `~/.claude/token-usage.py` (cost by project, model, main thread vs subagent, token type, tool) and `~/.claude/context-breakdown.py` (the context a main session starts with, by component). Both read `~/.claude/projects/**/*.jsonl`.

## Baseline (last 30 days, measured 2026-11-30)

- About $1,456 at API list price over 21,314 calls. Cache reads 40%, cache writes 40% (1h 25%, 5m 15%), output 17%, uncached input 3%.
- Main thread 65%, subagents 35% (general-purpose 17%, validator 13%, Explore 4%). Opus 5.5 78%, Fable 5.1/5.2 19% from about 900 calls.
- A main session's first call carries a **median of 81,860 tokens** (80 sessions with a recorded request shape; max 96,568). That prefix is about 42% of all main-thread context tokens (82k × 8,774 calls ≈ 720M of 1.72B), and each new session pays about $0.65 to write it to the cache with a 1h TTL.

## Breakdown of the 82k (median tokens)

| Component | Tokens | Share |
|---|---|---|
| Built-in tool schemas (58 tools) | 26.7k | 33% |
| Memory payload (SessionStart hook, 7 chunks) | 20–22k | 25% |
| Skill listing (85 skills) | 12.3k | 15% |
| MCP tools: claude_security | 7.4k | 9% |
| MCP tools: Claude Docs | 2.2k | 3% |
| MCP stubs needing login (Atlassian ×2, Todoist, Figma, Canva, Clay) | 3.2k | 4% |
| System prompt | 2.3k | 3% |
| Agent listing (19 agents) | 2.2k | 3% |
| superpowers SessionStart hook | 1.2k | 1.5% |
| CLAUDE.md, MCP instructions, output style, environment | ~2.5k | 3% |

Tokens are estimated from character counts using each session's own ratio of first-call tokens to recorded characters (median 0.36 tokens/char). That is higher than usual, so part of the context is probably not recorded in the transcript and every figure is somewhat high. The shares are reliable.

## Levers (all four are in scope)

1. **MCP connectors (~13k).** Disconnect claude_security, Claude Docs and the six login stubs in claude.ai → Settings → Connectors, or set `ENABLE_CLAUDEAI_MCP_SERVERS=false` if no claude.ai connector is used in Claude Code. Decide per connector whether any is actually used.
2. **Built-in tools (~27k).** Candidates for `permissions.deny`: Monitor (7.7k chars), SendMessage, Workflow, AskUserQuestion, ScheduleWakeup, CronCreate, RemoteTrigger, EnterPlanMode, EnterWorktree, ReportFindings, NotebookEdit. Unverified: that a deny rule removes the schema from the request rather than only blocking the call. Prove it with `context-breakdown.py --session <id>` on a fresh session. Check against the doctrine first: some of these tools are part of the workflow (AskUserQuestion, EnterWorktree, SendMessage).
3. **Skill listing (~12k).** Move repo-specific skills (kyverno ×5, grafana ×4, datadog ×3, okta ×2, tpe, pr-review-release, terraform-example-gen) to project scope (`projects/<name>/skills/`, `sync-project-skills.sh`). Decide whether the superpowers plugin stays: it adds skills to the listing plus a 1.2k-token hook, and overlaps with `design-brainstorm`.
4. **Memory payload (~20k).** This is the only lever that is an engine change in this repo. Candidates: cap the `working.md` checkpoint injection (chunk 7, about 2.5k tokens of history) to the latest entry or its `Resume` line; slim the index tables (about 3k). Has to keep the ~10k-char-per-chunk Claude cap and the chunk-ordering contract.

5. **Main-thread discipline (accumulated context, not the prefix).** Measured 2026-11-30 over the last 30 days with an ad-hoc split of transcript tool calls (main thread vs subagent; file class by path pattern, Bash writes by a rough command heuristic):

   | | Main | Subagent | Main % |
   |---|---|---|---|
   | Output tokens | 14.9M | 14.0M | 52% |
   | Read | 186 | 530 | 26% |
   | Bash | 6,086 | 12,177 | 33% |
   | Edit + Write | 684 | 520 | 57% |

   - The 65% main-thread cost share is mostly how sessions are shaped. Main calls average about 196k context (1.72B / 8,774) against the 82k prefix, so each call re-reads about 114k of accumulated conversation. Subagents start small and end early.
   - Exploration is already delegated: subagents make about two-thirds of reads and Bash calls.
   - Of 684 main-thread edits, 379 are doctrine-assigned bookkeeping (plans, investigations, initiatives, `todo.md`, `working.md`, `memory.md`). 240 are deliverable code or docs, about 32% of all deliverable edits. That share is the leak.
   - Two causes in the system: the doctrine's "handle quick items directly when delegating would be more overhead" has no limit, and nothing limits session length, so plan, validation rounds and bookkeeping pile up in one context.
   - Candidate fixes: a concrete delegation limit in the doctrine (e.g. a deliverable change touching more than one file or N lines goes to an executor), and a nudge to `/checkpoint` + `/clear` past a context threshold or at phase boundaries.

## Case: k8s-addons Grafana sidecar OOM triage (2026-11-30)

A short Tier-2 session: diagnose a Grafana CrashLoop on non-prod, fix one values line, open PR #1627. Roughly 10 tool calls of real work. What was loaded or spent but never used (token figures at ~4 chars/token, file sizes measured with `wc -c`):

- **Harness auto-memory `MEMORY.md`, about 2.5k tokens (9.8k chars).** This is Claude Code's own per-project memory (`~/.claude/projects/<slug>/memory/MEMORY.md`), not the ai-memory payload. It is almost entirely a Kyverno migration log that duplicates `domain/kyverno.md` and the project's `memory.md`. It isn't in the 82k breakdown above, so it is either inside "CLAUDE.md…" or unmeasured. It is a second memory system that loads alongside the payload (new lever 6).
- **`working.md` checkpoints (chunk 7), about 1.9k tokens.** Two checkpoints about unrelated plans (dashboard promotion, Vault Kyverno rules). Supports lever 4: inject only the latest `Resume` line, or nothing for a session that doesn't continue a plan.
- **superpowers `systematic-debugging` load, about 2.5k tokens (9.9k chars).** The superpowers hook ("if 1% chance a skill applies, you MUST invoke it") forced a full skill load for a single-pod triage. This adds to lever 3's plugin decision: the plugin costs a per-trigger skill-body load on top of its listing and its 1.2k hook.
- **`domain/git-cli.md` read, about 1.8k tokens (7k chars), only to make one commit.** The always-on summary in `orchestrator.local.md` § Git doesn't include the staging trap (`git add` the paths, then `commit -m` without `--all`), so the domain file had to be read. One extra line in the overlay would have avoided it.
- **Accumulated context from memory gaps (lever 5).** Three tool calls failed or wasted output because project memory was missing operational detail:
  - the vmsingle port and path (8428, `/prometheus`)
  - the victoria-metrics render needs `helm dependency build` plus a `route.main.hostnames` `--set`
  - triage started with container logs instead of a `containerStatuses` jsonpath

  Each failure is re-read by every later call in the session.

Takeaway: the payload isn't scoped to the task. A k8s triage session paid for Kyverno history, unrelated plan checkpoints and a process skill. That suggests lever 4 should key injection on whether the session resumes a plan, not just cap its size.

Levers 1–3 are instance settings (claude.ai, `~/.claude/settings.json`, skill placement). Levers 4 and 5 ship to users (engine and doctrine), so they need a PR.

## Success measure

`context-breakdown.py` median first-call context drops from about 82k to 45k or lower across sessions started after the change, with no workflow regressions (the skills, tools and memory the doctrine relies on still load where needed).

For lever 5, measured separately: the main-thread share of deliverable edits drops from about 32%, and the median main-thread context per call drops from about 196k.

## Open questions

- Which claude.ai connectors, if any, are used from Claude Code?
- Does `permissions.deny` drop a tool's schema, or only block calls to it?
- Does the superpowers plugin stay?
- Should subagent prefixes be measured too? Subagents are 35% of spend and build their own prefix.
- Lever 5: what delegation limit is concrete enough to check, and is the session-length nudge a hook (context-size trigger) or doctrine text? Fold the thread split into `token-usage.py` so the measure can be repeated.
- Lever 6: should the harness auto-memory (`~/.claude/projects/*/memory/MEMORY.md`) be disabled or reduced to a pointer, given ai-memory is the system of record? Measure its size across projects with `context-breakdown.py`.

## Baseline for plan `cut-session-start-context` (2026-12-01, before any change)

`python3 ~/.claude/context-breakdown.py --days 2`: 23 main sessions, first-call context **median 78,421 tokens**, max 86,195. Tokens per character: median 0.360.

| Component | Median tokens | Share of sessions |
|---|---|---|
| Built-in tools | 26,673 | 100% |
| Memory payload (SessionStart hook) | 18,243 | 87% |
| Skill listing | 12,302 | 100% |
| MCP tools: claude_ai_claude_security | 7,404 | 100% |
| System prompt | 2,287 | 100% |
| MCP tools: claude_ai_Claude_Docs | 2,160 | 100% |
| Agent listing | 2,150 | 100% |
| superpowers SessionStart hook | 1,180 | 100% |
| MCP login stubs (Atlassian ×2, Todoist, Canva, Figma, Clay) | 3,171 total | 100% |
| MCP instructions | 765 | 100% |
| CLAUDE.md and instruction files (harness `MEMORY.md` included here when present; mean 1,381) | 668 | 100% |
| Everything else (session context, output style, prompt, environment, model, auto mode) | ~1,500 | — |

Target R9: median ≤60k across 5 or more fresh sessions after Phase 6.

## After all phases of plan `cut-session-start-context` (2026-12-02)

`python3 ~/.claude/context-breakdown.py --session <id>` over 5 fresh processes, all started in ai-memory after Phase 5: `c1bbca4d`, `f63eaf28`, `ea4d1b63`, `d466ac54`, `1e238911`. First-call context **median 54,442 tokens** (range 54,441–54,445), down from 78,421 (−24.0k, −31%). Tokens per character: 0.362. **R9 met (≤60k).**

| Component | Before (median) | After (median) | Change |
|---|---|---|---|
| Built-in tools | 26,673 | 26,821 | +148 (deferred lever) |
| Memory payload (SessionStart hook) | 18,243 | 16,174 | −2,069 |
| Skill listing | 12,302 | 6,346 | −5,956 |
| MCP tools, login stubs and instructions | ~13,500 | 0 | −13,500 |
| System prompt | 2,287 | 1,525 | −762 |
| Agent listing | 2,150 | 1,391 | −759 |
| superpowers SessionStart hook | 1,180 | 0 | −1,180 |
| CLAUDE.md and instruction files | 668 | 672 | — |
| Everything else | ~1,500 | ~1,430 | — |

Caveats:
- All 5 sessions ran in ai-memory, which has no scoped skills, so they are near-identical. A session in a repo with scoped skills (k8s-addons, platform-sandbox) lists more skills and starts higher; that case is not sampled here.
- A process launched before the superpowers uninstall keeps its hook and skills after `/clear`. Only a relaunch picks up plugin and settings changes; the pre-change session `2174c8c0` measured 61,162.
- The remaining large item is built-in tools (~27k, deferred). The memory payload cut is smaller than the skill and MCP cuts; the payload is now the next-largest item.
