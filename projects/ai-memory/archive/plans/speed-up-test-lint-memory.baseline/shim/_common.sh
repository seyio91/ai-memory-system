# shellcheck shell=bash  (bash 3.2 compatible; no external commands in the logging path)
SHIM_DIR="${BASH_SOURCE[0]%/*}"
. "$SHIM_DIR/real-paths.sh"
SHIM_LOG_DIR="${SHIM_LOG_DIR:-$SHIM_DIR/../logs}"

shim_log() { # shim_log <cmd> args... ; line: SIDE<TAB>cmd<TAB>argv (newlines escaped, args capped at 300 chars)
    local f="$SHIM_LOG_DIR/exec.log" line a
    [ "${SHIM_NESTED:-}" = 1 ] && f="$SHIM_LOG_DIR/nested.log"
    line="${SHIM_SIDE:-harness}"$'\t'"$1"$'\t'; shift
    for a in "$@"; do a="${a:0:300}"; a="${a//$'\n'/\\n}"; line="$line $a"; done
    printf '%s\n' "$line" >> "$f"
}
shim_exec() { # shim_exec <cmd> args...
    local c="$1" v; shift
    shim_log "$c" "$@"
    v="REAL_$c"; exec "${!v}" "$@"
}
