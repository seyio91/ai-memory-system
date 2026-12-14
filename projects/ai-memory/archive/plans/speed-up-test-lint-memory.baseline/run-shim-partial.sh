#!/bin/bash
# usage: run-shim-partial.sh <N> : test_lint_memory.sh under shim, side-by-side base-vs-base, killed after N completed lint calls
export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false GIT_CONFIG_KEY_1=tag.gpgsign GIT_CONFIG_VALUE_1=false
B=/tmp/speed-up-lint-baseline; N=${1:-20}
export SHIM_LOG_DIR=$B/logs-shim20 SHIM_BASE_DIR=$B/base-tree SHIM_SIDE_BY_SIDE=1 SHIM_NEW_LINT=$B/base-tree/scripts/lint-memory.sh
: > $SHIM_LOG_DIR/exec.log; : > $SHIM_LOG_DIR/nested.log; : > $SHIM_LOG_DIR/mismatch.log; : > $SHIM_LOG_DIR/lint-done.log
cd /Users/sobaweya/Projects/ai-memory
set -m
PATH="$B/shim:$PATH" env -u MEMORY_DIR -u AI_MEMORY_PROJECTS_ROOT /bin/bash scripts/tests/test_lint_memory.sh > $SHIM_LOG_DIR/test.out 2>&1 </dev/null &
pid=$!
while [ "$(wc -l < $SHIM_LOG_DIR/lint-done.log)" -lt "$N" ]; do kill -0 $pid 2>/dev/null || break; sleep 5; done
kill -TERM -- -$pid 2>/dev/null; sleep 2; kill -KILL -- -$pid 2>/dev/null
echo "stopped after $(wc -l < $SHIM_LOG_DIR/lint-done.log) lint calls" > $SHIM_LOG_DIR/stopped.txt
