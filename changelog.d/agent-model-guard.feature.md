- **The `Agent` tool is now guarded against the executor role's model.** A claude install
  registers a `PreToolUse:Agent` hook (`harnesses/claude/hooks/agent_model_guard.sh`) that
  denies an `Agent` call whose `model` does not match the family configured for its role
  (`scripts/executor.sh --role <role> --which`), so a subagent cannot silently run on the
  session model. It fails open on missing config, `cli:` executors, and unparseable input.
  Re-run `install.sh` to register it.
