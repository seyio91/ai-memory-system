#!/usr/bin/env bash
# lint-memory.sh: clean tree exits 0; missing frontmatter -> ERROR exit 1;
# missing required section -> WARN exit 1; _template excluded.

run_lint() { # -> sets OUT, CODE
    set +e
    OUT=$(bash "$SCRIPTS_DIR/lint-memory.sh" 2>&1); CODE=$?
    set -e
}

build_clean() { # build_clean <memdir> : a fully valid tree + regenerated index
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

