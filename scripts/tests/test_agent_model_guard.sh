#!/usr/bin/env bash
# agent_model_guard.sh: Agent-tool model guard against executor role.
. "$(dirname "$0")/_assert.sh"

REPO="$(cd "$SCRIPTS_DIR/.." && pwd)"
GUARD="$REPO/harnesses/claude/hooks/agent_model_guard.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
MD="$TMP/mem"
mkdir -p "$MD/scripts"

# Stub executor: prints $STUB_OUT, exits $STUB_RC (default 0), records its args.
cat >"$MD/scripts/executor.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${STUB_LOG:-/dev/null}"
printf 'noise on stderr\n' >&2
[ -n "${STUB_OUT:-}" ] && printf '%s\n' "$STUB_OUT"
exit "${STUB_RC:-0}"
EOF

# run_guard <stub_out> <json>  -> sets RC, ERR
run_guard() {
    ERR="$(printf '%s' "$2" | STUB_OUT="$1" STUB_RC="${STUB_RC:-0}" MEMORY_DIR="$MD" bash "$GUARD" 2>&1 >/dev/null)"
    RC=$?
}

# payload <subagent_type|-> <model|->
payload() {
    local t="" m=""
    [ "$1" = "-" ] || t="\"subagent_type\":\"$1\""
    [ "$2" = "-" ] || m="\"model\":\"$2\""
    local sep=""
    [ -n "$t" ] && [ -n "$m" ] && sep=","
    printf '{"tool_name":"Agent","tool_input":{"prompt":"x"%s%s%s%s}}' \
        "$([ -n "$t$m" ] && echo ,)" "$t" "$sep" "$m"
}

SONNET=subagent:sonnet

# R1: deny without model / with wrong model, stderr content
run_guard "$SONNET" "$(payload Explore -)"
assert_exit 2 "$RC" "R1 Explore no model denied"
assert_contains "$ERR" "explore" "R1 stderr names role"
assert_contains "$ERR" "sonnet" "R1 stderr names expected model"
assert_contains "$ERR" "none" "R1 stderr says given none"
assert_contains "$ERR" "scripts/executor.sh --role explore --which" "R1 stderr names command"
assert_contains "$ERR" "model: sonnet" "R1 stderr instructs model param"

run_guard "$SONNET" "$(payload Explore opus)"
assert_exit 2 "$RC" "R1 Explore opus denied"
assert_contains "$ERR" "opus" "R1 stderr names given model"

# R2: right model passes
run_guard "$SONNET" "$(payload Explore sonnet)"
assert_exit 0 "$RC" "R2 Explore sonnet allowed"
run_guard "$SONNET" "$(payload general-purpose sonnet)"
assert_exit 0 "$RC" "R2 general-purpose sonnet allowed"
run_guard "$SONNET" "$(payload - sonnet)"
assert_exit 0 "$RC" "R2 absent type sonnet allowed"
run_guard "$SONNET" "$(payload general-purpose -)"
assert_exit 2 "$RC" "task role no model denied"
assert_contains "$ERR" "role:     task" "task role named"
run_guard "$SONNET" "$(payload - -)"
assert_exit 2 "$RC" "absent type no model denied"
run_guard "$SONNET" "$(payload general-purpose haiku)"
assert_exit 2 "$RC" "task role wrong model denied"

# R3: role map (via the role passed to executor.sh)
role_of() {
    STUB_LOG="$TMP/log"; : >"$STUB_LOG"
    printf '%s' "$(payload "$1" sonnet)" | STUB_LOG="$STUB_LOG" STUB_OUT="$SONNET" MEMORY_DIR="$MD" bash "$GUARD" >/dev/null 2>&1
    cat "$STUB_LOG"
}
assert_eq "--role explore --which" "$(role_of Explore)" "R3 Explore -> explore"
assert_eq "--role validate --which" "$(role_of plan-feasibility)" "R3 plan-feasibility -> validate"
assert_eq "--role validate --which" "$(role_of auditor)" "R3 auditor -> validate"
assert_eq "--role validate --which" "$(role_of validator)" "R3 validator -> validate"
assert_eq "--role task --which" "$(role_of Plan)" "R3 other -> task"
assert_eq "--role task --which" "$(role_of kyverno-policy-writer)" "R3 custom agent -> task"
assert_eq "" "$(role_of fork)" "R3 fork exempt (executor not consulted)"
for t in fork claude-code-guide statusline-setup; do
    run_guard "$SONNET" "$(payload "$t" -)"
    assert_exit 0 "$RC" "R3 $t exempt without model"
    run_guard "$SONNET" "$(payload "$t" opus)"
    assert_exit 0 "$RC" "R3 $t exempt with any model"
done

run_guard "$SONNET" "$(payload auditor opus)"
assert_exit 0 "$RC" "R3 auditor opus allowed"
run_guard "$SONNET" "$(payload plan-feasibility opus)"
assert_exit 0 "$RC" "R3 plan-feasibility opus allowed"
run_guard "$SONNET" "$(payload auditor -)"
assert_exit 2 "$RC" "R3 auditor no model denied"
assert_contains "$ERR" "role:     validate" "R3 auditor stderr names validate role"

# R4: validate requires a model, any value
run_guard "$SONNET" "$(payload validator -)"
assert_exit 2 "$RC" "R4 validator no model denied"
assert_contains "$ERR" "validate" "R4 stderr names validate role"
assert_contains "$ERR" "no model was named" "R4 validate headline says no model named"
assert_contains "$ERR" "given:    none" "R4 validate stderr shows given none"
assert_not_contains "$ERR" "expected:" "R4 validate stderr has no expected line"
assert_contains "$ERR" "any model is accepted" "R4 validate hint says any model accepted"
assert_contains "$ERR" "different family is preferred for final passes" "R4 validate hint prefers different family"
run_guard "$SONNET" "$(payload validator opus)"
assert_exit 0 "$RC" "R4 validator opus allowed"
run_guard "$SONNET" "$(payload validator sonnet)"
assert_exit 0 "$RC" "R4 validator sonnet allowed"

# R5: bare subagent, cli, failures, normalisation
run_guard "subagent" "$(payload Explore sonnet)"
assert_exit 0 "$RC" "R5 bare subagent + sonnet allowed"
run_guard "subagent" "$(payload Explore opus)"
assert_exit 2 "$RC" "R5 bare subagent + opus denied"
assert_contains "$ERR" "expected: sonnet" "R5 bare subagent expects sonnet"
run_guard "cli:codex" "$(payload Explore -)"
assert_exit 0 "$RC" "R5 cli:codex allowed"

STUB_RC=1 run_guard "$SONNET" "$(payload Explore -)"
assert_exit 0 "$RC" "R5 executor non-zero fails open"

mv "$MD/scripts/executor.sh" "$MD/scripts/executor.sh.off"
run_guard "$SONNET" "$(payload Explore -)"
assert_exit 0 "$RC" "R5 executor missing fails open"
mv "$MD/scripts/executor.sh.off" "$MD/scripts/executor.sh"

run_guard "subagent:claude-sonnet-5-5" "$(payload Explore sonnet)"
assert_exit 0 "$RC" "R5 full id expected normalised, sonnet allowed"
run_guard "subagent:claude-sonnet-5-5" "$(payload Explore claude-sonnet-5-5)"
assert_exit 0 "$RC" "R5 full id given normalised"
run_guard "subagent:claude-sonnet-5-5" "$(payload Explore Claude-OPUS-5)"
assert_exit 2 "$RC" "R5 full id given, other family denied"
run_guard "subagent:claude-opus-5" "$(payload Explore sonnet)"
assert_exit 2 "$RC" "R5 opus expected, sonnet denied"
assert_contains "$ERR" "expected: opus" "R5 expected family normalised in stderr"
run_guard "subagent:gpt-9" "$(payload Explore -)"
assert_exit 0 "$RC" "R5 unrecognised model id fails open"
run_guard "weird" "$(payload Explore -)"
assert_exit 0 "$RC" "R5 unrecognised which output fails open"

# invalid JSON fails open
run_guard "$SONNET" 'not json'
assert_exit 0 "$RC" "invalid JSON fails open"

# HOME and MEMORY_DIR both unset: fails open rather than dying under set -u
printf '%s' "$(payload Explore -)" | env -u HOME -u MEMORY_DIR bash "$GUARD" >/dev/null 2>&1
assert_exit 0 "$?" "HOME and MEMORY_DIR unset fails open"

# whitespace around the --which output is trimmed before matching
run_guard "  subagent:sonnet  " "$(payload Explore sonnet)"
assert_exit 0 "$RC" "padded which output: matching model allowed"
run_guard "  subagent:sonnet  " "$(payload Explore opus)"
assert_exit 2 "$RC" "padded which output: wrong model still denied"
run_guard "  cli:codex  " "$(payload Explore -)"
assert_exit 0 "$RC" "padded cli which output fails open"

# python3 absent
NOPY="$TMP/nopy"
mkdir -p "$NOPY"
for tool in bash cat sed tr; do
    ln -s "$(command -v "$tool")" "$NOPY/$tool"
done
printf '%s' "$(payload Explore -)" | PATH="$NOPY" STUB_OUT="$SONNET" MEMORY_DIR="$MD" "$(command -v bash)" "$GUARD" >/dev/null 2>&1
assert_exit 0 "$?" "R5 python3 absent fails open"

finish
