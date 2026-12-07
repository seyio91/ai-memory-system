#!/usr/bin/env bash
# Pins the procedure the orchestrator doctrine delegates to runtime-loaded files
# (agent, skill, commands): the doctrine must still name each file or command, and
# each file must still carry the anchor the doctrine relies on. See
# projects/ai-memory/plans/slim-doctrine.md.
. "$(dirname "$0")/_assert.sh"
set -euo pipefail

REPO_ROOT="$(cd "$SCRIPTS_DIR/.." && pwd)"

# Env overrides let the mutation check point each path at a scratch copy.
DOCTRINE="${DOCTRINE_FILE:-$REPO_ROOT/doctrine/orchestrator.md}"
VALIDATOR="${VALIDATOR_FILE:-$REPO_ROOT/agents/validator.md}"
BRAINSTORM="${BRAINSTORM_FILE:-$REPO_ROOT/skills/design-brainstorm/SKILL.md}"
NEWPLAN="${NEWPLAN_FILE:-$REPO_ROOT/commands/new-plan.md}"
CHECKPOINT="${CHECKPOINT_FILE:-$REPO_ROOT/commands/checkpoint.md}"
PROMOTE="${PROMOTE_FILE:-$REPO_ROOT/commands/promote-memory.md}"
PLAN_ARCHIVE="${PLAN_ARCHIVE_FILE:-$REPO_ROOT/commands/plan-archive.md}"
TODO_ARCHIVE="${TODO_ARCHIVE_FILE:-$REPO_ROOT/commands/todo-archive.md}"
SELF_RATING="${SELF_RATING_FILE:-$REPO_ROOT/scripts/partials/self-rating.md}"

assert_file "$DOCTRINE" "doctrine/orchestrator.md exists"
DOC="$(cat "$DOCTRINE")"

check_file() {
    # check_file <file> <name the doctrine must carry> <label>
    local file="$1" name="$2" label="$3"
    assert_file "$file" "$label exists"
    assert_contains "$DOC" "$name" "doctrine names $label ($name)"
}

check_anchor() {
    # check_anchor <file> <anchor> <label>
    local file="$1" anchor="$2" label="$3"
    if [ -f "$file" ] && grep -qF -- "$anchor" "$file"; then
        _ok "$label carries: $anchor"
    else
        _bad "$label carries: $anchor"
    fi
}

check_file "$VALIDATOR" "agents/validator.md" "agents/validator.md"
check_anchor "$VALIDATOR" "read-only: verify work and never repair it" "validator.md"
check_anchor "$VALIDATOR" "Part A — contract" "validator.md"
check_anchor "$VALIDATOR" "BLOCKED (goal)" "validator.md"
check_anchor "$VALIDATOR" "check-plan-drift.sh" "validator.md"
check_anchor "$VALIDATOR" "\`low\` runs Part A only" "validator.md"
check_anchor "$VALIDATOR" "Do the cold pass first" "validator.md"
check_anchor "$VALIDATOR" "in a separate pass" "validator.md"
check_anchor "$VALIDATOR" "recurring defect classes" "validator.md"
check_anchor "$VALIDATOR" "Part B — review (code phases only)" "validator.md"
check_anchor "$VALIDATOR" "At \`high\`, running the deliverable is mandatory," "validator.md"

check_file "$BRAINSTORM" "design-brainstorm" "skills/design-brainstorm/SKILL.md"
check_anchor "$BRAINSTORM" "Propose 2-3 approaches" "design-brainstorm SKILL.md"
check_anchor "$BRAINSTORM" "Brainstorming is an orchestrator-role activity" "design-brainstorm SKILL.md"
check_anchor "$BRAINSTORM" "fold the design into the plan" "design-brainstorm SKILL.md"
check_anchor "$BRAINSTORM" "a new subsystem, a new integration, or a real architecture decision" "design-brainstorm SKILL.md"

# The doctrine keeps the brainstorm trigger split: open design -> skill, settled shape -> /new-plan.
assert_contains "$DOC" "A feature with open" "doctrine keeps the open-design brainstorm trigger"
assert_contains "$DOC" "design-brainstorm" "doctrine routes open design to design-brainstorm"
assert_contains "$DOC" "settled shape" "doctrine keeps the settled-shape trigger"
assert_contains "$DOC" "straight to \`/new-plan\`" "doctrine routes settled shape straight to /new-plan"

check_file "$NEWPLAN" "commands/new-plan.md" "commands/new-plan.md"
check_anchor "$NEWPLAN" "running a command, or inspecting state" "new-plan.md"
check_anchor "$NEWPLAN" "for the WHOLE plan" "new-plan.md"
check_anchor "$NEWPLAN" "THIS phase alone" "new-plan.md"
check_anchor "$NEWPLAN" "status: draft" "new-plan.md"

check_file "$CHECKPOINT" "/checkpoint" "commands/checkpoint.md"
check_anchor "$CHECKPOINT" "**Resume:**" "checkpoint.md"

check_file "$PROMOTE" "/promote-memory" "commands/promote-memory.md"
check_anchor "$PROMOTE" "[wiki:<slug>]" "promote-memory.md"

check_file "$PLAN_ARCHIVE" "/plan-archive" "commands/plan-archive.md"
check_anchor "$PLAN_ARCHIVE" "archive/plans/" "plan-archive.md"

check_file "$TODO_ARCHIVE" "/todo-archive" "commands/todo-archive.md"
check_anchor "$TODO_ARCHIVE" "archive/todos/" "todo-archive.md"

# Self-rating detail lives in the skill partial; the doctrine keeps only the on-request rule.
check_anchor "$SELF_RATING" "Do not rate automatically" "scripts/partials/self-rating.md"
check_anchor "$SELF_RATING" "skills/<this-skill>/self-rating.md" "scripts/partials/self-rating.md"
assert_contains "$DOC" "on-request only" "doctrine keeps skill self-rating on-request only"

finish
