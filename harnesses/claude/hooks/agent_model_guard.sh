#!/usr/bin/env bash
# PreToolUse hook — denies Agent calls whose model does not match the executor
# role's configured subagent model. Exit 2 blocks; stderr is fed to Claude.
# Fails open (exit 0) on any missing dependency or unparseable input.
set -uo pipefail

INPUT="$(cat)"
if [ -z "${MEMORY_DIR:-}" ]; then
    [ -n "${HOME:-}" ] || exit 0
    MEMORY_DIR="$HOME/.claude-memory"
fi

command -v python3 >/dev/null 2>&1 || exit 0

PARSED="$(printf '%s' "$INPUT" | python3 -c '
import json, sys
d = json.load(sys.stdin)
ti = d.get("tool_input") or {}
t = ti.get("subagent_type")
m = ti.get("model")
print(t if isinstance(t, str) else "")
print(m if isinstance(m, str) else "")
' 2>/dev/null)" || exit 0

SUBAGENT_TYPE="$(printf '%s\n' "$PARSED" | sed -n '1p')"
GIVEN="$(printf '%s\n' "$PARSED" | sed -n '2p')"

case "$SUBAGENT_TYPE" in
    Explore) ROLE=explore ;;
    validator|plan-feasibility|auditor) ROLE=validate ;;
    fork|claude-code-guide|statusline-setup) exit 0 ;;
    *) ROLE=task ;;
esac

[ -f "$MEMORY_DIR/scripts/executor.sh" ] || exit 0
WHICH="$(bash "$MEMORY_DIR/scripts/executor.sh" --role "$ROLE" --which 2>/dev/null)" || exit 0
WHICH="$(printf '%s' "$WHICH" | tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"

family_of() {
    local lower family
    lower="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
    for family in opus sonnet haiku fable; do
        case "$lower" in
            *"$family"*) printf '%s' "$family"; return 0 ;;
        esac
    done
    return 0
}

case "$WHICH" in
    cli:*) exit 0 ;;
    subagent) EXPECTED=sonnet ;;
    subagent:*)
        EXPECTED="$(family_of "${WHICH#subagent:}")"
        [ -n "$EXPECTED" ] || exit 0
        ;;
    *) exit 0 ;;
esac

if [ "$ROLE" = validate ]; then
    [ -n "$GIVEN" ] && exit 0
else
    [ -n "$GIVEN" ] && [ "$(family_of "$GIVEN")" = "$EXPECTED" ] && exit 0
fi

if [ "$ROLE" = validate ]; then
    HINT="Name a model on the Agent call: any model is accepted, and a different family is preferred for final passes."
else
    HINT="Pass model: $EXPECTED to the Agent tool and retry."
fi

if [ "$ROLE" = validate ]; then
    cat >&2 <<MSG
Agent call denied: no model was named for the validate role.
  role:     $ROLE
  given:    none
  check:    scripts/executor.sh --role $ROLE --which
$HINT
MSG
else
    cat >&2 <<MSG
Agent call denied: model does not match the executor role.
  role:     $ROLE
  expected: $EXPECTED
  given:    ${GIVEN:-none}
  check:    scripts/executor.sh --role $ROLE --which
$HINT
MSG
fi
exit 2
