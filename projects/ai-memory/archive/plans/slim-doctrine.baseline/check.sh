#!/bin/bash
cd /Users/seyi/Projects/claude/ai-memory-wt-slim-doctrine
T=$1; fail=0; n=0
while IFS=$'\t' read -r id lines disp anchor; do
  n=$((n+1))
  case "$disp" in
    keep*|reworded*|merged*|cut:another-row*) src="doctrine/orchestrator.md"; txt=$(cat $src);;
    cut:loaded-at:*) f=${disp#cut:loaded-at:}; src="$f@0f8432d"; txt=$(git show 0f8432d:$f);;
    cut:explained-in:*) f=${disp#cut:explained-in:}; f=${f%% *}; src="$f@0f8432d"; txt=$(git show 0f8432d:$f);;
    cut:header*) continue;;
    *) echo "UNKNOWN $id $disp"; fail=1; continue;;
  esac
  if printf '%s' "$txt" | grep -qF -- "$anchor"; then echo "HIT  $id $src"; else echo "MISS $id $src [$anchor]"; fail=1; fi
done < "$T"
echo "rows=$n fail=$fail"
