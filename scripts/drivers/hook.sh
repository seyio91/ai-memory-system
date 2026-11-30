#!/usr/bin/env bash
# drivers/hook.sh — install driver for the `hook` archetype (in-band, live
# per-prompt injection). Two registration styles, chosen by the manifest:
#   - hooks_dir/settings_json (Claude): install runtime assets and merge hook
#                 entries into the harness's native settings JSON.
#   - hooks_json (Antigravity): register a namespaced PreInvocation entry that runs
#                 hook_script into the harness's JSON hooks file.
# Codex is a sanctioned hybrid: file archetype plus the same native hooks schema
# registration branch called directly by install.sh after the file driver.
# Sourced by install.sh, which provides HARNESS, HARNESS_DIR, MANIFEST, MEMORY_DIR
# and the helpers step/info/link plus manifest_get. Exposes driver_install +
# driver_notes.

# driver_install — dispatch on which registration style the manifest declares.
driver_install() {
    local hooks_dir hooks_json copilot_hooks_json settings_json statusline sl_settings
    hooks_dir="$(manifest_get "$MANIFEST" hooks_dir)"
    hooks_json="$(manifest_get "$MANIFEST" hooks_json)"
    copilot_hooks_json="$(manifest_get "$MANIFEST" copilot_hooks_json)"
    settings_json="$(manifest_get "$MANIFEST" settings_json)"
    statusline="$(manifest_get "$MANIFEST" statusline)"

    if [ -n "$statusline" ]; then
        _hook_link_statusline "$statusline"
    fi

    if [ -n "$hooks_dir" ]; then
        _hook_install_scripts "$hooks_dir"
        if [ -z "$settings_json" ]; then
            settings_json="${hooks_dir%/hooks}/settings.json"
        fi
        _hook_register_native_json "$settings_json"
    elif [ -n "$hooks_json" ]; then
        _hook_register_json "$hooks_json"
    elif [ -n "$copilot_hooks_json" ]; then
        _hook_register_copilot_json "$copilot_hooks_json"
    elif [ -n "$(manifest_get "$MANIFEST" plugins_dir)" ]; then
        _hook_register_plugin
    else
        info "hook archetype but no supported hook target in manifest — nothing wired"
    fi

    # Optional statusline registered into a JSON settings file (Antigravity —
    # ~/.gemini/antigravity-cli/settings.json → "statusLine"). Distinct from the
    # hooks.json above and from Claude's symlinked statusline (hooks_dir style).
    sl_settings="$(manifest_get "$MANIFEST" statusline_settings)"
    if [ -n "$sl_settings" ]; then
        _hook_register_statusline "$sl_settings"
    fi
}

# _hook_register_plugin — plugin style (opencode): symlink plugin_file into
# plugins_dir (the harness auto-loads that dir; no config edit) and symlink every
# harnesses/<h>/agents/*.md into agents_dir. Idempotent via link(). The plugin, not
# this driver, runs the hook and guard scripts (paths hard-coded), so nothing is written
# to a hooks.json. Never edits a shell rc: the skills-switch export is only printed.
# Also called directly by install.sh for file-archetype harnesses (like Codex's
# native-hooks branch).
_hook_register_plugin() {
    local plugins_dir plugin_file agents_dir f
    plugins_dir="$(manifest_get "$MANIFEST" plugins_dir)"
    plugin_file="$(manifest_get "$MANIFEST" plugin_file)"
    agents_dir="$(manifest_get "$MANIFEST" agents_dir)"
    plugin_file="${plugin_file//\$MEMORY_DIR/$MEMORY_DIR}"

    if [ -n "$plugins_dir" ] && [ -n "$plugin_file" ]; then
        step "Plugin -> $plugins_dir"
        if [ -f "$plugin_file" ]; then
            mkdir -p "$plugins_dir"
            link "$plugin_file" "$plugins_dir/$(basename "$plugin_file")"
        else
            info "WARN: plugin_file $plugin_file does not exist — plugin not linked"
        fi
    fi

    if [ -n "$agents_dir" ] && [ -d "$HARNESS_DIR/agents" ]; then
        step "Harness agents -> $agents_dir"
        mkdir -p "$agents_dir"
        for f in "$HARNESS_DIR"/agents/*.md; do
            [ -e "$f" ] || continue
            link "$f" "$agents_dir/$(basename "$f")"
        done
    fi

    step "Skills double-listing switch (printed, not applied)"
    info "export OPENCODE_DISABLE_CLAUDE_CODE_SKILLS=1"
    info "  (add to your shell rc: otherwise skills listed in both ~/.claude/skills and ~/.agents/skills show twice)"
    info "Restart any running opencode service (opencode service restart) or quit the TUI so the plugin loads."
}

# _hook_ts — timestamp for .bak-<ts> names. install.sh exports TS; fall back so the
# driver stays usable (and testable) standalone.
_hook_ts() { printf '%s' "${TS:-$(date +%Y%m%d-%H%M%S)}"; }

# _hook_merge_rc <rc> <path> — interpret a merge helper's exit status.
#
# FAIL CLOSED. The old code did `except Exception: data = {}` and then rewrote the
# file, so a JSONC / trailing-comma settings.json or hooks.json was silently
# destroyed — with no backup, contradicting install.sh's promise to back up what it
# overwrites. An unparseable file is a file we do not understand; the only safe move
# is to touch nothing and say so loudly. Returning 1 aborts the install under
# `set -e`, which is intended: a half-registered harness nobody noticed is exactly
# the fail-open outcome this replaces.
_hook_merge_rc() {
    local rc="$1" path="$2"
    [ "$rc" -eq 0 ] && return 0
    if [ "$rc" -eq 3 ]; then
        printf '  ERROR %s exists but is not a JSON object.\n' "$path" >&2
        printf '        Refusing to overwrite it. Nothing was written and nothing was backed up.\n' >&2
        printf '        Fix or move the file, then re-run install.\n' >&2
    else
        printf '  ERROR merging into %s failed (exit %s).\n' "$path" "$rc" >&2
    fi
    return 1
}

# _hook_register_statusline <settings_json> — merge a "statusLine" entry pointing
# at statusline_script into the harness's JSON settings file, idempotently and
# WITHOUT clobbering existing keys (colorScheme, trustedWorkspaces, …).
_hook_register_statusline() {
    local settings="$1" ss
    ss="$(manifest_get "$MANIFEST" statusline_script)"; ss="${ss//\$MEMORY_DIR/$MEMORY_DIR}"
    [ -n "$ss" ] || { info "statusline_settings set but no statusline_script — nothing to register"; return; }
    chmod +x "$ss" 2>/dev/null || true

    step "Statusline -> $settings"
    mkdir -p "$(dirname "$settings")"
    if command -v python3 >/dev/null 2>&1; then
        local rc=0 bak
        bak="$settings.bak-$(_hook_ts)"   # resolve ONCE: two calls can straddle a second
        AIM_SL_SETTINGS="$settings" AIM_SL_CMD="bash $ss" AIM_BAK="$bak" python3 - <<'PY' || rc=$?
import json, os, shutil, sys
path = os.environ["AIM_SL_SETTINGS"]
cmd  = os.environ["AIM_SL_CMD"]
bak  = os.environ["AIM_BAK"]
data = {}
if os.path.exists(path):
    with open(path) as f:
        raw = f.read()
    # An empty/whitespace-only file carries no user config: treat as {} and proceed.
    if raw.strip():
        try:
            data = json.loads(raw)
        except Exception as e:
            sys.stderr.write("not valid JSON: %s\n" % e)
            sys.exit(3)
        if not isinstance(data, dict):
            sys.stderr.write("top-level JSON is %s, expected an object\n" % type(data).__name__)
            sys.exit(3)
    # Back up BEFORE rewriting — install.sh promises to back up what it overwrites.
    shutil.copy2(path, bak)
data["statusLine"] = {"type": "", "command": cmd, "enabled": True}
with open(path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PY
        _hook_merge_rc "$rc" "$settings" || return 1
        if [ -f "$bak" ]; then
            info "backed up existing -> $bak"
        fi
        info "registered statusLine -> bash $ss"
    else
        info "python3 absent — add \"statusLine\": {\"command\": \"bash $ss\", \"enabled\": true} to $settings by hand"
    fi
}

_hook_link_statusline() {
    local statusline="$1"
    if [ -n "$statusline" ]; then
        if [ -f "$HARNESS_DIR/statusline.sh" ]; then
            step "Status line -> $statusline"
            chmod +x "$HARNESS_DIR/statusline.sh"
            link "$HARNESS_DIR/statusline.sh" "$statusline"
        else
            info "no $HARNESS_DIR/statusline.sh — skipping status line"
        fi
    fi
}

# _hook_install_scripts <hooks_dir> — Claude style: keep the runtime root around.
# Hook scripts run by absolute path from settings.json, so harnesses/claude/hooks/*.sh
# is no longer fanned into HOME.
_hook_install_scripts() {
    local hooks_dir="$1"
    step "Hook runtime -> $hooks_dir"
    mkdir -p "$hooks_dir"
}

# _hook_register_json <hooks_json> — Antigravity style: register namespaced hook
# entries into the JSON hooks file from the manifest's [hooks] role map.
# Idempotent merge via python3 (preserves any other hooks + only touches our
# namespaced keys); if python3 is absent, write a new file wholesale, or (file
# already exists) defer to a manual merge note.
_hook_register_json() {
    local hooks_json="$1" hs gs role spec event matcher
    local inject_event="" inject_matcher="" guard_event="" guard_matcher="" hook_count=0
    hs="$(manifest_get "$MANIFEST" hook_script)"; hs="${hs//\$MEMORY_DIR/$MEMORY_DIR}"
    gs="$(manifest_get "$MANIFEST" guard_script)"; gs="${gs//\$MEMORY_DIR/$MEMORY_DIR}"
    [ -n "$hs" ] || { info "hooks_json set but no hook_script in manifest — nothing to register"; return; }
    chmod +x "$hs" 2>/dev/null || true
    if [ -n "$gs" ]; then chmod +x "$gs" 2>/dev/null || true; fi

    while IFS=$'\t' read -r role spec; do
        [ -n "$role" ] || continue
        event="${spec%%:*}"
        matcher=""
        case "$spec" in *:*) matcher="${spec#*:}" ;; esac
        case "$role" in
            per_turn_inject)
                inject_event="$event"
                inject_matcher="$matcher"
                hook_count=$((hook_count + 1))
                ;;
            infra_guard)
                [ -n "$gs" ] || continue
                guard_event="$event"
                guard_matcher="$matcher"
                hook_count=$((hook_count + 1))
                ;;
            *)
                info "hook role '$role' has no hooks_json script association — skipping"
                ;;
        esac
    done < <(manifest_hooks "$MANIFEST")

    if [ "$hook_count" -eq 0 ]; then
        info "hooks_json set but [hooks] has no registerable roles — nothing to register"
        return
    fi

    step "Hooks -> $hooks_json"
    mkdir -p "$(dirname "$hooks_json")"
    if command -v python3 >/dev/null 2>&1; then
        local rc=0 bak
        bak="$hooks_json.bak-$(_hook_ts)"   # resolve ONCE: two calls can straddle a second
        AIM_HOOKS_JSON="$hooks_json" AIM_INJECT_CMD="bash $hs" AIM_GUARD_CMD="${gs:+bash $gs}" \
            AIM_INJECT_EVENT="$inject_event" AIM_INJECT_MATCHER="$inject_matcher" \
            AIM_GUARD_EVENT="$guard_event" AIM_GUARD_MATCHER="$guard_matcher" \
            AIM_BAK="$bak" python3 - <<'PY' || rc=$?
import json, os, shutil, sys
path = os.environ["AIM_HOOKS_JSON"]
inject = os.environ["AIM_INJECT_CMD"]
guard  = os.environ.get("AIM_GUARD_CMD", "")
inject_event = os.environ.get("AIM_INJECT_EVENT", "")
inject_matcher = os.environ.get("AIM_INJECT_MATCHER", "")
guard_event = os.environ.get("AIM_GUARD_EVENT", "")
guard_matcher = os.environ.get("AIM_GUARD_MATCHER", "")
bak  = os.environ["AIM_BAK"]
data = {}
if os.path.exists(path):
    with open(path) as f:
        raw = f.read()
    # An empty/whitespace-only file carries no user config: treat as {} and proceed.
    if raw.strip():
        try:
            data = json.loads(raw)
        except Exception as e:
            sys.stderr.write("not valid JSON: %s\n" % e)
            sys.exit(3)
        if not isinstance(data, dict):
            sys.stderr.write("top-level JSON is %s, expected an object\n" % type(data).__name__)
            sys.exit(3)
    # Back up BEFORE rewriting — install.sh promises to back up what it overwrites.
    shutil.copy2(path, bak)
def entry(event, matcher, cmd):
    if matcher:
        return {event: [{"matcher": matcher, "hooks": [{"type": "command", "command": cmd}]}]}
    return {event: [{"type": "command", "command": cmd}]}

if inject_event:
    data["ai-memory-inject"] = entry(inject_event, inject_matcher, inject)
if guard and guard_event:
    data["ai-memory-guard"] = entry(guard_event, guard_matcher, guard)
with open(path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PY
        _hook_merge_rc "$rc" "$hooks_json" || return 1
        # NB: an `[ -f x ] && info …` one-liner here would be the `set -e`
        # last-statement trap that once aborted install.sh mid-run. Use an if.
        if [ -f "$bak" ]; then
            info "backed up existing -> $bak"
        fi
        if [ -n "$inject_event" ]; then
            info "registered $inject_event 'ai-memory-inject' -> bash $hs"
        fi
        if [ -n "$guard_event" ]; then
            info "registered $guard_event  'ai-memory-guard'  -> bash $gs"
        fi
    elif [ ! -e "$hooks_json" ]; then
        {
            if [ -n "$inject_event" ]; then
                printf '{\n  "ai-memory-inject": {\n    "%s": [\n' "$inject_event"
                if [ -n "$inject_matcher" ]; then
                    printf '      { "matcher": "%s", "hooks": [ { "type": "command", "command": "bash %s" } ] }\n' "$inject_matcher" "$hs"
                else
                    printf '      { "type": "command", "command": "bash %s" }\n' "$hs"
                fi
                printf '    ]\n  }'
            fi
            if [ -n "$guard_event" ]; then
                if [ -n "$inject_event" ]; then
                    printf ','
                else
                    printf '{'
                fi
                printf '\n  "ai-memory-guard": {\n    "%s": [\n' "$guard_event"
                if [ -n "$guard_matcher" ]; then
                    printf '      { "matcher": "%s", "hooks": [ { "type": "command", "command": "bash %s" } ] }\n' "$guard_matcher" "$gs"
                else
                    printf '      { "type": "command", "command": "bash %s" }\n' "$gs"
                fi
                printf '    ]\n  }'
            fi
            printf '\n}\n'
        } > "$hooks_json"
        info "wrote $hooks_json (no python3 — new file)"
    else
        info "python3 absent and $hooks_json exists — merge the 'ai-memory-inject'/'ai-memory-guard' entries by hand (see notes)"
    fi
}

_hook_manifest_chunk_count() {
    local key="$1" value
    value="$(manifest_get "$MANIFEST" "$key")"
    [ -n "$value" ] || value=1
    case "$value" in
        ''|*[!0-9]*|0)
            info "$key must be a positive integer (got '${value:-<empty>}') — using 1"
            value=1
            ;;
    esac
    printf '%s' "$value"
}

_hook_chunked_commands() {
    local base="$1" script="$2" chunks="$3" i
    if [ "$chunks" -eq 1 ]; then
        printf '%s bash %s\n' "$base" "$script"
        return
    fi
    i=1
    while [ "$i" -le "$chunks" ]; do
        printf '%s AI_MEMORY_HOOK_CHUNK=%s/%s bash %s\n' "$base" "$i" "$chunks" "$script"
        i=$((i + 1))
    done
}

# _hook_register_native_json <settings_or_hooks_json> — register Claude/Codex
# native hook schema: top-level {"hooks": {"Event": [{matcher?, hooks:[...]}]}}.
# Only ai-memory hook commands are removed/replaced; sibling top-level settings
# and unrelated hook groups are preserved.
_hook_register_native_json() {
    local hooks_json="$1" fmt role spec event matcher key script hook_count=0
    local inject_chunks session_chunks
    local inject_event="" inject_matcher="" inject_cmd=""
    local guard_event="" guard_matcher="" guard_cmd=""
    local session_event="" session_matcher="" session_cmd=""
    local block_event="" block_matcher="" block_cmd=""
    local arm_event="" arm_matcher="" arm_cmd=""
    local write_guard_event="" write_guard_matcher="" write_guard_cmd=""
    local agent_event="" agent_matcher="" agent_cmd=""
    local guard_scope="" guard_env=""
    fmt="$(manifest_get "$MANIFEST" format)"
    [ -n "$fmt" ] || fmt=xml
    inject_chunks="$(_hook_manifest_chunk_count inject_chunks)"
    session_chunks="$(_hook_manifest_chunk_count session_chunks)"

    # Claude only: bake AI_MEMORY_GUARD_SCOPE (config.local.sh, default executor)
    # into the guard command. Codex shares this writer and its guard command must
    # stay unchanged. install.sh validates first, before any write; this re-check is
    # defence in depth for callers that source the driver directly.
    if [ "${HARNESS:-}" = claude ]; then
        command -v guard_scope_resolve >/dev/null 2>&1 \
            || . "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/_lib.sh"
        if ! guard_scope="$(guard_scope_resolve)"; then
            printf '  Nothing was written to %s.\n' "$hooks_json" >&2
            return 1
        fi
        guard_env=" AI_MEMORY_GUARD_SCOPE=$guard_scope"
    fi

    while IFS=$'\t' read -r role spec; do
        [ -n "$role" ] || continue
        event="${spec%%:*}"
        matcher=""
        case "$spec" in *:*) matcher="${spec#*:}" ;; esac
        key=""
        case "$role" in
            per_turn_inject)   key=hook_script ;;
            infra_guard)       key=guard_script ;;
            session_bootstrap) key=session_script ;;
            task_tool_block)   key=block_script ;;
            compaction_arm)    key=arm_script ;;
            memory_write_guard) key=write_guard_script ;;
            agent_model_guard) key=agent_guard_script ;;
            *)
                info "hook role '$role' has no native JSON script association — skipping"
                continue
                ;;
        esac
        script="$(manifest_get "$MANIFEST" "$key")"; script="${script//\$MEMORY_DIR/$MEMORY_DIR}"
        if [ -z "$script" ]; then
            info "hook role '$role' missing $key — skipping"
            continue
        fi
        chmod +x "$script" 2>/dev/null || true
        case "$role" in
            per_turn_inject)
                inject_event="$event"; inject_matcher="$matcher"
                inject_cmd="$(_hook_chunked_commands "env MEMORY_DIR=$MEMORY_DIR AI_MEMORY_HOOK_FORMAT=$fmt AI_MEMORY_HOOK_EVENT=$event" "$script" "$inject_chunks")"
                ;;
            infra_guard)
                guard_event="$event"; guard_matcher="$matcher"
                guard_cmd="env MEMORY_DIR=$MEMORY_DIR${guard_env} bash $script"
                ;;
            session_bootstrap)
                session_event="$event"; session_matcher="$matcher"
                # Format-wrapped like inject_cmd: the shared session_start script renders
                # via content-core, so it needs AI_MEMORY_HOOK_FORMAT from the manifest
                # (xml for Claude, md for Codex once it points session_script here). Passing
                # MEMORY_DIR/AI_MEMORY_HOOK_FORMAT to Claude's xml script is a no-op (its
                # defaults already match), so this is behaviour-preserving for Claude.
                session_cmd="$(_hook_chunked_commands "env MEMORY_DIR=$MEMORY_DIR AI_MEMORY_HOOK_FORMAT=$fmt AI_MEMORY_HOOK_EVENT=$event" "$script" "$session_chunks")"
                ;;
            task_tool_block)
                block_event="$event"; block_matcher="$matcher"
                block_cmd="bash $script"
                ;;
            compaction_arm)
                arm_event="$event"; arm_matcher="$matcher"
                arm_cmd="env MEMORY_DIR=$MEMORY_DIR bash $script"
                ;;
            memory_write_guard)
                write_guard_event="$event"; write_guard_matcher="$matcher"
                write_guard_cmd="env MEMORY_DIR=$MEMORY_DIR bash $script"
                ;;
            agent_model_guard)
                agent_event="$event"; agent_matcher="$matcher"
                agent_cmd="env MEMORY_DIR=$MEMORY_DIR bash $script"
                ;;
        esac
        hook_count=$((hook_count + 1))
    done < <(manifest_hooks "$MANIFEST")

    if [ "$hook_count" -eq 0 ]; then
        info "native hook target set but [hooks] has no registerable roles — nothing to register"
        return
    fi

    step "Native hooks -> $hooks_json"
    mkdir -p "$(dirname "$hooks_json")"
    if command -v python3 >/dev/null 2>&1; then
        local rc=0 bak
        bak="$hooks_json.bak-$(_hook_ts)"
        AIM_HOOKS_JSON="$hooks_json" AIM_BAK="$bak" AIM_HARNESS="${HARNESS:-}" \
            AIM_INJECT_EVENT="$inject_event" AIM_INJECT_MATCHER="$inject_matcher" AIM_INJECT_CMD="$inject_cmd" \
            AIM_GUARD_EVENT="$guard_event" AIM_GUARD_MATCHER="$guard_matcher" AIM_GUARD_CMD="$guard_cmd" \
            AIM_SESSION_EVENT="$session_event" AIM_SESSION_MATCHER="$session_matcher" AIM_SESSION_CMD="$session_cmd" \
            AIM_BLOCK_EVENT="$block_event" AIM_BLOCK_MATCHER="$block_matcher" AIM_BLOCK_CMD="$block_cmd" \
            AIM_ARM_EVENT="$arm_event" AIM_ARM_MATCHER="$arm_matcher" AIM_ARM_CMD="$arm_cmd" \
            AIM_WRITE_GUARD_EVENT="$write_guard_event" AIM_WRITE_GUARD_MATCHER="$write_guard_matcher" AIM_WRITE_GUARD_CMD="$write_guard_cmd" \
            AIM_AGENT_EVENT="$agent_event" AIM_AGENT_MATCHER="$agent_matcher" AIM_AGENT_CMD="$agent_cmd" \
            python3 - <<'PY' || rc=$?
import json, os, shutil, sys

path = os.environ["AIM_HOOKS_JSON"]
bak = os.environ["AIM_BAK"]
ours = (
    "scripts/hooks/inject.sh",
    "scripts/hooks/guard.sh",
    # The shim file itself is DELETED, but this marker stays. A stale pre-flip
    # ~/.codex/hooks.json (manual `git pull`, no re-install) still names it, and
    # the target no longer exists -- so dropping the marker leaves that entry
    # unswept and codex errors on every SessionStart. Deleting a hook script and
    # retiring its sweep marker are two different releases; this is the second
    # half of the first. Same role as inject_memory.sh below.
    "arm_recompact.sh",
    "session_start_memory.sh",
    "block_task_tools.sh",
    # Legacy pre-P3 delivery name (symlink-in-HOME era). Kept in the marker set so a
    # re-sync sweeps the stale ~/.claude/hooks/inject_memory.sh entry instead of
    # orphaning it (dangling symlink -> /bin/sh error + double-injection every prompt).
    "inject_memory.sh",
)
# The write guard is a Claude-only role; on Codex a hand-wired copy is the user's.
if os.environ.get("AIM_HARNESS") == "claude":
    ours += ("memory_write_guard.sh", "agent_model_guard.sh")
# Markers for hooks that no longer ship: a swept entry naming one is reported as
# removed rather than replaced (there is nothing written in its place).
retired = ("inject_memory.sh", "arm_recompact.sh")

data = {}
if os.path.exists(path):
    with open(path) as f:
        raw = f.read()
    if raw.strip():
        try:
            data = json.loads(raw)
        except Exception as e:
            sys.stderr.write("not valid JSON: %s\n" % e)
            sys.exit(3)
        if not isinstance(data, dict):
            sys.stderr.write("top-level JSON is %s, expected an object\n" % type(data).__name__)
            sys.exit(3)
    shutil.copy2(path, bak)
    backed_up = True
else:
    backed_up = False

hooks = data.get("hooks", {})
if hooks is None:
    hooks = {}
if not isinstance(hooks, dict):
    sys.stderr.write("hooks key is %s, expected an object\n" % type(hooks).__name__)
    sys.exit(3)
data["hooks"] = hooks

def is_ours(cmd):
    return any(marker in cmd for marker in ours)

# Every swept hook as (event, group matcher, hook dict); diffed against what add()
# writes so a hand-edited entry (other command, matcher, timeout, ...) is reported
# instead of silently replaced.
dropped = []
written = set()
written_hooks = []

def sig(event, matcher, hook):
    return (event, matcher, json.dumps(hook, sort_keys=True))

for event in list(hooks.keys()):
    groups = hooks.get(event, [])
    if groups is None:
        groups = []
    if not isinstance(groups, list):
        sys.stderr.write("hooks.%s is %s, expected an array\n" % (event, type(groups).__name__))
        sys.exit(3)
    cleaned = []
    for group in groups:
        if not isinstance(group, dict):
            cleaned.append(group)
            continue
        entries = group.get("hooks")
        if isinstance(entries, list):
            kept = []
            for h in entries:
                if isinstance(h, dict) and is_ours(str(h.get("command", ""))):
                    dropped.append((event, str(group.get("matcher", "") or ""), h))
                else:
                    kept.append(h)
            if kept:
                new_group = dict(group)
                new_group["hooks"] = kept
                cleaned.append(new_group)
        else:
            cmd = str(group.get("command", ""))
            if is_ours(cmd):
                dropped.append((event, "", group))
            else:
                cleaned.append(group)
    hooks[event] = cleaned

def add(event, matcher, cmds):
    if not event or not cmds:
        return
    for cmd in cmds.splitlines():
        if not cmd:
            continue
        hook = {"type": "command", "command": cmd}
        group = {"hooks": [hook]}
        if matcher:
            group["matcher"] = matcher
        hooks.setdefault(event, []).append(group)
        written.add(sig(event, matcher, hook))
        written_hooks.append((event, matcher, hook))

for prefix in ("INJECT", "GUARD", "SESSION", "BLOCK", "ARM", "WRITE_GUARD", "AGENT"):
    add(
        os.environ.get("AIM_%s_EVENT" % prefix, ""),
        os.environ.get("AIM_%s_MATCHER" % prefix, ""),
        os.environ.get("AIM_%s_CMD" % prefix, ""),
    )

def marker_of(hook):
    cmd = str(hook.get("command", ""))
    for m in ours:
        if m in cmd:
            return m
    return ""

def rest(hook):
    return {k: v for k, v in hook.items() if k != "command"}

# Label each unmatched swept entry against the entries written in its place:
#   updated managed hook  - same script, event, matcher and keys; only the command
#                           changed (scope, MEMORY_DIR, chunk count). One line per
#                           script/event/matcher, no dump: it was ours all along.
#   replaced non-standard - same script written on this event, but the matcher or
#                           other keys differ: dump it, the user may want it back.
#   removed hook entry    - nothing written for that script on this event.
#   removed (retired hook)- names a script that no longer ships.
if backed_up:
    updated = set()
    for event, matcher, hook in dropped:
        if sig(event, matcher, hook) in written:
            continue
        m = marker_of(hook)
        cmd = str(hook.get("command", ""))
        if any(r in cmd for r in retired):
            label = "removed (retired hook)"
        else:
            peers = [w for w in written_hooks if w[0] == event and m and m in w[2]["command"]]
            if any(w[1] == matcher and rest(w[2]) == rest(hook) for w in peers):
                key = (os.path.basename(m), event, matcher)
                if key not in updated:
                    updated.add(key)
                    sys.stderr.write("ai-memory install: updated managed hook %s (%s [%s]) (backup: %s)\n"
                                     % (key + (bak,)))
                continue
            label = "replaced non-standard hook entry" if peers else "removed hook entry"
        sys.stderr.write("ai-memory install: %s in %s (backup: %s): %s [%s] %s\n"
                         % (label, path, bak, event, matcher, json.dumps(hook)))

with open(path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PY
        if ! _hook_merge_rc "$rc" "$hooks_json"; then
            return "$rc"
        fi
        if [ -f "$bak" ]; then
            info "backed up existing -> $bak"
        fi
        [ -z "$session_event" ] || info "registered $session_event -> $session_cmd"
        [ -z "$inject_event" ] || info "registered $inject_event -> $inject_cmd"
        [ -z "$block_event" ] || info "registered $block_event -> $block_cmd"
        [ -z "$guard_event" ] || info "registered $guard_event -> $guard_cmd"
        [ -z "$arm_event" ] || info "registered $arm_event -> $arm_cmd"
        [ -z "$write_guard_event" ] || info "registered $write_guard_event -> $write_guard_cmd"
        [ -z "$agent_event" ] || info "registered $agent_event -> $agent_cmd"
    elif [ ! -e "$hooks_json" ]; then
        {
            printf '{\n  "hooks": {'
            local wrote=0 first=1 seen=" " ev
            _hook_native_print_cmds() {
                local mt="$1" cm="$2" one_cmd
                [ -n "$cm" ] || return 0
                while IFS= read -r one_cmd || [ -n "$one_cmd" ]; do
                    [ -n "$one_cmd" ] || continue
                    [ "$first" -eq 1 ] || printf ','
                    printf '\n      { '
                    [ -z "$mt" ] || printf '"matcher": "%s", ' "$mt"
                    printf '"hooks": [ { "type": "command", "command": "%s" } ] }' "$one_cmd"
                    first=0
                done <<EOF
$cm
EOF
            }
            # One key per event: roles sharing an event (Claude's PreToolUse block +
            # guard) go into one array, or the later duplicate key would win.
            for ev in "$session_event" "$inject_event" "$block_event" "$guard_event" "$arm_event" "$write_guard_event" "$agent_event"; do
                [ -n "$ev" ] || continue
                case "$seen" in *" $ev "*) continue ;; esac
                seen="$seen$ev "
                [ "$wrote" -eq 0 ] || printf ','
                printf '\n    "%s": [' "$ev"
                first=1
                [ "$session_event" != "$ev" ] || _hook_native_print_cmds "$session_matcher" "$session_cmd"
                [ "$inject_event" != "$ev" ] || _hook_native_print_cmds "$inject_matcher" "$inject_cmd"
                [ "$block_event" != "$ev" ] || _hook_native_print_cmds "$block_matcher" "$block_cmd"
                [ "$guard_event" != "$ev" ] || _hook_native_print_cmds "$guard_matcher" "$guard_cmd"
                [ "$arm_event" != "$ev" ] || _hook_native_print_cmds "$arm_matcher" "$arm_cmd"
                [ "$write_guard_event" != "$ev" ] || _hook_native_print_cmds "$write_guard_matcher" "$write_guard_cmd"
                [ "$agent_event" != "$ev" ] || _hook_native_print_cmds "$agent_matcher" "$agent_cmd"
                printf '\n    ]'
                wrote=1
            done
            printf '\n  }\n}\n'
        } > "$hooks_json"
        info "wrote $hooks_json (no python3 — new file)"
    else
        info "python3 absent and $hooks_json exists — merge native hook entries by hand (see notes)"
    fi
}

_hook_register_codex_json() {
    _hook_register_native_json "$1"
}

_hook_json_escape_string() {
    printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/\t/\\t/g'
}

# _hook_register_copilot_json <hooks_json> — Copilot style: write the owned
# ~/.copilot/hooks/ai-memory.json file from the manifest's [hooks] role map.
_hook_register_copilot_json() {
    local hooks_json="$1" fmt role spec event key script cmd timeout hook_count=0 entries
    fmt="$(manifest_get "$MANIFEST" format)"
    [ -n "$fmt" ] || fmt=md
    entries=""

    while IFS=$'\t' read -r role spec; do
        [ -n "$role" ] || continue
        event="${spec%%:*}"
        key=""
        timeout=10
        case "$role" in
            session_bootstrap) key=session_script ;;
            per_turn_inject)   key=hook_script ;;
            infra_guard)       key=guard_script; timeout=5 ;;
            compaction_arm)    key=arm_script ;;
            *)
                info "hook role '$role' has no Copilot script association — skipping"
                continue
                ;;
        esac
        script="$(manifest_get "$MANIFEST" "$key")"; script="${script//\$MEMORY_DIR/$MEMORY_DIR}"
        if [ -z "$script" ]; then
            info "hook role '$role' missing $key — skipping"
            continue
        fi
        chmod +x "$script" 2>/dev/null || true
        cmd="env MEMORY_DIR=$MEMORY_DIR AI_MEMORY_HOOK_FORMAT=$fmt AI_MEMORY_HOOK_EVENT=$event bash $script"
        if [ "$role" = infra_guard ]; then
            cmd="env MEMORY_DIR=$MEMORY_DIR AI_MEMORY_HOOK_FORMAT=$fmt AI_MEMORY_HOOK_EVENT=$event AI_MEMORY_GUARD_OUTPUT=copilot-json bash $script"
        fi
        entries="${entries}${event}	${timeout}	${cmd}
"
        hook_count=$((hook_count + 1))
    done < <(manifest_hooks "$MANIFEST")

    if [ "$hook_count" -eq 0 ]; then
        info "copilot_hooks_json set but [hooks] has no registerable roles — nothing to register"
        return
    fi

    step "Copilot hooks -> $hooks_json"
    mkdir -p "$(dirname "$hooks_json")"
    if command -v python3 >/dev/null 2>&1; then
        AIM_COPILOT_HOOKS_JSON="$hooks_json" AIM_COPILOT_ENTRIES="$entries" python3 - <<'PY'
import json, os

path = os.environ["AIM_COPILOT_HOOKS_JSON"]
entries = os.environ["AIM_COPILOT_ENTRIES"].splitlines()
data = {"version": 1, "hooks": {}}
for line in entries:
    if not line:
        continue
    event, timeout, cmd = line.split("\t", 2)
    data["hooks"].setdefault(event, []).append({
        "type": "command",
        "bash": cmd,
        "timeoutSec": int(timeout),
    })
with open(path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PY
    else
        {
            printf '{\n  "version": 1,\n  "hooks": {'
            local wrote=0
            while IFS=$'\t' read -r event timeout cmd; do
                [ -n "$event" ] || continue
                [ "$wrote" -eq 0 ] || printf ','
                printf '\n    "%s": [\n' "$(_hook_json_escape_string "$event")"
                printf '      { "type": "command", "bash": "%s", "timeoutSec": %s }\n' "$(_hook_json_escape_string "$cmd")" "$timeout"
                printf '    ]'
                wrote=1
            done <<EOF
$entries
EOF
            printf '\n  }\n}\n'
        } > "$hooks_json"
    fi
    info "registered Copilot hooks in owned file $hooks_json"
}

# driver_notes — manual steps the installer cannot fully do (global-rules
# placement, trust prompts). Printed at the end.
driver_notes() {
    local hooks_json copilot_hooks_json
    hooks_json="$(manifest_get "$MANIFEST" hooks_json)"
    copilot_hooks_json="$(manifest_get "$MANIFEST" copilot_hooks_json)"
    if [ -n "$copilot_hooks_json" ]; then
        cat <<EOF
  1. Copilot hooks were written to the owned file $copilot_hooks_json.
     Verify: run 'copilot' in a pinned repo and check it sees memory at session start.
  2. The statusline script is symlinked to ~/.copilot/statusline.sh, but the
     experimental STATUS_LINE flag and settings entry are manual. To enable it,
     add to ~/.copilot/settings.json:
       { "feature_flags": { "enabled": ["STATUS_LINE"] },
         "statusLine": { "type": "command", "command": "~/.copilot/statusline.sh", "padding": 1 } }
EOF
        return
    fi
    if [ -n "$hooks_json" ]; then
        local cd; cd="$(dirname "$hooks_json")"
        cat <<EOF
  1. Alias the launch wrapper so every agy session resolves the active project:
       alias agy='$MEMORY_DIR/harnesses/$HARNESS/scripts/agy.sh'
  2. Static workflow-rules base (the ~/.claude/CLAUDE.md analogue) is a hand-owned
     $cd/AGENTS.md — create/edit it yourself; the memory system never writes it.
     Per-project memory is injected live by the PreInvocation hook now registered
     in $hooks_json. Verify: run 'agy' in a pinned repo and check it sees memory.
  3. Statusline (if wired): registered in $(manifest_get "$MANIFEST" statusline_settings).
     It shows the memory project + folder + brain/runtime state. Needs a Nerd Font in
     your terminal (or set USE_NERD_FONTS=false for emoji). Toggle in-CLI: /statusline.
EOF
        return
    fi

    local sd sj; sd="$(manifest_get "$MANIFEST" hooks_dir)"; sd="${sd%/hooks}"
    sj="$(manifest_get "$MANIFEST" settings_json)"
    [ -n "$sj" ] || sj="$sd/settings.json"
    cat <<EOF
  1. Hook entries were auto-merged into $sj. The statusline script is symlinked to
     $sd/statusline.sh, but the statusLine ENTRY is not auto-merged (optional +
     user-owned). To enable the memory-aware statusline, add to $sj:
       "statusLine": { "type": "command", "command": "\$HOME/.claude/statusline.sh", "padding": 0 }

  2. Workflow rules: review $HARNESS_DIR/CLAUDE.md, then wire it into $sd/CLAUDE.md.
     PREFERRED — a thin shim that @-imports the versioned copy, so it never drifts and
     you keep machine-specific lines (e.g. @RTK.md):
       # in $sd/CLAUDE.md
       @$HARNESS_DIR/CLAUDE.md
     Or symlink it if you have no machine-specific additions:
       ln -s "$HARNESS_DIR/CLAUDE.md" "$sd/CLAUDE.md"
     Do NOT copy/merge the body inline — a merged copy freezes and drifts from the repo
     every time the doctrine changes.
EOF
}
