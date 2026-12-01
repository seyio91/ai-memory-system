#!/usr/bin/env python3
"""PreToolUse hook for project-scan.

Blocks Write/Edit to paths outside the memory root ($MEMORY_DIR, default $HOME/.claude-memory) and
outside this skill's folder. Symlinks are resolved. Exit 2 blocks, exit 0 allows.
"""
import json
import os
import sys

SKILL_DIR = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))


def allowed_roots():
    root = os.environ.get("MEMORY_DIR") or os.path.join(os.path.expanduser("~"), ".claude-memory")
    return [os.path.realpath(root), SKILL_DIR]


def inside(path, root):
    return path == root or path.startswith(root.rstrip(os.sep) + os.sep)


def main():
    try:
        event = json.loads(sys.stdin.read())
    except ValueError:
        return
    if not isinstance(event, dict) or event.get("tool_name") not in ("Write", "Edit", "MultiEdit", "NotebookEdit"):
        return
    ti = event.get("tool_input") if isinstance(event.get("tool_input"), dict) else {}
    path = ti.get("file_path") or ti.get("notebook_path")
    if not isinstance(path, str) or not path:
        print("project-scan: write has no file_path.", file=sys.stderr)
        sys.exit(2)
    real = os.path.realpath(os.path.expanduser(path))
    if not any(inside(real, r) for r in allowed_roots()):
        print("project-scan: writes are limited to the memory root and the skill folder; refused %s." % real,
              file=sys.stderr)
        sys.exit(2)


main()
sys.exit(0)
