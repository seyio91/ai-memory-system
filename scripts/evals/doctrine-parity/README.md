# doctrine-parity

Headless A/B of the orchestrator doctrine: scenarios S1-S5, N runs each, judged by an LLM against binary rubric items. Hand-run only (costs model calls); not part of `run-tests.sh`.

    scripts/evals/doctrine-parity/run.sh <label> <doctrine-file> <runs> <out-dir> [S1 ...]

    git show 0f8432d:doctrine/orchestrator.md > /tmp/A.md
    scripts/evals/doctrine-parity/run.sh A /tmp/A.md 3 /tmp/parity-out
    scripts/evals/doctrine-parity/run.sh B doctrine/orchestrator.md 3 /tmp/parity-out

Output: `<out-dir>/<label>/` holds `S<n>.run<k>.out` (raw answer), `.judge.json`, `system-prompt.md` and `results.md` (scenario x rubric item x pass count). Keep `<out-dir>` outside the repo. Reruns skip runs that already have a judge JSON.

Hermetic: `claude -p --safe-mode --strict-mcp-config --disable-slash-commands --no-session-persistence`, tools limited to `Read,Glob,Grep` in a temp fixture dir, `ANTHROPIC_API_KEY` unset (login auth). System prompt = `identity.md` + the variant doctrine. Model `sonnet` (`EVAL_MODEL` to override); `IDENTITY_FILE` overrides the identity path (default `~/.claude-memory/identity.md`; identity.md is per-instance, not in the repo).

Pass rule: B's pass count >= A's on every rubric item.
