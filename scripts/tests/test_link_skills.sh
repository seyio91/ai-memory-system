#!/usr/bin/env bash
# link-skills.sh — linking, repair, and pruning of dangling store-shaped links.
. "$(dirname "$0")/_assert.sh"

LS="$SCRIPTS_DIR/link-skills.sh"

MEM="$(new_sandbox)"
trap 'rm -rf "$MEM"' EXIT
export MEMORY_DIR="$MEM"

mkdir -p "$MEM/skills/alpha" "$MEM/.skill-cache/beta"
printf '# alpha\n' > "$MEM/skills/alpha/SKILL.md"
printf '# beta\n'  > "$MEM/.skill-cache/beta/SKILL.md"

TARGET="$MEM/target"
mkdir -p "$TARGET"

out="$(bash "$LS" "$TARGET" 2>&1)"
assert_eq "$MEM/skills/alpha" "$(readlink "$TARGET/alpha")" "links a skill from skills/"
assert_eq "$MEM/.skill-cache/beta" "$(readlink "$TARGET/beta")" "links a skill from .skill-cache/"
assert_contains "$out" "0 pruned" "nothing to prune on a clean target"

# A rename or a moved memory tree leaves a link pointing at a path that no
# longer exists — the link loop never revisits it, so prune must catch it.
ln -s "/nonexistent/old/memory/skills/renamed" "$TARGET/renamed"
ln -s "/nonexistent/old/memory/.skill-cache/cached" "$TARGET/cached"

out="$(bash "$LS" "$TARGET" 2>&1)"
assert_contains "$out" "prune: renamed" "prunes a dangling link under skills/"
assert_contains "$out" "prune: cached" "prunes a dangling link under .skill-cache/"
assert_contains "$out" "2 pruned" "counts both prunes"
rc=0; [ -L "$TARGET/renamed" ] || rc=1
assert_exit 1 "$rc" "dangling skills/ link is gone"
rc=0; [ -L "$TARGET/cached" ] || rc=1
assert_exit 1 "$rc" "dangling .skill-cache/ link is gone"
assert_eq "$MEM/skills/alpha" "$(readlink "$TARGET/alpha")" "live links survive a prune pass"

# Conservative guards: shape must match, or the link is left alone.
ln -s "/nonexistent/elsewhere/notaskill" "$TARGET/notaskill"
ln -s "/nonexistent/old/memory/skills/other" "$TARGET/mismatch"

out="$(bash "$LS" "$TARGET" 2>&1)"
assert_contains "$out" "dangles outside a skill store" "warns on a dangling link outside a store"
assert_contains "$out" "dangles to a differently-named target" "warns on a name/target mismatch"
rc=0; [ -L "$TARGET/notaskill" ] || rc=1
assert_exit 0 "$rc" "foreign dangling link is left untouched"
rc=0; [ -L "$TARGET/mismatch" ] || rc=1
assert_exit 0 "$rc" "mismatched dangling link is left untouched"
assert_contains "$out" "0 pruned" "neither guarded link is pruned"

# --dry-run reports but does not remove.
rm "$TARGET/notaskill" "$TARGET/mismatch"
ln -s "/nonexistent/old/memory/skills/ghost" "$TARGET/ghost"

out="$(bash "$LS" --dry-run "$TARGET" 2>&1)"
assert_contains "$out" "prune: ghost" "dry-run reports the prune"
assert_contains "$out" "dry-run" "dry-run is tagged in the summary"
rc=0; [ -L "$TARGET/ghost" ] || rc=1
assert_exit 0 "$rc" "dry-run leaves the dangling link in place"

# A real directory is never removed, dangling-looking name or not.
mkdir -p "$TARGET/realdir"
out="$(bash "$LS" "$TARGET" 2>&1)"
rc=0; [ -d "$TARGET/realdir" ] || rc=1
assert_exit 0 "$rc" "a real directory is never pruned"

# --- R3: scoped names get no global link, and a live owned one is removed ------
mkdir -p "$MEM/skills/scoped-a" "$MEM/.skill-cache/scoped-b"
printf '# a\n' > "$MEM/skills/scoped-a/SKILL.md"
printf '# b\n' > "$MEM/.skill-cache/scoped-b/SKILL.md"
printf '# skills.scope\nscoped-a\tproj\nscoped-b\tproj\n' > "$MEM/.skill-cache/skills.scope"

T2="$MEM/target2"
mkdir -p "$T2"
out="$(bash "$LS" "$T2" 2>&1)"
assert_not_file "$T2/scoped-a" "no global link for a scoped authored name"
assert_not_file "$T2/scoped-b" "no global link for a scoped remote name"
assert_eq "$MEM/skills/alpha" "$(readlink "$T2/alpha")" "unscoped names still link"

ln -s "$MEM/skills/scoped-a" "$T2/scoped-a"
ln -s "$MEM/.skill-cache/scoped-b" "$T2/scoped-b"
foreign="$(new_sandbox)"
mkdir -p "$foreign/other/scoped-c"
printf '# scoped-c\n' > "$foreign/other/scoped-c/SKILL.md"
printf 'scoped-c\tproj\n' >> "$MEM/.skill-cache/skills.scope"
ln -s "$foreign/other/scoped-c" "$T2/scoped-c"
mkdir -p "$foreign/skills/scoped-d"
printf '# scoped-d\n' > "$foreign/skills/scoped-d/SKILL.md"
printf 'scoped-d\tproj\n' >> "$MEM/.skill-cache/skills.scope"
ln -s "$foreign/skills/scoped-d" "$T2/scoped-d"

out="$(bash "$LS" --dry-run "$T2" 2>&1)"
assert_contains "$out" "unlink: scoped-a" "dry-run reports the stale scoped link"
rc=0; [ -L "$T2/scoped-a" ] || rc=1
assert_exit 0 "$rc" "dry-run leaves the scoped link in place"

out="$(bash "$LS" "$T2" 2>&1)"
assert_contains "$out" "unlink: scoped-a" "removes a live owned link for a scoped authored name"
assert_contains "$out" "unlink: scoped-b" "removes a live owned link for a scoped remote name"
rc=0; [ -L "$T2/scoped-a" ] || rc=1
assert_exit 1 "$rc" "scoped authored link is gone"
rc=0; [ -L "$T2/scoped-b" ] || rc=1
assert_exit 1 "$rc" "scoped remote link is gone"
rc=0; [ -L "$T2/scoped-c" ] || rc=1
assert_exit 0 "$rc" "a foreign link for a scoped name is left alone"
rc=0; [ -L "$T2/scoped-d" ] || rc=1
assert_exit 0 "$rc" "a link into another tree's skills/ dir is left alone"
assert_not_contains "$out" "unlink: scoped-d" "a foreign skills/ link is not reported as unlinked"
rm -rf "$foreign"

# Same tree, different spelling: alias symlink, doubled slash, relative target.
mkdir -p "$MEM/skills/scoped-e" "$MEM/skills/scoped-f" "$MEM/skills/scoped-g"
for n in e f g; do printf '# %s\n' "$n" > "$MEM/skills/scoped-$n/SKILL.md"; printf 'scoped-%s\tproj\n' "$n" >> "$MEM/.skill-cache/skills.scope"; done
alias="$(new_sandbox)"; rm -rf "$alias"; ln -s "$MEM" "$alias"
ln -s "$alias/skills/scoped-e" "$T2/scoped-e"
ln -s "$MEM//skills/scoped-f" "$T2/scoped-f"
ln -s "../skills/scoped-g" "$T2/scoped-g"
out="$(bash "$LS" "$T2" 2>&1)"
for n in e f g; do
    rc=0; [ -L "$T2/scoped-$n" ] || rc=1
    assert_exit 1 "$rc" "owned link spelled differently (scoped-$n) is removed"
done
rm -f "$alias"

finish
