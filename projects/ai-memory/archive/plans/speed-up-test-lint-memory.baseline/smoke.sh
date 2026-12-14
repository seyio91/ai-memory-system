#!/bin/bash
# usage: smoke.sh  -> builds one clean fixture (unshimmed), hashes, lints under shim side-by-side, hashes again
export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false GIT_CONFIG_KEY_1=tag.gpgsign GIT_CONFIG_VALUE_1=false
R=/Users/sobaweya/Projects/ai-memory; B=/tmp/speed-up-lint-baseline
mkdir -p $B/smoke-logs; : > $B/smoke-logs/exec.log; : > $B/smoke-logs/nested.log; rm -f $B/smoke-logs/mismatch.log
sed -n '/^# --- clean tree ---/q;p' $R/scripts/tests/test_lint_memory.sh | grep -v '^\. "\$(dirname' > $B/smoke-helpers.sh
. $R/scripts/tests/_assert.sh
. $B/smoke-helpers.sh
M="$(new_sandbox)"; export MEMORY_DIR="$M"
build_clean "$M"
hash() { (cd "$M" && find . -print0 | sort -z | xargs -0 stat -f '%N %m %z %p' ; find . -type f -print0 | sort -z | xargs -0 shasum) | shasum; }
h1=$(hash)
export SHIM_LOG_DIR=$B/smoke-logs SHIM_BASE_DIR=$B/base-tree SHIM_SIDE_BY_SIDE=1
PATH="$B/shim:$PATH" bash "$SCRIPTS_DIR/lint-memory.sh" > $B/smoke-logs/out.txt 2>&1; echo "rc=$?" 
h2=$(hash)
[ "$h1" = "$h2" ] && echo "MEMORY_DIR unchanged ($h1)" || echo "MEMORY_DIR CHANGED"
echo fixture=$M
