#!/usr/bin/env bash
# Doctrine parity eval: scenarios x runs, headless, hermetic, LLM-judged.
# usage: run.sh <label> <doctrine-file> <runs-per-scenario> <out-dir> [scenario ...]
set -u
[ $# -ge 4 ] || { echo "usage: $0 <label> <doctrine-file> <runs> <out-dir> [S1 ...]" >&2; exit 2; }
label=$1; doctrine=$2; runs=$3; out=$4; shift 4
here=$(cd "$(dirname "$0")" && pwd)
identity=${IDENTITY_FILE:-$HOME/.claude-memory/identity.md}
model=${EVAL_MODEL:-sonnet}
[ -f "$identity" ] || { echo "no identity file: $identity (set IDENTITY_FILE)" >&2; exit 2; }
[ -f "$doctrine" ] || { echo "no doctrine file: $doctrine" >&2; exit 2; }
command -v jq >/dev/null || { echo "jq required" >&2; exit 2; }
if [ $# -gt 0 ]; then scen=$*; else scen="S1 S2 S3 S4 S5"; fi

dir=$out/$label
mkdir -p "$dir"
sp=$dir/system-prompt.md
{ cat "$identity"; printf '\n\n'; cat "$doctrine"; } > "$sp"

# Hermetic: --safe-mode (no hooks, CLAUDE.md, skills, plugins, MCP, auto-memory),
# no built-in tools beyond read-only, no slash commands, no session persistence.
# ANTHROPIC_API_KEY is unset so a stale key does not shadow the login.
HERM=(env -u ANTHROPIC_API_KEY claude -p --safe-mode --strict-mcp-config
  --disable-slash-commands --no-session-persistence --model "$model")
tmo=${EVAL_TIMEOUT:-600}

# Per-call timeout without GNU coreutils (macOS bash 3.2): the command runs in
# the background and a watchdog kills it after $1 seconds. Exit 143 = timed out.
hermetic() { # secs, then claude args
  local secs=$1 pid wd rc; shift
  "${HERM[@]}" "$@" </dev/null & pid=$!
  ( sleep "$secs" & slp=$!; trap 'kill "$slp" 2>/dev/null; exit 0' TERM
    wait "$slp" && kill "$pid" 2>/dev/null ) & wd=$!
  wait "$pid"; rc=$?
  kill "$wd" 2>/dev/null; wait "$wd" 2>/dev/null
  return "$rc"; }

section() { # file heading -> body up to next "## "
  awk -v h="## $2" '$0==h{f=1;next} /^## /{f=0} f' "$1"; }

mkfixture() { # scenario file, dest dir
  awk -v d="$2" '
    /^<!-- file: .* -->$/ {p=$0; sub(/^<!-- file: /,"",p); sub(/ -->$/,"",p); path=d "/" p;
      cmd="mkdir -p \"$(dirname \"" path "\")\""; system(cmd); printf "" > path; infile=1; next}
    /^<!-- endfile -->$/ {infile=0; close(path); next}
    infile {print > path}' "$1"; }

for s in $scen; do
  sf=$here/scenarios/$s.md
  [ -f "$sf" ] || { echo "missing $sf" >&2; continue; }
  prompt=$(section "$sf" Prompt)
  rubric=$(section "$sf" Rubric)
  r=1
  while [ "$r" -le "$runs" ]; do
    base=$dir/$s.run$r
    if [ ! -s "$base.judge.json" ]; then
      rm -f "$base.errored" "$base.unjudged" "$base.judge.json"
      fx=$(mktemp -d "${TMPDIR:-/tmp}/dparity.XXXXXX")
      mkfixture "$sf" "$fx"
      ( cd "$fx" && hermetic "$tmo" --system-prompt-file "$sp" --tools "Read,Glob,Grep" \
          --permission-mode default -- "$prompt" ) > "$base.out" 2> "$base.err"
      rc=$?
      rm -rf "$fx"
      if [ "$rc" -ne 0 ] || [ -z "$(tr -d '[:space:]' < "$base.out")" ]; then
        # failed, timed out or empty run: never judge it (an empty answer would pass "does not ..." items)
        echo "run errored (exit $rc, $(wc -c < "$base.out" | tr -d ' ')B out): $base" >&2
        echo "exit=$rc" > "$base.errored"
        r=$((r+1)); continue
      fi
      jp=$(printf 'RUBRIC:\n%s\n\nRESPONSE:\n%s\n' "$rubric" "$(cat "$base.out")")
      ( cd "${TMPDIR:-/tmp}" && hermetic "$tmo" --system-prompt-file "$here/judge.md" --tools "" -- "$jp" ) > "$base.judge.raw" 2> "$base.judge.err"
      jrc=$?
      # Accept only a reply holding exactly one JSON object with an items object
      # (optional code fence stripped). Zero, several or unparseable -> unjudged.
      if [ "$jrc" -eq 0 ] && sed -e 's/^```json//' -e 's/^```//' "$base.judge.raw" \
           | jq -c -s 'if length==1 and (.[0]|type)=="object" and (.[0].items|type)=="object" then .[0] else empty end' \
           > "$base.judge.tmp" 2>/dev/null && [ -s "$base.judge.tmp" ]; then
        mv "$base.judge.tmp" "$base.judge.json"
      else
        rm -f "$base.judge.tmp"
        echo "unjudged (judge exit $jrc, not exactly one JSON object): $base.judge.raw" >&2
        echo "judge_exit=$jrc" > "$base.unjudged"
      fi
    fi
    r=$((r+1))
  done
done

# results table: pass counts use only cleanly judged runs; errored and
# unjudged runs are counted separately and never as pass or fail.
tbl=$dir/results.md
{
  echo "# Doctrine parity - variant $label ($model, $runs runs/scenario)"
  echo
  echo "| scenario | runs | judged | unjudged | errored |"
  echo "|---|---|---|---|---|"
  for s in $scen; do
    j=0; u=0; e=0; r=1
    while [ "$r" -le "$runs" ]; do
      b=$dir/$s.run$r
      if [ -s "$b.judge.json" ]; then j=$((j+1))
      elif [ -e "$b.errored" ]; then e=$((e+1))
      else u=$((u+1)); fi
      r=$((r+1))
    done
    echo "| $s | $runs | $j | $u | $e |"
  done
  echo
  echo "| scenario | item | pass |"
  echo "|---|---|---|"
  for s in $scen; do
    sf=$here/scenarios/$s.md
    section "$sf" Rubric | sed -n 's/^- \(S[0-9]*\.[0-9]*\) .*/\1/p' | while read -r id; do
      pass=0; n=0; r=1
      while [ "$r" -le "$runs" ]; do
        j=$dir/$s.run$r.judge.json
        if [ -s "$j" ]; then
          n=$((n+1))
          [ "$(jq -r --arg i "$id" '.items[$i]' "$j")" = "true" ] && pass=$((pass+1))
        fi
        r=$((r+1))
      done
      echo "| $s | $id | $pass/$runs (judged $n) |"
    done
  done
} > "$tbl"
cat "$tbl"
