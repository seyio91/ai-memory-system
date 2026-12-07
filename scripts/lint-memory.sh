#!/usr/bin/env bash
# Mechanical lint checks for the memory tree. Prints one finding per line:
#   ERROR: <file> <reason>
#   WARN:  <file> <reason>
# Exit 0 if clean, 1 if any ERROR or WARN was emitted.
set -uo pipefail

SCRIPT_DIR="$0"
case "$SCRIPT_DIR" in */*) SCRIPT_DIR="${SCRIPT_DIR%/*}"; [ -n "$SCRIPT_DIR" ] || SCRIPT_DIR=/ ;; *) SCRIPT_DIR=. ;; esac
SCRIPT_DIR="$(cd "$SCRIPT_DIR" && pwd)"
. "$SCRIPT_DIR/_lib.sh"

INDEX="$MEMORY_DIR/index.md"
STALE_DAYS="${MEMORY_STALE_DAYS:-30}"
FOUND=0

emit() {
    printf '%s\n' "$*"
    FOUND=1
}

NL=$'\n'
INDEX_OK=0
INDEX_TXT=""
if [ -f "$INDEX" ] && [ -r "$INDEX" ]; then
    INDEX_TXT="$(<"$INDEX")"
    INDEX_OK=1
fi

index_has() {
    if [ "$INDEX_OK" -eq 1 ]; then
        case "$INDEX_TXT" in *"$1"*) return 0 ;; esac
        return 1
    fi
    grep -qF "$1" "$INDEX"
}

file_has_line() {
    local txt
    if [ -f "$2" ] && [ -r "$2" ]; then
        txt="$(<"$2")"
        case "$NL$txt$NL" in *"$NL$1$NL"*) return 0 ;; esac
        return 1
    fi
    grep -qxF "$1" "$2"
}

# Decision-stream grammar lives in lib/decision-stream.awk (shared with
# initiative-status.sh and the 1.7.0 migration); this is only the lint program.
# Paths reach awk through ENVIRON: -v would interpret backslash escapes in them.
DS_LIB=""
[ -f "$SCRIPT_DIR/lib/decision-stream.awk" ] && [ -r "$SCRIPT_DIR/lib/decision-stream.awk" ] && DS_LIB="$(<"$SCRIPT_DIR/lib/decision-stream.awk")"
read -r -d '' DS_LINT_PROG <<'AWK' || true
BEGIN { file = ENVIRON["DS_FILE"]; lt = ENVIRON["DS_LT"] + 0; ds_reset(); nt = split(ENVIRON["DS_TOPICS"], tl, "\n") }
function flush(   legacy) {
    if (!have) return
    have = 0
    if (!(id in cnt)) ord[++nid] = id
    cnt[id]++
    if (!unmig && ds_streq(status, "superseded")) sup[id]++
    if (unmig) {
        printf "WARN:  %s decision-stream %s is an unmigrated old-shape entry (expected `- D<n> <status> <YYYY-MM-DD> — ...`)\n", file, id
        return
    }
    if (!ds_status_ok(status))
        printf "WARN:  %s decision-stream %s status '%s' is not one of proposed|confirmed|rejected|superseded|retired\n", file, id, status
    if (ds_legacy(id, lt)) return
    if (!ds_dateshape(date))
        printf "WARN:  %s decision-stream %s has no bare YYYY-MM-DD date after the status\n", file, id
    if (ds_streq(status, "confirmed") && !hasev)
        printf "WARN:  %s decision-stream %s is confirmed with no evidence: continuation line\n", file, id
    if (ds_streq(status, "proposed") && !hasunc)
        printf "WARN:  %s decision-stream %s is proposed with no unconfirmed: continuation line\n", file, id
}
function topics_txt(   k, o) {
    for (k = 1; k <= nt; k++) if (tl[k] != "") o = o (o == "" ? "" : ", ") tl[k]
    return o
}
function lines_of(out, arr) { return split(out, arr, "\n") }
# Topic enum, forward pointers and AMENDS/SUPERSEDES targets (collector API in
# lib/decision-stream.awk). Every finding carries `decision-stream ` so the
# memory-write guard relays it.
function meta_checks(   i, k, n, t, found, declared, a, f, m, w) {
    declared = (topics_txt() != "")
    n = ds_count()
    for (i = 1; i <= n && declared; i++) {
        t = ds_topic(i)
        if (t != "") {
            found = 0
            for (k = 1; k <= nt; k++) if (tl[k] != "" && ds_streq(tl[k], t)) found = 1
            if (!found) printf "WARN:  %s decision-stream %s topic '%s' is not in frontmatter topics: [%s]\n", file, ds_id(i), t, topics_txt()
        } else if (ds_live(i)) {
            printf "WARN:  %s decision-stream %s is %s but has no topic: continuation line (frontmatter declares topics:)\n", file, ds_id(i), ds_status(i)
        }
    }
    m = lines_of(ds_missing_pointers(), a)
    for (k = 1; k <= m; k++) if (a[k] != "") {
        split(a[k], f, " ")
        printf "WARN:  %s decision-stream %s is named by %s (%s) but has no `%s %s` forward pointer on its head\n", file, f[1], f[2], f[3], ds_arrow(), f[2]
    }
    m = lines_of(ds_dangling_pointers(), a)
    for (k = 1; k <= m; k++) if (a[k] != "") {
        split(a[k], f, " ")
        printf "WARN:  %s decision-stream %s forward pointer `%s %s` names no decision in the stream\n", file, f[1], ds_arrow(), f[2]
    }
    m = lines_of(ds_unknown_targets(), a)
    for (k = 1; k <= m; k++) if (a[k] != "") {
        split(a[k], f, " ")
        printf "WARN:  %s decision-stream %s %s %s names a decision that is not in the stream\n", file, f[1], f[3], f[2]
    }
    m = lines_of(ds_bad_keywords(), a)
    for (k = 1; k <= m; k++) if (a[k] != "") {
        w = a[k]; sub(/^[^ ]+ /, "", w)
        split(a[k], f, " ")
        printf "WARN:  %s decision-stream %s has an AMENDS/SUPERSEDES line naming no decision id: `%s`\n", file, f[1], substr(w, 1, 60)
    }
}
function malformed() {
    printf "WARN:  %s decision-stream malformed head `%s` (expected `- D<n>[a-z]? <status> <YYYY-MM-DD> — ...`, single spaces)\n", file, substr($0, 1, 50)
}
{ sub(/\r$/, "") }
{ inst = ds_track($0) }
DS_FOPEN { if (ds_in && $0 ~ /^[^ \t]/) flush(); next }
DS_END { flush(); exit }
!inst { next }
{ ds_feed($0) }
/^[ \t]*$/ { flush(); next }
{ k = ds_head($0) }
k != "" {
    flush()
    unmig = 0; hasev = 0; hasunc = 0
    if (k == "bad") { malformed(); next }
    id = DS_ID; status = DS_STATUS; date = DS_DATE
    unmig = (k == "unmig"); have = 1
    next
}
/^[^ \t]/ { flush(); next }
have && /^[ \t]+evidence:/ { hasev = 1 }
have && /^[ \t]+unconfirmed:/ { hasunc = 1 }
END {
    flush()
    for (i = 1; i <= nid; i++)
        if (cnt[ord[i]] - sup[ord[i]] > 1)
            printf "WARN:  %s decision-stream %s appears on more than one entry head (all but one must be superseded)\n", file, ord[i]
    meta_checks()
    if (ds_fence_open()) printf "WARN:  %s decision-stream unclosed code fence — the rest of the file is skipped\n", file
}
AWK

# Target checks (initiatives only), on the shared lib/initiative-targets.awk
# parser: concatenated AFTER the decision-stream lib (it needs ds_fence and
# ds_streq). Prints finished findings; `TASK<sep>id<sep>task` lines feed the
# cross-file task-ref check and `META<sep>targets<sep>n` the fence check. The
# frontmatter `envs:` list arrives newline-separated in IL_ENVS.
IT_LIB=""
[ -f "$SCRIPT_DIR/lib/initiative-targets.awk" ] && [ -r "$SCRIPT_DIR/lib/initiative-targets.awk" ] && IT_LIB="$(<"$SCRIPT_DIR/lib/initiative-targets.awk")"
LINT_SEP=$(printf '\034')
read -r -d '' INIT_LINT_PROG <<'AWK' || true
function lt_trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
# `<project>/<name>[@<env>]`: no whitespace, one project segment, one optional @env.
function lt_valid_id(id) { return (id ~ "^[^/ \t@]+/[^ \t@]+(@[^ \t@]+)?$") }
# The Target id of a depends_on item: a trailing `(stage: ...)` is dropped.
function lt_dep_id(d,   inner, pos, p, last) {
    d = lt_trim(d)
    if (substr(d, length(d), 1) == ")") {
        inner = substr(d, 1, length(d) - 1)
        last = 0; pos = 1
        while ((p = index(substr(inner, pos), "(stage: ")) > 0) { last = pos + p - 1; pos = last + 1 }
        if (last > 0 && index(substr(inner, last), ")") == 0) return lt_trim(substr(d, 1, last - 1))
    }
    return d
}
BEGIN {
    file = ENVIRON["IL_FILE"]; sep = "\034"
    nenv = split(ENVIRON["IL_ENVS"], envl, "\n")
    envs_txt = ""
    for (k = 1; k <= nenv; k++) if (envl[k] != "") envs_txt = envs_txt (envs_txt == "" ? "" : ", ") envl[k]
}
{ sub(/\r$/, "") }
{ it_line($0) }
END {
    it_finish()
    for (i = 1; i <= IT_NE; i++) printf "ERROR: %s %s\n", file, IT_E[i]
    for (i = 1; i <= IT_N; i++) known[IT_ID[i]] = 1
    for (i = 1; i <= IT_N; i++) {
        id = IT_ID[i]; closed = IT_CLOSED[i]
        if (!closed && !lt_valid_id(id))
            printf "ERROR: %s Targets heading '### %s' is neither '### Closed' nor '### <project>/<name>[@<env>]'\n", file, id
        if (id in seen) printf "ERROR: %s duplicate Target id '%s'\n", file, id
        seen[id] = 1
        if (!closed && !lt_valid_id(id)) continue
        p = index(id, "@")
        if (p > 0) {
            env = substr(id, p + 1); found = 0
            for (k = 1; k <= nenv; k++) if (envl[k] != "" && ds_streq(envl[k], env)) found = 1
            if (!found) {
                if (envs_txt == "") printf "WARN:  %s Target '%s' is an @env Target but frontmatter has no envs: list\n", file, id
                else printf "WARN:  %s Target '%s' env '%s' is not in frontmatter envs: [%s]\n", file, id, env, envs_txt
            }
        }
        if (closed) continue
        sw = ds_streq(IT_MODE[i], "software_adw")
        if (sw && IT_STAGES[i] == "") printf "WARN:  %s Target '%s' execution_mode 'software_adw' has no stages\n", file, id
        if (!sw && IT_STAGES[i] != "") printf "WARN:  %s Target '%s' has stages but execution_mode is '%s'\n", file, id, IT_MODE[i]
        if (length(IT_STATUS[i]) > 300)
            printf "WARN:  %s Target '%s' status is %d chars (over 300): keep it one line and move prose to `scope:` or the progress log\n", file, id, length(IT_STATUS[i])
        live = (IT_STATE[i] == "open" || IT_STATE[i] == "blocked")
        if (live && index(IT_NEXT[i], " " ds_dash() " ") == 0)
            printf "WARN:  %s Target '%s' next: has no ' %s ' action part (expected `<session %s action>`)\n", file, id, ds_dash(), ds_dash()
        if (live && IT_TASK[i] == "") printf "WARN:  %s Target '%s' is open/blocked but has no task\n", file, id
        if (IT_TASK[i] != "") printf "TASK%s%s%s%s\n", sep, id, sep, IT_TASK[i]
        nd = split(IT_DEPS[i], parts, ",")
        for (k = 1; k <= nd; k++) {
            d = lt_trim(parts[k])
            if (d == "" || d == "none") continue
            did = lt_dep_id(d)
            if (!(did in known)) printf "WARN:  %s Target '%s' depends_on unresolved Target id '%s'\n", file, id, did
        }
    }
    printf "META%stargets%s%d\n", sep, sep, IT_N
}
AWK

# Frontmatter list fields (inline `[a, b]` or YAML block) as `e:<item>` /
# `t:<item>` lines for `envs:` / `topics:`; same reading as initiative-render.sh.
read -r -d '' FM_LISTS_PROG <<'AWK' || true
function unq(x,   c) {
    sub(/^[ \t]+/, "", x); sub(/[ \t]+$/, "", x)
    if (length(x) >= 2) {
        c = substr(x, 1, 1)
        if ((c == "\"" || c == "\047") && substr(x, length(x), 1) == c) x = substr(x, 2, length(x) - 2)
    }
    return x
}
{ sub(/\r$/, "") }
NR == 1 { if ($0 ~ /^---[ \t]*$/) { infm = 1; next } else exit }
infm && /^---[ \t]*$/ { exit }
!infm { exit }
blk != "" {
    if ($0 ~ /^[ \t]*-([ \t]|$)/) { v = $0; sub(/^[ \t]*-[ \t]*/, "", v); v = unq(v); if (v != "") print blk ":" v; next }
    if ($0 ~ /^[ \t]*$/) next
    blk = ""
}
{
    key = ""
    if (index($0, "envs:") == 1) key = "e"
    else if (index($0, "topics:") == 1) key = "t"
    if (key == "") next
    v = substr($0, index($0, ":") + 1); sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v)
    if (v == "") { blk = key; next }
    sub(/^\[/, "", v); sub(/\]$/, "", v)
    m = split(v, p, ",")
    for (i = 1; i <= m; i++) { x = unq(p[i]); if (x != "") print key ":" x }
}
AWK

require_fm() {
    local file="$1"; shift
    local missing=""
    for field in "$@"; do
        if [ -z "$(extract_fm_field "$file" "$field")" ]; then
            missing="$missing $field"
        fi
    done
    if [ -n "$missing" ]; then
        emit "ERROR: $file missing frontmatter fields:$missing"
    fi
}

# fm_field_each <field> <file>... — extract_fm_field's value for every file,
# into FM_VALUES[] in argument order, from one awk pass instead of one per file.
# An empty file still gets its "" slot (awk never sees a line of it); if any
# file is unreadable, fall back to per-file calls so stderr stays per-file.
fm_field_each() {
    local field="$1" v batch=1
    shift
    FM_VALUES=()
    [ "$#" -gt 0 ] || return 0
    for v in "$@"; do
        { [ -f "$v" ] && [ -r "$v" ]; } || batch=0
    done
    if [ "$batch" -eq 0 ]; then
        for v in "$@"; do
            FM_VALUES[${#FM_VALUES[@]}]="$(extract_fm_field "$v" "$field")"
        done
        return 0
    fi
    while IFS= read -r v; do
        FM_VALUES[${#FM_VALUES[@]}]="$v"
    done < <(awk -v f="$field" '
        function done_file() { if (a) print val }
        FNR == 1 {
            done_file()
            while (++a < ARGC && ARGV[a] != FILENAME) print ""
            val = ""; in_fm = 0; stop = 0
            if ($0 ~ /^---[[:space:]]*$/) { in_fm = 1; next }
        }
        stop || !in_fm { next }
        /^---[[:space:]]*$/ { stop = 1; next }
        match($0, "^" f ":[[:space:]]*") {
            val = substr($0, RLENGTH + 1)
            sub(/[[:space:]]+$/, "", val)
            stop = 1
        }
        END { done_file(); while (++a < ARGC) print "" }
    ' "$@")
}

# 1. Frontmatter required on every domain + project memory file.
for f in "$MEMORY_DIR"/domain/*.md; do
    [ -e "$f" ] || continue
    require_fm "$f" topic triggers summary
done

for f in "$MEMORY_DIR"/projects/*/memory.md; do
    [ -e "$f" ] || continue
    case "$f" in *"/_template/"*) continue;; esac
    require_fm "$f" topic scope summary
done

# 2. Orphan check — every domain/project memory file must be catalogued in
#    index.md. The index is path-less (a roster), so match by identifier:
#    project → its dir name; domain → its frontmatter topic. Catches a stale
#    index (file added without /reindex).
if [ -f "$INDEX" ]; then
    for f in "$MEMORY_DIR"/projects/*/memory.md; do
        [ -e "$f" ] || continue
        case "$f" in *"/_template/"*) continue;; esac
        name="${f%/*}"; name="${name##*/}"
        if ! index_has "| $name |"; then
            emit "WARN:  $f orphan — project '$name' not in index.md (run /reindex)"
        fi
    done
    for f in "$MEMORY_DIR"/domain/*.md; do
        [ -e "$f" ] || continue
        # The domain scaffold carries a placeholder `topic: <topic>` and can
        # never appear in the index — mirrors the */_template/* skip above.
        case "$f" in */_template.md) continue;; esac
        topic=$(extract_fm_field "$f" "topic")
        [ -z "$topic" ] && { topic="${f##*/}"; topic="${topic%.md}"; }
        if ! index_has "| $topic |"; then
            emit "WARN:  $f orphan — domain '$topic' not in index.md (run /reindex)"
        fi
    done
else
    emit "WARN:  $INDEX missing — run /reindex to create it"
fi

# 3. Project memory section coverage.
REQUIRED_PROJECT_SECTIONS=(
    "## What It Is"
    "## Architecture Decisions"
    "## Known Constraints / Gotchas"
)
# Retired sections: each invites frequently-changing status, which the content
# contract keeps out of memory.md. The WARN names where the content goes.
OBSOLETE_PROJECT_SECTIONS=(
    "## Current State|move standing facts to What It Is or Known Constraints / Gotchas, session history to working.md"
    "## Current Goal|the active goal lives in todo.md (/state reads it from there)"
)
for f in "$MEMORY_DIR"/projects/*/memory.md; do
    [ -e "$f" ] || continue
    case "$f" in *"/_template/"*) continue;; esac
    for section in "${REQUIRED_PROJECT_SECTIONS[@]}"; do
        if ! file_has_line "$section" "$f"; then
            emit "WARN:  $f missing section: $section"
        fi
    done
    for entry in "${OBSOLETE_PROJECT_SECTIONS[@]}"; do
        section="${entry%%|*}"
        if file_has_line "$section" "$f"; then
            emit "WARN:  $f obsolete section: $section — ${entry#*|}"
        fi
    done
done

for f in "$MEMORY_DIR"/domain/*.md; do
    [ -e "$f" ] || continue
    if ! file_has_line "## Knowledge" "$f"; then
        emit "WARN:  $f missing section: ## Knowledge"
    fi
done

# 4. Orchestrator workflow scaffold — every project must have todo.md, plans/, archive/{plans,todos}.
for d in "$MEMORY_DIR"/projects/*/; do
    [ -d "$d" ] || continue
    case "$d" in *"/_template/"*) continue;; esac
    project="${d%/}"; project="${project##*/}"
    [ -f "${d}todo.md" ]            || emit "WARN:  ${d}todo.md missing — run scaffold or create the file"
    [ -d "${d}plans" ]              || emit "WARN:  ${d}plans/ missing — orchestrator plans dir not scaffolded"
    [ -d "${d}archive/plans" ]      || emit "WARN:  ${d}archive/plans/ missing — completed-plan archive not scaffolded"
    [ -d "${d}archive/todos" ]      || emit "WARN:  ${d}archive/todos/ missing — rolled-todo archive not scaffolded"
    [ -d "${d}archive/working" ]    || emit "WARN:  ${d}archive/working/ missing — promoted-working-memory archive not scaffolded"
done

# 5. Reverse-map drift — repo_path is optional, but when present it must resolve
#    to a real checkout that back-pins to this same project. Never error on the
#    absence of repo/repo_path/tags.
for f in "$MEMORY_DIR"/projects/*/memory.md; do
    [ -e "$f" ] || continue
    case "$f" in *"/_template/"*) continue;; esac
    rp=$(extract_fm_field "$f" repo_path)
    [ -n "$rp" ] || continue
    project="${f%/*}"; project="${project##*/}"
    case "$rp" in
        '$MEMORY_DIR')    cand="$MEMORY_DIR" ;;
        '$MEMORY_DIR/'*)  cand="$MEMORY_DIR/${rp#\$MEMORY_DIR/}" ;;
        /*) cand="$rp" ;;
        *)  cand="$(projects_root)/$rp" ;;
    esac
    if [ ! -d "$cand" ]; then
        emit "WARN:  $f repo_path resolves to missing dir: $cand"
        continue
    fi
    # Prefer the harness-neutral marker; a legacy .claude one still counts but
    # gets a migration nudge (the deprecation warning lives here, off the hot path).
    pin="$cand/.agents/memory-project"
    if [ ! -f "$pin" ] && [ -f "$cand/.claude/memory-project" ]; then
        emit "WARN:  $cand still uses legacy .claude/memory-project — migrate with memory-pin.sh $project"
        pin="$cand/.claude/memory-project"
    fi
    if [ ! -f "$pin" ]; then
        emit "WARN:  $cand missing .agents/memory-project back-pin (run memory-pin.sh $project)"
        continue
    fi
    backpin=$(head -n1 "$pin" | tr -d '[:space:]')
    if [ "$backpin" != "$project" ]; then
        emit "WARN:  $cand back-pin names '$backpin', expected '$project'"
    fi
done

# 6. Stale working memory.
NOW=$(date +%s)
SECONDS_THRESHOLD=$((STALE_DAYS * 86400))
for f in "$MEMORY_DIR"/projects/*/working.md "$MEMORY_DIR"/projects/*/working.*.md; do
    [ -e "$f" ] || continue
    case "$f" in *"/_template/"*) continue;; esac
    [ -s "$f" ] || continue
    # A working file holding only headings and `_(placeholder)_` lines has
    # nothing to promote or checkpoint, so its mtime is not evidence of
    # neglect — warning on it is noise that trains the reader to ignore the
    # check. `[ -s ]` above only catches a zero-BYTE file, not an empty one.
    if [ -z "$(grep -vE '^[[:space:]]*$|^#{1,6}[[:space:]]|^_\(.*\)_[[:space:]]*$' "$f")" ]; then
        continue
    fi
    # GNU form first: `stat -c` fails cleanly on BSD, but BSD's `stat -f` is a
    # valid *different* mode on GNU and pollutes the value. See regenerate-state.sh.
    MTIME=$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null)
    [ -z "$MTIME" ] && continue
    AGE=$(( NOW - MTIME ))
    if [ "$AGE" -gt "$SECONDS_THRESHOLD" ]; then
        DAYS=$(( AGE / 86400 ))
        emit "WARN:  $f stale ($DAYS days, threshold $STALE_DAYS) — consider /promote-memory or /checkpoint"
    fi
done

# 7. Changelog drift — memory records DECISIONS and CONSTRAINTS, not events.
#    Flag high-precision "work landed" phrasings in project/domain memory so they
#    get rewritten present-tense or dropped (git already has the event). Patterns
#    are deliberately narrow to spare legit single-anchor gotchas like
#    "fixed in PR #83 via ..." or "restored in <hash>" — only multi-PR / "X merged" /
#    "complete as of" framings, which are unambiguously changelog.
#    The patterns live in check-changelog-drift.sh so that this sweep and the
#    memory-write hook share one definition — a rule enforced in two places
#    with two copies of the regex is a rule that will disagree with itself.
for f in "$MEMORY_DIR"/projects/*/memory.md "$MEMORY_DIR"/domain/*.md; do
    [ -e "$f" ] || continue
    case "$f" in *"/_template/"*) continue;; esac
    while IFS= read -r finding; do
        [ -n "$finding" ] || continue
        emit "WARN:  changelog drift — ${finding#"$MEMORY_DIR"/}"
    done < <("$SCRIPT_DIR/check-changelog-drift.sh" "$f" 2>/dev/null)
done

# 8. Plan status vocabulary — a live plan carries exactly one of `draft`,
#    `in_progress`, `done`. That is what the tooling itself produces: /new-plan
#    scaffolds `draft` and /plan-done writes `done`. Anything else (or a missing
#    `status:`) is drift, because /state and /activity render the value
#    verbatim — a synonym like `active` silently splits one column into two, and
#    an absent status renders blank. Documented in docs/file-formats.md; this
#    rule is the enforcement, not the source. Live plans only; archive not scanned.
#
#    Checked by value rather than by blacklisting one typo: the previous rule
#    flagged only the hyphenated `in-progress`, which nothing in the tree ever
#    used, while `active` and missing-status plans passed clean.
live_plans=()
for f in "$MEMORY_DIR"/projects/*/plans/*.md; do
    [ -e "$f" ] || continue
    case "$f" in *"/_template/"*) continue;; esac
    live_plans[${#live_plans[@]}]="$f"
done
fm_field_each status ${live_plans[@]+"${live_plans[@]}"}
for k in "${!live_plans[@]}"; do
    f="${live_plans[$k]}"
    st="${FM_VALUES[$k]}"
    case "$st" in
        draft|in_progress|done) ;;
        "")
            emit "WARN:  $f has no status — add one of: draft, in_progress, done (/state and /activity render it blank)"
            ;;
        in-progress)
            emit "WARN:  $f status 'in-progress' — use 'in_progress' (underscore)"
            ;;
        *)
            emit "WARN:  $f status '$st' is not a plan status — use one of: draft, in_progress, done"
            ;;
    esac
done

# 20. Plan contract — a live (`draft`/`in_progress`) plan created on or after
#     PLAN_CONTRACT_SINCE (_lib.sh) carries the verification contract: criteria
#     with tags, phases with Files/Risk/Depends/Verify, Non-goals, Before/After.
#     WARN only, every line prefixed `plan-contract:` and tagged with its check
#     letter (a)-(j); shape only, never truth. Grammar and check table:
#     docs/file-formats.md "Plan body (verification contract)". Reuses the rule 8
#     plan walk. Fence/frontmatter handling is scripts/plan-fence.awk (shared with check-plan-drift.sh); `####` stays in a phase.
# Heredoc kept outside $(...): bash 3.2 mis-parses quotes/parens in a heredoc inside command substitution.
read -r -d '' PC_AWK <<'PCAWK' || true
        function w(letter, msg) { print "plan-contract: " ENVIRON["PC_FILE"] " (" letter ") " msg }
        function endphase() {
            if (!cur) return
            if (!pf)  w("e", "Phase " cur " has no valid **Files touched:** (comma-separated backticked paths)")
            if (!pr)  w("e", "Phase " cur " has no valid **Risk:** low|medium|high")
            if (!pd)  w("e", "Phase " cur " has no valid **Depends:** none | Phase N[, Phase N...]")
            if (pft > 1) w("e", "Phase " cur " has " pft " **Files touched:** lines (need exactly one)")
            if (pv != 1) w("e", "Phase " cur " has " pv " **Verify:** lines (need exactly one)")
            cur = 0
        }
        {
            if (pf_skip($0)) next
            raw = PF_RAW
            if (raw ~ /^## /) {
                endphase()
                insec = 0
                sec = raw; sub(/[ \t]+$/, "", sec)
                if (sec == "## Non-goals") nongoals = 1
                if (sec == "## Security") security = 1
                next
            }
            if (raw ~ /^### /) {
                endphase()
                insec = 1
                if (raw ~ /^### Phase [0-9]+ — /) {
                    cur = raw; sub(/^### Phase /, "", cur); sub(/[^0-9].*$/, "", cur)
                    pf = pr = pd = pv = pft = 0
                    if (raw ~ /^### Phase [0-9]+ — Baseline/) baseline = 1
                } else if (raw ~ /^### Phase /)
                    w("e", "line \"" raw "\" is not a phase heading per the Grammar (### Phase <n> — <title>)")
                next
            }
            if (sec == "## Goal") {
                if (raw ~ /^\*\*Before:\*\*/) before = 1
                if (raw ~ /^\*\*After:\*\*/) after = 1
            }
            if (sec == "## Success criteria" && raw ~ /^- R[0-9]+ /) {
                id = raw; sub(/^- /, "", id); sub(/ .*$/, "", id)
                nr++; known[id] = 1
                if (raw !~ /^- R[0-9]+ \[(acceptance|parity)\] /) w("b", id " has no [acceptance] or [parity] tag")
                else if (raw ~ /^- R[0-9]+ \[parity\] /) {
                    if (raw !~ /vs `[^`]+`/ && raw !~ /baseline `plans\/[^`]*\.baseline\/[^`]+`/)
                        w("g", id " [parity] names neither vs `<git-ref>` nor baseline `plans/<slug>.baseline/<path>`")
                    if (raw ~ /baseline `plans\/[^`]*\.baseline\/[^`]+`/) needbase = 1
                }
                next
            }
            if (sec == "## Success criteria" && raw ~ /^- (\*\*)?R[0-9]+/ && raw !~ /^- R[0-9]+ /)
                w("b", "malformed criterion line \"" raw "\" (need - R<n> [acceptance|parity] ...)")
            if (!cur && !insec && raw ~ /^\*\*(Verify|Files touched|Risk|Depends):\*\*/)
                w("e", "a phase field line \"" raw "\" sits outside any ### Phase section")
            if (raw ~ /^\*\*Files touched:\*\*/) {
                if (cur) pft++
                v = raw; sub(/^\*\*Files touched:\*\*[ \t]*/, "", v)
                if (cur && v ~ /^`[^`]+`( \(new\))?([ \t]*,[ \t]*`[^`]+`( \(new\))?)*[ \t]*$/) pf = 1
            } else if (raw ~ /^\*\*Risk:\*\*/) {
                v = raw; sub(/^\*\*Risk:\*\*[ \t]*/, "", v)
                if (cur && v ~ /^(low|medium|high)[ \t]*$/) pr = 1
                if (cur && v ~ /^high[ \t]*$/) high = 1
            } else if (raw ~ /^\*\*Depends:\*\*/) {
                v = raw; sub(/^\*\*Depends:\*\*[ \t]*/, "", v)
                if (cur && v ~ /^(none|Phase [0-9]+([ \t]*,[ \t]*Phase [0-9]+)*)[ \t]*$/) pd = 1
            } else if (raw ~ /^\*\*Verify:\*\*/) {
                if (cur) pv++
                where = cur ? "Phase " cur : "a **Verify:** outside any phase"
                v = raw; sub(/^\*\*Verify:\*\*[ \t]*/, "", v)
                p = index(v, " — ")
                head = (p > 0) ? substr(v, 1, p - 1) : ""
                ok = 0
                if (head ~ /^R[0-9]+([ \t]*,[ \t]*R[0-9]+)*[ \t]*$/) {
                    n = split(head, parts, /[ \t]*,[ \t]*/)
                    for (i = 1; i <= n; i++) { gsub(/[ \t]/, "", parts[i]); if (cur) cited[parts[i]] = 1 }
                    ok = 1
                } else if (cur) w("e", where " **Verify:** does not start with R<n>[, R<n>...] before an em dash")
                if (ok) { ok = 0; for (i = 1; i <= n; i++) if (parts[i] in known) ok = 1 }
                if (!ok) w("c", where " **Verify:** cites no existing R-id")
            }
        }
        END {
            endphase()
            if (!nr) w("a", "no R<n> criterion line under ## Success criteria")
            for (id in known) if (!(id in cited)) w("d", id " is cited by no **Verify:** line")
            if (!nongoals) w("f", "## Non-goals is missing")
            if (needbase && !baseline) w("g", "a baseline parity reference needs a ### Phase N — Baseline")
            if (high && !security) w("h", "a Risk: high phase requires ## Security")
            if (!before) w("i", "**Before:** missing under ## Goal")
            if (!after) w("i", "**After:** missing under ## Goal")
        }
PCAWK
for k in "${!live_plans[@]}"; do
    f="${live_plans[$k]}"
    case "${FM_VALUES[$k]}" in draft|in_progress) ;; *) continue;; esac
    created="$(extract_fm_field "$f" created)"
    case "$created" in
        [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
        *)
            emit "plan-contract: $f (j) created: '${created}' is missing or not YYYY-MM-DD — contract scope cannot be decided"
            continue
            ;;
    esac
    [[ "$created" < "$PLAN_CONTRACT_SINCE" ]] && continue
    pc_out="$(PC_FILE="$f" LC_ALL=C awk -f "$SCRIPT_DIR/plan-fence.awk" -f /dev/stdin "$f" 2>/dev/null <<< "$PC_AWK")"
    pc_rc=$?
    if [ "$pc_rc" -ne 0 ]; then
        emit "ERROR: $f lint rule 20 could not scan the plan (awk exit $pc_rc)"
    elif [ -n "$pc_out" ]; then
        while IFS= read -r finding; do
            emit "$finding"
        done <<PCEOF
$pc_out
PCEOF
    fi
done

# 9. Investigations must be tied to a task lifecycle — a live investigation
#    carries a frontmatter `task_ref` (the task it seeds or serves); `none` is
#    plans-only vocabulary: a plan may be plan-only, an investigation never is.
#    When that task closes, the file moves to archive/investigations/. An orphan
#    has no lifecycle anchor and never gets archived. Live dir only; archive not scanned.
for f in "$MEMORY_DIR"/projects/*/investigations/*.md; do
    [ -e "$f" ] || continue
    case "$f" in *"/_template/"*) continue;; esac
    ref=$(extract_fm_field "$f" task_ref)
    if [ -z "$ref" ] || [ "$ref" = "none" ]; then
        emit "WARN:  $f has no task_ref — attach the task it serves (or archive it to archive/investigations/)"
    fi
done

# 10. Stale investigation — a live investigation whose `task_ref` matches a plan
#     already sitting in archive/plans/ means that task's work has shipped and
#     the investigation was left behind by mistake (/plan-archive should have
#     moved it too). Purely local: compare `task_ref` frontmatter values within
#     the same project's investigations/ and archive/plans/ trees — never calls
#     the task provider. Live investigations dir only; archive not scanned.
for f in "$MEMORY_DIR"/projects/*/investigations/*.md; do
    [ -e "$f" ] || continue
    case "$f" in *"/_template/"*) continue;; esac
    ref=$(extract_fm_field "$f" task_ref)
    if [ -z "$ref" ] || [ "$ref" = "none" ]; then
        continue
    fi
    project_dir="${f%/*/*}"
    # Investigations glob in project order, so read each project's archived
    # plan refs once rather than once per investigation.
    if [ "$project_dir" != "${archived_dir-}" ]; then
        archived_dir="$project_dir"
        archived_plans=()
        for p in "$project_dir"/archive/plans/*.md; do
            [ -e "$p" ] || continue
            archived_plans[${#archived_plans[@]}]="$p"
        done
        fm_field_each task_ref ${archived_plans[@]+"${archived_plans[@]}"}
        archived_refs=(${FM_VALUES[@]+"${FM_VALUES[@]}"})
    fi
    for k in "${!archived_plans[@]}"; do
        if [ "${archived_refs[$k]}" = "$ref" ]; then
            emit "WARN:  $f stale — task_ref matches archived plan ${archived_plans[$k]} (work shipped; archive this investigation too)"
            break
        fi
    done
done

# 11. Initiatives are live, cross-project work state rather than catalogued
#     knowledge. Check only top-level instances: the scaffold and closed archive
#     are deliberately excluded.

# Cross-file accumulator for rule 15a — populated per-Target inside the loop
# below, compared once after every initiative file has been scanned.
ALL_TASK_REFS=()
ALL_TASK_TARGET_IDS=()
ALL_TASK_TARGET_FILES=()

for f in "$MEMORY_DIR"/initiatives/*.md; do
    [ -e "$f" ] || continue
    case "$f" in */_template.md) continue;; esac

    require_fm "$f" kind slug status created
    kind=$(extract_fm_field "$f" kind)
    initiative_slug=$(extract_fm_field "$f" slug)
    initiative_status=$(extract_fm_field "$f" status)
    filename_slug="${f##*/}"; filename_slug="${filename_slug%.md}"

    if [ -n "$kind" ] && [ "$kind" != "initiative" ]; then
        emit "WARN:  $f kind '$kind' is not 'initiative'"
    fi
    if [ -n "$initiative_slug" ] && [ "$initiative_slug" != "$filename_slug" ]; then
        emit "WARN:  $f slug '$initiative_slug' does not match filename '$filename_slug'"
    fi
    case "$initiative_status" in
        active|closed|"") ;;
        *) emit "WARN:  $f status '$initiative_status' is not an initiative status — use one of: active, closed" ;;
    esac

    # 11a. Decision-stream entry shape (initiatives only); grammar in
    #      lib/decision-stream.awk. Head grammar, single
    #      spaces: `- D<n>[a-z]? <status> <YYYY-MM-DD> — <decision>`; any other
    #      line starting `- D` that is not a recognised unmigrated old-shape head
    #      is one "malformed head" WARN. Continuation lines (`evidence:` /
    #      `unconfirmed:`) end at a blank line, the next head or a column-0 line;
    #      fenced blocks are skipped. Legacy = plain `D<n>` (no letter) with n <=
    #      frontmatter `legacy_through:`; none -> nothing is legacy. Legacy
    #      entries may omit the date and skip the date/evidence/unconfirmed
    #      checks, never the status, unmigrated or malformed-head checks. An id on
#      more than one head is one WARN unless all copies but one are superseded.
    fm_lists="$(awk "$FM_LISTS_PROG" "$f")"
    fm_envs=""
    fm_topics=""
    while IFS= read -r fm_line; do
        case "$fm_line" in
            e:*) fm_envs="$fm_envs${fm_envs:+$NL}${fm_line#e:}" ;;
            t:*) fm_topics="$fm_topics${fm_topics:+$NL}${fm_line#t:}" ;;
        esac
    done <<<"$fm_lists"

    if [ "$kind" = "initiative" ]; then
        legacy_mark=$(extract_fm_field "$f" legacy_through)
        legacy_mark="${legacy_mark//$'\r'/}"
        legacy_num=""
        case "$legacy_mark" in
            D[0-9]*) case "${legacy_mark#D}" in *[!0-9]*) ;; *) legacy_num="${legacy_mark#D}" ;; esac ;;
        esac
        legacy_present=""
        if [ -f "$f" ] && [ -r "$f" ]; then
            _fm_scan "$f" legacy_through
            [ "$_FM_FOUND" -eq 1 ] && legacy_present=1
        else
            legacy_present=$(awk 'NR == 1 { if ($0 !~ /^---[[:space:]]*$/) exit; next } /^---[[:space:]]*$/ { exit } /^legacy_through:/ { print 1; exit }' "$f")
        fi
        if [ -n "$legacy_present" ] && [ -z "$legacy_num" ]; then
            emit "WARN:  $f legacy_through '$legacy_mark' is not D<n> — nothing is treated as legacy"
        fi
        [ -n "$legacy_num" ] || legacy_num=-1
        if [ -z "$DS_LIB" ]; then
            emit "ERROR: $SCRIPT_DIR/lib/decision-stream.awk is missing — decision-stream checks skipped"
        else
            while IFS= read -r stream_finding; do
                [ -n "$stream_finding" ] || continue
                emit "$stream_finding"
            done < <(
                DS_FILE="$f" DS_LT="$legacy_num" DS_TOPICS="$fm_topics" awk "$DS_LIB
$DS_LINT_PROG" "$f"
            )
        fi
    fi

    # 11b. Targets, parsed by the shared lib/initiative-targets.awk (same
    #      grammar initiative-status.sh reads, so the two cannot drift). The
    #      awk program prints finished findings, plus `TASK<sep>id<sep>task` and
    #      `META<sep>targets<sep>n` lines this loop consumes. ERROR: `next_actor:`,
    #      a status off the new grammar (old `<state> — prose`, missing next:/
    #      blocked_by:, state outside open|blocked|done|closed), an interactive
    #      Target with no status, a `### ` heading under `## Targets` that is
    #      not `### Closed` or `<project>/<name>[@<env>]`, a repeated Target id
    #      (heading or Closed row). WARN: status over 300 chars, open/blocked
    #      `next:` with no ` — ` action, an @env not in frontmatter `envs:`,
    #      stages/mode mismatch, unresolved depends_on (Closed rows and @env ids
    #      resolve), an open/blocked Target with no task, a `status: open` Target
    #      whose `initiative-status.sh --tsv` row says depends_on is unsatisfied
    #      and not only by `not found` edges, which the unresolved check reports
    #      (11c, below). Stale fences: below.
    it_format_errors=0
    it_target_count=0
    if [ -z "$IT_LIB" ]; then
        emit "ERROR: $SCRIPT_DIR/lib/initiative-targets.awk is missing — Target checks skipped"
    else
        while IFS= read -r target_line; do
            [ -n "$target_line" ] || continue
            case "$target_line" in
                "TASK$LINT_SEP"*)
                    IFS="$LINT_SEP" read -r _ target_id target_task <<<"$target_line"
                    ALL_TASK_REFS[${#ALL_TASK_REFS[@]}]="$target_task"
                    ALL_TASK_TARGET_IDS[${#ALL_TASK_TARGET_IDS[@]}]="$target_id"
                    ALL_TASK_TARGET_FILES[${#ALL_TASK_TARGET_FILES[@]}]="$f"
                    ;;
                "META$LINT_SEP"*) it_target_count="${target_line##*"$LINT_SEP"}" ;;
                "ERROR: "*) it_format_errors=1; emit "$target_line" ;;
                *) emit "$target_line" ;;
            esac
        done < <(
            IL_FILE="$f" IL_ENVS="$fm_envs" awk "$DS_LIB
$IT_LIB
$INIT_LINT_PROG" "$f"
        )
    fi

    # 11c. Fences: `initiative-render.sh <slug> --check` is the single source of
    #      truth for stale, missing or orphan Now / matrix / Current-rules fences.
    #      Active initiatives with parseable Targets only (a format ERROR above
    #      already says the file cannot be rendered). It also reads `--tsv` for the
    #      same Targets: state `open` with deps-satisfied `no` is a WARN (set
    #      `status: blocked`) unless every unsatisfied edge is `not found`; the status script alone decides what satisfies.
    if [ "$it_format_errors" -eq 0 ] && [ "$it_target_count" -gt 0 ] && [ "$initiative_status" = "active" ] \
       && [ -f "$SCRIPT_DIR/initiative-render.sh" ]; then
        render_err="$(MEMORY_DIR="$MEMORY_DIR" bash "$SCRIPT_DIR/initiative-render.sh" "$filename_slug" --check 2>&1 >/dev/null)"
        render_rc=$?
        if [ "$render_rc" -ne 0 ]; then
            render_err="$(printf '%s\n' "$render_err" | sed -e 's/^initiative-render: //' | paste -sd ';' - | sed 's/;/; /g')"
            emit "WARN:  $f initiative-render fences are stale or missing (${render_err}) — run \`initiative-render.sh $filename_slug --write\`"
        fi
        if tsv_out="$(MEMORY_DIR="$MEMORY_DIR" bash "$SCRIPT_DIR/initiative-status.sh" --tsv "$filename_slug" 2>/dev/null)"; then
            while IFS=$'\t' read -r tsv_id _ tsv_sat _ _ tsv_unsat tsv_state; do
                if [ "$tsv_state" = "open" ] && [ "$tsv_sat" = "no" ]; then
                    case "$tsv_unsat" in *"(at "*) ;; *) continue ;; esac
                    emit "WARN:  $f $tsv_id: status open but depends_on is unsatisfied ($tsv_unsat) — set status: blocked"
                fi
            done <<<"$tsv_out"
        fi
    fi
done

# 15. Task/plan uniqueness, joined on the task ref.
#
#     (a) A task ref must appear on at most one Target across ALL live
#         initiative files — the accumulator above was filled per-Target while
#         scanning them; compare it pairwise once, here, after every file has
#         contributed.
for i in "${!ALL_TASK_REFS[@]}"; do
    for j in "${!ALL_TASK_REFS[@]}"; do
        [ "$i" -ge "$j" ] && continue
        if [ "${ALL_TASK_REFS[$i]}" = "${ALL_TASK_REFS[$j]}" ]; then
            emit "WARN:  ${ALL_TASK_TARGET_FILES[$j]} task '${ALL_TASK_REFS[$i]}' on Target '${ALL_TASK_TARGET_IDS[$j]}' is already used by Target '${ALL_TASK_TARGET_IDS[$i]}' in ${ALL_TASK_TARGET_FILES[$i]}"
        fi
    done
done

#     (b) At most one live plan may carry a given task ref. `none` is
#         plans-only vocabulary meaning deliberately plan-only and is never
#         compared. Matching is full-string equality, never a prefix — the
#         same rule Phase 2's derivation relies on. Archive is not scanned:
#         only live plans can collide with a live Target.
fm_field_each task_ref ${live_plans[@]+"${live_plans[@]}"}
live_plan_refs=(${FM_VALUES[@]+"${FM_VALUES[@]}"})
SEEN_TASK_REFS=""
for i in "${!ALL_TASK_REFS[@]}"; do
    ref="${ALL_TASK_REFS[$i]}"
    [ "$ref" = "none" ] && continue
    case "$SEEN_TASK_REFS" in
        *"|$ref|"*) continue ;;
    esac
    SEEN_TASK_REFS="${SEEN_TASK_REFS}|$ref|"

    matching_plans=()
    for k in "${!live_plans[@]}"; do
        [ "${live_plan_refs[$k]}" = "$ref" ] || continue
        matching_plans[${#matching_plans[@]}]="${live_plans[$k]}"
    done
    if [ "${#matching_plans[@]}" -gt 1 ]; then
        joined=""
        for p in "${matching_plans[@]}"; do
            joined="${joined:+$joined, }$p"
        done
        emit "WARN:  task '$ref' is claimed by multiple live plans: $joined"
    fi
done

# 12. Task linkage — every live plan either serves a task or explicitly records
#     that it is deliberately plan-only. Archive/plans/ is historical and never
#     scanned; its task_ref belongs to the completed work, not a live decision.
for k in "${!live_plans[@]}"; do
    if [ -z "${live_plan_refs[$k]}" ]; then
        emit "WARN:  ${live_plans[$k]} has no task_ref — link the task it serves, or set task_ref: none if deliberately plan-only"
    fi
done

# 16. Size budgets — a project `memory.md` over 16 KB or carrying lines over
#     400 B reads more slowly every session; a rendered session payload that
#     needs more chunks than a harness's manifest declares gets truncated
#     silently past the cap. Both checks live in check-memory-size.sh so that
#     this sweep and the memory-write hook share one definition — same reuse
#     pattern as rule 7's check-changelog-drift.sh. Budget and long-line
#     findings are WARN (style); payload overflow is ERROR (the harness
#     actually drops content).
#
#     check-memory-size.sh's own finding text already carries a "WARN "/
#     "ERROR " label (it needs one when run by hand — see that script's
#     header) immediately after the "<file>:<line>: " prefix. Re-prepending
#     this sweep's own "WARN:  "/"ERROR: " on top of that unstripped would
#     double the label ("WARN:  ...:1: WARN budget — ..."). emit_size_finding
#     classifies AND strips that inner label in one step.
#
#     The $MEMORY_DIR/ prefix is stripped FIRST, before classification, not
#     after: the case patterns below test for the "<file>:<N>: (ERROR|WARN) "
#     shape anywhere in the string, not anchored to its actual fixed
#     position right after check-memory-size.sh's own "<file>:<line>: "
#     prefix (a plain case glob can't express "only at this offset"). A
#     $MEMORY_DIR path that itself happens to contain ":<digits>: ERROR "
#     (an unusual but legal directory name) would otherwise match the ERROR
#     arm before the classifier ever reaches the real, correctly-WARN,
#     severity token — misclassifying it. Stripping the known $MEMORY_DIR/
#     prefix first removes that false match from the string the case
#     patterns see, leaving only the path lint-memory.sh itself controls
#     (projects/*/memory.md, projects/*/working*.md) where such a collision
#     is not expected.
emit_size_finding() {
    local finding="$1" rel stripped
    rel="${finding#"$MEMORY_DIR"/}"
    case "$rel" in
        *:[0-9]*': ERROR '*)
            stripped="$(printf '%s\n' "$rel" | sed -E 's/^(.*:[0-9]+): ERROR /\1: /')"
            emit "ERROR: $stripped"
            ;;
        *:[0-9]*': WARN '*)
            stripped="$(printf '%s\n' "$rel" | sed -E 's/^(.*:[0-9]+): WARN /\1: /')"
            emit "WARN:  $stripped"
            ;;
        *)
            emit "WARN:  $rel"
            ;;
    esac
}

for f in "$MEMORY_DIR"/projects/*/memory.md; do
    [ -e "$f" ] || continue
    case "$f" in *"/_template/"*) continue;; esac
    while IFS= read -r finding; do
        [ -n "$finding" ] || continue
        emit_size_finding "$finding"
    done < <("$SCRIPT_DIR/check-memory-size.sh" --file "$f" 2>/dev/null)
done

# One --payload call for every project, not one per project: the domain-index
# render and the initiative alert are the same across projects, and a batched
# run computes each once (see check-memory-size.sh's _cms_get_alert).
payload_projects=()
for d in "$MEMORY_DIR"/projects/*/; do
    [ -d "$d" ] || continue
    case "$d" in *"/_template/"*) continue;; esac
    project="${d%/}"
    payload_projects[${#payload_projects[@]}]="${project##*/}"
done
if [ "${#payload_projects[@]}" -gt 0 ]; then
    while IFS= read -r finding; do
        [ -n "$finding" ] || continue
        emit_size_finding "$finding"
    done < <("$SCRIPT_DIR/check-memory-size.sh" --payload "${payload_projects[@]}" 2>/dev/null)
fi

# 17. Exact cross-file duplicate lines — a content line that appears verbatim
#     (list, ordered-list and blockquote markers stripped, whitespace
#     collapsed) in two or more different project `memory.md` / `domain/*.md`
#     files is a fact stated twice, which drifts. Frontmatter, fenced code,
#     HTML comments, headings, table separator and header rows, and lines
#     under 40 bytes (boilerplate like `_(none yet)_`) are ignored; repeats
#     inside one file are not this rule's concern. Every `_template` is
#     skipped. Inline: only a whole-tree sweep can see cross-file repeats, so
#     the memory-write hook has nothing to reuse (contrast rules 7 and 16).
#
# 18. Unresolved markers — `NEEDS REVIEW` or a case-sensitive whole-word `TODO`
#     in the same file set. Frontmatter, fenced code, HTML comments and inline
#     code spans are skipped, so `todo.md`, `TODOs`, `TODO.md`, `TODO/`,
#     `TODO-list` and a backticked mention of the marker do not fire.
#
#     Both run in one awk under LC_ALL=C (byte lengths, same on BSD awk and
#     gawk); a non-zero awk exit is an ERROR, never a silent pass.
dup_files=()
for f in "$MEMORY_DIR"/projects/*/memory.md "$MEMORY_DIR"/domain/*.md; do
    [ -e "$f" ] || continue
    case "$f" in *"/_template/"*|*"/_template.md") continue;; esac
    dup_files[${#dup_files[@]}]="$f"
done
if [ "${#dup_files[@]}" -gt 0 ]; then
    dup_out="$(LC_ALL=C awk '
        function flush() {
            if (pk == "") return
            if (!(pk in files)) { order[++n] = pk; files[pk] = pf; first[pk] = pl; locs[pk] = ""; cnt[pk] = 1 }
            else {
                locs[pk] = (locs[pk] == "" ? pl : locs[pk] ", " pl)
                if (index(files[pk] "\n", pf "\n") == 0) { files[pk] = files[pk] "\n" pf; cnt[pk]++ }
            }
            pk = ""
        }
        function mask(s,    out, sp) {
            out = ""
            while (match(s, /``[^`]*(`[^`]+)*``|`[^`]*`/)) {
                sp = substr(s, RSTART, RLENGTH)
                gsub(/<!--/, "<\001!--", sp); gsub(/-->/, "-\001->", sp)
                out = out substr(s, 1, RSTART - 1) sp
                s = substr(s, RSTART + RLENGTH)
            }
            return out s
        }
        function clip(t,    i) {
            if (length(t) <= 80) return t
            for (i = 81; i > 1; i--) if (substr(t, i, 1) == " ") return substr(t, 1, i - 1) "..."
            return t
        }
        FNR == 1 { flush(); fm = 0; cm = 0; fence = 0; fch = ""; flen = 0 }
        {
            raw = $0
            sub(/\r$/, "", raw)
            if (FNR == 1 && raw == "---") { fm = 1; next }
            if (fm) { if (raw == "---") fm = 0; next }
            if (cm) {
                e = index(raw, "-->")
                if (e == 0) { flush(); next }
                raw = substr(raw, e + 3); cm = 0
            } else if (fence) {
                flush()
                t = raw; sub(/^[ \t]+/, "", t); sub(/[ \t]+$/, "", t)
                if (substr(t, 1, 1) == fch && t ~ /^(`+|~+)$/ && length(t) >= flen) fence = 0
                next
            } else if (raw ~ /^[ \t]*```+[^`]*$/ || raw ~ /^[ \t]*~~~+/) {
                flush()
                t = raw; sub(/^[ \t]+/, "", t)
                fch = substr(t, 1, 1); flen = 0
                while (substr(t, flen + 1, 1) == fch) flen++
                fence = 1
                next
            }
            raw = mask(raw)
            while ((st = index(raw, "<!--")) > 0) {
                rest = substr(raw, st + 4); e = index(rest, "-->")
                if (e == 0) { raw = substr(raw, 1, st - 1); cm = 1; break }
                raw = substr(raw, 1, st - 1) " " substr(rest, e + 3)
            }
            gsub(/\001/, "", raw)
            if (raw ~ /^[ \t]*$/) { flush(); next }
            if (raw ~ /^[ \t]*\|?[ \t:|-]+\|?[ \t]*$/ && raw ~ /-/) { pk = ""; next }
            flush()
            line = raw
            sub(/^[ \t]*(>[ \t]*)*/, "", line)
            sub(/^([-*+]|[0-9]+[.)])[ \t]+/, "", line)
            gsub(/[ \t]+/, " ", line)
            sub(/^ /, "", line); sub(/ $/, "", line)
            if (line !~ /^#/ && length(line) >= 40) { pk = line; pf = FILENAME; pl = FILENAME ":" FNR }
            code = raw
            gsub(/``[^`]*(`[^`]+)*``|`[^`]*`/, "", code)
            if (code ~ /NEEDS REVIEW($|[^A-Za-z0-9_])/) mk[++m] = "WARN:  " FILENAME ":" FNR " unresolved marker NEEDS REVIEW"
            else if (code ~ /(^|[^A-Za-z0-9_.\/-])TODO($|[^A-Za-z0-9_.\/-]|\.($|[])} \t"\047,;:]))/) mk[++m] = "WARN:  " FILENAME ":" FNR " unresolved marker TODO"
        }
        END {
            flush()
            for (i = 1; i <= n; i++) {
                k = order[i]
                if (cnt[k] >= 2) print "WARN:  " first[k] " duplicate line in " cnt[k] " files (also " locs[k] "): " clip(k)
            }
            for (i = 1; i <= m; i++) print mk[i]
        }
    ' "${dup_files[@]}" 2>/dev/null)"
    dup_rc=$?
    if [ "$dup_rc" -ne 0 ]; then
        emit "ERROR: $MEMORY_DIR lint rules 17/18 could not scan memory files (awk exit $dup_rc)"
    elif [ -n "$dup_out" ]; then
        while IFS= read -r finding; do
            emit "$finding"
        done <<EOF
$dup_out
EOF
    fi
fi

# 19. Misplaced checkpoint — a `### YYYY-MM-DD` entry holding a `**Task:**`
#     line that sits outside `## Checkpoints` in a working file. Checkpoints
#     are appended at end of file, so one under another section is invisible
#     to the checkpoint window. Dated headings without `**Task:**` (dated
#     learnings) are not checkpoints. Fenced code (``` and ~~~) is skipped.
cp_files=()
for f in "$MEMORY_DIR"/projects/*/working.md "$MEMORY_DIR"/projects/*/working.*.md; do
    [ -e "$f" ] || continue
    cp_files[${#cp_files[@]}]="$f"
done
if [ "${#cp_files[@]}" -gt 0 ]; then
    cp_out="$(LC_ALL=C awk '
        function flush() {
            if (hl > 0 && istask && !incp) print "WARN:  " hf ":" hl " checkpoint entry outside ## Checkpoints — move it into the ## Checkpoints section"
            hl = 0; istask = 0
        }
        FNR == 1 { flush(); fence = 0; fch = ""; flen = 0; incp = 0 }
        {
            raw = $0; sub(/\r$/, "", raw)
            t = raw; sub(/^ ? ? ?/, "", t)
            if (fence) {
                s = t; sub(/[ \t]+$/, "", s)
                if (substr(s, 1, 1) == fch && s ~ /^(`+|~+)$/ && length(s) >= flen) fence = 0
                next
            }
            if (t ~ /^```+[^`]*$/ || t ~ /^~~~+/) {
                fch = substr(t, 1, 1); flen = 0
                while (substr(t, flen + 1, 1) == fch) flen++
                fence = 1
                next
            }
            if (raw ~ /^## /) { flush(); incp = (raw ~ /^## Checkpoints[ \t]*$/); next }
            if (raw ~ /^### /) {
                flush()
                if (raw ~ /^### [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]([^0-9]|$)/) { hl = FNR; hf = FILENAME }
                next
            }
            if (hl > 0 && raw ~ /^\*\*Task:\*\*/) istask = 1
        }
        END { flush() }
    ' "${cp_files[@]}" 2>/dev/null)"
    cp_rc=$?
    if [ "$cp_rc" -ne 0 ]; then
        emit "ERROR: $MEMORY_DIR lint rule 19 could not scan working files (awk exit $cp_rc)"
    elif [ -n "$cp_out" ]; then
        while IFS= read -r finding; do
            emit "$finding"
        done <<EOF
$cp_out
EOF
    fi
fi

if [ "$FOUND" -eq 0 ]; then
    echo "lint-memory: clean (no warnings or errors)"
    exit 0
fi
exit 1
