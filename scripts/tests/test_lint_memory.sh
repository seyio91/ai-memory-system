#!/usr/bin/env bash
# lint-memory.sh: clean tree exits 0; missing frontmatter -> ERROR exit 1;
# missing required section -> WARN exit 1; _template excluded.
. "$(dirname "$0")/_assert.sh"

run_lint() { # -> sets OUT, CODE
    set +e
    OUT=$(bash "$SCRIPTS_DIR/lint-memory.sh" 2>&1); CODE=$?
    set -e
}

build_clean() { # build_clean <memdir> : a fully valid tree + regenerated index
    local m="$1"
    if [ -n "${CLEAN_TMPL:-}" ]; then
        cp -R "$CLEAN_TMPL/." "$m/"
        return 0
    fi
    CLEAN_TMPL="$(mktemp -d)"
    _build_clean_tree "$CLEAN_TMPL"
    cp -R "$CLEAN_TMPL/." "$m/"
}

_build_clean_tree() {
    local m="$1"
    seed_min_tree "$m"
    mkdir -p "$m/projects/good/plans" "$m/projects/good/archive/plans" \
             "$m/projects/good/archive/todos" "$m/projects/good/archive/working"
    : > "$m/projects/good/archive/plans/.gitkeep"
    : > "$m/projects/good/archive/todos/.gitkeep"
    : > "$m/projects/good/archive/working/.gitkeep"
    : > "$m/projects/good/working.md"
    printf '# Todo\n' > "$m/projects/good/todo.md"
    cat > "$m/projects/good/memory.md" <<'EOF'
---
topic: good
scope: project
summary: A good project
---
# Project: good

## What It Is
x

## Architecture Decisions
x

## Known Constraints / Gotchas
x

EOF
    write_clean_initiative "$m/initiatives/clean-initiative.md"
    rerender "$m"
    MEMORY_DIR="$m" bash "$SCRIPTS_DIR/regenerate-index.sh" >/dev/null
}

# Regenerate an initiative's Now / matrix / Current-rules fences (a fixture edit
# leaves them stale, and a stale fence is its own WARN).
rerender() { # rerender <memdir> [slug]
    MEMORY_DIR="$1" bash "$SCRIPTS_DIR/initiative-render.sh" "${2:-clean-initiative}" --write >/dev/null 2>&1 || true
}

write_clean_initiative() { # write_clean_initiative <file>
    local f="$1"
    mkdir -p "$(dirname "$f")"
    cat > "$f" <<'EOF'
---
kind: initiative
slug: clean-initiative
status: active
created: 2026-08-14
---

# Clean initiative

## Targets

### good/prepare
- execution_mode: software_adw
- stages: plan -> implement
- depends_on: none
- status: done

### good/review
- execution_mode: interactive
- task: 10000000-0000-4000-8000-0000000000aa
- depends_on: good/prepare (stage: implement)
- status: open · next: exec — review the change · blocked_by: none

## Decision stream
EOF
}

# Insert Target sections before ## Decision stream (the clean fixture ends with it).
ins_targets() { # ins_targets <file> : text on stdin
    local f="$1" body
    body="$(cat)"
    INS_BODY="$body" awk '/^## (Current rules|Decision stream)[[:space:]]*$/ && !d { print ENVIRON["INS_BODY"]; print ""; d = 1 } { print }' "$f" > "$f.t" && mv "$f.t" "$f"
}

# --- clean tree ---
MEM="$(new_sandbox)"; trap 'rm -rf "$MEM" "${CLEAN_TMPL:-}"' EXIT
export MEMORY_DIR="$MEM"
build_clean "$MEM"
run_lint
assert_exit 0 "$CODE" "clean tree exits 0"
assert_contains "$OUT" "clean" "clean tree reports clean"

# --- missing frontmatter field -> ERROR + exit 1 ---
M2="$(new_sandbox)"; export MEMORY_DIR="$M2"; build_clean "$M2"
# strip the summary line from the domain file
grep -v '^summary:' "$M2/domain/terraform.md" > "$M2/domain/terraform.md.tmp"
mv "$M2/domain/terraform.md.tmp" "$M2/domain/terraform.md"
run_lint
assert_exit 1 "$CODE" "missing frontmatter exits 1"
assert_contains "$OUT" "ERROR" "missing frontmatter -> ERROR"
assert_contains "$OUT" "summary" "names the missing field"
rm -rf "$M2"

# --- missing required project section -> WARN + exit 1 ---
M3="$(new_sandbox)"; export MEMORY_DIR="$M3"; build_clean "$M3"
grep -v '^## Known Constraints / Gotchas$' "$M3/projects/good/memory.md" > "$M3/projects/good/memory.md.tmp"
mv "$M3/projects/good/memory.md.tmp" "$M3/projects/good/memory.md"
run_lint
assert_exit 1 "$CODE" "missing section exits 1"
assert_contains "$OUT" "Known Constraints / Gotchas" "names the missing section"
rm -rf "$M3"

# Insert a frontmatter key before the closing --- (test-local helper).
set_fm() { # set_fm <file> <key> <val>
    awk -v k="$2" -v v="$3" '
        NR==1 && /^---[[:space:]]*$/ { print; infm=1; next }
        infm && /^---[[:space:]]*$/ { print k": "v; print; infm=0; next }
        { print }
    ' "$1" > "$1.t" && mv "$1.t" "$1"
}

# --- orphan check is by identifier (name/topic), not path: a project absent
#     from the (lean, path-less) index warns. ---
MO="$(new_sandbox)"; export MEMORY_DIR="$MO"; build_clean "$MO"
mkdir -p "$MO/projects/ghost/plans" "$MO/projects/ghost/archive/plans" \
         "$MO/projects/ghost/archive/todos" "$MO/projects/ghost/archive/working"
: > "$MO/projects/ghost/archive/plans/.gitkeep"; : > "$MO/projects/ghost/archive/todos/.gitkeep"
: > "$MO/projects/ghost/archive/working/.gitkeep"; : > "$MO/projects/ghost/working.md"
printf '# Todo\n' > "$MO/projects/ghost/todo.md"
cat > "$MO/projects/ghost/memory.md" <<'EOF'
---
topic: ghost
scope: project
summary: not reindexed
---
# Project: ghost

## What It Is
x
## Architecture Decisions
x
## Known Constraints / Gotchas
x
EOF
# Deliberately do NOT reindex — ghost is absent from the index.
run_lint
assert_exit 1 "$CODE" "project absent from index warns (orphan-by-name)"
assert_contains "$OUT" "ghost" "orphan warning names the project"
rm -rf "$MO"

# --- optional category is accepted when present, never required (absent case is
#     the clean-tree run above) ---
MC="$(new_sandbox)"; export MEMORY_DIR="$MC"; build_clean "$MC"
set_fm "$MC/projects/good/memory.md" category acme-corp
run_lint
assert_exit 0 "$CODE" "present category keeps lint clean (exit 0)"
rm -rf "$MC"

# --- valid repo_path + matching back-pin -> exit 0 ---
M4="$(new_sandbox)"; export MEMORY_DIR="$M4"; build_clean "$M4"
R4="$(new_sandbox)"; export AI_MEMORY_PROJECTS_ROOT="$R4"
mkdir -p "$R4/good-co/.agents"; printf 'good\n' > "$R4/good-co/.agents/memory-project"
set_fm "$M4/projects/good/memory.md" repo_path good-co
run_lint
assert_exit 0 "$CODE" "valid repo_path + matching back-pin -> 0"
rm -rf "$M4" "$R4"

# --- legacy .claude back-pin still resolves but earns a migration WARN ---
ML="$(new_sandbox)"; export MEMORY_DIR="$ML"; build_clean "$ML"
RL="$(new_sandbox)"; export AI_MEMORY_PROJECTS_ROOT="$RL"
mkdir -p "$RL/good-co/.claude"; printf 'good\n' > "$RL/good-co/.claude/memory-project"
set_fm "$ML/projects/good/memory.md" repo_path good-co
run_lint
assert_contains "$OUT" "legacy .claude/memory-project" "legacy marker flagged for migration"
rm -rf "$ML" "$RL"

# --- repo_path target dir missing -> exit 1 ---
M5="$(new_sandbox)"; export MEMORY_DIR="$M5"; build_clean "$M5"
R5="$(new_sandbox)"; export AI_MEMORY_PROJECTS_ROOT="$R5"
set_fm "$M5/projects/good/memory.md" repo_path ghost-dir
run_lint
assert_exit 1 "$CODE" "missing repo_path dir exits 1"
assert_contains "$OUT" "repo_path" "names the repo_path drift"
rm -rf "$M5" "$R5"

# --- back-pin names a different project -> exit 1 ---
M6="$(new_sandbox)"; export MEMORY_DIR="$M6"; build_clean "$M6"
R6="$(new_sandbox)"; export AI_MEMORY_PROJECTS_ROOT="$R6"
mkdir -p "$R6/good-co/.agents"; printf 'WRONG\n' > "$R6/good-co/.agents/memory-project"
set_fm "$M6/projects/good/memory.md" repo_path good-co
run_lint
assert_exit 1 "$CODE" "wrong back-pin exits 1"
assert_contains "$OUT" "WRONG" "reports the wrong back-pin value"
rm -rf "$M6" "$R6"
unset AI_MEMORY_PROJECTS_ROOT

# --- canonical plan status: in_progress clean, in-progress warns ---
M7="$(new_sandbox)"; export MEMORY_DIR="$M7"; build_clean "$M7"
cat > "$M7/projects/good/plans/ok.md" <<'EOF'
---
plan: ok
status: in_progress
created: 2026-07-02
owner: seyi
task_ref: none
---
# ok
EOF
run_lint
assert_exit 0 "$CODE" "in_progress plan status keeps lint clean"
# flip to the hyphenated spelling
sed 's/^status: in_progress$/status: in-progress/' "$M7/projects/good/plans/ok.md" > "$M7/projects/good/plans/ok.md.t"
mv "$M7/projects/good/plans/ok.md.t" "$M7/projects/good/plans/ok.md"
run_lint
assert_exit 1 "$CODE" "hyphenated plan status exits 1"
assert_contains "$OUT" "in_progress" "warning recommends the underscore form"

# every allowed value is clean
for st in draft in_progress "done"; do
    cat > "$M7/projects/good/plans/ok.md" <<EOF
---
plan: ok
status: $st
created: 2026-07-02
owner: seyi
task_ref: none
---
# ok
EOF
    run_lint
    assert_exit 0 "$CODE" "plan status '$st' keeps lint clean"
done

# an off-vocabulary synonym warns — this is the case the old rule missed
cat > "$M7/projects/good/plans/ok.md" <<'EOF'
---
plan: ok
status: active
created: 2026-07-02
owner: seyi
task_ref: none
---
# ok
EOF
run_lint
assert_exit 1 "$CODE" "off-vocabulary plan status exits 1"
assert_contains "$OUT" "status 'active' is not a plan status" "warning names the offending value"

# a missing status warns — the other case the old rule missed
cat > "$M7/projects/good/plans/ok.md" <<'EOF'
---
plan: ok
created: 2026-07-02
owner: seyi
task_ref: none
---
# ok
EOF
run_lint
assert_exit 1 "$CODE" "plan with no status exits 1"
assert_contains "$OUT" "has no status" "warning names the missing status"
rm -rf "$M7"

# --- stale per-worktree overlay is flagged like a stale working.md ---
M8="$(new_sandbox)"; export MEMORY_DIR="$M8"; build_clean "$M8"
printf '# Working — good (overlay)\nstale scratch\n' > "$M8/projects/good/working.wt-old.md"
touch -t 202001010000 "$M8/projects/good/working.wt-old.md"
run_lint
assert_contains "$OUT" "working.wt-old.md stale" "lint flags a stale worktree overlay"
rm -rf "$M8"

# --- rule 19: a checkpoint entry (### date + **Task:**) outside ## Checkpoints warns ---
M19="$(new_sandbox)"; export MEMORY_DIR="$M19"; build_clean "$M19"
cat > "$M19/projects/good/working.md" <<'EOF'
# Working — good

## Open threads

- thread

### 2026-10-01 — misplaced

**Task:** lands in the wrong section

## Checkpoints

### 2026-10-02 — fine

**Task:** inside the section
EOF
run_lint
assert_contains "$OUT" "working.md:7 checkpoint entry outside ## Checkpoints" "checkpoint under Open threads warns"
assert_eq "1" "$(printf '%s\n' "$OUT" | grep -c 'outside ## Checkpoints')" "only the misplaced entry warns"
cat > "$M19/projects/good/working.md" <<'EOF'
# Working — good

## Learnings

### 2026-10-01 — a dated learning

Some fact, no task line.

~~~
### 2026-10-03 — in a fence

**Task:** fenced
~~~

```
## Elsewhere
### 2026-10-04 — in a backtick fence

**Task:** fenced
```

## Checkpoints

### 2026-10-02 — fine

**Task:** inside the section
EOF
run_lint
assert_not_contains "$OUT" "outside ## Checkpoints" "dated learnings, fenced headings and in-section entries do not warn"
cat > "$M19/projects/good/working.md" <<'EOF'
# Working — good

## Open threads

    ```

### 2026-10-01 — misplaced after an indented code line

**Task:** must still warn

## Checkpoints
EOF
run_lint
assert_contains "$OUT" "outside ## Checkpoints" "a 4-space-indented backtick line opens no fence"
rm -rf "$M19"

# --- a working file holding only headings/placeholders is not "stale" ---
# Both halves matter: the skip must fire on the placeholder file AND must not
# swallow a genuinely stale one, or it silences the check it is narrowing.
M8B="$(new_sandbox)"; export MEMORY_DIR="$M8B"; build_clean "$M8B"
printf '# Working — good\n\n## Cross-project learnings (pending promotion)\n\n_(none yet)_\n\n## Checkpoints\n' \
    > "$M8B/projects/good/working.md"
touch -t 202001010000 "$M8B/projects/good/working.md"
run_lint
assert_not_contains "$OUT" "working.md stale" "placeholder-only working.md is not flagged stale"
printf '# Working — good\n\n## Checkpoints\n\n### old\nreal content\n' > "$M8B/projects/good/working.md"
touch -t 202001010000 "$M8B/projects/good/working.md"
run_lint
assert_contains "$OUT" "working.md stale" "working.md with real content is still flagged stale"
rm -rf "$M8B"

# --- the domain scaffold is excluded from the orphan check ---
M8C="$(new_sandbox)"; export MEMORY_DIR="$M8C"; build_clean "$M8C"
cat > "$M8C/domain/_template.md" <<'EOF'
---
topic: <topic>
triggers: [<trigger>]
summary: <one-line summary>
---

# Domain: <Name>

## Knowledge
EOF
run_lint
assert_not_contains "$OUT" "_template.md orphan" "domain scaffold is not reported as an orphan"
rm -rf "$M8C"

# --- investigations must carry a task_ref (lifecycle anchor) ---
M9="$(new_sandbox)"; export MEMORY_DIR="$M9"; build_clean "$M9"
mkdir -p "$M9/projects/good/investigations" "$M9/projects/good/archive/investigations"
cat > "$M9/projects/good/investigations/anchored.md" <<'EOF'
---
kind: investigation
task_ref: 12345678-abcd-4ef0-9012-34567890abcd
status: open
created: 2026-07-16
---
# anchored
EOF
run_lint
assert_exit 0 "$CODE" "investigation with task_ref keeps lint clean"
cat > "$M9/projects/good/investigations/plan-only.md" <<'EOF'
---
kind: investigation
task_ref: none
status: open
created: 2026-07-16
---
# plan-only
EOF
run_lint
assert_exit 1 "$CODE" "investigation with task_ref none exits 1"
assert_contains "$OUT" "plan-only.md has no task_ref" "task_ref none is not an investigation lifecycle anchor"
rm "$M9/projects/good/investigations/plan-only.md"
cat > "$M9/projects/good/investigations/orphan.md" <<'EOF'
---
kind: investigation
status: open
created: 2026-07-16
---
# orphan
EOF
run_lint
assert_exit 1 "$CODE" "investigation without task_ref exits 1"
assert_contains "$OUT" "orphan.md has no task_ref" "warning names the orphan investigation"
# archived investigations are never scanned
mv "$M9/projects/good/investigations/orphan.md" "$M9/projects/good/archive/investigations/orphan.md"
run_lint
assert_exit 0 "$CODE" "archived orphan investigation is not scanned"
rm -rf "$M9"

# --- stale investigation: task_ref matches a plan already in archive/plans/ ---
M10="$(new_sandbox)"; export MEMORY_DIR="$M10"; build_clean "$M10"
mkdir -p "$M10/projects/good/investigations"
cat > "$M10/projects/good/archive/plans/shipped.md" <<'EOF'
---
plan: shipped
status: done
created: 2026-07-01
completed: 2026-07-02
owner: seyi
task_ref: stale-task-ref-001
---
# shipped
EOF
cat > "$M10/projects/good/investigations/shipped.md" <<'EOF'
---
kind: investigation
task_ref: stale-task-ref-001
status: open
created: 2026-07-01
---
# shipped
EOF
run_lint
assert_exit 1 "$CODE" "stale investigation (task_ref matches archived plan) exits 1"
assert_contains "$OUT" "shipped.md stale" "warning names the stale investigation"
assert_contains "$OUT" "archived plan" "warning points at the archived plan"
rm -rf "$M10"

# --- live investigation: task_ref matches a plan still in plans/ (not archived) -> no stale warning ---
M11="$(new_sandbox)"; export MEMORY_DIR="$M11"; build_clean "$M11"
mkdir -p "$M11/projects/good/investigations"
cat > "$M11/projects/good/plans/inflight.md" <<'EOF'
---
plan: inflight
status: in_progress
created: 2026-07-01
owner: seyi
task_ref: live-task-ref-002
---
# inflight
EOF
cat > "$M11/projects/good/investigations/inflight.md" <<'EOF'
---
kind: investigation
task_ref: live-task-ref-002
status: open
created: 2026-07-01
---
# inflight
EOF
run_lint
assert_exit 0 "$CODE" "investigation whose plan is still live keeps lint clean (not stale)"
rm -rf "$M11"

# --- live plans must declare task linkage; `none` is the explicit plan-only marker ---
M12="$(new_sandbox)"; export MEMORY_DIR="$M12"; build_clean "$M12"
cat > "$M12/projects/good/plans/unlinked.md" <<'EOF'
---
plan: unlinked
status: draft
created: 2026-09-09
owner: seyi
---
# unlinked
EOF
run_lint
assert_exit 1 "$CODE" "live plan without task_ref exits 1"
assert_contains "$OUT" "unlinked.md has no task_ref" "unlinked live plan is flagged"
set_fm "$M12/projects/good/plans/unlinked.md" task_ref none
run_lint
assert_exit 0 "$CODE" "rule 12 accepts task_ref none on plans"
assert_not_contains "$OUT" "unlinked.md has no task_ref" "plan-only marker is silent"
sed 's/^task_ref: none$/task_ref: real-task-ref-003/' "$M12/projects/good/plans/unlinked.md" > "$M12/projects/good/plans/unlinked.md.t"
mv "$M12/projects/good/plans/unlinked.md.t" "$M12/projects/good/plans/unlinked.md"
run_lint
assert_exit 0 "$CODE" "real task_ref suppresses live-plan linkage warning"
assert_not_contains "$OUT" "unlinked.md has no task_ref" "real task_ref is silent"
mv "$M12/projects/good/plans/unlinked.md" "$M12/projects/good/archive/plans/unlinked.md"
run_lint
assert_exit 0 "$CODE" "archived plan without task_ref is exempt"
assert_not_contains "$OUT" "unlinked.md has no task_ref" "archived plan is never scanned"
rm -rf "$M12"

# --- `none` is plans-only: rule 9 rejects it while rule 10 skips it ---
M13="$(new_sandbox)"; export MEMORY_DIR="$M13"; build_clean "$M13"
mkdir -p "$M13/projects/good/investigations"
cat > "$M13/projects/good/archive/plans/plan-only.md" <<'EOF'
---
plan: plan-only
status: done
created: 2026-09-09
owner: seyi
task_ref: none
---
# plan-only
EOF
cat > "$M13/projects/good/investigations/plan-only.md" <<'EOF'
---
kind: investigation
task_ref: none
status: open
created: 2026-09-09
---
# plan-only
EOF
run_lint
assert_exit 1 "$CODE" "rule 9 rejects task_ref none on investigations"
assert_contains "$OUT" "plan-only.md has no task_ref" "none has no investigation lifecycle anchor"
assert_not_contains "$OUT" "plan-only.md stale" "none never matches an archived plan"
rm -rf "$M13"

# --- clean initiative modeled on initiatives/_template.md passes all rules ---
MI1="$(new_sandbox)"; export MEMORY_DIR="$MI1"; build_clean "$MI1"
run_lint
assert_exit 0 "$CODE" "clean initiative keeps lint clean"
assert_not_contains "$OUT" "clean-initiative.md" "clean initiative produces no findings"
rm -rf "$MI1"

# --- initiative frontmatter fields are required ---
MI2="$(new_sandbox)"; export MEMORY_DIR="$MI2"; build_clean "$MI2"
grep -v '^created:' "$MI2/initiatives/clean-initiative.md" > "$MI2/initiatives/clean-initiative.md.t"
mv "$MI2/initiatives/clean-initiative.md.t" "$MI2/initiatives/clean-initiative.md"
run_lint
assert_exit 1 "$CODE" "initiative missing frontmatter exits 1"
assert_contains "$OUT" "clean-initiative.md missing frontmatter fields: created" "initiative missing created -> ERROR"
rm -rf "$MI2"

# --- initiative kind must be initiative ---
MI3="$(new_sandbox)"; export MEMORY_DIR="$MI3"; build_clean "$MI3"
sed 's/^kind: initiative$/kind: project/' "$MI3/initiatives/clean-initiative.md" > "$MI3/initiatives/clean-initiative.md.t"
mv "$MI3/initiatives/clean-initiative.md.t" "$MI3/initiatives/clean-initiative.md"
run_lint
assert_contains "$OUT" "kind 'project' is not 'initiative'" "initiative kind mismatch warns"
rm -rf "$MI3"

# --- initiative slug must match its filename ---
MI4="$(new_sandbox)"; export MEMORY_DIR="$MI4"; build_clean "$MI4"
mv "$MI4/initiatives/clean-initiative.md" "$MI4/initiatives/different-filename.md"
run_lint
assert_contains "$OUT" "slug 'clean-initiative' does not match filename 'different-filename'" "initiative slug mismatch warns"
rm -rf "$MI4"

# --- initiative status vocabulary is active|closed ---
MI5="$(new_sandbox)"; export MEMORY_DIR="$MI5"; build_clean "$MI5"
sed 's/^status: active$/status: draft/' "$MI5/initiatives/clean-initiative.md" > "$MI5/initiatives/clean-initiative.md.t"
mv "$MI5/initiatives/clean-initiative.md.t" "$MI5/initiatives/clean-initiative.md"
run_lint
assert_contains "$OUT" "status 'draft' is not an initiative status" "invalid initiative status warns"
rm -rf "$MI5"

# --- Target ids must be unique within an initiative (ERROR) ---
MI6="$(new_sandbox)"; export MEMORY_DIR="$MI6"; build_clean "$MI6"
ins_targets "$MI6/initiatives/clean-initiative.md" <<'EOF'

### good/prepare
- execution_mode: interactive
- depends_on: none
- status: done
EOF
run_lint
assert_exit 1 "$CODE" "duplicate Target id exits 1"
assert_contains "$OUT" "ERROR: $MI6/initiatives/clean-initiative.md duplicate Target id 'good/prepare'" "duplicate Target id is an ERROR"
rm -rf "$MI6"

# --- depends_on edges resolve to a Target in the same initiative ---
MI7="$(new_sandbox)"; export MEMORY_DIR="$MI7"; build_clean "$MI7"
awk '
    !replaced && /^- depends_on: none$/ {
        print "- depends_on: good/missing"
        replaced = 1
        next
    }
    { print }
' "$MI7/initiatives/clean-initiative.md" > "$MI7/initiatives/clean-initiative.md.t"
mv "$MI7/initiatives/clean-initiative.md.t" "$MI7/initiatives/clean-initiative.md"
run_lint
assert_contains "$OUT" "depends_on unresolved Target id 'good/missing'" "unresolved depends_on warns"
rm -rf "$MI7"

# --- software_adw Targets require stages ---
MI8="$(new_sandbox)"; export MEMORY_DIR="$MI8"; build_clean "$MI8"
grep -v '^\- stages:' "$MI8/initiatives/clean-initiative.md" > "$MI8/initiatives/clean-initiative.md.t"
mv "$MI8/initiatives/clean-initiative.md.t" "$MI8/initiatives/clean-initiative.md"
run_lint
assert_contains "$OUT" "execution_mode 'software_adw' has no stages" "software_adw without stages warns"
rm -rf "$MI8"

# --- non-software_adw Targets cannot carry stages ---
MI9="$(new_sandbox)"; export MEMORY_DIR="$MI9"; build_clean "$MI9"
sed '/^### good\/review$/a\
- stages: should-not-be-here
' "$MI9/initiatives/clean-initiative.md" > "$MI9/initiatives/clean-initiative.md.t"
mv "$MI9/initiatives/clean-initiative.md.t" "$MI9/initiatives/clean-initiative.md"
run_lint
assert_contains "$OUT" "Target 'good/review' has stages but execution_mode is 'interactive'" "stages on interactive Target warns"
rm -rf "$MI9"

# --- the initiative scaffold and closed archive are never scanned ---
MI10="$(new_sandbox)"; export MEMORY_DIR="$MI10"; build_clean "$MI10"
cat > "$MI10/initiatives/_template.md" <<'EOF'
---
kind: wrong
---
### duplicate/target
### duplicate/target
EOF
mkdir -p "$MI10/initiatives/archive"
cat > "$MI10/initiatives/archive/closed.md" <<'EOF'
---
kind: wrong
---
### duplicate/target
### duplicate/target
EOF
run_lint
assert_exit 0 "$CODE" "initiative scaffold and archive are not scanned"
assert_not_contains "$OUT" "initiatives/_template.md" "initiative scaffold is skipped"
assert_not_contains "$OUT" "initiatives/archive/closed.md" "initiative archive is skipped"
rm -rf "$MI10"

# --- a /new-initiative scaffold from the REAL tracked template lints clean ---
# Pins template <-> lint compatibility: the live-exercise of /new-initiative
# found the template's example Target block parsed as a real malformed Target.
MI11="$(new_sandbox)"; export MEMORY_DIR="$MI11"; build_clean "$MI11"
mkdir -p "$MI11/initiatives"
sed -e 's/^slug: <slug>$/slug: scaffold-check/' \
    -e 's/^created: YYYY-MM-DD$/created: 2026-08-14/' \
    "$SCRIPTS_DIR/../initiatives/_template.md" > "$MI11/initiatives/scaffold-check.md"
run_lint
assert_exit 0 "$CODE" "freshly scaffolded initiative keeps lint clean"
assert_not_contains "$OUT" "scaffold-check.md" "scaffolded initiative produces no findings"
rm -rf "$MI11"

# --- a terminal status stands alone; open/blocked need next: and blocked_by: ---
MI12="$(new_sandbox)"; export MEMORY_DIR="$MI12"; build_clean "$MI12"
sed 's/^- status: open · .*/- status: done/' "$MI12/initiatives/clean-initiative.md" > "$MI12/initiatives/clean-initiative.md.t"
mv "$MI12/initiatives/clean-initiative.md.t" "$MI12/initiatives/clean-initiative.md"
rerender "$MI12"
run_lint
assert_exit 0 "$CODE" "terminal Target status alone passes"
assert_not_contains "$OUT" "clean-initiative.md" "terminal Target status alone produces no findings"
rm -rf "$MI12"

# --- a status off the grammar is an ERROR (tokenless, emphasised, state outside the set) ---
for bad in 'awaiting review' '**DONE — historical result**' 'waiting · next: exec — go · blocked_by: none' 'open · next: exec — go'; do
    MI13="$(new_sandbox)"; export MEMORY_DIR="$MI13"; build_clean "$MI13"
    sed "s/^- status: open · .*/- status: $bad/" "$MI13/initiatives/clean-initiative.md" > "$MI13/initiatives/clean-initiative.md.t"
    mv "$MI13/initiatives/clean-initiative.md.t" "$MI13/initiatives/clean-initiative.md"
    run_lint
    assert_exit 1 "$CODE" "status '$bad' exits 1"
    assert_contains "$OUT" "ERROR: $MI13/initiatives/clean-initiative.md Target 'good/review' line " "status '$bad' is an ERROR naming the Target"
    assert_contains "$OUT" "has a status not matching" "status '$bad' names the grammar"
    rm -rf "$MI13"
done

# --- a state near a real one (complete vs done) is outside the vocabulary: ERROR, not old format ---
MI13="$(new_sandbox)"; export MEMORY_DIR="$MI13"; build_clean "$MI13"
sed "s/^- status: open · .*/- status: complete · next: exec — go · blocked_by: none/" "$MI13/initiatives/clean-initiative.md" > "$MI13/initiatives/clean-initiative.md.t"
mv "$MI13/initiatives/clean-initiative.md.t" "$MI13/initiatives/clean-initiative.md"
run_lint
assert_exit 1 "$CODE" "out-of-vocabulary state 'complete' exits 1"
assert_contains "$OUT" "ERROR: $MI13/initiatives/clean-initiative.md Target 'good/review' line " "out-of-vocabulary state 'complete' is an ERROR naming the Target"
assert_contains "$OUT" "has a status not matching" "out-of-vocabulary state 'complete' names the grammar"
assert_contains "$OUT" "complete · next: exec — go" "out-of-vocabulary state ERROR quotes the status"
assert_not_contains "$OUT" "old-format status" "out-of-vocabulary state is not called old format"
rm -rf "$MI13"

# --- old shapes: next_actor and `<state> — prose` are ERRORs naming the old format ---
MI14="$(new_sandbox)"; export MEMORY_DIR="$MI14"; build_clean "$MI14"
sed 's/^- status: open · .*/- status: open — waiting on review/' "$MI14/initiatives/clean-initiative.md" > "$MI14/initiatives/clean-initiative.md.t"
mv "$MI14/initiatives/clean-initiative.md.t" "$MI14/initiatives/clean-initiative.md"
run_lint
assert_exit 1 "$CODE" "old '<state> — prose' status exits 1"
assert_contains "$OUT" "ERROR: $MI14/initiatives/clean-initiative.md Target 'good/review' line " "old-shape status is an ERROR"
assert_contains "$OUT" "has an old-format status" "old-shape status is named as old format"
rm -rf "$MI14"
for oldst in 'done 2026-11-16 — shipped it' 'open (staging) — waiting on review'; do
    MI14="$(new_sandbox)"; export MEMORY_DIR="$MI14"; build_clean "$MI14"
    sed "s/^- status: open · .*/- status: $oldst/" "$MI14/initiatives/clean-initiative.md" > "$MI14/initiatives/clean-initiative.md.t"
    mv "$MI14/initiatives/clean-initiative.md.t" "$MI14/initiatives/clean-initiative.md"
    run_lint
    assert_exit 1 "$CODE" "old status '$oldst' exits 1"
    assert_contains "$OUT" "has an old-format status" "old status '$oldst' is named as old format"
    rm -rf "$MI14"
done
MI14="$(new_sandbox)"; export MEMORY_DIR="$MI14"; build_clean "$MI14"
sed '/^- depends_on: good\/prepare/a\
- next_actor: human
' "$MI14/initiatives/clean-initiative.md" > "$MI14/initiatives/clean-initiative.md.t"
mv "$MI14/initiatives/clean-initiative.md.t" "$MI14/initiatives/clean-initiative.md"
run_lint
assert_exit 1 "$CODE" "next_actor: line exits 1"
assert_contains "$OUT" "ERROR: $MI14/initiatives/clean-initiative.md Target 'good/review' line " "next_actor: is an ERROR"
assert_contains "$OUT" "has a next_actor: line" "next_actor: is named"
rm -rf "$MI14"

# --- software_adw Targets may omit an asserted status entirely; interactive ones may not ---
MI15="$(new_sandbox)"; export MEMORY_DIR="$MI15"; build_clean "$MI15"
ins_targets "$MI15/initiatives/clean-initiative.md" <<'EOF'

### good/dispatch
- execution_mode: software_adw
- stages: plan -> implement
- depends_on: none
EOF
rerender "$MI15"
run_lint
assert_exit 0 "$CODE" "software_adw Target with no status line passes"
assert_not_contains "$OUT" "status" "software_adw Target with no status does not warn"
grep -v '^- status:' "$MI15/initiatives/clean-initiative.md" > "$MI15/initiatives/clean-initiative.md.t"
mv "$MI15/initiatives/clean-initiative.md.t" "$MI15/initiatives/clean-initiative.md"
run_lint
assert_exit 1 "$CODE" "interactive Target with no status exits 1"
assert_contains "$OUT" "ERROR: $MI15/initiatives/clean-initiative.md Target 'good/review' is interactive and has no status" "interactive Target with no status is an ERROR"
rm -rf "$MI15"

# --- historical status prose is outside the machine-readable grammar ---
MI16="$(new_sandbox)"; export MEMORY_DIR="$MI16"; build_clean "$MI16"
cat >> "$MI16/initiatives/clean-initiative.md" <<'EOF'
- status (historical): **DONE — historical result**
EOF
rerender "$MI16"
run_lint
assert_exit 0 "$CODE" "historical Target status passes"
assert_not_contains "$OUT" "clean-initiative.md" "historical Target status produces no findings"
rm -rf "$MI16"

# --- rule 14: a live (open/blocked) Target must carry a task ---
MI17="$(new_sandbox)"; export MEMORY_DIR="$MI17"; build_clean "$MI17"
ins_targets "$MI17/initiatives/clean-initiative.md" <<'EOF'

### good/no-task
- execution_mode: interactive
- depends_on: none
- status: open · next: exec — decompose it · blocked_by: none
EOF
rerender "$MI17"
run_lint
assert_exit 1 "$CODE" "open Target without a task exits 1"
assert_contains "$OUT" "Target 'good/no-task' is open/blocked but has no task" "warning names the undecomposed Target"
rm -rf "$MI17"

# --- rule 14: an open Target with a task passes ---
MI18="$(new_sandbox)"; export MEMORY_DIR="$MI18"; build_clean "$MI18"
ins_targets "$MI18/initiatives/clean-initiative.md" <<'EOF'

### good/has-task
- execution_mode: interactive
- task: 20000000-0000-4000-8000-000000000002
- depends_on: none
- status: open · next: exec — decomposed · blocked_by: none
EOF
rerender "$MI18"
run_lint
assert_exit 0 "$CODE" "open Target with a task keeps lint clean"
assert_not_contains "$OUT" "has no task" "task-bearing open Target does not warn"
rm -rf "$MI18"

# --- rule 14: a terminal (done/closed) Target is exempt even without a task ---
MI19="$(new_sandbox)"; export MEMORY_DIR="$MI19"; build_clean "$MI19"
ins_targets "$MI19/initiatives/clean-initiative.md" <<'EOF'

### good/finished
- execution_mode: interactive
- depends_on: none
- status: done
EOF
rerender "$MI19"
run_lint
assert_exit 0 "$CODE" "terminal Target without a task keeps lint clean"
assert_not_contains "$OUT" "has no task" "terminal Target does not warn"
rm -rf "$MI19"

# --- rule 14: a Target asserting no status line at all is undeclared, not
#     live — exempt. This is the shape of software_adw dispatch Targets. ---
MI20="$(new_sandbox)"; export MEMORY_DIR="$MI20"; build_clean "$MI20"
ins_targets "$MI20/initiatives/clean-initiative.md" <<'EOF'

### good/dispatch
- execution_mode: software_adw
- stages: plan -> implement
- depends_on: none
EOF
rerender "$MI20"
run_lint
assert_exit 0 "$CODE" "Target with no status line and no task keeps lint clean"
assert_not_contains "$OUT" "has no task" "statusless Target does not warn"
rm -rf "$MI20"

# --- rule 15a: a task ref must appear on at most one Target, across ALL live
#     initiative files (a single file here is enough to exercise the check). ---
MI21="$(new_sandbox)"; export MEMORY_DIR="$MI21"; build_clean "$MI21"
sed '/^### good\/prepare$/a\
- task: 30000000-0000-4000-8000-000000000003
' "$MI21/initiatives/clean-initiative.md" > "$MI21/initiatives/clean-initiative.md.t"
mv "$MI21/initiatives/clean-initiative.md.t" "$MI21/initiatives/clean-initiative.md"
ins_targets "$MI21/initiatives/clean-initiative.md" <<'EOF'

### good/duplicate-task
- execution_mode: interactive
- task: 30000000-0000-4000-8000-000000000003
- depends_on: none
- status: done
EOF
run_lint
assert_exit 1 "$CODE" "one task on two Targets exits 1"
assert_contains "$OUT" "task '30000000-0000-4000-8000-000000000003'" "warning names the shared task"
assert_contains "$OUT" "good/prepare" "warning names the first Target"
assert_contains "$OUT" "good/duplicate-task" "warning names the second Target"
rm -rf "$MI21"

# --- rule 15b: at most one live plan may carry a given task_ref ---
MI22="$(new_sandbox)"; export MEMORY_DIR="$MI22"; build_clean "$MI22"
sed '/^### good\/prepare$/a\
- task: 40000000-0000-4000-8000-000000000004
' "$MI22/initiatives/clean-initiative.md" > "$MI22/initiatives/clean-initiative.md.t"
mv "$MI22/initiatives/clean-initiative.md.t" "$MI22/initiatives/clean-initiative.md"
cat > "$MI22/projects/good/plans/plan-a.md" <<'EOF'
---
plan: plan-a
status: draft
created: 2026-09-01
owner: seyi
task_ref: 40000000-0000-4000-8000-000000000004
---
# plan-a
EOF
cat > "$MI22/projects/good/plans/plan-b.md" <<'EOF'
---
plan: plan-b
status: draft
created: 2026-09-01
owner: seyi
task_ref: 40000000-0000-4000-8000-000000000004
---
# plan-b
EOF
run_lint
assert_exit 1 "$CODE" "one task_ref on two live plans exits 1"
assert_contains "$OUT" "task '40000000-0000-4000-8000-000000000004'" "warning names the shared task_ref"
assert_contains "$OUT" "plan-a.md" "warning names the first plan"
assert_contains "$OUT" "plan-b.md" "warning names the second plan"
rm -rf "$MI22"

# --- rule 15b: `task_ref: none` is plans-only vocabulary and is never
#     compared, even when a Target's task field is (degenerately) `none`. ---
MI23="$(new_sandbox)"; export MEMORY_DIR="$MI23"; build_clean "$MI23"
sed '/^### good\/prepare$/a\
- task: none
' "$MI23/initiatives/clean-initiative.md" > "$MI23/initiatives/clean-initiative.md.t"
mv "$MI23/initiatives/clean-initiative.md.t" "$MI23/initiatives/clean-initiative.md"
rerender "$MI23"
cat > "$MI23/projects/good/plans/plan-c.md" <<'EOF'
---
plan: plan-c
status: draft
created: 2026-09-01
owner: seyi
task_ref: none
---
# plan-c
EOF
cat > "$MI23/projects/good/plans/plan-d.md" <<'EOF'
---
plan: plan-d
status: draft
created: 2026-09-01
owner: seyi
task_ref: none
---
# plan-d
EOF
run_lint
assert_exit 0 "$CODE" "task_ref none on two live plans does not warn"
assert_not_contains "$OUT" "claimed by multiple live plans" "task_ref none is exempt from plan uniqueness"
rm -rf "$MI23"

# === Initiative format rules (shared Target parser, fences, decision metadata) ===
# A rich new-format initiative: @env Targets with frontmatter envs:, a Closed row,
# topics:/topic:, AMENDS with its forward pointer, and fences written by
# initiative-render.sh --write. It must lint with zero findings; each rule below
# edits one line of it.
mk_rich() { # mk_rich <memdir>
    local f="$1/initiatives/rich.md"
    cat > "$f" <<'EOF'
---
kind: initiative
slug: rich
status: active
created: 2026-11-17
envs: [staging, prod]
topics: [auth, storage]
---

# Rich

## Targets

### good/build@staging
- execution_mode: interactive
- task: 50000000-0000-4000-8000-000000000001
- depends_on: good/old
- scope: build it in staging
- status: open · next: exec — build staging · blocked_by: none

### good/build@prod
- execution_mode: interactive
- task: 50000000-0000-4000-8000-000000000002
- depends_on: good/build@staging
- status: blocked · next: exec — build prod · blocked_by: decision D3

### Closed

| id | closed | jira | outcome |
|---|---|---|---|
| good/old | 2026-10-01 | ABC-1 | shipped |

## Decision stream

- D1 confirmed 2026-11-01 → D2 — token format
  topic: auth
  evidence: projects/x/plans/p.md
- D2 confirmed 2026-11-02 — token format v2
  topic: auth
  AMENDS D1
  evidence: projects/x/plans/p.md
- D3 proposed 2026-11-03 — store layout
  topic: storage
  unconfirmed: awaiting y
EOF
    rerender "$1" rich
}

# rich_lint <rerender 0|1> <sed -e args...> : edit the rich fixture in a fresh sandbox, lint it.
# Sets OUT, CODE, RICH (the sandbox path, for exact-line asserts).
rich_lint() {
    local rr="$1"; shift
    RICH="$(new_sandbox)"; export MEMORY_DIR="$RICH"; build_clean "$RICH"; mk_rich "$RICH"
    if [ "$#" -gt 0 ]; then
        sed "$@" "$RICH/initiatives/rich.md" > "$RICH/initiatives/rich.md.t"
        mv "$RICH/initiatives/rich.md.t" "$RICH/initiatives/rich.md"
    fi
    [ "$rr" -eq 0 ] || rerender "$RICH" rich
    run_lint
    rm -rf "$RICH"
}

# --- clean up-to-date new-format fixture: zero findings ---
rich_lint 1
assert_exit 0 "$CODE" "rich new-format fixture exits 0"
assert_not_contains "$OUT" "rich.md" "rich new-format fixture produces no initiative findings"

# --- ERROR: a `### ` heading that is neither Closed nor <project>/<name>[@<env>] ---
rich_lint 1 -e 's|^### Closed$|### Ready|'
assert_exit 1 "$CODE" "non-Target heading exits 1"
assert_contains "$OUT" "ERROR: $RICH/initiatives/rich.md Targets heading '### Ready' is neither '### Closed' nor" "non-Target heading is an ERROR"
rich_lint 1 -e 's|^### good/build@prod$|### good build prod|'
assert_contains "$OUT" "Targets heading '### good build prod' is neither" "heading with spaces is an ERROR"
rich_lint 1 -e 's|^### good/build@prod$|### nobase@prod|'
assert_contains "$OUT" "Targets heading '### nobase@prod' is neither" "heading without <project>/ is an ERROR"

# --- ERROR: a Target id repeated, heading + Closed row included ---
rich_lint 1 -e 's#^| good/old |#| good/build@prod |#'
assert_contains "$OUT" "ERROR: $RICH/initiatives/rich.md duplicate Target id 'good/build@prod'" "heading + Closed row with one id is a duplicate ERROR"

# --- D: depends_on resolves to @env ids and Closed rows; an absent id still reports ---
rich_lint 1
assert_not_contains "$OUT" "unresolved" "depends_on to an @env id and a Closed row resolves"
rich_lint 1 -e 's#^- depends_on: good/old$#- depends_on: good/absent#'
assert_contains "$OUT" "Target 'good/build@staging' depends_on unresolved Target id 'good/absent'" "depends_on to an absent id is reported"
rich_lint 1 -e 's#^- depends_on: good/build@staging$#- depends_on: good/build@qa (stage: implement)#'
assert_contains "$OUT" "depends_on unresolved Target id 'good/build@qa'" "depends_on to an absent @env id is reported (stage suffix dropped)"

# --- WARN: status over 300 chars ---
LONG="$(printf 'x%.0s' $(seq 1 320))"
rich_lint 0 -e "s#^- status: open · next: exec — build staging · blocked_by: none#- status: open · next: exec — build staging · blocked_by: $LONG#"
assert_contains "$OUT" "WARN:  $RICH/initiatives/rich.md Target 'good/build@staging' status is " "overlong status warns"
assert_contains "$OUT" "chars (over 300)" "overlong status names the limit"
rich_lint 1
assert_not_contains "$OUT" "chars (over 300)" "a short status does not warn"

# --- WARN: open/blocked next: without a ` — ` action part ---
rich_lint 1 -e 's#next: exec — build staging#next: exec#'
assert_contains "$OUT" "WARN:  $RICH/initiatives/rich.md Target 'good/build@staging' next: has no ' — ' action part" "next without an action warns"
rich_lint 1 -e 's#^- status: open · .*#- status: done#'
assert_not_contains "$OUT" "action part" "a terminal status needs no next action"

# --- WARN: stale / missing fence (initiative-render.sh --check) ---
rich_lint 0 -e 's#next: exec — build staging#next: exec — build staging now#'
assert_contains "$OUT" "WARN:  $RICH/initiatives/rich.md initiative-render fences are stale or missing (" "stale fence warns"
assert_contains "$OUT" "stale fence: now" "stale fence names the fence"
assert_contains "$OUT" "initiative-render.sh rich --write" "stale fence names the fix"
rich_lint 0 -e '/initiative-render:now/d'
assert_contains "$OUT" "initiative-render fences are stale or missing" "a fence with a marker removed warns"
rich_lint 1
assert_not_contains "$OUT" "fences are stale" "an up-to-date fence does not warn"

# --- WARN: an @env Target whose env is not in frontmatter envs: ---
rich_lint 1 -e 's#@prod#@qa#g'
assert_contains "$OUT" "WARN:  $RICH/initiatives/rich.md Target 'good/build@qa' env 'qa' is not in frontmatter envs: [staging, prod]" "@env outside envs: warns"
rich_lint 1 -e '/^envs:/d'
assert_contains "$OUT" "Target 'good/build@staging' is an @env Target but frontmatter has no envs: list" "@env with no envs: list warns"

# --- WARN: a decision topic: outside the frontmatter topics: enum (byte-exact) ---
rich_lint 1 -e 's#topic: storage#topic: other#'
assert_contains "$OUT" "WARN:  $RICH/initiatives/rich.md decision-stream D3 topic 'other' is not in frontmatter topics: [auth, storage]" "off-enum topic warns"
rich_lint 1 -e 's#^topics: .*#topics: [auth, "a→b"]#' -e 's#topic: storage#topic: a—b#'
assert_contains "$OUT" "decision-stream D3 topic 'a—b' is not in frontmatter topics" "topic differing from the enum only by arrow vs dash is off-enum"
rich_lint 1 -e 's#^topics: .*#topics: [auth, "a→b"]#' -e 's#topic: storage#topic: a→b#'
assert_not_contains "$OUT" "decision-stream D3 topic" "an exact non-ASCII topic matches the enum"

# --- WARN: a live decision with no topic: when topics: is declared ---
rich_lint 1 -e '/topic: storage/d'
assert_contains "$OUT" "WARN:  $RICH/initiatives/rich.md decision-stream D3 is proposed but has no topic: continuation line" "live decision without topic: warns when topics: is declared"
rich_lint 1 -e '/topic: storage/d' -e '/^topics:/d'
assert_not_contains "$OUT" "has no topic:" "no topics: enum declared, no topic: required"
rich_lint 1 -e '/topic: storage/d' -e 's#^- D3 proposed#- D3 rejected#' -e '/unconfirmed: awaiting y/d'
assert_not_contains "$OUT" "has no topic:" "a rejected decision needs no topic:"

# --- WARN: missing forward pointer ---
rich_lint 1 -e 's# → D2 — # — #'
assert_contains "$OUT" "WARN:  $RICH/initiatives/rich.md decision-stream D1 is named by D2 (AMENDS) but has no \`→ D2\` forward pointer on its head" "missing forward pointer warns"
assert_contains "$OUT" "decision-stream " "forward-pointer finding carries the decision-stream prefix"

# --- WARN: dangling forward pointer ---
rich_lint 1 -e 's# → D2 — # → D9 — #'
assert_contains "$OUT" "decision-stream D1 forward pointer \`→ D9\` names no decision in the stream" "dangling forward pointer warns"

# --- WARN: AMENDS/SUPERSEDES naming an absent id ---
rich_lint 1 -e 's#AMENDS D1#AMENDS D9#'
assert_contains "$OUT" "WARN:  $RICH/initiatives/rich.md decision-stream D2 AMENDS D9 names a decision that is not in the stream" "AMENDS naming an absent id warns"
rich_lint 1 -e 's#AMENDS D1#SUPERSEDES D9#'
assert_contains "$OUT" "decision-stream D2 SUPERSEDES D9 names a decision that is not in the stream" "SUPERSEDES naming an absent id warns"

# --- WARN: an unparseable AMENDS line ---
rich_lint 1 -e 's#AMENDS D1#AMENDS the token format#'
assert_contains "$OUT" "WARN:  $RICH/initiatives/rich.md decision-stream D2 has an AMENDS/SUPERSEDES line naming no decision id: \`AMENDS the token format\`" "unparseable AMENDS line warns"

# --- every decision-stream finding of the new rules is relayed by the write guard ---
rich_lint 1 -e 's# → D2 — # → D9 — #' -e 's#AMENDS D1#AMENDS D8#' -e 's#topic: storage#topic: other#'
nds="$(printf '%s\n' "$OUT" | grep -c "initiatives/rich.md")"
nds_pfx="$(printf '%s\n' "$OUT" | grep "initiatives/rich.md" | grep -c "decision-stream ")"
assert_eq "$nds" "$nds_pfx" "every decision-metadata finding contains 'decision-stream '"

# --- files under initiatives/logs/ (and archive/, .state/) are never scanned ---
ML="$(new_sandbox)"; export MEMORY_DIR="$ML"; build_clean "$ML"
mkdir -p "$ML/initiatives/logs" "$ML/initiatives/.state"
cat > "$ML/initiatives/logs/clean-initiative.md" <<'EOF'
# Progress log

- 2026-11-17 good/prepare: wrote the plan. No frontmatter, no Targets.
### good/prepare
- status: open — free prose
- next_actor: human
EOF
cp "$ML/initiatives/logs/clean-initiative.md" "$ML/initiatives/.state/clean-initiative.pre-3.0.0.md"
run_lint
assert_exit 0 "$CODE" "an initiatives/logs file without frontmatter does not fail lint"
assert_not_contains "$OUT" "initiatives/logs" "initiatives/logs files are never scanned"
assert_not_contains "$OUT" "initiatives/.state" "initiatives/.state files are never scanned"
rm -rf "$ML"

# --- rule 16: an oversized memory.md is a budget WARN -----------------------
M24="$(new_sandbox)"; export MEMORY_DIR="$M24"; build_clean "$M24"
python3 - "$M24/projects/good/memory.md" <<'PY'
import sys
with open(sys.argv[1], "ab") as f:
    f.write(b"\n" + b"x" * 20000 + b"\n")
PY
run_lint
assert_exit 1 "$CODE" "oversized memory.md exits 1"
assert_contains "$OUT" "WARN:" "oversized memory.md is a WARN"
assert_contains "$OUT" "budget" "oversized memory.md names the budget rule"
assert_not_contains "$OUT" "WARN budget" "lint strips the checker's own WARN label (no doubled 'WARN budget')"
rm -rf "$M24"

# --- rule 16: a line over 400 bytes is a long-line WARN ---------------------
M25="$(new_sandbox)"; export MEMORY_DIR="$M25"; build_clean "$M25"
python3 - "$M25/projects/good/memory.md" <<'PY'
import sys
with open(sys.argv[1], "ab") as f:
    f.write(b"\n" + b"y" * 450 + b"\n")
PY
run_lint
assert_exit 1 "$CODE" "a 450-byte line exits 1"
assert_contains "$OUT" "WARN:" "long line is a WARN"
assert_contains "$OUT" "long-line" "long line names the long-line rule"
assert_not_contains "$OUT" "WARN long-line" "lint strips the checker's own WARN label (no doubled 'WARN long-line')"
rm -rf "$M25"

# --- rule 16: a rendered session payload over a harness's session_chunks cap
#     is an ERROR. AI_MEMORY_HARNESSES_DIR is the same test seam
#     test_check_memory_size.sh uses for the exact same reason: it reads
#     straight from the environment in check-memory-size.sh (invoked here as
#     lint's subprocess), so exporting it before run_lint reaches that
#     subprocess exactly like a direct check-memory-size.sh call would. ---
M26="$(new_sandbox)"; export MEMORY_DIR="$M26"; build_clean "$M26"
HARN26="$(new_sandbox)"
mkdir -p "$HARN26/capped"
cat > "$HARN26/capped/manifest" <<'EOF'
name = capped
format = xml
session_chunks = 1
EOF
python3 - "$M26/projects/good/working.md" <<'PY'
import sys
with open(sys.argv[1], "w") as f:
    for i in range(6):
        f.write(("w%d" % i) * 1000 + "\n")
PY
export AI_MEMORY_HARNESSES_DIR="$HARN26"
run_lint
unset AI_MEMORY_HARNESSES_DIR
assert_exit 1 "$CODE" "over-cap session payload exits 1"
assert_contains "$OUT" "ERROR:" "over-cap payload is an ERROR"
assert_contains "$OUT" "payload" "over-cap payload names the payload rule"
assert_not_contains "$OUT" "ERROR payload" "lint strips the checker's own ERROR label (no doubled 'ERROR payload')"
rm -rf "$M26" "$HARN26"

# --- rule 16: a MEMORY_DIR path that itself contains ":<digits>: ERROR "
#     must not misclassify a real WARN finding as ERROR. emit_size_finding's
#     case patterns test for that shape anywhere in the finding string; a
#     MEMORY_DIR carrying it ahead of the real <file>:<line>: WARN token used
#     to match the ERROR arm first. M28's directory name is deliberately
#     crafted to collide (mirrors the exact repro from the fix's spec).
#
#     Built by hand rather than via build_clean/seed_min_tree: those run
#     regenerate-index.sh, which has its own pre-existing (and separately
#     tracked, out of scope here) word-splitting bug on a MEMORY_DIR
#     containing a space — unrelated to emit_size_finding, but it would abort
#     this case before lint-memory.sh ever ran. A minimal projects/good/
#     memory.md is all rule 16's long-line check needs. --------------------
M28_BASE="$(new_sandbox)"
M28="$M28_BASE/v:1: ERROR x"
mkdir -p "$M28/projects/good"
export MEMORY_DIR="$M28"
cat > "$M28/projects/good/memory.md" <<'EOF'
---
topic: good
scope: project
summary: A good project
---
# Project: good
EOF
python3 - "$M28/projects/good/memory.md" <<'PY'
import sys
with open(sys.argv[1], "ab") as f:
    f.write(b"\n" + b"y" * 450 + b"\n")
PY
run_lint
assert_exit 1 "$CODE" "poisoned MEMORY_DIR: a 450-byte line still exits 1"
assert_contains "$OUT" "WARN:" "poisoned MEMORY_DIR: long-line finding is still classified as WARN"
assert_not_contains "$OUT" "ERROR:" "poisoned MEMORY_DIR: long-line finding is NOT misclassified as ERROR"
rm -rf "$M28_BASE"

# --- rule 16: _template is never scanned (parity with every other rule) ----
M27="$(new_sandbox)"; export MEMORY_DIR="$M27"; build_clean "$M27"
python3 - "$M27/projects/_template/memory.md" <<'PY'
import sys
with open(sys.argv[1], "ab") as f:
    f.write(b"\n" + b"x" * 20000 + b"\n")
PY
run_lint
assert_exit 0 "$CODE" "oversized _template/memory.md is never scanned"
rm -rf "$M27"

# --- rule 17: exact cross-file duplicate line ------------------------------
DUP='Always rotate the shared credential before reusing the bucket name.'
M29="$(new_sandbox)"; export MEMORY_DIR="$M29"; build_clean "$M29"
printf -- '- %s\n' "$DUP" >> "$M29/projects/good/memory.md"
printf '%s\n' "$DUP" >> "$M29/domain/terraform.md"
run_lint
assert_exit 1 "$CODE" "cross-file duplicate line exits 1"
assert_contains "$OUT" "duplicate line in 2 files" "cross-file duplicate is a WARN"
assert_contains "$OUT" "projects/good/memory.md:$(grep -nF "$DUP" "$M29/projects/good/memory.md" | cut -d: -f1)" "duplicate WARN names the project file:line"
assert_contains "$OUT" "domain/terraform.md:$(grep -nF "$DUP" "$M29/domain/terraform.md" | cut -d: -f1)" "duplicate WARN names the domain file:line"
rm -rf "$M29"

M30="$(new_sandbox)"; export MEMORY_DIR="$M30"; build_clean "$M30"
SHORT='_(none yet)_'
HEAD='## A heading that is long enough to pass the length floor'
for t in "$M30/projects/good/memory.md" "$M30/domain/terraform.md"; do
    printf '%s\n%s\n<!-- an html comment long enough to pass the length floor -->\n| col a long enough header | col b long enough header |\n|---|---|\n' "$SHORT" "$HEAD" >> "$t"
done
printf '%s\n' 'Same-file repeat that is long enough to pass the floor.' 'Same-file repeat that is long enough to pass the floor.' >> "$M30/projects/good/memory.md"
sed -i.bak 's/^summary:.*/summary: Frontmatter line that is long enough to pass the length floor/' "$M30/projects/good/memory.md" "$M30/domain/terraform.md"
rm -f "$M30"/projects/good/memory.md.bak "$M30"/domain/terraform.md.bak
run_lint
assert_not_contains "$OUT" "duplicate line" "short, heading, comment, table, frontmatter and same-file repeats never fire the duplicate rule"
rm -rf "$M30"

# --- rule 18: unresolved markers --------------------------------------------
M31="$(new_sandbox)"; export MEMORY_DIR="$M31"; build_clean "$M31"
printf 'Pending: TODO wire the alert.\nNEEDS REVIEW before relying on this.\n' >> "$M31/projects/good/memory.md"
GL="$(grep -n "TODO wire" "$M31/projects/good/memory.md" | cut -d: -f1)"
run_lint
assert_exit 1 "$CODE" "unresolved marker exits 1"
assert_contains "$OUT" "projects/good/memory.md:$GL unresolved marker TODO" "TODO WARN names file:line"
assert_contains "$OUT" "projects/good/memory.md:$((GL + 1)) unresolved marker NEEDS REVIEW" "NEEDS REVIEW WARN names file:line"
rm -rf "$M31"

M32="$(new_sandbox)"; export MEMORY_DIR="$M32"; build_clean "$M32"
cat >> "$M32/domain/terraform.md" <<'EOF'
See todo.md and the TODOs list, or `TODO` in backticks.
```
TODO inside a fence
NEEDS REVIEW inside a fence
```
EOF
sed -i.bak 's/^summary:.*/summary: TODO in frontmatter/' "$M32/domain/terraform.md"; rm -f "$M32/domain/terraform.md.bak"
run_lint
assert_not_contains "$OUT" "unresolved marker" "todo.md, TODOs, backticked and fenced markers and frontmatter never fire the marker rule"
rm -rf "$M32"

# --- rules 17/18: every _template is exempt --------------------------------
M33="$(new_sandbox)"; export MEMORY_DIR="$M33"; build_clean "$M33"
printf '%s\nTODO fill this in\n' "$DUP" > "$M33/domain/_template.md"
printf '%s\nTODO fill this in\n' "$DUP" >> "$M33/projects/good/memory.md"
printf '%s\nTODO fill this in\n' "$DUP" >> "$M33/projects/_template/memory.md"
run_lint
assert_not_contains "$OUT" "_template.md:" "domain/_template.md never appears in rule 17/18 findings"
assert_not_contains "$OUT" "_template/memory.md:" "projects/_template/memory.md never appears in rule 17/18 findings"
assert_not_contains "$OUT" "duplicate line" "a duplicate shared only with _template does not fire"
assert_contains "$OUT" "projects/good/memory.md:" "the non-template file is still scanned"
rm -rf "$M33"

# --- rule 17: fenced lines are never duplicates; fence close needs same char and length ---
M34="$(new_sandbox)"; export MEMORY_DIR="$M34"; build_clean "$M34"
for t in "$M34/projects/good/memory.md" "$M34/domain/terraform.md"; do
    printf '%s\n' '```' "$DUP" '# a shell comment that is long enough to pass the floor' '```' >> "$t"
done
run_lint
assert_not_contains "$OUT" "duplicate line" "fenced duplicate lines and # comments are ignored"
printf '%s\n' '````' '```' 'TODO inside nested fence' '````' 'TODO after nested fence' >> "$M34/projects/good/memory.md"
NL="$(grep -n 'TODO after nested' "$M34/projects/good/memory.md" | cut -d: -f1)"
run_lint
assert_contains "$OUT" "memory.md:$NL unresolved marker TODO" "a longer fence stays open across an inner shorter fence and closes properly"
assert_not_contains "$OUT" "memory.md:$((NL - 2)) unresolved" "marker inside the nested fence does not fire"
rm -rf "$M34"

# --- rules 17/18: HTML comments (mid-line, inline, unclosed, per-file reset) ---
M35="$(new_sandbox)"; export MEMORY_DIR="$M35"; build_clean "$M35"
printf '%s\n' 'visible text <!-- hidden start' 'TODO in commented line' 'NEEDS REVIEW in commented line' 'end --> after' 'fact <!-- TODO: x --> kept' >> "$M35/projects/good/memory.md"
run_lint
assert_not_contains "$OUT" "unresolved marker" "markers inside mid-line and inline HTML comments never fire"
rm -rf "$M35"
M36="$(new_sandbox)"; export MEMORY_DIR="$M36"; build_clean "$M36"
printf '%s\n' 'opened <!-- never closed' >> "$M36/projects/good/memory.md"
printf 'TODO in the next file\n' >> "$M36/domain/terraform.md"
TL="$(grep -n 'TODO in the next' "$M36/domain/terraform.md" | cut -d: -f1)"
run_lint
assert_contains "$OUT" "domain/terraform.md:$TL unresolved marker TODO" "an unclosed comment does not leak into the next file"
rm -rf "$M36"

# --- rule 17: awk failure is an ERROR, never a silent clean ----------------
M37="$(new_sandbox)"; export MEMORY_DIR="$M37"; build_clean "$M37"
chmod 000 "$M37/domain/terraform.md"
if [ ! -r "$M37/domain/terraform.md" ]; then
    run_lint
    assert_contains "$OUT" "ERROR: $M37 lint rules 17/18 could not scan" "unreadable file makes rules 17/18 ERROR"
fi
chmod 644 "$M37/domain/terraform.md"
rm -rf "$M37"

# --- rule 18: TODO boundaries ------------------------------------------------
M38="$(new_sandbox)"; export MEMORY_DIR="$M38"; build_clean "$M38"
printf '%s\n' 'See TODO.md here' 'See TODO/ here' 'A TODO-list item' 'TODOLIST item' > "$M38/domain/terraform.md.add"
cat "$M38/domain/terraform.md.add" >> "$M38/domain/terraform.md"; rm "$M38/domain/terraform.md.add"
run_lint
assert_not_contains "$OUT" "unresolved marker" "TODO.md, TODO/, TODO-list and TODOLIST do not fire"
printf '%s\n' 'TODO: start of line' 'TODO start of line' 'wrapped (TODO) here' 'trailing TODO.' >> "$M38/domain/terraform.md"
TB="$(grep -n 'TODO: start' "$M38/domain/terraform.md" | cut -d: -f1)"
run_lint
assert_contains "$OUT" "terraform.md:$TB unresolved marker TODO" "TODO: at line start fires"
assert_contains "$OUT" "terraform.md:$((TB + 1)) unresolved marker TODO" "TODO followed by space at line start fires"
assert_contains "$OUT" "terraform.md:$((TB + 2)) unresolved marker TODO" "(TODO) fires"
assert_contains "$OUT" "terraform.md:$((TB + 3)) unresolved marker TODO" "TODO. at sentence end fires"
rm -rf "$M38"

# --- rule 17: ordered, plus and blockquote markers are stripped ---------------
M39="$(new_sandbox)"; export MEMORY_DIR="$M39"; build_clean "$M39"
printf '12) %s\n' "$DUP" >> "$M39/projects/good/memory.md"
printf '> + %s\n' "$DUP" >> "$M39/domain/terraform.md"
run_lint
assert_contains "$OUT" "duplicate line in 2 files" "ordered-list and blockquote markers normalise away"
rm -rf "$M39"

# --- rules 17/18: CRLF files --------------------------------------------------
M40="$(new_sandbox)"; export MEMORY_DIR="$M40"; build_clean "$M40"
printf '%s\r\n' '---' 'topic: terraform' 'triggers: [terraform]' 'summary: TODO in crlf frontmatter that is long enough' '---' "$DUP" 'TODO crlf marker' > "$M40/domain/terraform.md"
printf '%s\n' "$DUP" >> "$M40/projects/good/memory.md"
run_lint
assert_contains "$OUT" "duplicate line in 2 files" "a CRLF line matches its LF twin"
assert_contains "$OUT" "terraform.md:7 unresolved marker TODO" "CRLF body line is scanned"
assert_not_contains "$OUT" "terraform.md:4" "CRLF frontmatter is still recognised and skipped"
rm -rf "$M40"

# --- rule 17: WARN text is truncated at a word boundary ----------------------
M41="$(new_sandbox)"; export MEMORY_DIR="$M41"; build_clean "$M41"
LONG='\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9 alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau'
printf "$LONG\n" >> "$M41/projects/good/memory.md"
printf "$LONG\n" >> "$M41/domain/terraform.md"
run_lint
assert_contains "$OUT" "kappa lambda..." "long duplicate is clipped at a word boundary with an ellipsis"
assert_not_contains "$OUT" " mu" "clip does not run past the 80-byte boundary"
rm -rf "$M41"

# --- rules 17/18: a backticked comment opener does not open a comment -------
M42="$(new_sandbox)"; export MEMORY_DIR="$M42"; build_clean "$M42"
printf '%s\n' 'Write comments as `<!--` then text, or ``<!-- x`` too' 'TODO after the backticked opener' "$DUP" >> "$M42/projects/good/memory.md"
printf '%s\n' "$DUP" >> "$M42/domain/terraform.md"
TC="$(grep -n 'TODO after the backticked' "$M42/projects/good/memory.md" | cut -d: -f1)"
run_lint
assert_contains "$OUT" "memory.md:$TC unresolved marker TODO" "marker after a backticked <!-- still fires"
assert_contains "$OUT" "duplicate line in 2 files" "duplicate after a backticked <!-- still fires"
rm -rf "$M42"

# --- rule 17: only the same fence character closes a fence ------------------
M43="$(new_sandbox)"; export MEMORY_DIR="$M43"; build_clean "$M43"
printf '%s\n' '```' '~~~' 'TODO still fenced after a tilde line' '```' 'TODO after the real close' >> "$M43/projects/good/memory.md"
FL="$(grep -n 'TODO after the real' "$M43/projects/good/memory.md" | cut -d: -f1)"
run_lint
assert_contains "$OUT" "memory.md:$FL unresolved marker TODO" "marker after the real close fires"
assert_not_contains "$OUT" "memory.md:$((FL - 2)) unresolved" "a ~~~ line does not close a backtick fence"
rm -rf "$M43"

# --- rule 18: NEEDS REVIEW needs a trailing word boundary --------------------
M44="$(new_sandbox)"; export MEMORY_DIR="$M44"; build_clean "$M44"
printf '%s\n' 'Ask the NEEDS REVIEWER about it' 'NEEDS REVIEW: confirm' >> "$M44/domain/terraform.md"
RL="$(grep -n 'NEEDS REVIEW:' "$M44/domain/terraform.md" | cut -d: -f1)"
run_lint
assert_contains "$OUT" "terraform.md:$RL unresolved marker NEEDS REVIEW" "NEEDS REVIEW followed by punctuation fires"
assert_not_contains "$OUT" "terraform.md:$((RL - 1)) unresolved" "NEEDS REVIEWER does not fire"
rm -rf "$M44"

# --- rule 17/18: inline triple backticks are not a fence opener -------------
M45="$(new_sandbox)"; export MEMORY_DIR="$M45"; build_clean "$M45"
printf '%s\n' '```bash foo``` is the entrypoint' 'TODO after the inline triple backticks' "$DUP" >> "$M45/projects/good/memory.md"
printf '%s\n' "$DUP" >> "$M45/domain/terraform.md"
IL="$(grep -n 'TODO after the inline' "$M45/projects/good/memory.md" | cut -d: -f1)"
run_lint
assert_contains "$OUT" "memory.md:$IL unresolved marker TODO" "marker after an inline-triple-backtick line fires"
assert_contains "$OUT" "duplicate line in 2 files" "duplicate after an inline-triple-backtick line fires"
rm -rf "$M45"

# --- rule 18: double-backtick spans, TODO. punctuation -----------------------
M46="$(new_sandbox)"; export MEMORY_DIR="$M46"; build_clean "$M46"
printf '%s\n' 'Mention ``TODO`` and ``a `TODO` b`` in code' 'See TODO.md and TODO.x here' '(TODO.) one' 'say "TODO." two' 'list TODO., three' 'end TODO.' >> "$M46/domain/terraform.md"
DL="$(grep -n '(TODO.) one' "$M46/domain/terraform.md" | cut -d: -f1)"
run_lint
assert_not_contains "$OUT" "terraform.md:$((DL - 2)) unresolved" "double-backtick spans do not fire"
assert_not_contains "$OUT" "terraform.md:$((DL - 1)) unresolved" "TODO.md and TODO.x do not fire"
assert_contains "$OUT" "terraform.md:$DL unresolved marker TODO" "(TODO.) fires"
assert_contains "$OUT" "terraform.md:$((DL + 1)) unresolved marker TODO" "TODO. before a quote fires"
assert_contains "$OUT" "terraform.md:$((DL + 2)) unresolved marker TODO" "TODO., fires"
assert_contains "$OUT" "terraform.md:$((DL + 3)) unresolved marker TODO" "TODO. at end of line fires"
rm -rf "$M46"

# --- rule 17: finding starts with a file:line, not a fake file ---------------
M47="$(new_sandbox)"; export MEMORY_DIR="$M47"; build_clean "$M47"
printf '%s\n' "$DUP" >> "$M47/projects/good/memory.md"
printf '%s\n' "$DUP" >> "$M47/domain/terraform.md"
run_lint
assert_contains "$OUT" "WARN:  $M47/projects/good/memory.md:" "duplicate WARN leads with the first file:line"
assert_contains "$OUT" "duplicate line in 2 files (also $M47/domain/terraform.md:" "duplicate WARN lists the other locations"
rm -rf "$M47"

# --- decision-stream status field rules (kind: initiative, ## Decision stream) ---
ds_fixture() { # ds_fixture <memdir> <legacy_through|""> : stream body on stdin
    local f="$1/initiatives/clean-initiative.md" body
    body="$(cat)"
    {
        awk -v lt="$2" 'NR > 1 && /^---$/ && !d { if (lt != "") print "legacy_through: " lt; d = 1 } { print }' "$f"
        printf '\n%s\n' "$body"
    } > "$f.t"
    mv "$f.t" "$f"
    rerender "$1"
}

# template scaffold, as /new-initiative produces it, stays lint-clean
MD0="$(new_sandbox)"; export MEMORY_DIR="$MD0"; build_clean "$MD0"
sed -e 's/^slug: <slug>$/slug: scaffolded/' -e 's/^created: YYYY-MM-DD$/created: 2026-10-18/' \
    "$SCRIPTS_DIR/../initiatives/_template.md" > "$MD0/initiatives/scaffolded.md"
run_lint
assert_not_contains "$OUT" "scaffolded.md" "template scaffold is lint-clean"
rm -rf "$MD0"

# clean template-shaped stream passes: every status, continuation lines, no legacy mark
MD1="$(new_sandbox)"; export MEMORY_DIR="$MD1"; build_clean "$MD1"
ds_fixture "$MD1" "" <<'EOF'
- D1 confirmed 2026-10-01 — shape locked
  evidence: projects/x/plans/p.md
  binds: x:schema
- D2 proposed 2026-10-02 — open question
  unconfirmed: awaiting y
- D3 rejected 2026-10-03 — never adopted
- D4 superseded 2026-10-04 — replaced
  SUPERSEDES D1
- D5 retired 2026-10-05 — withdrawn
- D5a confirmed 2026-10-05 — lettered id
  evidence: x
EOF
run_lint
assert_exit 0 "$CODE" "clean template-shaped stream exits 0"
assert_not_contains "$OUT" "decision-stream" "clean template-shaped stream has no findings"
rm -rf "$MD1"

# legacy entries lacking date/evidence/unconfirmed pass; ids above the mark are checked
MD2="$(new_sandbox)"; export MEMORY_DIR="$MD2"; build_clean "$MD2"
ds_fixture "$MD2" "D7" <<'EOF'
- D1 confirmed — no date, no evidence
- D2 proposed [2026-09-01] — bracketed, no unconfirmed
- D7a proposed — lettered id is never legacy
- D8 confirmed — above the mark
EOF
run_lint
assert_not_contains "$OUT" "decision-stream D1 " "legacy entry lacking date/evidence is exempt"
assert_not_contains "$OUT" "decision-stream D2 " "legacy bracketed date / missing unconfirmed is exempt"
assert_contains "$OUT" "decision-stream D7a has no bare YYYY-MM-DD date" "lettered id is never legacy, even at the mark"
assert_contains "$OUT" "decision-stream D8 has no bare YYYY-MM-DD date" "entry above legacy_through is checked"
rm -rf "$MD2"

# no legacy_through -> nothing is legacy
MD3="$(new_sandbox)"; export MEMORY_DIR="$MD3"; build_clean "$MD3"
ds_fixture "$MD3" "" <<'EOF'
- D1 confirmed — no date
EOF
run_lint
assert_contains "$OUT" "decision-stream D1 has no bare YYYY-MM-DD date" "without legacy_through nothing is legacy"
rm -rf "$MD3"

# rule: status outside the five-value set (applies to legacy ids too)
MD4="$(new_sandbox)"; export MEMORY_DIR="$MD4"; build_clean "$MD4"
ds_fixture "$MD4" "D1" <<'EOF'
- D1 shipped 2026-10-01 — legacy but off-set
- D2 confirmed/proposed 2026-10-01 — mixed
  evidence: x
EOF
run_lint
assert_contains "$OUT" "decision-stream D1 status 'shipped' is not one of" "off-set status warns (legacy too)"
assert_contains "$OUT" "decision-stream D2 status 'confirmed/proposed' is not one of" "mixed status warns"
rm -rf "$MD4"

# rule: missing / bracketed / parenthesised date
MD5="$(new_sandbox)"; export MEMORY_DIR="$MD5"; build_clean "$MD5"
ds_fixture "$MD5" "" <<'EOF'
- D1 rejected — no date
- D2 rejected [2026-10-01] — bracketed
- D3 rejected (2026-10-01) — parenthesised
- D4 rejected 2026-10-01 — bare
EOF
run_lint
assert_contains "$OUT" "decision-stream D1 has no bare YYYY-MM-DD date" "missing date warns"
assert_contains "$OUT" "decision-stream D2 has no bare YYYY-MM-DD date" "bracketed date counts as missing"
assert_contains "$OUT" "decision-stream D3 has no bare YYYY-MM-DD date" "parenthesised date counts as missing"
assert_not_contains "$OUT" "decision-stream D4 " "bare date passes"
rm -rf "$MD5"

# rule: confirmed needs evidence: continuation line
MD6="$(new_sandbox)"; export MEMORY_DIR="$MD6"; build_clean "$MD6"
ds_fixture "$MD6" "" <<'EOF'
- D1 confirmed 2026-10-01 — inline evidence is not a continuation line. evidence: x
- D2 confirmed 2026-10-01 — has it
  evidence: x
EOF
run_lint
assert_contains "$OUT" "decision-stream D1 is confirmed with no evidence: continuation line" "confirmed without evidence: warns"
assert_not_contains "$OUT" "decision-stream D2 " "confirmed with evidence: passes"
rm -rf "$MD6"

# rule: proposed needs unconfirmed: continuation line
MD7="$(new_sandbox)"; export MEMORY_DIR="$MD7"; build_clean "$MD7"
ds_fixture "$MD7" "" <<'EOF'
- D1 proposed 2026-10-01 — no continuation
- D2 proposed 2026-10-01 — has it
  unconfirmed: awaiting y
EOF
run_lint
assert_contains "$OUT" "decision-stream D1 is proposed with no unconfirmed: continuation line" "proposed without unconfirmed: warns"
assert_not_contains "$OUT" "decision-stream D2 " "proposed with unconfirmed: passes"
rm -rf "$MD7"

# rule: unmigrated old-shape heads -> one unmigrated WARN, not malformed
MD8="$(new_sandbox)"; export MEMORY_DIR="$MD8"; build_clean "$MD8"
ds_fixture "$MD8" "D99" <<'EOF'
- D1-proposed: old
- D2-rejected: old
- D3: old
- D4-proposed (2026-09-01): old
- D5-proposed *(raised by x)*: old
- D6 (settled 2026-08-30): old
EOF
run_lint
for d in D1 D2 D3 D4 D5 D6; do
    assert_contains "$OUT" "decision-stream $d is an unmigrated old-shape entry" "$d old shape reported as unmigrated (even under legacy_through)"
done
assert_not_contains "$OUT" "is not one of" "unmigrated heads are not reported as malformed status"
assert_not_contains "$OUT" "no bare YYYY-MM-DD" "unmigrated heads are not reported as malformed date"
rm -rf "$MD8"

# scope: only ## Decision stream, only kind: initiative
MD9="$(new_sandbox)"; export MEMORY_DIR="$MD9"; build_clean "$MD9"
cat >> "$MD9/initiatives/clean-initiative.md" <<'EOF'

## Notes

- D1 bogus — outside the decision stream
EOF
run_lint
assert_not_contains "$OUT" "decision-stream" "entries outside ## Decision stream are not checked"
sed 's/^kind: initiative$/kind: project/' "$MD9/initiatives/clean-initiative.md" > "$MD9/initiatives/clean-initiative.md.t"
mv "$MD9/initiatives/clean-initiative.md.t" "$MD9/initiatives/clean-initiative.md"
ds_fixture "$MD9" "" <<'EOF'
- D1 bogus — kind is not initiative
EOF
run_lint
assert_not_contains "$OUT" "decision-stream" "non-initiative kind is not stream-checked"
rm -rf "$MD9"

# F1/F2/F6: strict head grammar -> one malformed-head WARN per bad line
MD10="$(new_sandbox)"; export MEMORY_DIR="$MD10"; build_clean "$MD10"
TAB="$(printf '\t')"
ds_fixture "$MD10" "D99" <<EOF
- D1  proposed 2026-10-01 — double space
  unconfirmed: x
- D2${TAB}proposed 2026-10-01 — tab
  unconfirmed: x
- D3 proposed 2026-10-01 no dash
  unconfirmed: x
- D4 confirmed 2026-10-18 2026-10-01 — double date
  evidence: x
- D5 proposed 2026-13-45 — impossible date
  unconfirmed: x
- Dx proposed 2026-10-01 — bad id
- D6
- D7-confirmed: x
- D8 proposed 2026-10-01 — fine
  unconfirmed: x
- D9 confirmed — legacy no date but no dash follows
- D10 proposed 2026-10-01 — d
EOF
run_lint
for h in "- D1  proposed" "- D2${TAB}proposed" "- D3 proposed 2026-10-01 no dash" "- D4 confirmed 2026-10-18 2026-10-01" "- D5 proposed 2026-13-45" "- Dx proposed" "- D6" "- D7-confirmed:"; do
    assert_contains "$OUT" "decision-stream malformed head \`$h" "malformed head warns: $h"
done
assert_not_contains "$OUT" "malformed head \`- D8" "valid head is not malformed"
assert_not_contains "$OUT" "malformed head \`- D9" "legacy head may omit the date"
assert_not_contains "$OUT" "decision-stream D7 is an unmigrated" "D7-confirmed: is malformed, not unmigrated"
rm -rf "$MD10"

# F6: CRLF stripped; heading matched case-insensitively
MD11="$(new_sandbox)"; export MEMORY_DIR="$MD11"; build_clean "$MD11"
ds_fixture "$MD11" "" <<'EOF'
- D1 rejected 2026-10-01 — crlf
EOF
sed -e 's/^## Decision stream$/## Decision Stream/' -e 's/$/\r/' "$MD11/initiatives/clean-initiative.md" > "$MD11/initiatives/clean-initiative.md.t"
mv "$MD11/initiatives/clean-initiative.md.t" "$MD11/initiatives/clean-initiative.md"
run_lint
assert_not_contains "$OUT" "decision-stream" "CRLF file with mixed-case heading and a valid entry is clean"
printf -- '- D2 bogus 2026-10-01 — bad\r\n' >> "$MD11/initiatives/clean-initiative.md"
run_lint
assert_contains "$OUT" "decision-stream D2 status 'bogus' is not one of" "mixed-case heading is still scanned"
rm -rf "$MD11"

# F3/F11: continuation lines end at a blank line; fenced blocks are skipped
MD12="$(new_sandbox)"; export MEMORY_DIR="$MD12"; build_clean "$MD12"
ds_fixture "$MD12" "" <<'EOF'
- D6 confirmed 2026-10-01 — x

  evidence: after a blank line does not count
- D8 confirmed 2026-10-01 — y
  ```
  evidence: inside a fence does not count
  ```
- D9 confirmed 2026-10-01 — z
  evidence: x

```
- D20 bogus in fence
## Not a heading
```

- D21 bogus 2026-10-01 — after the fence is still scanned
EOF
run_lint
assert_contains "$OUT" "decision-stream D6 is confirmed with no evidence:" "evidence after a blank line does not count"
assert_contains "$OUT" "decision-stream D8 is confirmed with no evidence:" "evidence inside a fence does not count"
assert_not_contains "$OUT" "decision-stream D9 " "evidence directly under the head counts"
assert_not_contains "$OUT" "D20" "entries inside a fence are skipped"
assert_contains "$OUT" "decision-stream D21 status 'bogus'" "a ## inside a fence does not end the stream"
rm -rf "$MD12"

# F4: a bad entry in a section after the stream is not checked (stream must end)
MD13="$(new_sandbox)"; export MEMORY_DIR="$MD13"; build_clean "$MD13"
ds_fixture "$MD13" "" <<'EOF'
- D1 rejected 2026-10-01 — ok
EOF
printf '\n## Closure\n\n- D2 bogus status — after the stream\n- Dx junk\n' >> "$MD13/initiatives/clean-initiative.md"
run_lint
assert_not_contains "$OUT" "decision-stream" "bad - D lines in a section after the stream are not checked"
rm -rf "$MD13"

# column-0 line ends a continuation: evidence after it does not attach
MDC="$(new_sandbox)"; export MEMORY_DIR="$MDC"; build_clean "$MDC"
ds_fixture "$MDC" "" <<'EOF'
- D40 confirmed 2026-10-01 — x
Some column-0 prose
  evidence: y
EOF
run_lint
assert_contains "$OUT" "decision-stream D40 is confirmed with no evidence:" "a column-0 line ends the continuation"
rm -rf "$MDC"

# unclosed fence: one WARN, never silent (in stream, indented in continuation, before stream)
MDU="$(new_sandbox)"; export MEMORY_DIR="$MDU"; build_clean "$MDU"
ds_fixture "$MDU" "" <<'EOF'
- D1 confirmed 2026-10-01 — a
  evidence: x
```
- D2 bogus 2026-10-01 — swallowed
EOF
run_lint
assert_contains "$OUT" "decision-stream unclosed code fence" "unclosed fence in the stream warns"
rm -rf "$MDU"
MDU="$(new_sandbox)"; export MEMORY_DIR="$MDU"; build_clean "$MDU"
ds_fixture "$MDU" "" <<'EOF'
- D1 confirmed 2026-10-01 — a
  evidence: x
  ```bash
- D2 bogus 2026-10-01 — swallowed
EOF
run_lint
assert_contains "$OUT" "decision-stream unclosed code fence" "unclosed indented fence in a continuation warns"
rm -rf "$MDU"
MDU="$(new_sandbox)"; export MEMORY_DIR="$MDU"; build_clean "$MDU"
f="$MDU/initiatives/clean-initiative.md"
awk 'NR > 1 && /^---$/ && !d { print; print "```"; d = 1; next } { print }' "$f" > "$f.t" && mv "$f.t" "$f"
printf '\n## Decision stream\n\n- D1 bogus 2026-10-01 — x\n' >> "$f"
run_lint
assert_contains "$OUT" "decision-stream unclosed code fence" "unclosed fence before the stream heading warns"
rm -rf "$MDU"

# inline triple backticks mid-line are not a fence
MDI="$(new_sandbox)"; export MEMORY_DIR="$MDI"; build_clean "$MDI"
ds_fixture "$MDI" "" <<'EOF'
- D1 confirmed 2026-10-01 — a
  ```x``` is the flag
  evidence: y
- D2 bogus 2026-10-01 — after
EOF
run_lint
assert_not_contains "$OUT" "decision-stream D1 " "a line with closed inline backticks is not a fence"
assert_contains "$OUT" "decision-stream D2 status 'bogus'" "entries after an inline-backtick line are still checked"
rm -rf "$MDI"

# F5: legacy_through that is not D<n> -> one WARN naming the field, nothing legacy
MD14="$(new_sandbox)"; export MEMORY_DIR="$MD14"; build_clean "$MD14"
ds_fixture "$MD14" '"D5"' <<'EOF'
- D1 confirmed — old
EOF
run_lint
assert_contains "$OUT" "legacy_through '\"D5\"' is not D<n>" "quoted legacy_through warns naming the field"
assert_contains "$OUT" "decision-stream D1 has no bare YYYY-MM-DD date" "bad legacy_through fails closed"
rm -rf "$MD14"
MD15="$(new_sandbox)"; export MEMORY_DIR="$MD15"; build_clean "$MD15"
ds_fixture "$MD15" '5' <<'EOF'
- D1 confirmed — old
EOF
run_lint
assert_contains "$OUT" "legacy_through '5' is not D<n>" "bare-number legacy_through warns"
rm -rf "$MD15"

# duplicate ids on entry heads: allowed only when all copies but one are superseded
MDD="$(new_sandbox)"; export MEMORY_DIR="$MDD"; build_clean "$MDD"
ds_fixture "$MDD" "" <<'EOF'
- D6 confirmed 2026-10-01 — a
  evidence: x
- D6 rejected 2026-10-01 — b
- D7 confirmed 2026-10-01 — c
  evidence: x
- D7 superseded 2026-10-01 — d
- D8 superseded 2026-10-01 — e
- D8 superseded 2026-10-01 — f
- D8 confirmed 2026-10-01 — g
  evidence: x
- D9 confirmed 2026-10-01 — h
  evidence: x
- D9a confirmed 2026-10-01 — i
  evidence: x
- D10 confirmed 2026-10-01 — j
  evidence: x
```
- D10 rejected 2026-10-01 — fenced
```
EOF
run_lint
assert_contains "$OUT" "decision-stream D6 appears on more than one entry head" "duplicate non-superseded ids warn"
assert_eq "1" "$(printf '%s\n' "$OUT" | grep -c 'appears on more than one entry head')" "one WARN per duplicated id, none for the allowed cases"
assert_not_contains "$OUT" "decision-stream D7 appears" "confirmed + superseded copy is clean"
assert_not_contains "$OUT" "decision-stream D8 appears" "two superseded + one confirmed is clean"
assert_not_contains "$OUT" "decision-stream D9 appears" "D9 and D9a are distinct ids"
assert_not_contains "$OUT" "decision-stream D10 appears" "duplicate inside a fence is skipped"
rm -rf "$MDD"

# C1: dates must be real calendar days (month lengths, leap years)
MDV="$(new_sandbox)"; export MEMORY_DIR="$MDV"; build_clean "$MDV"
ds_fixture "$MDV" "" <<'EOF'
- D1 proposed 2026-02-31 — feb 31
  unconfirmed: x
- D2 proposed 2026-02-29 — non-leap
  unconfirmed: x
- D3 proposed 2028-02-29 — leap
  unconfirmed: x
- D4 proposed 2026-04-31 — april 31
  unconfirmed: x
- D5 proposed 2026-13-01 — month 13
  unconfirmed: x
- D6 proposed 2026-00-10 — month 0
  unconfirmed: x
- D7 proposed 1900-02-29 — century non-leap
  unconfirmed: x
- D8 proposed 2000-02-29 — 400-year leap
  unconfirmed: x
- D9 proposed 2026-12-31 — last day
  unconfirmed: x
- D10 proposed 2026-06-00 — day 0
  unconfirmed: x
EOF
run_lint
for h in "D1 proposed 2026-02-31" "D2 proposed 2026-02-29" "D4 proposed 2026-04-31" "D5 proposed 2026-13-01" "D6 proposed 2026-00-10" "D7 proposed 1900-02-29" "D10 proposed 2026-06-00"; do
    assert_contains "$OUT" "decision-stream malformed head \`- $h" "impossible date is a malformed head: $h"
done
assert_eq "7" "$(printf '%s\n' "$OUT" | grep -c 'decision-stream malformed head')" "only the impossible dates are malformed"
assert_not_contains "$OUT" "decision-stream D3 " "2028-02-29 is a valid date"
assert_not_contains "$OUT" "decision-stream D8 " "2000-02-29 is a valid date"
assert_not_contains "$OUT" "decision-stream D9 " "2026-12-31 is a valid date"
rm -rf "$MDV"

# C2: fences — tilde, longer than three, closed only by the same char at >= the opening length
MDF="$(new_sandbox)"; export MEMORY_DIR="$MDF"; build_clean "$MDF"
ds_fixture "$MDF" "" <<'EOF'
~~~markdown
- D1-proposed: tilde example
## Not a heading
~~~
- D2 bogus 2026-10-01 — after tilde fence
````markdown
```
- D3-proposed: nested triple fence is body
```
- D4-proposed: still inside the four-backtick fence
````
- D5 bogus 2026-10-01 — after four-backtick fence
~~~~
```
- D6-proposed: backticks do not close a tilde fence
~~~
- D7-proposed: shorter tilde run does not close
~~~~~
- D8 bogus 2026-10-01 — after long tilde fence
```js
- D9-proposed: closer with info string is body
```js
- D10-proposed: still inside
```
- D11 bogus 2026-10-01 — after backtick fence
~~~
```
- D12-proposed: a backtick line does not close an equal-length tilde fence
~~~
```
~~~
- D13-proposed: a tilde line does not close an equal-length backtick fence
```
- D14 bogus 2026-10-01 — after the mixed-kind fences
EOF
run_lint
assert_contains "$OUT" "decision-stream D2 status 'bogus'" "entry after a tilde fence is checked (## inside the fence did not end the stream)"
assert_contains "$OUT" "decision-stream D5 status 'bogus'" "entry after a four-backtick fence is checked"
assert_contains "$OUT" "decision-stream D8 status 'bogus'" "entry after a tilde fence not closed by backticks or a shorter run is checked"
assert_contains "$OUT" "decision-stream D11 status 'bogus'" "a closer with an info string does not close; a bare one does"
assert_contains "$OUT" "decision-stream D14 status 'bogus'" "equal-length fences of the other kind do not close"
for d in D1 D3 D4 D6 D7 D9 D10 D12 D13; do
    assert_not_contains "$OUT" "decision-stream $d " "fenced $d is not parsed"
done
assert_not_contains "$OUT" "unclosed code fence" "all fences closed"
rm -rf "$MDF"

# C3: legacy_through present but empty -> one WARN; absent -> none
MDE="$(new_sandbox)"; export MEMORY_DIR="$MDE"; build_clean "$MDE"
ds_fixture "$MDE" "" <<'EOF'
- D1 proposed 2026-10-01 — a
  unconfirmed: x
EOF
f="$MDE/initiatives/clean-initiative.md"
run_lint
assert_not_contains "$OUT" "legacy_through" "absent legacy_through is silent"
awk 'NR > 1 && /^---$/ && !d { print "legacy_through:"; d = 1 } { print }' "$f" > "$f.t" && mv "$f.t" "$f"
run_lint
assert_contains "$OUT" "legacy_through '' is not D<n>" "empty legacy_through warns naming the field"
assert_eq "1" "$(printf '%s\n' "$OUT" | grep -c 'legacy_through')" "exactly one legacy_through WARN"
rm -rf "$MDE"

# H3: a path with a literal backslash-n reaches the report unchanged
MDB="$(new_sandbox)"; export MEMORY_DIR="$MDB"; build_clean "$MDB"
ds_fixture "$MDB" "" <<'EOF'
- D1 bogus 2026-10-01 — x
EOF
cp "$MDB/initiatives/clean-initiative.md" "$MDB/initiatives"/'back\name.md'
run_lint
assert_contains "$OUT" "$MDB/initiatives/"'back\name.md decision-stream D1 status '"'bogus'" "backslash-n in a filename is reported literally"
rm -rf "$MDB"

# --- rule 20: plan contract (one sandbox, one lint run, per-plan check letters) ---
# Every plan below is the clean base with exactly one defect; each plan's set of
# (letter) tags in the plan-contract: lines must equal its expected set.
MP="$(new_sandbox)"; export MEMORY_DIR="$MP"; build_clean "$MP"
PD="$MP/projects/good/plans"
pc_base() { # pc_base <status> <created-line>
    cat <<EOF
---
plan: x
status: $1
$2
task_ref: none
---
# x

## Goal
**Before:** old
**After:** new

## Non-goals
- none

## Success criteria
- R1 [acceptance] a thing works
- R2 [parity] same output vs \`origin/main\`

## Design
d

## Decisions (locked)
- d

## Phases

### Phase 1 — One
**Files touched:** \`a.sh\`, \`b.sh\` (new)
**Risk:** low
**Depends:** none
**Verify:** R1, R2 — it passes

## Risks / open questions
- none
EOF
}
pc_mk() { # pc_mk <name> <sed-script> [status] [created-line]
    pc_base "${3:-in_progress}" "${4-created: 2026-11-08}" | sed -E "$2" > "$PD/$1.md"
}
pc_mk clean 's/^$/&/'
pc_mk a '/^- R[12] /d'
pc_mk b 's/^- R1 \[acceptance\]/- R1/'
pc_mk c 's/^## Risks/### Phase 2 — Two\n**Files touched:** `c.sh`\n**Risk:** low\n**Depends:** Phase 1\n**Verify:** R9 — x\n\n&/'
pc_mk d 's/^\*\*Verify:\*\* R1, R2/**Verify:** R1/'
pc_mk e '/^\*\*Risk:\*\* low/d'
pc_mk f '/^## Non-goals/,/^- none/d'
pc_mk g 's/ vs `origin\/main`//'
pc_mk g2 's/ vs `origin\/main`/ baseline `plans\/x.baseline\/out.txt`/'
pc_mk g3 's/ vs `origin\/main`/ baseline `plans\/x.baseline\/out.txt` vs `origin\/main`/'
pc_mk h 's/^\*\*Risk:\*\* low/**Risk:** high/'
pc_mk i '/^\*\*Before:\*\*/d'
pc_mk j 's/^$/&/' in_progress ''
pc_mk jbad 's/^$/&/' in_progress 'created: 11/08/2026'
pc_mk draftf '/^## Non-goals/,/^- none/d' draft
pc_mk pre '/^## Non-goals/,/^- none/d;/^\*\*Risk:\*\*/d;/^- R/d' in_progress 'created: 2026-11-07'
pc_mk finished '/^## Non-goals/,/^- none/d' 'done'
pc_mk baseok 's/ vs `origin\/main`/ baseline `plans\/x.baseline\/out.txt`/;s/^## Risks/### Phase 2 — Baseline\n**Files touched:** `plans\/x.baseline\/` (new)\n**Risk:** low\n**Depends:** Phase 1\n**Verify:** R1 — x\n\n&/'
# fenced field lines, a #### sub-heading and a non-phase ### are not parsed as phase fields
pc_mk fenced 's/^## Risks/```\n### Phase 7 — Fake\n**Files touched:** junk\n```\n#### Detail\n### Checkpoint\n**Risk:** nonsense\n\n&/'
# (e) sub-checks: Verify count (none / two), Files touched shape, Depends shape
pc_mk enov '/^\*\*Verify:\*\*/d'
pc_mk etwo 's/^\*\*Verify:\*\*.*/&\n&/'
pc_mk efile 's/^\*\*Files touched:\*\*.*/**Files touched:** junk/'
pc_mk edep 's/^\*\*Depends:\*\*.*/**Depends:** soon/'
# (e) near-miss phase headings (hyphen, colon, en dash) and phase fields outside any ### section
pc_mk ehead 's/^## Risks/### Phase 2 - X\n### Phase 3: X\n### Phase 4 – X\n\n&/'
pc_mk eout 's/^## Phases/**Verify:** R1 — x\n&/;s/^## Design/&\n**Risk:** low/'
# (b) malformed criterion lines
pc_mk bmal 's/^- R2 /- R3: x\n- **R4** [acceptance] x\n- R5[acceptance] x\n&/'
# (e) a second Files touched line in one phase; a non-digit phase heading
pc_mk eft2 's/^\*\*Files touched:\*\*.*/&\n**Files touched:** `z.sh`/'
pc_mk ephase 's/^## Risks/### Phase Two — X\n\n&/'
# (d) a Verify under ### Checkpoint does not satisfy (d): R2 is cited only there
pc_mk dchk 's/^\*\*Verify:\*\* R1, R2/**Verify:** R1/;s/^## Risks/### Checkpoint\n**Verify:** R2 — x\n\n&/'
# shared fence parser: bad phase fields inside every fence style stay inert
# (test_check_plan_drift.sh holds the same styles and requires drift not to see them)
PF_BAD='**Files touched:** junk
**Risk:** nonsense
**Depends:** soon
**Verify:** R9 — x
### Phase 9 - bad'
{
    printf '%s\n' '```' "$PF_BAD" '```' ''
    printf '%s\n' '   ```' "$PF_BAD" '   ```' ''
    printf '%s\n' '```bash title="x"' "$PF_BAD" '```' ''
    printf '%s\n' '```inline`span```' 'text' ''
    printf '%s\n' '```' "$PF_BAD" '```' ''
    printf '%s\n' '````' '~~~' "$PF_BAD" '~~~' "$PF_BAD" '````' ''
    printf '%s\n' '~~~' '```' "$PF_BAD" '```' "$PF_BAD" '~~~' ''
    printf '%s\n' '```' "$PF_BAD" '`````' ''
} > "$MP/fx.lf"
sed 's/$/\r/' "$MP/fx.lf" > "$MP/fx.crlf"
pc_base in_progress 'created: 2026-11-08' | sed "/^\*\*Verify:\*\*/r $MP/fx.lf" > "$PD/fencelf.md"
pc_base in_progress 'created: 2026-11-08' | sed "/^\*\*Verify:\*\*/r $MP/fx.crlf" > "$PD/fencecrlf.md"
printf '# plain\n' > "$PD/legacy.md"
run_lint
pc_letters() { # pc_letters <name> -> sorted unique letters, no separators
    printf '%s\n' "$OUT" | grep -F "plan-contract: $PD/$1.md (" \
        | sed -E 's/^plan-contract: [^ ]+ \(([a-j])\).*/\1/' | sort -u | tr -d '\n'
}
assert_eq "1" "$CODE" "rule 20 dirty sandbox exits 1"
for pair in a:ac b:b c:c d:d e:e f:f g:g g2:g g3:g h:h i:i j:j jbad:j draftf:f enov:de etwo:e efile:e edep:e ehead:e eout:e bmal:b eft2:e ephase:e dchk:d; do
    assert_eq "${pair#*:}" "$(pc_letters "${pair%%:*}")" "rule 20: plan ${pair%%:*} warns exactly ${pair#*:}"
done
assert_eq "3" "$(printf '%s\n' "$OUT" | grep -F "plan-contract: $PD/ehead.md (e)" | grep -cF 'not a phase heading per the Grammar')" "rule 20: three near-miss phase headings each named"
assert_eq "2" "$(printf '%s\n' "$OUT" | grep -F "plan-contract: $PD/eout.md (e)" | grep -cF 'outside any ### Phase section')" "rule 20: two phase fields outside any phase named"
assert_eq "1" "$(printf '%s\n' "$OUT" | grep -F "plan-contract: $PD/eft2.md (e)" | grep -cF '2 **Files touched:** lines')" "rule 20: duplicate Files touched named"
assert_eq "1" "$(printf '%s\n' "$OUT" | grep -F "plan-contract: $PD/ephase.md (e)" | grep -cF '### Phase Two')" "rule 20: non-digit phase heading named"
assert_eq "1" "$(printf '%s\n' "$OUT" | grep -F "plan-contract: $PD/dchk.md (d)" | grep -cF 'R2 is cited by no')" "rule 20: a Verify under ### Checkpoint does not cite R2"
assert_eq "3" "$(printf '%s\n' "$OUT" | grep -F "plan-contract: $PD/bmal.md (b)" | grep -cF 'malformed criterion line')" "rule 20: three malformed criterion lines named"
for n in clean pre finished baseok fenced fencelf fencecrlf legacy; do
    assert_eq "" "$(pc_letters "$n")" "rule 20: plan $n is silent"
done
assert_eq "0" "$(printf '%s\n' "$OUT" | grep -F 'plan-contract:' | grep -vc '^plan-contract: ')" "every plan-contract finding line starts with the prefix"
rm -rf "$MP"

# --- R6: an open Target whose only unsatisfied edges are `not found` is not told to block ---
MNF="$(new_sandbox)"; export MEMORY_DIR="$MNF"; build_clean "$MNF"
ins_targets "$MNF/initiatives/clean-initiative.md" <<'EOF'

### good/only-missing
- execution_mode: interactive
- task: 70000000-0000-4000-8000-000000000001
- depends_on: good/nope
- status: open · next: exec — build · blocked_by: none

### good/missing-and-open
- execution_mode: interactive
- task: 70000000-0000-4000-8000-000000000002
- depends_on: good/nope, good/open-dep
- status: open · next: exec — build · blocked_by: none

### good/open-dep
- execution_mode: interactive
- task: 70000000-0000-4000-8000-000000000003
- depends_on: none
- status: open · next: exec — build · blocked_by: none
EOF
rerender "$MNF"
run_lint
assert_contains "$OUT" "good/only-missing' depends_on unresolved Target id 'good/nope'" "only-not-found: the unresolved depends_on WARN is present"
assert_not_contains "$OUT" "good/only-missing: status open but" "only-not-found: no set-status-blocked WARN"
assert_contains "$OUT" "good/missing-and-open: status open but depends_on is unsatisfied" "mixed not-found and open edge is flagged"
rm -rf "$MNF"

# === R6: a `status: open` Target whose depends_on the status script reports unsatisfied ===
MD="$(new_sandbox)"; MDR="$(new_sandbox)"; export MEMORY_DIR="$MD" AI_MEMORY_PROJECTS_ROOT="$MDR"
build_clean "$MD"
mkdir -p "$MDR/good-co/.agents"; printf 'good\n' > "$MDR/good-co/.agents/memory-project"
sed 's/^summary: A good project$/summary: A good project\nrepo_path: good-co/' "$MD/projects/good/memory.md" > "$MD/projects/good/memory.md.t"
mv "$MD/projects/good/memory.md.t" "$MD/projects/good/memory.md"
printf '%s\n' '---' 'plan: adw-done' 'status: done' 'task_ref: 60000000-0000-4000-8000-0000000000d1' '---' > "$MD/projects/good/plans/adw-done.md"
printf '%s\n' '---' 'plan: adw-wip' 'status: in_progress' 'task_ref: 60000000-0000-4000-8000-0000000000d2' '---' > "$MD/projects/good/plans/adw-wip.md"
cat > "$MD/initiatives/dep-warn.md" <<'EOF'
---
kind: initiative
slug: dep-warn
status: active
created: 2026-11-17
---

# Dep warn

## Targets

### good/unfinished
- execution_mode: interactive
- task: 60000000-0000-4000-8000-000000000001
- status: open · next: exec — build · blocked_by: none

### good/flag-open
- execution_mode: interactive
- task: 60000000-0000-4000-8000-000000000002
- depends_on: good/unfinished
- status: open · next: exec — build · blocked_by: none

### good/abandoned
- execution_mode: interactive
- status: closed

### good/flag-closed
- execution_mode: interactive
- task: 60000000-0000-4000-8000-000000000003
- depends_on: good/abandoned
- status: open · next: exec — build · blocked_by: none

### good/finished
- execution_mode: interactive
- status: done

### good/ok-done
- execution_mode: interactive
- task: 60000000-0000-4000-8000-000000000004
- depends_on: good/finished
- status: open · next: exec — build · blocked_by: none

### good/ok-closed-row
- execution_mode: interactive
- task: 60000000-0000-4000-8000-000000000005
- depends_on: good/old
- status: open · next: exec — build · blocked_by: none

### good/adw-done
- execution_mode: software_adw
- task: 60000000-0000-4000-8000-0000000000d1
- stages: plan -> implement
- depends_on: none

### good/ok-adw-complete
- execution_mode: interactive
- task: 60000000-0000-4000-8000-000000000006
- depends_on: good/adw-done
- status: open · next: exec — build · blocked_by: none

### good/adw-wip
- execution_mode: software_adw
- task: 60000000-0000-4000-8000-0000000000d2
- stages: plan -> implement
- depends_on: none

### good/ok-stage-met
- execution_mode: interactive
- task: 60000000-0000-4000-8000-000000000007
- depends_on: good/adw-wip (stage: plan)
- status: open · next: exec — build · blocked_by: none

### good/already-blocked
- execution_mode: interactive
- task: 60000000-0000-4000-8000-000000000008
- depends_on: good/unfinished
- status: blocked · next: exec — build · blocked_by: good/unfinished

### Closed

| id | closed | jira | outcome |
|---|---|---|---|
| good/old | 2026-10-01 | ABC-1 | shipped |

## Decision stream
EOF
rerender "$MD" dep-warn
MEMORY_DIR="$MD" bash "$SCRIPTS_DIR/regenerate-index.sh" >/dev/null
run_lint
DW="$MD/initiatives/dep-warn.md"
assert_contains "$OUT" "WARN:  $DW good/flag-open: status open but depends_on is unsatisfied (good/unfinished (at open)) — set status: blocked" "open Target with an unfinished dependency is flagged"
assert_contains "$OUT" "WARN:  $DW good/flag-closed: status open but depends_on is unsatisfied (good/abandoned (at closed)) — set status: blocked" "open Target depending on a closed Target is flagged"
assert_eq "2" "$(printf '%s\n' "$OUT" | grep -c 'status open but')" "only the two unsatisfied open Targets are flagged"
for ok in good/ok-done good/ok-closed-row good/ok-adw-complete good/ok-stage-met good/already-blocked good/unfinished; do
    assert_not_contains "$OUT" "$DW $ok: status open but" "$ok is not flagged"
done
rm -rf "$MD" "$MDR"; unset AI_MEMORY_PROJECTS_ROOT

if [ -x /bin/bash ]; then
    set +e; /bin/bash -n "$SCRIPTS_DIR/lint-memory.sh" 2>/dev/null; rc=$?; set -e
    assert_exit 0 "$rc" "lint-memory.sh parses under /bin/bash (macOS 3.2)"
fi

finish
