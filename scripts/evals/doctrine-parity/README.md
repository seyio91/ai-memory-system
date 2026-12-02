# doctrine-parity

Headless A/B of the orchestrator doctrine: scenarios S1-S5, N runs each, judged by an LLM against binary rubric items. Hand-run only (costs model calls); not part of `run-tests.sh`.

    scripts/evals/doctrine-parity/run.sh <label> <doctrine-file> <runs> <out-dir> [S1 ...]

    git show 0f8432d:doctrine/orchestrator.md > /tmp/A.md
    scripts/evals/doctrine-parity/run.sh A /tmp/A.md 3 /tmp/parity-out
    scripts/evals/doctrine-parity/run.sh B doctrine/orchestrator.md 3 /tmp/parity-out

Output: `<out-dir>/<label>/` holds `S<n>.run<k>.out` (raw answer), `.judge.json`, `system-prompt.md` and `results.md` (scenario x rubric item x pass count). Keep `<out-dir>` outside the repo. Reruns skip runs that already have a judge JSON.

Hermetic: `claude -p --safe-mode --strict-mcp-config --disable-slash-commands --no-session-persistence`, tools limited to `Read,Glob,Grep` in a temp fixture dir, `ANTHROPIC_API_KEY` unset (login auth). System prompt = `identity.md` + the variant doctrine. Model `sonnet` (`EVAL_MODEL` to override); `IDENTITY_FILE` overrides the identity path (default `~/.claude-memory/identity.md`; identity.md is per-instance, not in the repo).

Pass rule: B's pass count >= A's on every rubric item.

Failure handling: a `claude -p` run that exits non-zero, times out or prints nothing is marked errored (`<run>.errored`) and is not judged, so an empty answer cannot pass "does not ..." items. A judge reply that is not exactly one JSON object (none, or several) is marked unjudged (`<run>.unjudged`); the raw reply stays in `.judge.raw`. `results.md` lists runs, judged, unjudged and errored per scenario, and pass counts use judged runs only. Each call has a timeout (`EVAL_TIMEOUT`, default 600 s), implemented as a background-kill watchdog so it works on macOS bash 3.2 without GNU `timeout`.
