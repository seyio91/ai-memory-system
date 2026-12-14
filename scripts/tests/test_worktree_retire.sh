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
    *"--state MERGED"*)
        set -- ${STUB_MERGED:-}
        if [ -z "${1:-}" ]; then echo '[]'; else
            jq -n --arg id "$1" --arg sha "${2:-}" --arg b "${STUB_BKT_BRANCH:-}" \
                '[{id: ($id | tonumber), fromRef: ({displayId: $b} + (if $sha == "" then {} else {latestCommit: $sha} end))}]'
        fi ;;
    *"--state OPEN"*)
        if [ "${STUB_OPEN:-0}" = 0 ]; then echo '[]'; else
            jq -n --arg b "${STUB_BKT_BRANCH:-}" '[{id: 1, fromRef: {displayId: $b}}]'
        fi ;;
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

assert_contains "$out" "ignored: none" "check: no ignored files"

mk_wt ign1
printf 'secret.env\n' > "$CODE/.claude/worktrees/ign1/.gitignore"
git -C "$CODE/.claude/worktrees/ign1" add .gitignore
git -C "$CODE/.claude/worktrees/ign1" -c user.name=T -c user.email=t@e commit -qm "ignore"
printf 'k=v\n' > "$CODE/.claude/worktrees/ign1/secret.env"
set_merged 47 ign1
out="$(run proj ign1)"; rc=$?
assert_exit 0 "$rc" "ignored files do not block"
assert_contains "$out" "ignored: 1 path(s)" "ignored: count shown"
assert_contains "$out" "  secret.env" "ignored: path listed"
assert_contains "$out" "verdict: retirable" "ignored: verdict still retirable"
git -C "$CODE" worktree remove --force "$CODE/.claude/worktrees/ign1"
git -C "$CODE" branch -D ign1 >/dev/null
rm -f "$PROJ/working.ign1.md"

mk_wt ign2
for i in 1 2 3 4 5 6 7 8 9 10 11 12; do printf 'x\n' > "$CODE/.claude/worktrees/ign2/f$i.log"; done
printf '*.log\n' > "$CODE/.claude/worktrees/ign2/.gitignore"
git -C "$CODE/.claude/worktrees/ign2" add .gitignore
git -C "$CODE/.claude/worktrees/ign2" -c user.name=T -c user.email=t@e commit -qm "ignore logs"
set_merged 48 ign2
out="$(run proj ign2)"
assert_contains "$out" "ignored: 12 path(s)" "ignored: many paths counted"
assert_contains "$out" "(+2 more)" "ignored: overflow summarised"
git -C "$CODE" worktree remove --force "$CODE/.claude/worktrees/ign2"
git -C "$CODE" branch -D ign2 >/dev/null

mk_wt ign3
mkdir -p "$CODE/.claude/worktrees/ign3/src"
printf '*.o\n' > "$CODE/.claude/worktrees/ign3/.gitignore"
printf 'x\n' > "$CODE/.claude/worktrees/ign3/src/keep.c"
git -C "$CODE/.claude/worktrees/ign3" add .gitignore src/keep.c
git -C "$CODE/.claude/worktrees/ign3" -c user.name=T -c user.email=t@e commit -qm "ignore objects"
i=0
while [ "$i" -lt 3000 ]; do
    : > "$CODE/.claude/worktrees/ign3/src/build_artifact_output_$i.o"
    i=$((i + 1))
done
set_merged 49 ign3
out="$(run proj ign3)"; rc=$?
assert_exit 0 "$rc" "large ignored list: no SIGPIPE exit"
assert_contains "$out" "ignored: 3000 path(s)" "large ignored list: counted"
assert_contains "$out" "verdict: retirable" "large ignored list: verdict printed"
git -C "$CODE" worktree remove --force "$CODE/.claude/worktrees/ign3"
git -C "$CODE" branch -D ign3 >/dev/null
rm -f "$PROJ/working.ign2.md"
set_merged 42 feat1 2>/dev/null || true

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
mk_wt bb1; export STUB_BKT_BRANCH=bb1
set_merged 77 bb1
out="$(run proj bb1)"; rc=$?
assert_exit 0 "$rc" "bkt: merged PR retirable"
assert_contains "$out" "pr: merged #77" "bkt: PR state read through bkt"

mk_wt bb2; export STUB_BKT_BRANCH=bb2
export STUB_MERGED="78 0000000000000000000000000000000000000000"
out="$(run proj bb2)"; rc=$?
assert_exit 1 "$rc" "bkt: HEAD differs from PR head blocked"

# bkt reporting no head commit falls back to upstream comparison
mk_wt bb3; export STUB_BKT_BRANCH=bb3
export STUB_MERGED="79"
out="$(run proj bb3)"; rc=$?
assert_exit 1 "$rc" "bkt: no head + no upstream blocked"
git -C "$CODE" update-ref refs/remotes/origin/bb3 "$(wt_head bb3)"
git -C "$CODE" config branch.bb3.remote origin
git -C "$CODE" config branch.bb3.merge refs/heads/bb3
out="$(run proj bb3)"; rc=$?
assert_exit 0 "$rc" "bkt: no head, pushed upstream retirable"
mk_wt bb4; export STUB_BKT_BRANCH=bb4
git -C "$CODE" update-ref refs/remotes/origin/bb4 "$(git -C "$CODE" rev-parse bb4~1)"
git -C "$CODE" config branch.bb4.remote origin
git -C "$CODE" config branch.bb4.merge refs/heads/bb4
export STUB_MERGED="80"
out="$(run proj bb4)"; rc=$?
assert_exit 1 "$rc" "bkt: no head, unpushed commit blocked"

mk_wt bb5; export STUB_BKT_BRANCH=bb5
export STUB_MERGED="" STUB_OPEN=2
out="$(run proj bb5)"
assert_contains "$out" "pr: open" "bkt: open PR detected"

QB='q"b'
git -C "$CODE" worktree add -q -b "$QB" "$CODE/.claude/worktrees/quoted" 2>/dev/null
git -C "$CODE/.claude/worktrees/quoted" -c user.name=T -c user.email=t@e commit --allow-empty -qm "work quoted"
printf '# Working\n' > "$PROJ/working.quoted.md"
QSHA="$(wt_head quoted)"
export STUB_OPEN=0 STUB_MERGED="55 $QSHA" STUB_BKT_BRANCH='other'
out="$(run proj quoted)"; rc=$?
assert_exit 1 "$rc" "bkt: quote in branch, stub returns a different branch: blocked"
assert_not_contains "$out" "pr: merged" "bkt: quote in branch never reports merged for another branch"
export STUB_BKT_BRANCH="$QB"
out="$(run proj quoted)"; rc=$?
assert_exit 0 "$rc" "bkt: quote in branch, stub returns that branch: retirable"
assert_contains "$out" "pr: merged #55" "bkt: quote in branch matched literally"
export STUB_BKT_BRANCH='q"b" or true or "'
out="$(run proj quoted)"; rc=$?
assert_exit 1 "$rc" "bkt: injection-shaped branch in stub does not match"
git -C "$CODE" worktree remove --force "$CODE/.claude/worktrees/quoted"
git -C "$CODE" branch -D "$QB" >/dev/null
rm -f "$PROJ/working.quoted.md"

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

# ---- pruned entry, overlay present: branch never guessed or deleted
mk_wt pruned1
git -C "$CODE" worktree remove --force "$CODE/.claude/worktrees/pruned1"
set_merged_tip() { local sha; sha="$(git -C "$CODE" rev-parse "refs/heads/$2")"; export STUB_MERGED="$1 $sha"; }
set_merged_tip 60 pruned1
out="$(run proj pruned1)"; rc=$?
assert_exit 0 "$rc" "pruned entry: overlay-only retire in check mode"
assert_contains "$out" "branch: unknown (worktree entry pruned; check local branches by hand)" "pruned entry: branch line (check)"
out="$(run proj pruned1 --apply)"; rc=$?
assert_exit 0 "$rc" "pruned entry: apply exits 0"
assert_contains "$out" "branch: unknown (worktree entry pruned; check local branches by hand)" "pruned entry: branch line (apply)"
branch_exists pruned1 && _ok "pruned entry: branch never deleted" || _bad "pruned entry: branch never deleted"
assert_file "$PROJ/archive/working/$TODAY-pruned1.md" "pruned entry: overlay archived"
git -C "$CODE" branch -D pruned1 >/dev/null

# ---- prunable entry: folder deleted by hand, git still lists it
mk_wt prun2
set_merged_tip 61 prun2
rm -rf "$CODE/.claude/worktrees/prun2"
out="$(run proj prun2)"; rc=$?
assert_exit 0 "$rc" "prunable: retirable exits 0"
assert_contains "$out" "folder missing" "prunable: reported as missing folder"
assert_contains "$out" "branch: prun2" "prunable: branch kept from porcelain"
assert_contains "$out" "pr: merged #61" "prunable: PR check still runs"
assert_not_contains "$out" "uncommitted" "prunable: no misleading dirty reason"
assert_contains "$(git -C "$CODE" worktree list --porcelain)" "prun2" "prunable: check leaves entry"
out="$(run proj prun2 --apply)"; rc=$?
assert_exit 0 "$rc" "prunable: apply exits 0"
assert_not_contains "$(git -C "$CODE" worktree list --porcelain)" "worktrees/prun2" "prunable: entry pruned"
branch_exists prun2 && _bad "prunable: branch deleted" || _ok "prunable: branch deleted"
assert_file "$PROJ/archive/working/$TODAY-prun2.md" "prunable: overlay archived under recorded name"

mk_wt prun3
export STUB_MERGED="62 0000000000000000000000000000000000000000"
rm -rf "$CODE/.claude/worktrees/prun3"
out="$(run proj prun3 --apply)"; rc=$?
assert_exit 1 "$rc" "prunable: branch tip differs from PR head blocked"
branch_exists prun3 && _ok "prunable: blocked leaves branch" || _bad "prunable: blocked leaves branch"
assert_file "$PROJ/working.prun3.md" "prunable: blocked leaves overlay"

export STUB_MERGED="63"
out="$(run proj prun3)"; rc=$?
assert_exit 1 "$rc" "prunable: no provider head SHA blocked"
assert_contains "$out" "no PR head commit" "prunable: no-head reason"
git -C "$CODE" worktree prune
git -C "$CODE" branch -D prun3 >/dev/null

mk_wt prun4
set_merged_tip 64 prun4
git -C "$CODE" worktree lock "$CODE/.claude/worktrees/prun4"
rm -rf "$CODE/.claude/worktrees/prun4"
out="$(run proj prun4 --apply)"; rc=$?
assert_exit 1 "$rc" "locked prunable: apply exits 1"
assert_contains "$out" "apply failed: worktree entry" "locked prunable: clear failure message"
branch_exists prun4 && _ok "locked prunable: branch kept" || _bad "locked prunable: branch kept"
assert_file "$PROJ/working.prun4.md" "locked prunable: overlay kept"
git -C "$CODE" worktree unlock "$CODE/.claude/worktrees/prun4"
git -C "$CODE" worktree prune
git -C "$CODE" branch -D prun4 >/dev/null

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
