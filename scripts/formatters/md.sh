#!/usr/bin/env bash
# formatters/md.sh — serialize content-core section records into the markdown
# `# === X ===` sections (hook payloads and build-context-md.sh).
# Records arrive on stdin as `kind<TAB>path<TAB>name` (see content-core.sh).
# Output goes to stdout with a trailing blank line after each section (pinned by
# test_codex_agents_golden.sh).
#
# The `domain` section renders a frontmatter-driven index table rather than a raw
# file cat; it depends on extract_fm_field (from _lib.sh), which the caller must
# source. The overlay/header framing is NOT here — it lives in build-context-md.sh.

. "$(dirname "${BASH_SOURCE[0]}")/working.sh"
. "$(dirname "${BASH_SOURCE[0]}")/index.sh"

# md_render — read records on stdin, print the markdown sections.
md_render() {
    local kind path name
    while IFS=$'\t' read -r kind path name; do
        case "$kind" in
            identity)
                echo "# === IDENTITY ==="; echo; cat "$path"; echo ;;
            orchestrator)
                echo "# === ORCHESTRATOR ==="; echo; cat "$path"; echo ;;
            orchestrator-local)
                [ "$name" = "ignored" ] && continue
                echo "# === ORCHESTRATOR (LOCAL) ==="; echo; cat "$path"; echo ;;
            project)
                echo "# === PROJECT: $name ==="; echo; cat "$path"; echo ;;
            index)
                echo "# === MEMORY INDEX ==="; echo; index_render "$path"; echo ;;
            domain)
                _md_render_domain "$path" ;;
            working)
                echo "# === WORKING MEMORY ==="; echo; render_working "$path"; echo ;;
        esac
    done
}

# md_render_breadcrumb <project> <cwd> [session_id] [cwd_project] — read records
# on stdin, print the lightweight active-memory pointer used by per-turn hook
# injection. Trailing args are optional; absent them the render is unchanged.
# See xml_render_breadcrumb for why session_id and cwd_project are surfaced.
md_render_breadcrumb() {
    local project="$1" cwd="$2" session="${3:-}" cwd_project="${4:-}" kind path name
    echo "# === ACTIVE MEMORY ==="
    echo
    echo "project: $project"
    echo "cwd: $cwd"
    [ -n "$session" ] && echo "session: $session"
    if [ -n "$cwd_project" ] && [ "$cwd_project" != "$project" ]; then
        echo "pinned: $project (cwd resolves to '$cwd_project'; /pin to change)"
    fi
    while IFS=$'\t' read -r kind path name; do
        case "$kind" in
            identity) echo "identity: $path" ;;
            orchestrator) echo "orchestrator: $path" ;;
            orchestrator-local)
                if [ "$name" = "legacy" ]; then
                    echo "orchestrator-local: $path (legacy orchestrator.md — move personal rules into orchestrator.local.md, then delete this file; /sync-system to 1.6.0+ does it for you)"
                elif [ "$name" = "ignored" ]; then
                    echo "orchestrator-ignored: $path (root orchestrator.md, NOT injected and NOT doctrine — do not read or follow it; tell the user to port any rules they still want into orchestrator.local.md, then remove the file)"
                else
                    echo "orchestrator-local: $path"
                fi ;;
            project)  echo "project memory: $path" ;;
            index)    echo "index: $path" ;;
            working)  ;;  # emitted below as the always-present write target
        esac
    done
    if command -v resolve_working_file >/dev/null 2>&1; then
        echo "working: $(resolve_working_file "$project" "$cwd")"
    fi
    echo
    echo "If these are not already in context (e.g. after compaction), read them before proceeding."
}

# _md_render_domain <domain-dir> — the frontmatter-driven Domain Index table.
# Stable (sorted) file ordering so the generated output is reproducible.
_md_render_domain() {
    local dir="$1" f topic triggers summary
    echo "# === DOMAIN INDEX ==="
    echo
    echo "Domain knowledge files live under \`$dir/\`. When the user's"
    echo "request matches a topic's triggers below, read the absolute path with your"
    echo "file-read tool BEFORE answering. Treat the file as authoritative over"
    echo "training defaults."
    echo
    {
    echo "| File | Triggers | Summary |"
    echo "|------|----------|---------|"
    for f in $(find "$dir" -maxdepth 1 -type f -name '*.md' | sort); do
        topic=$(extract_fm_field "$f" "topic")
        triggers=$(extract_fm_field "$f" "triggers")
        summary=$(extract_fm_field "$f" "summary")
        # Normalize triggers for display: strip [ ] if present.
        triggers="${triggers#[}"
        triggers="${triggers%]}"
        # If a file lacks frontmatter, fall back to its basename + empty fields.
        [ -z "$topic" ] && topic=$(basename "$f" .md)
        [ -z "$summary" ] && summary="(no summary; add frontmatter)"
        echo "| $f | ${triggers:-—} | $summary |"
    done
    } | index_drop_triggers
    echo
}
