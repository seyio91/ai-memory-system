#!/usr/bin/env bash
# resolve-skills.sh — remote-skill manifest -> gitignored .skill-cache/ resolver.
# Uses a local file:// git repo as the "remote", so it runs fully offline.
. "$(dirname "$0")/_assert.sh"

RS="$SCRIPTS_DIR/resolve-skills.sh"
command -v git >/dev/null 2>&1 || { printf 'SKIP: git unavailable\n'; finish; }
python3 -c 'import tomllib' >/dev/null 2>&1 || { printf 'SKIP: need python3.11+ (tomllib)\n'; finish; }

MEM="$(new_sandbox)"; REPO="$(new_sandbox)"
trap 'rm -rf "$MEM" "$REPO"' EXIT
export MEMORY_DIR="$MEM"
mkdir -p "$MEM/skills"

run() { set +e; out=$(bash "$@" 2>&1); code=$?; set -e; }
manifest() { cat > "$MEM/skills.toml"; }

# --- build a "remote" git repo: skill at a subpath + one at the repo root -----
mkdir -p "$REPO/pkg/remote-sub"
printf -- '---\nname: remote-sub\ndescription: remote skill at a subpath.\n---\n# remote-sub\n' > "$REPO/pkg/remote-sub/SKILL.md"
printf -- '---\nname: remote-root\ndescription: skill at repo root (no path).\n---\n# remote-root\n' > "$REPO/SKILL.md"
git -C "$REPO" init -q
git -C "$REPO" config user.email t@t.co; git -C "$REPO" config user.name t
git -C "$REPO" add -A; git -C "$REPO" commit -qm init
BRANCH="$(git -C "$REPO" rev-parse --abbrev-ref HEAD)"
HEAD_SHA="$(git -C "$REPO" rev-parse HEAD)"

# --- no manifest -> nothing to do (exit 0) ------------------------------------
run "$RS"
assert_exit 0 "$code" "no manifest -> exit 0"
assert_contains "$out" "no remote skills declared" "reports nothing declared"

# --- resolve a subpath skill from the root manifest ----------------------------
manifest <<EOF
[[skills]]
name = "remote-sub"
url  = "file://$REPO"
ref  = "$BRANCH"
path = "pkg/remote-sub"
EOF
run "$RS"
assert_exit 0 "$code" "resolve root subpath skill -> exit 0"
assert_file "$MEM/.skill-cache/remote-sub/SKILL.md" "subpath skill materialized into cache"
set +e; [ -e "$MEM/.skill-cache/remote-sub/.git" ]
# Intentional status capture around a negative assertion.
# shellcheck disable=SC2319
e=$?; set -e
assert_exit 1 "$e" "cache copy carries no nested .git"
assert_contains "$(cat "$MEM/.skill-cache/skills.lock")" "$HEAD_SHA" "lockfile pins the resolved sha"

# it enumerates as a skill (list_skill_dirs third root)
. "$SCRIPTS_DIR/_lib.sh"
assert_contains "$(list_skill_dirs)" "$MEM/.skill-cache/remote-sub" "cached remote skill enumerated"
run "$SCRIPTS_DIR/validate-skills.sh"
assert_exit 0 "$code" "cached remote skill validates clean"

# --- cache hit: a plain re-resolve needs no network ---------------------------
# Move the repo away so any fetch would fail; the lockfile+cache must still satisfy.
mv "$REPO" "$REPO.hidden"
run "$RS"
assert_exit 0 "$code" "re-resolve is a cache hit (offline) -> exit 0"
assert_contains "$out" "cached" "reports cache hit, no fetch"
mv "$REPO.hidden" "$REPO"

# --- --update re-fetches (repo present again) ---------------------------------
run "$RS" --update
assert_exit 0 "$code" "--update re-resolves -> exit 0"
assert_contains "$out" "resolved" "--update actually fetches"

# --- --update re-pins to a moved ref (the whole point of --update) ------------
pin_before="$(awk -F '\t' '/^#/{next} $1=="remote-sub"{print $2; exit}' "$MEM/.skill-cache/skills.lock")"
printf 'v2\n' >> "$REPO/pkg/remote-sub/SKILL.md"       # advance the branch
git -C "$REPO" commit -q -am v2
new_sha="$(git -C "$REPO" rev-parse HEAD)"
run "$RS" --update
assert_exit 0 "$code" "--update after upstream moved -> exit 0"
pin_after="$(awk -F '\t' '/^#/{next} $1=="remote-sub"{print $2; exit}' "$MEM/.skill-cache/skills.lock")"
assert_eq "$new_sha" "$pin_after" "--update re-pins the lockfile to the new HEAD"
[ "$pin_before" != "$pin_after" ] && _ok "pin actually changed" || _bad "pin actually changed"
assert_contains "$(cat "$MEM/.skill-cache/remote-sub/SKILL.md")" "v2" "cache content updated to the new commit"
# a plain resolve now sees the new pin as the cache-hit baseline
run "$RS"
assert_contains "$out" "cached" "post-update plain resolve is a cache hit at the new pin"

# --- root skill at repo root (no path) ----------------------------------------
manifest <<EOF
[[skills]]
name = "remote-sub"
url  = "file://$REPO"
ref  = "$BRANCH"
path = "pkg/remote-sub"

[[skills]]
name = "remote-root"
url  = "file://$REPO"
ref  = "$BRANCH"
EOF
run "$RS"
assert_exit 0 "$code" "resolve root-level skill -> exit 0"
assert_file "$MEM/.skill-cache/remote-root/SKILL.md" "root skill materialized"

# --list shows both with resolved sha
run "$RS" --list
assert_contains "$out" "remote-sub" "--list shows subpath remote"
assert_contains "$out" "remote-root" "--list shows root remote"
assert_not_contains "$out" "SCOPE" "--list no longer has a scope column"

# --- hard-fail: bad ref is a fetch error (exit 1), strict --------------------
manifest <<EOF
[[skills]]
name = "remote-root"
url  = "file://$REPO"
ref  = "no-such-ref"
EOF
run "$RS" --update
assert_exit 1 "$code" "bad ref hard-fails -> exit 1"
assert_contains "$out" "no-such-ref" "error names the unresolvable ref"

# --- validation: SKILL.md missing at the declared path -> exit 1 --------------
manifest <<EOF
[[skills]]
name = "remote-root"
url  = "file://$REPO"
ref  = "$BRANCH"
path = "pkg/does-not-exist"
EOF
run "$RS" --update
assert_exit 1 "$code" "missing SKILL.md at path -> exit 1"
assert_contains "$out" "no SKILL.md" "names the missing SKILL.md"

# --- guards: missing url / ref are rejected -----------------------------------
manifest <<'EOF'
[[skills]]
name = "noref"
url  = "file:///x"
EOF
run "$RS"
assert_exit 1 "$code" "missing ref -> exit 1"
assert_contains "$out" "missing ref" "flags missing ref"

# --dry-run never fetches
rm -rf "$MEM/.skill-cache"
manifest <<EOF
[[skills]]
name = "remote-sub"
url  = "file://$REPO"
ref  = "$BRANCH"
path = "pkg/remote-sub"
EOF
run "$RS" --dry-run
assert_exit 0 "$code" "--dry-run exits 0"
assert_contains "$out" "would-fetch" "--dry-run reports intent"
if [ -e "$MEM/.skill-cache/remote-sub" ]; then e=0; else e=1; fi
assert_exit 1 "$e" "--dry-run wrote nothing to the cache"

# --- R3: project scope (scoped remote + scoped authored) ------------------------
TAB="$(printf '\t')"
rm -rf "$MEM/.skill-cache"
mkdir -p "$MEM/skills/auth-scoped"
printf -- '---\nname: auth-scoped\ndescription: authored scoped skill.\n---\n# a\n' > "$MEM/skills/auth-scoped/SKILL.md"
manifest <<EOF
[[skills]]
name     = "remote-sub"
url      = "file://$REPO"
ref      = "$BRANCH"
path     = "pkg/remote-sub"
projects = ["projA", "projB"]

[[skills]]
name     = "auth-scoped"
projects = ["projA"]
EOF
run "$RS"
assert_exit 0 "$code" "scoped remote + scoped authored resolve -> exit 0"
SCOPE="$MEM/.skill-cache/skills.scope"
assert_file "$SCOPE" "scope file written beside the lock"
rows="$(grep -v '^#' "$SCOPE")"
assert_contains "$rows" "remote-sub${TAB}projA" "scope row: remote skill, first project"
assert_contains "$rows" "remote-sub${TAB}projB" "scope row: remote skill, second project"
assert_contains "$rows" "auth-scoped${TAB}projA" "scope row: authored skill"
assert_eq "3" "$(printf '%s\n' "$rows" | wc -l | tr -d ' ')" "one row per name/project pair"
lock="$(cat "$MEM/.skill-cache/skills.lock")"
assert_contains "$lock" "remote-sub" "scoped remote is still locked"
assert_not_contains "$lock" "auth-scoped" "url-less authored entry never reaches the lock"
assert_eq "6" "$(grep -v '^#' "$MEM/.skill-cache/skills.lock" | awk -F '\t' '{print NF}' | sort -u | tr -d ' ')" "lock keeps its 6 columns"
assert_not_file "$MEM/.skill-cache/auth-scoped" "authored entry is never fetched into the cache"

# the scope file is rewritten on every resolve
manifest <<EOF
[[skills]]
name = "remote-sub"
url  = "file://$REPO"
ref  = "$BRANCH"
path = "pkg/remote-sub"
EOF
run "$RS"
assert_exit 0 "$code" "unscoped re-resolve -> exit 0"
assert_not_contains "$(grep -v '^#' "$SCOPE")" "remote-sub" "scope file rewritten with the scope removed"

# --- R4: url-less entry errors --------------------------------------------------
manifest <<EOF
[[skills]]
name     = "no-such-authored"
projects = ["projA"]
EOF
run "$RS"
assert_exit 1 "$code" "url-less entry with no skills/<name> dir -> exit 1"
assert_contains "$out" "skills/no-such-authored does not exist" "names the missing authored dir"

manifest <<EOF
[[skills]]
name = "auth-scoped"
EOF
run "$RS"
assert_exit 1 "$code" "url-less entry without projects -> exit 1"
assert_contains "$out" "needs projects" "says projects is required"

finish
