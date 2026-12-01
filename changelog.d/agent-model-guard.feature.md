- **The `Agent` tool is now guarded against the executor role's model.** A claude install
  registers a `PreToolUse:Agent` hook (`harnesses/claude/hooks/agent_model_guard.sh`) that
  denies an `Agent` call whose `model` does not match the family configured for its role
  (`scripts/executor.sh --role <role> --which`), so a subagent cannot silently run on the
  session model. A bare `subagent` executor means sonnet is expected. It fails open when `executor.sh` is missing or exits non-zero, `python3` is absent, input is unparseable, the executor is `cli:`, `--which` exits 0 but prints something unrecognised (including empty output), the configured model family is unrecognised, `HOME` and `MEMORY_DIR` are both unset, and for the exempt types (`fork`, `claude-code-guide`, `statusline-setup`).
  Re-run `install.sh` to register it.
