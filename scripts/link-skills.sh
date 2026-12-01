#!/usr/bin/env bash
#
# link-skills.sh — symlink canonical skills from the memory system into an
# agent harness's skills directory. LLM/harness-agnostic: point it at any
# runtime's skills dir and every skill in memory/skills/ gets linked in.
#
# Skill stores: ~/.claude-memory/skills/ plus ~/.claude-memory/.skill-cache/.
# Enumeration is centralized in _lib.sh:list_skill_dirs (override the roots via
# AI_MEMORY_SKILL_ROOTS); the legacy SKILLS_SRC env still pins it to a single
# dir. Each entry is a skill dir containing a SKILL.md.
#
# Usage:
#   link-skills.sh [TARGET_DIR]        # default: ~/.claude/skills
#   link-skills.sh --list              # list canonical skills and exit
#   link-skills.sh --dry-run [TARGET]  # show what would change, do nothing
#
# Examples:
#   link-skills.sh                                  # Claude Code
#   link-skills.sh ~/.config/opencode/skills        # another harness
#
# Idempotent. Only creates/repairs symlinks that point into the canonical
# store; never touches real dirs or foreign symlinks it didn't create.
#
# Also prunes dangling store-shaped symlinks: a link left behind when its skill
# was renamed or the memory tree moved is never revisited by the link loop
# (which only walks skills that still exist), so it would otherwise survive
# indefinitely. A link is pruned only when it is dangling AND its target sits
# directly under a skills/ or .skill-cache/ dir AND the target basename matches
# the link name — deliberately matching on shape rather than on the *current*
# store roots, since a moved tree leaves links pointing at the old root.

set -euo pipefail

. "$(cd "$(dirname "$0")" && pwd)/_lib.sh"

# Legacy single-source override: SKILLS_SRC pins enumeration to one dir.
[ -n "${SKILLS_SRC:-}" ] && export AI_MEMORY_SKILL_ROOTS="$SKILLS_SRC"

DRY_RUN=0
TARGET=""

for arg in "$@"; do
  case "$arg" in
    --list)
      list_skill_dirs | while IFS= read -r d; do basename "$d"; done
      exit 0
      ;;
    --dry-run) DRY_RUN=1 ;;
    -*) echo "unknown flag: $arg" >&2; exit 2 ;;
    *) TARGET="$arg" ;;
  esac
done

TARGET="${TARGET:-$HOME/.claude/skills}"

mkdir -p "$TARGET"

SCOPE_FILE="$(skill_cache_dir)/skills.scope"
scoped_names=""
[ -f "$SCOPE_FILE" ] && scoped_names="$(awk -F '\t' '/^#/{next} NF>=2{print $1}' "$SCOPE_FILE" | sort -u)"

linked=0 skipped=0 repaired=0 unscoped=0
while IFS= read -r d; do
  [ -n "$d" ] || continue
  name="$(basename "$d")"
  if [ -n "$scoped_names" ] && printf '%s\n' "$scoped_names" | grep -Fxq -- "$name"; then continue; fi
  src="$d"
  dst="$TARGET/$name"

  if [ -L "$dst" ]; then
    cur="$(readlink "$dst")"
    if [ "$cur" = "$src" ]; then skipped=$((skipped+1)); continue; fi
    echo "repair: $name ($cur -> $src)"
    [ "$DRY_RUN" = 1 ] || { rm "$dst"; ln -s "$src" "$dst"; }
    repaired=$((repaired+1))
    continue
  fi
  if [ -e "$dst" ]; then
    echo "WARN: $dst exists and is not a symlink — leaving untouched" >&2
    continue
  fi
  echo "link: $name"
  [ "$DRY_RUN" = 1 ] || ln -s "$src" "$dst"
  linked=$((linked+1))
done < <(list_skill_dirs)

# A scoped name must have no global link. Remove a live one only when it is ours:
# its target is <root>/<name> for one of this tree's skill roots or its cache dir.
# Dangling links are left to the prune below.
# Paths are compared physically so a symlinked alias, extra slash or relative
# target of the same tree still counts as ours.
owned_roots="$({ skill_roots; skill_cache_dir; } | while IFS= read -r r; do (cd -P "$r" 2>/dev/null && pwd -P) || true; done | sort -u)"
while IFS= read -r name; do
  [ -n "$name" ] || continue
  dst="$TARGET/$name"
  [ -L "$dst" ] && [ -e "$dst" ] || continue
  tgt="$(readlink "$dst")"
  [ "$(basename "$tgt")" = "$name" ] || continue
  case "$tgt" in /*) ;; *) tgt="$TARGET/$tgt" ;; esac
  tdir="$(cd -P "$(dirname "$tgt")" 2>/dev/null && pwd -P)" || continue
  printf '%s\n' "$owned_roots" | grep -Fxq -- "$tdir" || continue
  echo "unlink: $name (project-scoped)"
  [ "$DRY_RUN" = 1 ] || rm "$dst"
  unscoped=$((unscoped+1))
done <<EOF
$scoped_names
EOF

# Matches on shape (dangling + target directly under skills/ or .skill-cache/
# + basename == link name) rather than against the *current* store roots: a
# moved or renamed tree leaves links pointing at a root that's no longer
# configured, and the main loop above only visits skills that still exist, so
# it never revisits one whose source is gone.
pruned=0
for dst in "$TARGET"/*; do
  [ -L "$dst" ] || continue
  [ -e "$dst" ] && continue

  name="$(basename "$dst")"
  tgt="$(readlink "$dst")"
  parent="$(basename "$(dirname "$tgt")")"

  case "$parent" in
    skills|.skill-cache) ;;
    *)
      echo "WARN: $name dangles outside a skill store ($tgt) — leaving untouched" >&2
      continue
      ;;
  esac

  if [ "$(basename "$tgt")" != "$name" ]; then
    echo "WARN: $name dangles to a differently-named target ($tgt) — leaving untouched" >&2
    continue
  fi

  echo "prune: $name (dangling -> $tgt)"
  [ "$DRY_RUN" = 1 ] || rm "$dst"
  pruned=$((pruned+1))
done

tag=""; [ "$DRY_RUN" = 1 ] && tag=" [dry-run]"
echo "done: ${linked} linked, ${repaired} repaired, ${unscoped} unlinked, ${pruned} pruned, ${skipped} already-current (target: $TARGET)${tag}"
