#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/_lib.sh"

usage() {
    echo "usage: worktree-retire.sh <project> <worktree-name> [--apply]" >&2
}

APPLY=0
POS=()
while [ $# -gt 0 ]; do
    case "$1" in
        --apply) APPLY=1; shift ;;
        --) shift; while [ $# -gt 0 ]; do POS+=("$1"); shift; done ;;
        -*) usage; exit 2 ;;
        *) POS+=("$1"); shift ;;
    esac
done
[ "${#POS[@]}" -eq 2 ] || { usage; exit 2; }
PROJECT="${POS[0]}"
NAME="${POS[1]}"

case "$PROJECT" in
    ""|.*|*/*|*[!A-Za-z0-9._-]*) echo "worktree-retire: invalid project '$PROJECT'" >&2; usage; exit 2 ;;
esac
case "$NAME" in
    ""|.*|*/*|*[!A-Za-z0-9._-]*) echo "worktree-retire: invalid worktree name '$NAME'" >&2; usage; exit 2 ;;
esac

blocked() {
    echo "verdict: blocked — $1"
    exit 1
}

REPO="$(resolve_repo_path "$PROJECT")" || blocked "cannot resolve repo_path for project '$PROJECT'"
REPO="$(cd "$REPO" && pwd -P)"
git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1 || blocked "$REPO is not a git repository"

WT=""
BRANCH=""
FOUND="$(git -C "$REPO" worktree list --porcelain | awk -v want="$NAME" '
    function flush() {
        if (path != "" && !first) {
            n = split(path, parts, "/")
            if (parts[n] == want) print path "\t" branch
        }
        if (path != "") first = 0
        path = ""; branch = ""
    }
    BEGIN { first = 1 }
    /^worktree / { flush(); path = substr($0, 10) }
    /^branch refs\/heads\// { branch = substr($0, 19) }
    END { flush() }
' | head -n 1)"
if [ -n "$FOUND" ]; then
    WT="${FOUND%%	*}"
    BRANCH="${FOUND#*	}"
fi

PROJ_DIR="$MEMORY_DIR/projects/$PROJECT"
KEY=""
MISSING=0
[ -z "$WT" ] || [ -d "$WT" ] || MISSING=1
if [ -n "$WT" ] && [ "$MISSING" -eq 0 ]; then
    KEY="$(resolve_session_key "$WT")"
else
    KEY="$NAME"
fi
OVERLAY=""
[ -z "$KEY" ] || OVERLAY="$PROJ_DIR/working.$KEY.md"

PR_STATE="unknown"
PR_NUM=""
PR_HEAD=""
CLEAN="n/a"
REASON=""

bkt_filter() {
    command -v jq >/dev/null 2>&1 || return 1
    (cd "$REPO" && bkt pr list --state "$1" --json 2>/dev/null) \
        | jq -r --arg b "$BRANCH" '(if type == "array" then . else (.values // .pull_requests // []) end)
            | map(select((.fromRef.displayId // .source.branch.name // "") == $b)) | '"$2"
}

pr_lookup() {
    local url tool out
    url="$(git -C "$REPO" remote get-url origin 2>/dev/null)" || return 0
    case "$url" in
        *github.com*) tool=gh ;;
        *bitbucket*) tool=bkt ;;
        *) return 0 ;;
    esac
    command -v "$tool" >/dev/null 2>&1 || return 0
    if [ "$tool" = gh ]; then
        out="$(cd "$REPO" && gh pr list --head "$BRANCH" --state merged --json number,headRefOid \
            --jq '.[0] | select(.) | "\(.number) \(.headRefOid)"' 2>/dev/null)" || return 0
    else
        out="$(bkt_filter MERGED '.[0] | select(.) | "\(.id) \(.fromRef.latestCommit // .source.commit.hash // "")"')" || return 0
    fi
    if [ -n "$out" ]; then
        PR_STATE="merged"
        PR_NUM="${out%% *}"
        case "$out" in *" "*) PR_HEAD="${out#* }" ;; esac
        return 0
    fi
    if [ "$tool" = gh ]; then
        out="$(cd "$REPO" && gh pr list --head "$BRANCH" --state open --json number --jq 'length' 2>/dev/null)" || return 0
    else
        out="$(bkt_filter OPEN 'length')" || return 0
    fi
    case "$out" in
        ""|*[!0-9]*) return 0 ;;
        0) PR_STATE="none" ;;
        *) PR_STATE="open" ;;
    esac
}

if [ -n "$WT" ]; then
    if [ "$MISSING" -eq 1 ]; then
        echo "worktree: $WT (folder missing, entry prunable)"
    else
        echo "worktree: $WT"
    fi
    if [ -z "$BRANCH" ]; then
        echo "branch: (detached)"
        REASON="worktree has a detached HEAD, no branch to retire"
    else
        echo "branch: $BRANCH"
        pr_lookup
    fi
    if [ "$PR_STATE" = merged ]; then
        echo "pr: merged #$PR_NUM"
    else
        echo "pr: $PR_STATE"
    fi

    if [ "$MISSING" -eq 1 ]; then
        CLEAN="n/a"
        HEAD_SHA=""
        [ -z "$BRANCH" ] || HEAD_SHA="$(git -C "$REPO" rev-parse "refs/heads/$BRANCH" 2>/dev/null || true)"
        echo "clean: n/a (folder missing)"
    else
        DIRTY="$(git -C "$WT" status --porcelain 2>/dev/null || echo "?")"
        if [ -z "$DIRTY" ]; then CLEAN="clean"; else CLEAN="dirty"; fi
        HEAD_SHA="$(git -C "$WT" rev-parse HEAD 2>/dev/null || true)"
        echo "clean: $CLEAN"
        IGNORED="$(git -C "$WT" status --porcelain --ignored 2>/dev/null | grep '^!! ' | sed 's/^!! //' || true)"
        if [ -z "$IGNORED" ]; then
            echo "ignored: none"
        else
            IGN_COUNT="$(printf '%s\n' "$IGNORED" | wc -l | tr -d ' ')"
            echo "ignored: $IGN_COUNT path(s)"
            printf '%s\n' "$IGNORED" | head -n 10 | sed 's/^/  /'
            [ "$IGN_COUNT" -le 10 ] || echo "  … (+$((IGN_COUNT - 10)) more)"
        fi
    fi
    [ "$MISSING" -eq 0 ] || echo "ignored: n/a"

    if [ -z "$REASON" ]; then
        case "$PR_STATE" in
            merged) ;;
            open) REASON="PR is still open" ;;
            none) REASON="no merged PR found for branch $BRANCH" ;;
            *) REASON="PR state unknown for branch $BRANCH" ;;
        esac
    fi
    if [ -z "$REASON" ] && [ "$MISSING" -eq 0 ] && [ "$CLEAN" != clean ]; then
        REASON="worktree has uncommitted changes"
    fi
    if [ -z "$REASON" ]; then
        if [ -n "$PR_HEAD" ]; then
            [ "$HEAD_SHA" = "$PR_HEAD" ] || REASON="local HEAD $HEAD_SHA differs from merged PR head $PR_HEAD (unpushed work)"
        elif [ "$MISSING" -eq 1 ]; then
            REASON="worktree folder is missing and the provider gave no PR head commit to compare the branch tip against"
        else
            UNPUSHED="$(git -C "$WT" rev-list --count '@{u}..HEAD' 2>/dev/null || echo "?")"
            [ "$UNPUSHED" = 0 ] || REASON="merged PR head commit unavailable and local HEAD cannot be shown pushed (unpushed: $UNPUSHED)"
        fi
    fi
    if [ -z "$REASON" ] && [ "$MISSING" -eq 0 ]; then
        WT_REAL="$(cd "$WT" && pwd -P)"
        case "$(pwd -P)/" in
            "$WT_REAL"/*) REASON="current directory is inside the worktree; leave it first with ExitWorktree" ;;
        esac
    fi
else
    echo "worktree: gone"
    echo "branch: unknown (worktree entry pruned; check local branches by hand)"
    echo "pr: n/a"
    echo "clean: n/a"
    echo "ignored: n/a"
    if [ -z "$OVERLAY" ] || [ ! -f "$OVERLAY" ]; then
        REASON="worktree '$NAME' not found and no overlay to retire"
    fi
fi

if [ -n "$OVERLAY" ] && [ -f "$OVERLAY" ]; then
    echo "overlay: $OVERLAY"
elif [ -n "$OVERLAY" ]; then
    echo "overlay: none ($OVERLAY missing)"
else
    echo "overlay: none (no session key)"
fi

[ -z "$REASON" ] || blocked "$REASON"

if [ "$APPLY" -eq 0 ]; then
    echo "verdict: retirable"
    exit 0
fi

if [ -n "$WT" ]; then
    if [ "$MISSING" -eq 1 ]; then
        git -C "$REPO" worktree prune
        if git -C "$REPO" worktree list --porcelain | grep -Fxq "worktree $WT"; then
            echo "apply failed: worktree entry $WT not pruned (locked?)" >&2
            exit 1
        fi
        echo "pruned worktree entry: $WT"
    else
        git -C "$REPO" worktree remove "$WT"
        echo "removed worktree: $WT"
    fi
    git -C "$REPO" branch -D "$BRANCH" >/dev/null
    echo "deleted local branch: $BRANCH"
fi

if [ -n "$OVERLAY" ] && [ -f "$OVERLAY" ]; then
    ARCHIVE_DIR="$PROJ_DIR/archive/working"
    DEST="$ARCHIVE_DIR/$(date +%Y-%m-%d)-$KEY.md"
    mkdir -p "$ARCHIVE_DIR"
    if [ -e "$DEST" ]; then
        echo "overlay left in place: $DEST already exists"
    else
        mv "$OVERLAY" "$DEST"
        echo "archived overlay: $DEST"
    fi
fi
echo "verdict: retirable"
exit 0
