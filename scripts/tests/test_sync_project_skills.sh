#!/usr/bin/env bash
# Tests for scripts/sync-project-skills.sh — project-scoped skill fan-out.
# Focus: repo_path resolution via the shared resolve_repo_path (relative to
# AI_MEMORY_PROJECTS_ROOT, the $MEMORY_DIR sentinel, unresolvable), plus link/
# copy/list/idempotency behavior. Pure bash 3.2; isolated MEMORY_DIR + root.
. "$(dirname "$0")/_assert.sh"

SYNC="$SCRIPTS_DIR/sync-project-skills.sh"

MEM="$(new_sandbox)"          # the memory tree (projects/<p>/skills/<s>/SKILL.md live here)
ROOT="$(new_sandbox)"         # where code checkouts live (AI_MEMORY_PROJECTS_ROOT)
export AI_MEMORY_PROJECTS_ROOT="$ROOT"
trap 'rm -rf "$MEM" "$ROOT"' EXIT

# mk_project <project> <repo_path-value> — scaffold a project + one skill.
mk_project() {
    local proj="$1" rpval="$2"
    mkdir -p "$MEM/projects/$proj/skills/$proj-skill"
    printf '# %s skill\n' "$proj" > "$MEM/projects/$proj/skills/$proj-skill/SKILL.md"
    cat > "$MEM/projects/$proj/memory.md" <<EOF
---
topic: $proj
scope: project
summary: s
repo_path: $rpval
---
EOF
}

run() { MEMORY_DIR="$MEM" bash "$SYNC" "$@" 2>&1; }

# --- relative repo_path resolves and links (the core regression) ---
mkdir -p "$ROOT/myrepo"
mk_project relproj myrepo
out="$(run --harness claude relproj)"
assert_contains "$out" "link: relproj/relproj-skill" "relative repo_path links"
assert_not_contains "$out" "normalize first" "no stale normalize-first rejection"
assert_file "$ROOT/myrepo/.claude/skills/relproj-skill" "symlink created under resolved checkout"
assert_eq "$MEM/projects/relproj/skills/relproj-skill" \
          "$(readlink "$ROOT/myrepo/.claude/skills/relproj-skill")" \
          "symlink points back to the canonical store"

# --- second run is idempotent ---
out="$(run --harness claude relproj)"
assert_contains "$out" "already-current/skipped" "re-run is idempotent"

# --- $MEMORY_DIR sentinel resolves to the memory tree itself ---
mk_project metaproj '$MEMORY_DIR'
run --harness claude metaproj >/dev/null
assert_file "$MEM/.claude/skills/metaproj-skill" "\$MEMORY_DIR sentinel resolves to memory tree"

# --- unresolvable repo_path (missing dir, no remote) -> warn + skip ---
mk_project ghostproj does-not-exist-anywhere
out="$(run --harness claude ghostproj)"
assert_contains "$out" "cannot resolve" "unresolvable repo_path warns"
assert_contains "$out" "1 warnings" "skips the one project, no crash"

# --- --list prints the absolute resolved target ---
out="$(run --harness claude --list relproj)"
assert_contains "$out" "$ROOT/myrepo/.claude/skills/relproj-skill" "--list shows absolute resolved target"

# --- copy mode materializes the SKILL.md in the repo ---
mkdir -p "$ROOT/copyrepo"
mk_project copyproj copyrepo
run --harness claude --mode copy copyproj >/dev/null
assert_file "$ROOT/copyrepo/.claude/skills/copyproj-skill/SKILL.md" "copy mode copies the skill into the repo"

# --- MEMORY_DIR selects the tree; it used to be clobbered ---------------------
# The script assigned MEMORY_DIR="$MEM" BEFORE sourcing _lib.sh, so a user-set
# MEMORY_DIR was discarded and the SELF-LOCATED tree synced instead — silently,
# and into whatever real repos that tree points at. The sandbox here holds only
# `relproj`, so if resolution regresses to self-location the listing names some
# other project (or nothing) and these assertions fail.
out="$(MEMORY_DIR="$MEM" bash "$SYNC" --harness claude --list relproj)"
assert_contains "$out" "relproj/relproj-skill" "MEMORY_DIR selects the tree to sync"
assert_not_contains "$out" "WARN: MEMORY_ROOT" "no deprecation notice when MEMORY_ROOT is unset"

# A tree with no projects/ at all must fail loudly rather than silently falling
# back to self-location — the fail-closed half of the same bug.
EMPTY="$(new_sandbox)"
set +e
out="$(MEMORY_DIR="$EMPTY" bash "$SYNC" --harness claude --list 2>&1)"; code=$?
set -e
assert_exit 1 "$code" "MEMORY_DIR pointing at a tree with no projects/ exits 1"
assert_contains "$out" "no projects dir" "…and says so rather than syncing another tree"
rm -rf "$EMPTY"

# --- MEMORY_ROOT still works, but warns (deprecated alias) --------------------
# Honoured deliberately: silently ignoring it would reintroduce the very
# wrong-tree failure above for anyone who had set it.
out="$(MEMORY_ROOT="$MEM" bash "$SYNC" --harness claude --list relproj 2>&1)"
assert_contains "$out" "relproj/relproj-skill" "MEMORY_ROOT is still honoured"
assert_contains "$out" "MEMORY_ROOT is deprecated" "…and prints a deprecation notice"

# MEMORY_ROOT wins over MEMORY_DIR while the shim exists, so anyone who set both
# keeps the tree they had rather than silently switching.
out="$(MEMORY_ROOT="$MEM" MEMORY_DIR="$ROOT" bash "$SYNC" --harness claude --list relproj 2>&1)"
assert_contains "$out" "relproj/relproj-skill" "MEMORY_ROOT takes precedence over MEMORY_DIR"

# --- R3/R4: the scope file is a second source ---------------------------------
mkdir -p "$ROOT/scoperepoA" "$ROOT/scoperepoB"
mk_project scopeA scoperepoA
mk_project scopeB scoperepoB
mk_project scopenorepo does-not-exist-anywhere
mkdir -p "$MEM/skills/auth-s" "$MEM/.skill-cache/rem-s"
printf '# auth\n' > "$MEM/skills/auth-s/SKILL.md"
printf '# rem\n' > "$MEM/.skill-cache/rem-s/SKILL.md"
printf '# skills.scope\nauth-s\tscopeA\nauth-s\tscopeB\nrem-s\tscopeA\nauth-s\tnosuchproject\nauth-s\tscopenorepo\n' > "$MEM/.skill-cache/skills.scope"

out="$(run --dry-run --harness all scopeA)"
assert_contains "$out" "link: scopeA/auth-s -> .claude/skills" "dry-run reports the authored claude link"
assert_contains "$out" "link: scopeA/rem-s -> .agents/skills" "dry-run reports the remote codex link"
assert_not_file "$ROOT/scoperepoA/.claude/skills/auth-s" "dry-run writes no scoped link"

set +e; out="$(run --harness all)"; code=$?; set -e
assert_exit 0 "$code" "scoped sync exits 0 despite unknown and unresolvable projects"
for h in .claude/skills .agents/skills; do
    assert_eq "$MEM/skills/auth-s" "$(readlink "$ROOT/scoperepoA/$h/auth-s")" "authored scoped skill linked into scopeA $h"
    assert_eq "$MEM/.skill-cache/rem-s" "$(readlink "$ROOT/scoperepoA/$h/rem-s")" "remote scoped skill linked into scopeA $h"
    assert_eq "$MEM/skills/auth-s" "$(readlink "$ROOT/scoperepoB/$h/auth-s")" "authored scoped skill linked into scopeB $h"
done
assert_not_file "$ROOT/scoperepoB/.claude/skills/rem-s" "a skill is not linked into a project it does not list"
assert_contains "$out" "nosuchproject" "unknown project is named"
assert_contains "$out" "WARN: nosuchproject" "unknown project warns"
assert_contains "$out" "WARN: scopenorepo — cannot resolve" "project with no resolvable repo warns"

out="$(run --harness claude --list scopeA)"
assert_contains "$out" "scopeA/auth-s -> $ROOT/scoperepoA/.claude/skills/auth-s" "--list shows scoped targets"

# --- a name both project-local and scoped: project-local wins, no flip-flop ---
mkdir -p "$ROOT/clashrepo" "$MEM/projects/clash/skills/dup-s" "$MEM/skills/dup-s"
mk_project clash clashrepo
printf '# local\n' > "$MEM/projects/clash/skills/dup-s/SKILL.md"
printf '# global\n' > "$MEM/skills/dup-s/SKILL.md"
printf 'dup-s\tclash\n' >> "$MEM/.skill-cache/skills.scope"
out="$(run --harness claude clash)"
assert_contains "$out" "WARN: clash/dup-s" "a name in both sources warns"
assert_eq "$MEM/projects/clash/skills/dup-s" "$(readlink "$ROOT/clashrepo/.claude/skills/dup-s")" "project-local copy wins"
out="$(run --harness claude clash)"
assert_not_contains "$out" "repair:" "re-run does not flip the clashing link"
assert_contains "$out" "0 repaired" "re-run reports no repair"

# --- a leftover project-local dir without SKILL.md does not hide the scoped skill ---
mkdir -p "$ROOT/leftrepo" "$MEM/skills/left-s"
mk_project left leftrepo
mkdir -p "$MEM/projects/left/skills/left-s"
printf '# global\n' > "$MEM/skills/left-s/SKILL.md"
printf 'left-s\tleft\n' >> "$MEM/.skill-cache/skills.scope"
out="$(run --harness claude left)"
assert_not_contains "$out" "WARN: left/left-s" "an empty project-local dir is not a clash"
assert_eq "$MEM/skills/left-s" "$(readlink "$ROOT/leftrepo/.claude/skills/left-s")" "scoped skill still links past an empty project-local dir"

# --- prune: dropping a project from the scope removes only our stale link ---
mkdir -p "$ROOT/prA" "$ROOT/prB" "$MEM/skills/pr-s" "$ROOT/elsewhere/skills/pr-f"
mk_project prA prA
mk_project prB prB
printf '# pr\n' > "$MEM/skills/pr-s/SKILL.md"
printf '# foreign\n' > "$ROOT/elsewhere/skills/pr-f/SKILL.md"
cp "$MEM/.skill-cache/skills.scope" "$MEM/.skill-cache/skills.scope.bak"
printf 'pr-s\tprA\npr-s\tprB\n' >> "$MEM/.skill-cache/skills.scope"
run --harness all prA prB >/dev/null
ln -s "$ROOT/elsewhere/skills/pr-f" "$ROOT/prB/.claude/skills/pr-f"
ln -s "../../../../nowhere/skills/pr-gone" "$ROOT/prB/.claude/skills/pr-gone"
mkdir -p "$ROOT/prB/.claude/skills/real-dir"
cp "$MEM/.skill-cache/skills.scope.bak" "$MEM/.skill-cache/skills.scope"
printf 'pr-s\tprA\n' >> "$MEM/.skill-cache/skills.scope"
out="$(run --dry-run --harness all prB)"
assert_contains "$out" "unlink: .claude/skills/pr-s" "dry-run reports the stale per-repo link"
assert_file "$ROOT/prB/.claude/skills/pr-s" "dry-run keeps the stale link"
out="$(run --harness all)"
for h in .claude/skills .agents/skills; do
    rc=0; [ -L "$ROOT/prB/$h/pr-s" ] || rc=1
    assert_exit 1 "$rc" "stale scoped link removed from prB $h"
    assert_eq "$MEM/skills/pr-s" "$(readlink "$ROOT/prA/$h/pr-s")" "still-scoped link kept in prA $h"
done
rc=0; [ -L "$ROOT/prB/.claude/skills/pr-f" ] || rc=1
assert_exit 0 "$rc" "a link into another tree's skills/ is left alone"
rc=0; [ -L "$ROOT/prB/.claude/skills/pr-gone" ] || rc=1
assert_exit 0 "$rc" "a dangling link outside our roots is left alone"
assert_file "$ROOT/prB/.claude/skills/real-dir" "a real dir is left alone"
assert_eq "$MEM/projects/relproj/skills/relproj-skill" "$(readlink "$ROOT/myrepo/.claude/skills/relproj-skill")" "project-local links survive a full prune"
out="$(run --harness all)"
assert_contains "$out" "0 unlinked" "prune is idempotent"

# a repo shared with a filtered-out project keeps that project's links
mkdir -p "$ROOT/shared" "$MEM/skills/sh-s"
mk_project shX shared
mk_project shY shared
printf '# sh\n' > "$MEM/skills/sh-s/SKILL.md"
printf 'sh-s\tshX\n' >> "$MEM/.skill-cache/skills.scope"
run --harness claude shX >/dev/null
out="$(run --harness claude shY)"
assert_not_contains "$out" "unlink: .claude/skills/sh-s" "filtered run keeps a shared repo's link for another project"
assert_file "$ROOT/shared/.claude/skills/sh-s" "shared repo link survives"

finish
