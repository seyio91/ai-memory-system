#!/bin/bash
# usage: run-timed.sh <outprefix> ; unshimmed. Writes <prefix>.raw, wall-time via epoch
export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false GIT_CONFIG_KEY_1=tag.gpgsign GIT_CONFIG_VALUE_1=false
cd /Users/sobaweya/Projects/ai-memory
s=$(date +%s)
env -u MEMORY_TASK_PROVIDER -u NOTION_STATUS_KIND -u NOTION_TOKEN -u NOTION_DATA_SOURCE_ID -u MEMORY_DIR -u AI_MEMORY_PROJECTS_ROOT -u AI_MEMORY_EXECUTOR -u AI_MEMORY_EXECUTOR_FALLBACK -u AI_MEMORY_ROLE /bin/bash scripts/tests/test_lint_memory.sh > "$1.raw" 2>&1 </dev/null
rc=$?
e=$(date +%s)
echo "$((e-s))s rc=$rc" > "$1.time"
