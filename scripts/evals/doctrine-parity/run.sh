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
hermetic() { env -u ANTHROPIC_API_KEY claude -p --safe-mode --strict-mcp-config \
  --disable-slash-commands --no-session-persistence --model "$model" "$@" </dev/null; }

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
      fx=$(mktemp -d "${TMPDIR:-/tmp}/dparity.XXXXXX")
      mkfixture "$sf" "$fx"
      ( cd "$fx" && hermetic --system-prompt-file "$sp" --tools "Read,Glob,Grep" \
          --permission-mode default -- "$prompt" ) > "$base.out" 2> "$base.err"
      rm -rf "$fx"
      jp=$(printf 'RUBRIC:\n%s\n\nRESPONSE:\n%s\n' "$rubric" "$(cat "$base.out")")
      ( cd "${TMPDIR:-/tmp}" && hermetic --system-prompt-file "$here/judge.md" --tools "" -- "$jp" ) > "$base.judge.raw" 2> "$base.judge.err"
      # strip optional code fence, keep the JSON object
      sed -e 's/^```json//' -e 's/^```//' "$base.judge.raw" | jq -c . > "$base.judge.json" 2>/dev/null \
        || { echo "judge parse failed: $base.judge.raw" >&2; : > "$base.judge.json"; }
    fi
    r=$((r+1))
  done
done

# results table
tbl=$dir/results.md
{
  echo "# Doctrine parity — variant $label ($model, $runs runs/scenario)"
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
