#!/usr/bin/env bash
# Tests scripts/worktree-retire.sh: check mode is read-only, --apply removes the
# worktree + local branch and archives the overlay, every blocker leaves the tree
# untouched, a gone worktree retires its overlay alone. gh/bkt are stubs on PATH,
# so real CLI output shapes are NOT proven here.
. "$(dirname "$0")/_assert.sh"

if ! command -v git >/dev/null 2>&1; then printf '  SKIP git unavailable\n'; finish; fi

export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false \
    GIT_CONFIG_KEY_1=tag.gpgsign GIT_CONFIG_VALUE_1=false

SCRIPT="$SCRIPTS_DIR/worktree-retire.sh"
MEM="$(new_sandbox)"; CODE="$(new_sandbox)"; BIN="$(new_sandbox)"
MEM="$(cd "$MEM" && pwd -P)"; CODE="$(cd "$CODE" && pwd -P)"; BIN="$(cd "$BIN" && pwd -P)"
trap 'rm -rf "$MEM" "$CODE" "$BIN"' EXIT
export MEMORY_DIR="$MEM"
seed_min_tree "$MEM"
PROJ="$MEM/projects/proj"
mkdir -p "$PROJ"
cat > "$PROJ/memory.md" <<EOF
---
topic: proj
scope: project
summary: proj summary
repo_path: $CODE
---
# Project: proj
EOF
TODAY="$(date +%Y-%m-%d)"

cat > "$BIN/gh" <<'EOF'
#!/usr/bin/env bash
[ -z "${STUB_FAIL:-}" ] || exit 1
case "$*" in
    *"--state merged"*) printf '%s\n' "${STUB_MERGED:-}" ;;
    *"--state open"*) printf '%s\n' "${STUB_OPEN:-0}" ;;
esac
exit 0
EOF
cat > "$BIN/bkt" <<'EOF'
#!/usr/bin/env bash
[ -z "${STUB_FAIL:-}" ] || exit 1
case "$*" in
    *"--state MERGED"*) printf '%s\n' "${STUB_MERGED:-}" ;;
    *"--state OPEN"*) printf '%s\n' "${STUB_OPEN:-0}" ;;
esac
exit 0
EOF
chmod +x "$BIN/gh" "$BIN/bkt"
export PATH="$BIN:$PATH"

git -C "$CODE" init -q
git -C "$CODE" -c user.name=T -c user.email=t@e commit --allow-empty -qm init
git -C "$CODE" remote add origin https://github.com/acme/proj.git

mk_wt() {
    git -C "$CODE" worktree add -q -b "$1" "$CODE/.claude/worktrees/$1" 2>/dev/null
    git -C "$CODE/.claude/worktrees/$1" -c user.name=T -c user.email=t@e commit --allow-empty -qm "work $1"
    printf '# Working\n\nOVERLAY-%s\n' "$1" > "$PROJ/working.$1.md"
}
wt_head() { git -C "$CODE/.claude/worktrees/$1" rev-parse HEAD; }
set_merged() { local sha; sha="$(wt_head "$2")"; export STUB_MERGED="$1 $sha"; }
run() { ( cd "$MEM" && bash "$SCRIPT" "$@" 2>&1 ); }
branch_exists() { git -C "$CODE" show-ref --verify --quiet "refs/heads/$1"; }

# ---- usage errors -> 2
out="$(run)"; rc=$?
assert_exit 2 "$rc" "no args exits 2"
out="$(run proj)"; rc=$?
assert_exit 2 "$rc" "one arg exits 2"
out="$(run proj feat1 --bogus)"; rc=$?
assert_exit 2 "$rc" "unknown flag exits 2"
out="$(run proj ../evil)"; rc=$?
assert_exit 2 "$rc" "path-ish name exits 2"

# ---- R1: check mode, merged + clean, makes no changes
mk_wt feat1
H="$(wt_head feat1)"
export STUB_MERGED="42 $H"
out="$(run proj feat1)"; rc=$?
assert_exit 0 "$rc" "check: retirable exits 0"
assert_contains "$out" "worktree: $CODE/.claude/worktrees/feat1" "check: prints worktree path"
assert_contains "$out" "branch: feat1" "check: prints branch"
assert_contains "$out" "pr: merged #42" "check: prints PR state"
assert_contains "$out" "clean: clean" "check: prints clean state"
assert_contains "$out" "overlay: $PROJ/working.feat1.md" "check: prints overlay path"
assert_contains "$out" "verdict: retirable" "check: verdict retirable"
assert_file "$CODE/.claude/worktrees/feat1" "check: worktree untouched"
assert_file "$PROJ/working.feat1.md" "check: overlay untouched"
branch_exists feat1 && _ok "check: branch untouched" || _bad "check: branch untouched"

# ---- R2: --apply
git -C "$CODE" update-ref refs/remotes/origin/feat1 "$H"
out="$(run proj feat1 --apply)"; rc=$?
assert_exit 0 "$rc" "apply: exits 0"
assert_not_file "$CODE/.claude/worktrees/feat1" "apply: worktree removed"
branch_exists feat1 && _bad "apply: local branch deleted" || _ok "apply: local branch deleted"
assert_not_file "$PROJ/working.feat1.md" "apply: overlay moved away"
assert_file "$PROJ/archive/working/$TODAY-feat1.md" "apply: overlay archived with date-key name"
assert_contains "$(cat "$PROJ/archive/working/$TODAY-feat1.md")" "OVERLAY-feat1" "apply: archived content intact"
git -C "$CODE" show-ref --verify --quiet refs/remotes/origin/feat1 \
    && _ok "apply: remote-tracking ref untouched" || _bad "apply: remote-tracking ref untouched"

# ---- R2: archive collision does not overwrite
mk_wt feat2
H="$(wt_head feat2)"; export STUB_MERGED="43 $H"
mkdir -p "$PROJ/archive/working"
printf 'PRE-EXISTING\n' > "$PROJ/archive/working/$TODAY-feat2.md"
out="$(run proj feat2 --apply)"; rc=$?
assert_exit 0 "$rc" "collision: exits 0"
assert_contains "$out" "already exists" "collision: reported"
assert_eq "PRE-EXISTING" "$(cat "$PROJ/archive/working/$TODAY-feat2.md")" "collision: archive not overwritten"
assert_file "$PROJ/working.feat2.md" "collision: overlay left in place"
assert_not_file "$CODE/.claude/worktrees/feat2" "collision: worktree still removed"

# ---- R3: blockers change nothing
assert_blocked() {
    # assert_blocked <name> <expect-substring> <label> [run-dir]
    local name="$1" want="$2" label="$3" dir="${4:-$MEM}" o rc
    o="$( cd "$dir" && bash "$SCRIPT" proj "$name" 2>&1 )"; rc=$?
    assert_exit 1 "$rc" "$label: check exits 1"
    assert_contains "$o" "verdict: blocked — " "$label: blocked verdict"
    assert_contains "$o" "$want" "$label: reason"
    o="$( cd "$dir" && bash "$SCRIPT" proj "$name" --apply 2>&1 )"; rc=$?
    assert_exit 1 "$rc" "$label: apply exits 1"
    assert_file "$CODE/.claude/worktrees/$name" "$label: worktree intact"
    assert_file "$PROJ/working.$name.md" "$label: overlay intact"
    branch_exists "$name" && _ok "$label: branch intact" || _bad "$label: branch intact"
}

mk_wt blk-open
export STUB_MERGED="" STUB_OPEN=1
assert_blocked blk-open "still open" "open PR"
out="$(run proj blk-open)"
assert_contains "$out" "pr: open" "open PR: state shown"

export STUB_OPEN=0
mk_wt blk-none
assert_blocked blk-none "no merged PR" "no PR"
out="$(run proj blk-none)"
assert_contains "$out" "pr: none" "no PR: state shown"

mk_wt blk-unk
export STUB_FAIL=1
assert_blocked blk-unk "unknown" "CLI failure"
out="$(run proj blk-unk)"
assert_contains "$out" "pr: unknown" "CLI failure: state shown"
unset STUB_FAIL

mk_wt blk-dirty
set_merged 44 blk-dirty
printf 'x\n' > "$CODE/.claude/worktrees/blk-dirty/untracked.txt"
assert_blocked blk-dirty "uncommitted" "dirty tree"

mk_wt blk-head
export STUB_MERGED="45 0000000000000000000000000000000000000000"
assert_blocked blk-head "unpushed" "HEAD differs from PR head"

mk_wt blk-cwd
set_merged 46 blk-cwd
assert_blocked blk-cwd "ExitWorktree" "cwd inside worktree" "$CODE/.claude/worktrees/blk-cwd"
mkdir -p "$CODE/.claude/worktrees/blk-cwd/sub"
o="$( cd "$CODE/.claude/worktrees/blk-cwd/sub" && bash "$SCRIPT" proj blk-cwd 2>&1 )"; rc=$?
assert_exit 1 "$rc" "cwd in worktree subdir: exits 1"

# ---- R4: provider from origin; Bitbucket through bkt
git -C "$CODE" remote set-url origin https://bitbucket.org/acme/proj.git
mk_wt bb1
set_merged 77 bb1
out="$(run proj bb1)"; rc=$?
assert_exit 0 "$rc" "bkt: merged PR retirable"
assert_contains "$out" "pr: merged #77" "bkt: PR state read through bkt"

mk_wt bb2
export STUB_MERGED="78 0000000000000000000000000000000000000000"
out="$(run proj bb2)"; rc=$?
assert_exit 1 "$rc" "bkt: HEAD differs from PR head blocked"

# bkt reporting no head commit falls back to upstream comparison
mk_wt bb3
export STUB_MERGED="79"
out="$(run proj bb3)"; rc=$?
assert_exit 1 "$rc" "bkt: no head + no upstream blocked"
git -C "$CODE" update-ref refs/remotes/origin/bb3 "$(wt_head bb3)"
git -C "$CODE" config branch.bb3.remote origin
git -C "$CODE" config branch.bb3.merge refs/heads/bb3
out="$(run proj bb3)"; rc=$?
assert_exit 0 "$rc" "bkt: no head, pushed upstream retirable"
mk_wt bb4
git -C "$CODE" update-ref refs/remotes/origin/bb4 "$(git -C "$CODE" rev-parse bb4~1)"
git -C "$CODE" config branch.bb4.remote origin
git -C "$CODE" config branch.bb4.merge refs/heads/bb4
export STUB_MERGED="80"
out="$(run proj bb4)"; rc=$?
assert_exit 1 "$rc" "bkt: no head, unpushed commit blocked"

mk_wt bb5
export STUB_MERGED="" STUB_OPEN=2
out="$(run proj bb5)"
assert_contains "$out" "pr: open" "bkt: open PR detected"

git -C "$CODE" remote set-url origin https://example.com/acme/proj.git
mk_wt other1
set_merged 81 other1
out="$(run proj other1)"; rc=$?
assert_exit 1 "$rc" "unknown provider: blocked"
assert_contains "$out" "pr: unknown" "unknown provider: state unknown"
git -C "$CODE" remote set-url origin https://github.com/acme/proj.git

# ---- R5: gone worktree with overlay retires the overlay only
printf '# Working\n\nGONE-OVERLAY\n' > "$PROJ/working.Gone-Feat.md"
out="$(run proj Gone-Feat)"; rc=$?
assert_exit 0 "$rc" "gone: retirable exits 0"
assert_contains "$out" "worktree: gone" "gone: reported"
assert_contains "$out" "verdict: retirable" "gone: verdict retirable"
assert_file "$PROJ/working.Gone-Feat.md" "gone: check leaves overlay"
out="$(run proj Gone-Feat --apply)"; rc=$?
assert_exit 0 "$rc" "gone: apply exits 0"
assert_not_file "$PROJ/working.Gone-Feat.md" "gone: overlay moved"
assert_file "$PROJ/archive/working/$TODAY-Gone-Feat.md" "gone: key kept as-is, not lowercased"

out="$(run proj never-existed)"; rc=$?
assert_exit 1 "$rc" "gone + no overlay: blocked"
assert_contains "$out" "verdict: blocked" "gone + no overlay: verdict"

# ---- R5: live worktree key honours .agents/memory-session (sanitized marker)
mk_wt marker1
mkdir -p "$CODE/.claude/worktrees/marker1/.agents"
printf 'Custom Key\n' > "$CODE/.claude/worktrees/marker1/.agents/memory-session"
printf '# Working\n\nMARKER-OVERLAY\n' > "$PROJ/working.custom-key.md"
set_merged 90 marker1
printf '.agents/\n' >> "$CODE/.git/info/exclude"
out="$(run proj marker1)"
assert_contains "$out" "overlay: $PROJ/working.custom-key.md" "live: overlay key from marker via resolve_session_key"
out="$(run proj marker1 --apply)"; rc=$?
assert_exit 0 "$rc" "live marker: apply exits 0"
assert_file "$PROJ/archive/working/$TODAY-custom-key.md" "live marker: archived under resolved key"
assert_file "$PROJ/working.marker1.md" "live marker: unrelated name-keyed overlay untouched"

# ---- live worktree without an overlay still retires
mk_wt noover
rm -f "$PROJ/working.noover.md"
set_merged 91 noover
out="$(run proj noover --apply)"; rc=$?
assert_exit 0 "$rc" "no overlay: apply exits 0"
assert_not_file "$CODE/.claude/worktrees/noover" "no overlay: worktree removed"

finish
