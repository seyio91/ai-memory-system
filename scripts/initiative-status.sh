#!/usr/bin/env bash
#
# initiative-status.sh — derive an initiative readiness table from local files.
#
# Target grammar is parsed by lib/initiative-targets.awk: `### <project>/<name>[@<env>]`
# headings (an @env id is a plain string, so `depends_on: y/thing@staging` resolves
# to the Target with exactly that id), `### Closed` table rows (terminal done
# Targets), `- scope:`, and the one-line status
# `- status: <state> · next: <session — action> · blocked_by: <…|none>` (terminal
# done/closed need no next:/blocked_by:). `- status:` is optional for software_adw
# Targets (stage derived) and required for interactive ones. An old-format file
# (`- next_actor:` or a status not in that grammar) exits 1 and names
# migrations/3.0.0-initiative-format.sh.
#
# Terminal short-circuit (any execution_mode): a Target whose status state is
# `done` or `closed`, and every Closed-table row, is reported as that state with
# no filesystem lookup.
#
# software_adw mapping (non-terminal): a `- task: <ref>` is joined against
# `projects/<project>/plans/*.md` frontmatter `task_ref` (full-string match);
# no live match falls back to `archive/plans/*.md`. No task -> not-started;
# exactly one live match maps its plan status draft -> plan, in_progress ->
# implement, done -> complete; exactly one archived match -> complete; zero
# matches anywhere -> not-started; two or more matches in either location ->
# unknown (fail closed, every matching path named). A missing project memory
# or repo_path checkout -> unknown.
# The table is intentionally hand-derivable: it reads only the initiative,
# project memory, plan, and todo files; it makes no network or provider calls.
#
# Snapshot format: initiatives/.state/<slug>.snapshot has one comment header,
# then '<target-id> <derived-stage>' for every software_adw Target and one
# 'stream-entries <count>' line. It is hand-editable: update those lines to
# acknowledge the current state without running this script.
#
# --list-proposed: print each proposed decision-stream entry in full (valid
# heads only, fenced text excluded, legacy included): head plus continuation
# lines, entries separated by one blank line, then exit with awk's status.
# Read-only: no snapshot is read or written.
#
# --tsv: print one line per Target, tab-separated, and nothing else:
# id, stage (derived stage or asserted state), deps-satisfied (yes/no), next,
# blocked_by, unsatisfied, state. `state` is the authored status state token
# (open/blocked/done/closed; a Closed-table row is done), `-` when none is
# authored. `unsatisfied` is the unsatisfied depends_on edges as
# this script computes them, ", "-separated, each `<edge as written> (<reason>)`
# where the reason is `at <stage>` / `at <stage>, needs <stage>` / `not found`;
# `-` when none. An absent next or blocked_by prints `-`; tabs in values become
# spaces. Read-only
# like --list-proposed: no snapshot is read or written and no staleness or
# decision summary is printed. Undeclared-stage warnings go to stderr.
#
# Usage: initiative-status.sh [--ack | --list-proposed | --tsv] <slug>

set -uo pipefail

HERE="$0"
case "$HERE" in */*) HERE="${HERE%/*}"; [ -n "$HERE" ] || HERE=/ ;; *) HERE=. ;; esac
HERE="$(cd "$HERE" && pwd)"
. "$HERE/_lib.sh"

usage() {
    echo "usage: initiative-status.sh [--ack | --list-proposed | --tsv] <slug>" >&2
    exit 2
}

ACK=0
LIST=0
TSV=0
SLUG=""
for arg in "$@"; do
    case "$arg" in
        --ack) ACK=1 ;;
        --list-proposed) LIST=1 ;;
        --tsv) TSV=1 ;;
        -*) usage ;;
        *) [ -z "$SLUG" ] || usage; SLUG="$arg" ;;
    esac
done
[ -n "$SLUG" ] || usage
[ "$ACK" -eq 0 ] || [ "$LIST" -eq 0 ] || usage
[ "$TSV" -eq 0 ] || { [ "$ACK" -eq 0 ] && [ "$LIST" -eq 0 ]; } || usage
INITIATIVE="$MEMORY_DIR/initiatives/$SLUG.md"

[ -f "$INITIATIVE" ] || { echo "initiative-status: initiative not found: $INITIATIVE" >&2; exit 1; }
[ "$(extract_fm_field "$INITIATIVE" kind)" = "initiative" ] || {
    echo "initiative-status: invalid initiative file (kind must be initiative): $INITIATIVE" >&2
    exit 1
}
[ "$(extract_fm_field "$INITIATIVE" slug)" = "$SLUG" ] || {
    echo "initiative-status: invalid initiative file (slug does not match filename): $INITIATIVE" >&2
    exit 1
}
case "$(extract_fm_field "$INITIATIVE" status)" in
    active|closed) ;;
    *)
        echo "initiative-status: invalid initiative file (status must be active or closed): $INITIATIVE" >&2
        exit 1
        ;;
esac
[ -n "$(extract_fm_field "$INITIATIVE" created)" ] || {
    echo "initiative-status: invalid initiative file (created is required): $INITIATIVE" >&2
    exit 1
}

# Decision-stream grammar is shared with lint-memory.sh and the 1.7.0
# migration.
DS_LIB=""
[ -f "$HERE/lib/decision-stream.awk" ] && [ -r "$HERE/lib/decision-stream.awk" ] && DS_LIB="$(<"$HERE/lib/decision-stream.awk")"
[ -n "$DS_LIB" ] || { echo "initiative-status: missing $HERE/lib/decision-stream.awk" >&2; exit 1; }

# list_proposed — each valid-head proposed entry in full (head plus its
# continuation lines, up to the next entry head or the stream end), legacy
# included, entries separated by one blank line. Returns awk's exit status.
list_proposed() {
    awk "$DS_LIB"'
        function flush() {
            if (!cur) return
            sub(/\n+$/, "", buf)
            printf "%s%s\n", (shown++ ? "\n" : ""), buf
            cur = 0; buf = ""
        }
        { sub(/\r$/, "") }
        { inst = ds_track($0) }
        DS_END { exit }
        !inst { next }
        {
            h = ds_head($0)
            if (h != "") {
                flush()
                if (h == "ok" && ds_streq(DS_STATUS, "proposed")) { cur = 1; buf = $0 "\n" }
                next
            }
            if (cur) buf = buf $0 "\n"
        }
        END { flush() }
    ' "$INITIATIVE"
}

if [ "$LIST" -eq 1 ]; then
    list_proposed
    exit $?
fi

IT_LIB=""
[ -f "$HERE/lib/initiative-targets.awk" ] && [ -r "$HERE/lib/initiative-targets.awk" ] && IT_LIB="$(<"$HERE/lib/initiative-targets.awk")"
[ -n "$IT_LIB" ] || { echo "initiative-status: missing $HERE/lib/initiative-targets.awk" >&2; exit 1; }

target_ids=()
target_modes=()
target_stages=()
target_depends=()
target_tasks=()
target_states=()
target_nexts=()
target_blocked=()
target_closed=()
format_errors=()
format_old=0
sep=$(printf '\034')

# Targets parsing is lib/initiative-targets.awk, shared with lint-memory.sh rule 11.
while IFS="$sep" read -r rec_kind target_id target_mode target_stages_value target_depends_on target_task _scope _jira _status target_state target_next target_block target_closed_row; do
    if [ "$rec_kind" = "E" ]; then
        # E <kind> <message>: kind `old` (next_actor / `<state> — prose`) names the migration.
        [ "$target_id" = "old" ] && format_old=1
        format_errors[${#format_errors[@]}]="$target_mode"
        continue
    fi
    [ -n "$target_id" ] || continue
    target_ids[${#target_ids[@]}]="$target_id"
    target_modes[${#target_modes[@]}]="$target_mode"
    target_stages[${#target_stages[@]}]="$target_stages_value"
    target_depends[${#target_depends[@]}]="$target_depends_on"
    target_tasks[${#target_tasks[@]}]="$target_task"
    target_states[${#target_states[@]}]="$target_state"
    target_nexts[${#target_nexts[@]}]="$target_next"
    target_blocked[${#target_blocked[@]}]="$target_block"
    target_closed[${#target_closed[@]}]="$target_closed_row"
done < <(
    awk -v sep="$sep" "$DS_LIB
$IT_LIB"'
        { sub(/\r$/, "") }
        { it_line($0) }
        END { it_emit(sep) }
    ' "$INITIATIVE"
)

if [ "${#format_errors[@]}" -gt 0 ]; then
    if [ "$format_old" -eq 1 ]; then
        echo "initiative-status: old-format initiative (3.0.0 status grammar required): $INITIATIVE" >&2
    else
        echo "initiative-status: invalid Target format: $INITIATIVE" >&2
    fi
    for err in "${format_errors[@]}"; do
        echo "initiative-status:   $err" >&2
    done
    if [ "$format_old" -eq 1 ]; then
        echo "initiative-status: if this instance has not synced to 3.0.0 yet, /sync-system runs the 3.0.0 migration. Otherwise fix the lines above by hand (e.g. change the state word to open|blocked|done|closed) and re-run MEMORY_DIR=<memory dir> REPO_ROOT=<engine checkout> bash <engine>/migrations/3.0.0-initiative-format.sh, which is idempotent and converts what is now matchable" >&2
    else
        echo "initiative-status: fix the lines above by hand" >&2
    fi
    exit 1
fi

[ "${#target_ids[@]}" -gt 0 ] || { echo "initiative-status: invalid initiative file (no Targets): $INITIATIVE" >&2; exit 1; }

# trim <s> — sets $TRIMMED to <s> without leading/trailing whitespace. A
# variable, not stdout: a $(...) capture would fork once per call.
trim() {
    TRIMMED="${1#"${1%%[![:space:]]*}"}"
    TRIMMED="${TRIMMED%"${TRIMMED##*[![:space:]]}"}"
}

target_index() {
    local wanted="$1" i=0
    while [ "$i" -lt "${#target_ids[@]}" ]; do
        [ "${target_ids[$i]}" = "$wanted" ] && { printf '%s\n' "$i"; return 0; }
        i=$((i + 1))
    done
    return 1
}

stage_position() {
    local stages="$1" wanted="$2" remaining stage pos=0
    remaining="$stages"
    while [ -n "$remaining" ]; do
        case "$remaining" in
            *'->'*) stage=${remaining%%'->'*}; remaining=${remaining#*'->'} ;;
            *) stage="$remaining"; remaining="" ;;
        esac
        trim "$stage"; stage="$TRIMMED"
        [ "$stage" = "$wanted" ] && { printf '%s\n' "$pos"; return 0; }
        pos=$((pos + 1))
    done
    return 1
}

resolve_checkout() {
    local project="$1" mf rp cand pin backpin
    mf="$MEMORY_DIR/projects/$project/memory.md"
    [ -f "$mf" ] || { RESOLVE_REASON="project memory missing"; return 1; }
    rp="$(extract_fm_field "$mf" repo_path)"
    [ -n "$rp" ] || { RESOLVE_REASON="repo_path missing"; return 1; }
    case "$rp" in
        '$MEMORY_DIR') cand="$MEMORY_DIR" ;;
        '$MEMORY_DIR/'*) cand="$MEMORY_DIR/${rp#\$MEMORY_DIR/}" ;;
        /*) cand="$rp" ;;
        *) cand="$(projects_root)/$rp" ;;
    esac
    [ -d "$cand" ] || { RESOLVE_REASON="checkout missing: $cand"; return 1; }
    pin="$cand/.agents/memory-project"
    [ -f "$pin" ] || pin="$cand/.claude/memory-project"
    [ -f "$pin" ] || { RESOLVE_REASON="checkout back-pin missing: $cand"; return 1; }
    backpin="$(head -n1 "$pin" | tr -d '[:space:]')"
    [ "$backpin" = "$project" ] || { RESOLVE_REASON="checkout back-pin is '$backpin', expected '$project'"; return 1; }
    RESOLVE_REASON=""
    return 0
}

# find_task_plans <dir> <task_ref> — print, one per line, every "$dir"/*.md
# whose frontmatter task_ref equals <task_ref> exactly (never a prefix match).
find_task_plans() {
    local dir="$1" ref="$2" f fref
    [ -d "$dir" ] || return 0
    for f in "$dir"/*.md; do
        [ -f "$f" ] || continue
        fref="$(extract_fm_field "$f" task_ref)"
        [ "$fref" = "$ref" ] && printf '%s\n' "$f"
    done
    return 0
}

# join_paths — print args as a comma-separated, MEMORY_DIR-relative list, for
# evidence that must name every matching path (fail-closed duplicate reports).
join_paths() {
    local out="" p
    for p in "$@"; do
        [ -n "$out" ] && out="$out, "
        out="$out${p#"$MEMORY_DIR"/}"
    done
    printf '%s' "$out"
}

todo_counts() {
    local todo="$1" plan_rel="$2"
    [ -f "$todo" ] || { printf 'todo missing'; return; }
    PLAN_REL="$plan_rel" awk '
        BEGIN { p = ENVIRON["PLAN_REL"] }
        /^### / { if (active) exit }
        index($0, "(" p ")") { active = 1 }
        active && /^[[:space:]]*- \[ \]/ { open++ }
        active && /^[[:space:]]*- \[x\]/ { done++ }
        END { if (active) printf "todo: %d open, %d done", open + 0, done + 0; else printf "todo: no linked section" }
    ' "$todo"
}

derived=()
evidence=()
for i in "${!target_ids[@]}"; do
    # Terminal short-circuit, any execution_mode: a first-word done/closed
    # assertion is load-bearing and stops the lookup before the mode switch.
    case "${target_states[$i]}" in
        done|closed)
            derived[${#derived[@]}]="${target_states[$i]}"
            if [ "${target_closed[$i]}" = "1" ]; then
                evidence[${#evidence[@]}]="closed row in initiative"
            else
                evidence[${#evidence[@]}]="asserted in initiative"
            fi
            continue
            ;;
    esac

    mode="${target_modes[$i]}"
    if [ "$mode" != "software_adw" ]; then
        if [ -n "${target_states[$i]}" ]; then
            derived[${#derived[@]}]="${target_states[$i]}"
            evidence[${#evidence[@]}]="asserted in initiative"
        else
            derived[${#derived[@]}]="no status asserted"
            evidence[${#evidence[@]}]="no - status: line"
        fi
        continue
    fi

    target_project="${target_ids[$i]%%/*}"
    task_ref="${target_tasks[$i]}"

    if [ -n "$task_ref" ]; then
        if ! resolve_checkout "$target_project"; then
            derived[${#derived[@]}]="unknown"
            evidence[${#evidence[@]}]="$RESOLVE_REASON"
            continue
        fi

        live_matches=()
        while IFS= read -r line; do
            [ -n "$line" ] || continue
            live_matches[${#live_matches[@]}]="$line"
        done < <(find_task_plans "$MEMORY_DIR/projects/$target_project/plans" "$task_ref")

        if [ "${#live_matches[@]}" -eq 1 ]; then
            plan_file="${live_matches[0]}"
            plan_name="$(basename "$plan_file")"
            plan_rel="${plan_file#"$MEMORY_DIR"/}"
            plan_status="$(extract_fm_field "$plan_file" status)"
            todo_evidence="$(todo_counts "$MEMORY_DIR/projects/$target_project/todo.md" "plans/$plan_name")"
            case "$plan_status" in
                draft) derived[${#derived[@]}]="plan" ;;
                in_progress) derived[${#derived[@]}]="implement" ;;
                done) derived[${#derived[@]}]="complete" ;;
                *)
                    derived[${#derived[@]}]="unknown"
                    evidence[${#evidence[@]}]="plan status unparseable: ${plan_status:-missing}; $todo_evidence"
                    continue
                    ;;
            esac
            evidence[${#evidence[@]}]="plan: $plan_rel; plan status: $plan_status; $todo_evidence"
            continue
        elif [ "${#live_matches[@]}" -ge 2 ]; then
            derived[${#derived[@]}]="unknown"
            evidence[${#evidence[@]}]="task $task_ref: multiple live plans carry it: $(join_paths "${live_matches[@]}")"
            continue
        fi

        archived_matches=()
        while IFS= read -r line; do
            [ -n "$line" ] || continue
            archived_matches[${#archived_matches[@]}]="$line"
        done < <(find_task_plans "$MEMORY_DIR/projects/$target_project/archive/plans" "$task_ref")

        if [ "${#archived_matches[@]}" -eq 1 ]; then
            plan_file="${archived_matches[0]}"
            plan_name="$(basename "$plan_file")"
            plan_rel="${plan_file#"$MEMORY_DIR"/}"
            derived[${#derived[@]}]="complete"
            evidence[${#evidence[@]}]="archived plan: $plan_rel; $(todo_counts "$MEMORY_DIR/projects/$target_project/todo.md" "plans/$plan_name")"
            continue
        elif [ "${#archived_matches[@]}" -ge 2 ]; then
            derived[${#derived[@]}]="unknown"
            evidence[${#evidence[@]}]="task $task_ref: multiple archived plans carry it: $(join_paths "${archived_matches[@]}")"
            continue
        fi

        derived[${#derived[@]}]="not-started"
        evidence[${#evidence[@]}]="task $task_ref: no plan carries it"
        continue
    fi

    derived[${#derived[@]}]="not-started"
    evidence[${#evidence[@]}]="no task pointer"
done

dependency_cells=()
deps_ok=()
deps_unsat=()
warnings=()
for i in "${!target_ids[@]}"; do
    remaining="${target_depends[$i]}"
    if [ -z "$remaining" ] || [ "$remaining" = "none" ]; then
        dependency_cells[${#dependency_cells[@]}]="none — n/a"
        deps_ok[${#deps_ok[@]}]="yes"
        deps_unsat[${#deps_unsat[@]}]=""
        continue
    fi
    cell=""
    unsat_list=""
    all_ok="yes"
    while [ -n "$remaining" ]; do
        case "$remaining" in
            *,*) dependency=${remaining%%,*}; remaining=${remaining#*,} ;;
            *) dependency="$remaining"; remaining="" ;;
        esac
        trim "$dependency"; dependency="$TRIMMED"
        case "$dependency" in
            *'(stage: '*) dependency_id="$(printf '%s\n' "$dependency" | sed 's/[[:space:]]*(stage: [^)]*)[[:space:]]*$//')" ;;
            *) dependency_id="$dependency" ;;
        esac
        wanted_stage=""
        case "$dependency" in
            *'(stage: '*) wanted_stage=${dependency#*'(stage: '}; wanted_stage=${wanted_stage%')'} ;;
        esac
        dep_index="$(target_index "$dependency_id")" || dep_index=""
        result="unsatisfied (unknown)"
        edge_short=""
        if [ -n "$dep_index" ]; then
            if [ -n "$wanted_stage" ] && [ "${target_closed[$dep_index]}" != "1" ]; then
                wanted_position="$(stage_position "${target_stages[$dep_index]}" "$wanted_stage")" || wanted_position=""
                if [ -z "$wanted_position" ]; then
                    warnings[${#warnings[@]}]="Target '${target_ids[$i]}' depends on undeclared stage '$wanted_stage' of '$dependency_id'"
                fi
            fi
            if [ "${derived[$dep_index]}" = "complete" ]; then
                result="satisfied"
            elif [ "${target_states[$dep_index]}" = "done" ]; then
                # A terminal assertion (or a Closed row) satisfies a dependency
                # in ANY mode, and satisfies a stage-qualified one too — a
                # frozen Target has no derivable stage. `closed` (abandoned or
                # retracted) deliberately does not satisfy: an abandoned
                # prerequisite must not unblock.
                result="satisfied"
            elif [ -n "${target_states[$dep_index]}" ] && [ "${target_modes[$dep_index]}" != "software_adw" ]; then
                :
            elif [ -n "$wanted_stage" ]; then
                derived_position="$(stage_position "${target_stages[$dep_index]}" "${derived[$dep_index]}")" || derived_position=""
                if [ -n "$wanted_position" ] && [ -n "$derived_position" ]; then
                    # Both positions known: this is a determinate verdict, not
                    # a fail-closed one — label it so unknown keeps meaning
                    # "underivable".
                    if [ "$derived_position" -ge "$wanted_position" ]; then
                        result="satisfied"
                    else
                        result="unsatisfied (at ${derived[$dep_index]}, needs $wanted_stage)"
                        edge_short="$wanted_stage"
                    fi
                fi
            fi
        fi
        if [ "$result" != "satisfied" ]; then
            all_ok="no"
            # --tsv reason, from the derivation values (not the table text).
            if [ -z "$dep_index" ]; then edge_why="not found"
            elif [ -n "$edge_short" ]; then edge_why="at ${derived[$dep_index]}, needs $edge_short"
            else edge_why="at ${derived[$dep_index]}"; fi
            [ -n "$unsat_list" ] && unsat_list="$unsat_list, "
            unsat_list="$unsat_list$dependency ($edge_why)"
        fi
        [ -n "$cell" ] && cell="$cell; "
        cell="$cell$dependency — $result"
    done
    dependency_cells[${#dependency_cells[@]}]="$cell"
    deps_ok[${#deps_ok[@]}]="$all_ok"
    deps_unsat[${#deps_unsat[@]}]="$unsat_list"
done


if [ "$TSV" -eq 1 ]; then
    for warning in "${warnings[@]+"${warnings[@]}"}"; do
        [ -n "$warning" ] && printf 'WARNING: %s\n' "$warning" >&2
    done
    tab=$(printf '\t')
    for i in "${!target_ids[@]}"; do
        tsv_next="${target_nexts[$i]:--}"
        tsv_blocked="${target_blocked[$i]:--}"
        tsv_unsat="${deps_unsat[$i]:--}"
        tsv_state="${target_states[$i]:--}"
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
            "${target_ids[$i]//$tab/ }" \
            "${derived[$i]//$tab/ }" \
            "${deps_ok[$i]}" \
            "${tsv_next//$tab/ }" \
            "${tsv_blocked//$tab/ }" \
            "${tsv_unsat//$tab/ }" \
            "${tsv_state//$tab/ }"
    done
    exit 0
fi

# Snapshot-based staleness is deliberately separate from derivation above so a
# caller can reuse this exact comparison and snapshot format without forking it.
stream_entry_count() {
    awk '
        /^## Decision stream[[:space:]]*$/ { in_stream = 1; next }
        in_stream && /^## / { exit }
        in_stream && /^- D[0-9A-Za-z]*/ { count++ }
        END { print count + 0 }
    ' "$INITIATIVE"
}

# decision_summary — prints 'N K oldest' for proposed entries with a valid head
# in the Decision stream (grammar: lib/decision-stream.awk). legacy = plain D<n>
# with n <= frontmatter legacy_through (missing/malformed -> none). oldest = age
# in days of the oldest dated non-legacy entry, empty when there is none. Test
# seam: INITIATIVE_STATUS_TODAY=YYYY-MM-DD.
decision_summary() {
    local mark num today
    mark="$(extract_fm_field "$INITIATIVE" legacy_through | tr -d '\r')"
    num="$(printf '%s\n' "$mark" | sed -n 's/^D\([0-9][0-9]*\)$/\1/p')"
    [ -n "$num" ] || num=-1
    today="${INITIATIVE_STATUS_TODAY:-$(date +%Y-%m-%d)}"
    awk -v lt="$num" -v today="$today" "$DS_LIB"'
        function days(d,   y, m, dd, era, yoe, doy, doe) {
            y = substr(d, 1, 4) + 0; m = substr(d, 6, 2) + 0; dd = substr(d, 9, 2) + 0
            if (m <= 2) y--
            era = int(y / 400); yoe = y - era * 400
            doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + dd - 1
            doe = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
            return era * 146097 + doe
        }
        { sub(/\r$/, "") }
        { inst = ds_track($0) }
        DS_END { exit }
        !inst { next }
        ds_head($0) == "ok" && ds_streq(DS_STATUS, "proposed") {
            n++
            if (ds_legacy(DS_ID, lt)) { k++; next }
            if (ds_isdate(DS_DATE) && (oldest == "" || DS_DATE < oldest)) oldest = DS_DATE
        }
        END {
            age = ""
            if (oldest != "") { age = days(today) - days(oldest); if (age < 0) age = 0 }
            printf "%d %d %s\n", n + 0, k + 0, age
        }
    ' "$INITIATIVE"
}

STATE_DIR="$MEMORY_DIR/initiatives/.state"
SNAPSHOT="$STATE_DIR/$SLUG.snapshot"
snapshot_ids=()
snapshot_stages=()
snapshot_stream_count=""

read_snapshot() {
    local line snapshot_id snapshot_stage
    [ -f "$SNAPSHOT" ] || return 1
    while IFS= read -r line || [ -n "$line" ]; do
        case "$line" in
            \#*|'') continue ;;
            'stream-entries '*) snapshot_stream_count=${line#stream-entries } ;;
            *' '*)
                snapshot_id=${line%% *}
                snapshot_stage=${line#* }
                [ -n "$snapshot_id" ] && [ -n "$snapshot_stage" ] || continue
                snapshot_ids[${#snapshot_ids[@]}]="$snapshot_id"
                snapshot_stages[${#snapshot_stages[@]}]="$snapshot_stage"
                ;;
        esac
    done < "$SNAPSHOT"
}

snapshot_stage_for() {
    local wanted="$1" j=0
    while [ "$j" -lt "${#snapshot_ids[@]}" ]; do
        if [ "${snapshot_ids[$j]}" = "$wanted" ]; then
            printf '%s\n' "${snapshot_stages[$j]}"
            return 0
        fi
        j=$((j + 1))
    done
    return 1
}

write_snapshot() {
    local tmp j
    mkdir -p "$STATE_DIR" || {
        echo "initiative-status: cannot create snapshot directory: $STATE_DIR" >&2
        exit 1
    }
    tmp="$SNAPSHOT.tmp.$$"
    {
        printf '%s\n' '# initiative-status snapshot: <target-id> <derived-stage> per software_adw Target; stream-entries <count>. Hand-edit these lines to acknowledge current state.'
        for j in "${!target_ids[@]}"; do
            [ "${target_modes[$j]}" = "software_adw" ] || continue
            printf '%s %s\n' "${target_ids[$j]}" "${derived[$j]}"
        done
        printf 'stream-entries %s\n' "$stream_entries"
    } > "$tmp" || {
        rm -f "$tmp"
        echo "initiative-status: cannot write snapshot: $SNAPSHOT" >&2
        exit 1
    }
    mv "$tmp" "$SNAPSHOT" || {
        rm -f "$tmp"
        echo "initiative-status: cannot update snapshot: $SNAPSHOT" >&2
        exit 1
    }
}

snapshot_exists=0
if read_snapshot; then
    snapshot_exists=1
fi
stream_entries="$(stream_entry_count)"
stale_ids=()
stale_old_stages=()
stale_new_stages=()

if [ "$snapshot_exists" -eq 1 ] && [ "$stream_entries" = "$snapshot_stream_count" ]; then
    for i in "${!target_ids[@]}"; do
        [ "${target_modes[$i]}" = "software_adw" ] || continue
        old_stage="$(snapshot_stage_for "${target_ids[$i]}")" || old_stage=""
        if [ -n "$old_stage" ] && [ "$old_stage" != "${derived[$i]}" ]; then
            stale_ids[${#stale_ids[@]}]="${target_ids[$i]}"
            stale_old_stages[${#stale_old_stages[@]}]="$old_stage"
            stale_new_stages[${#stale_new_stages[@]}]="${derived[$i]}"
        fi
    done
fi

if [ "$snapshot_exists" -eq 0 ] || [ "$stream_entries" != "$snapshot_stream_count" ] || [ "$ACK" -eq 1 ]; then
    write_snapshot
fi

printf '# Initiative readiness — %s\n\n' "$SLUG"
read -r dec_n dec_k dec_age <<DECISIONS
$(decision_summary)
DECISIONS
if [ -n "$dec_age" ]; then
    printf 'Decisions: %s proposed (%s legacy), oldest %s days\n\n' "$dec_n" "$dec_k" "$dec_age"
else
    printf 'Decisions: %s proposed (%s legacy)\n\n' "$dec_n" "$dec_k"
fi
printf '| id | execution_mode | derived stage/status | evidence | depends_on + satisfied? | next | blocked_by |\n'
printf '|---|---|---|---|---|---|---|\n'
for i in "${!target_ids[@]}"; do
    next_cell="${target_nexts[$i]:-none}"
    blocked_cell="${target_blocked[$i]:-none}"
    printf '| %s | %s | %s | %s | %s | %s | %s |\n' \
        "${target_ids[$i]//|/\\|}" \
        "${target_modes[$i]//|/\\|}" \
        "${derived[$i]//|/\\|}" \
        "${evidence[$i]//|/\\|}" \
        "${dependency_cells[$i]//|/\\|}" \
        "${next_cell//|/\\|}" \
        "${blocked_cell//|/\\|}"
done
if [ "${#warnings[@]}" -gt 0 ]; then
    printf '\n'
    for warning in "${warnings[@]}"; do
        printf '> WARNING: %s\n' "$warning"
    done
fi
if [ "$ACK" -eq 1 ]; then
    printf '\n## Snapshot acknowledged\n\n'
    printf 'Acknowledged %s at %s decision-stream entries.\n' "$SLUG" "$stream_entries"
elif [ "${#stale_ids[@]}" -gt 0 ]; then
    printf '\n## Stale targets\n\n'
    for i in "${!stale_ids[@]}"; do
        printf 'WARN: %s advanced (%s -> %s) with no new decision-stream entry — append the missing D<n> proposed <date> entry with an unconfirmed: line, or ack\n' \
            "${stale_ids[$i]}" "${stale_old_stages[$i]}" "${stale_new_stages[$i]}"
    done
fi
