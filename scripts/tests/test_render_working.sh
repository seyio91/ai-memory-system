#!/usr/bin/env bash
# formatters/working.sh render_working — latest-checkpoint Resume render, via both
# formatters and via check-memory-size.sh --payload.
. "$(dirname "$0")/_assert.sh"

REPO="$(cd "$SCRIPTS_DIR/.." && pwd)"
CHECK="$SCRIPTS_DIR/check-memory-size.sh"
. "$SCRIPTS_DIR/formatters/xml.sh"
. "$SCRIPTS_DIR/formatters/md.sh"

T="$(new_sandbox)"
trap 'rm -rf "$T"' EXIT
unset AI_MEMORY_CHECKPOINT_WINDOW

# mkwork <path> <n> [preamble-line]
mkwork() {
    local f="$1" n="$2" pre="${3:-}" i
    {
        printf '# Working\n\n## Open threads\n- thread\n\n## Checkpoints\n'
        [ -n "$pre" ] && printf '%s\n\n' "$pre"
        i=1
        while [ "$i" -le "$n" ]; do
            printf '### cp%d\nbody%d\n**Resume:** resume%d\n\n' "$i" "$i" "$i"
            i=$((i + 1))
        done
    } > "$f"
}

W="$T/working.md"
PTR="_(full entry in $W)_"

# --- 0 checkpoints / no section: raw -----------------------------------------
mkwork "$W" 0
assert_eq "$(cat "$W")" "$(render_working "$W")" "no checkpoints: unchanged"
printf '# Working\n\n## Open threads\n### a\n### b\n' > "$T/nosec.md"
assert_eq "$(cat "$T/nosec.md")" "$(render_working "$T/nosec.md")" "no Checkpoints section: unchanged"

# --- Resume-only: latest heading + Resume + pointer --------------------------
for n in 1 2 7; do
    mkwork "$W" "$n" '_(rolled 2026-01-01)_'
    out="$(render_working "$W")"
    assert_contains "$out" "### cp$n" "$n cp: latest heading kept"
    assert_contains "$out" "**Resume:** resume$n" "$n cp: latest Resume kept"
    assert_contains "$out" "$PTR" "$n cp: pointer names the resolved path"
    assert_not_contains "$out" "body$n" "$n cp: latest body dropped"
    assert_contains "$out" "_(rolled 2026-01-01)_" "$n cp: preamble preserved"
    assert_contains "$out" "- thread" "$n cp: other section kept"
    assert_eq "1" "$(printf '%s\n' "$out" | grep -c '^### ')" "$n cp: exactly one entry heading"
done
assert_not_contains "$out" "### cp6" "7 cp: older heading dropped"
assert_not_contains "$out" "resume6" "7 cp: older Resume dropped"
assert_not_contains "$out" "older checkpoints not loaded" "7 cp: no omitted-count line"
h="$(printf '%s\n' "$out" | grep -n '^### cp7$' | cut -d: -f1)"
r="$(printf '%s\n' "$out" | grep -n 'resume7' | cut -d: -f1)"
p="$(printf '%s\n' "$out" | grep -n -F "$PTR" | cut -d: -f1)"
assert_eq "yes" "$([ "$r" -eq $((h + 1)) ] && [ "$p" -eq $((h + 2)) ] && echo yes)" "7 cp: heading, Resume, pointer in order"
before="$(printf '%s\n' "$(cat "$W")" | sed '/^## Checkpoints/,$d')"
after="$(printf '%s\n' "$out" | sed '/^## Checkpoints/,$d')"
assert_eq "$before" "$after" "7 cp: text before Checkpoints identical"

# --- window no longer affects injection --------------------------------------
assert_eq "$out" "$(AI_MEMORY_CHECKPOINT_WINDOW=3 render_working "$W")" "window=3: same render"
assert_eq "$out" "$(AI_MEMORY_CHECKPOINT_WINDOW=99 render_working "$W")" "window=99: same render"

# --- no Resume line: heading + pointer ---------------------------------------
printf '# Working\n\n## Checkpoints\n\n### a\n**Resume:** ra\n\n### b\n**Task:** t\n\n**Done:**\n- x\n' > "$T/nores.md"
out="$(render_working "$T/nores.md")"
assert_contains "$out" "### b" "no Resume: heading kept"
assert_not_contains "$out" "Resume" "no Resume: older Resume not borrowed"
assert_not_contains "$out" "**Task:**" "no Resume: body dropped"
assert_contains "$out" "_(full entry in $T/nores.md)_" "no Resume: pointer present"

# --- section followed by another section ------------------------------------
mkwork "$W" 3
{ cat "$W"; printf '## Cross-project learnings\n- keep me\n'; } > "$T/tail.md"
out="$(render_working "$T/tail.md")"
assert_contains "$out" "- keep me" "trailing section after Checkpoints kept"
assert_contains "$out" "## Cross-project learnings" "trailing heading kept"
assert_contains "$out" "$(printf '_(full entry in %s)_\n\n## Cross' "$T/tail.md")" "trailing section separated by a blank line"
assert_not_contains "$out" "### cp2" "trailing-section case: old entries dropped"

# --- fences -----------------------------------------------------------------
cat > "$T/fence.md" <<'X'
# Working

```
## Checkpoints
### fake1
**Resume:** fake
```

## Checkpoints
### real1
```
### inside-fence
```
### real2
```
**Resume:** fenced-resume
```
**Resume:** true-resume
~~~
### tilde-fence
~~~
last
X
out="$(render_working "$T/fence.md")"
assert_contains "$out" "### fake1" "fence: fenced fake section untouched"
assert_not_contains "$out" "real1" "fence: real1 dropped"
assert_not_contains "$out" "inside-fence" "fence: fenced ### belongs to its entry (dropped)"
assert_contains "$out" "### real2" "fence: latest entry kept"
assert_contains "$out" "true-resume" "fence: Resume outside the fence used"
assert_not_contains "$out" "fenced-resume" "fence: fenced Resume ignored"
assert_not_contains "$out" "tilde-fence" "fence: tilde-fenced ### stays inside latest entry"

# --- fail-safe: awk failure prints the raw file ------------------------------
mkdir -p "$T/bin"
printf '#!/bin/sh\nexit 2\n' > "$T/bin/awk"; chmod +x "$T/bin/awk"
mkwork "$W" 7
assert_eq "$(cat "$W")" "$(PATH="$T/bin:$PATH" render_working "$W")" "awk failure: raw file"
printf '#!/bin/sh\nprintf junk\nexit 2\n' > "$T/bin/awk"
assert_eq "$(cat "$W")" "$(PATH="$T/bin:$PATH" render_working "$W")" "awk failure with partial output: raw file"
rm -rf "${T:?}/bin"

# --- never modifies the file ------------------------------------------------
h1="$(cksum < "$W")"; render_working "$W" >/dev/null; h2="$(cksum < "$W")"
assert_eq "$h1" "$h2" "working file untouched"

# --- both formatters --------------------------------------------------------
rec="$(printf 'working\t%s\tworking' "$W")"
xo="$(printf '%s\n' "$rec" | xml_render_full)"
mo="$(printf '%s\n' "$rec" | md_render)"
for pair in "xml:$xo" "md:$mo"; do
    f="${pair%%:*}"; o="${pair#*:}"
    assert_contains "$o" "### cp7" "$f formatter: newest heading kept"
    assert_contains "$o" "**Resume:** resume7" "$f formatter: newest Resume kept"
    assert_contains "$o" "_(full entry in $W)_" "$f formatter: pointer"
    assert_not_contains "$o" "### cp6" "$f formatter: older dropped"
    assert_not_contains "$o" "body7" "$f formatter: newest body dropped"
    assert_contains "$o" "- thread" "$f formatter: other section kept"
done
assert_contains "$xo" "<memory:working>" "xml formatter: wrapper kept"
assert_contains "$mo" "# === WORKING MEMORY ===" "md formatter: header kept"

# --- check-memory-size --payload counts the slim render ----------------------
MEM="$T/mem"; HARN="$T/harn"
mkdir -p "$MEM/projects/proj" "$HARN/capped"
printf -- '---\ntopic: proj\nscope: project\nsummary: s\n---\n# Project: proj\n' > "$MEM/projects/proj/memory.md"
python3 - "$MEM/projects/proj/working.md" <<'PY'
import sys
with open(sys.argv[1], "w") as f:
    f.write("# Working\n\n## Checkpoints\n")
    for i in range(1, 30):
        f.write("### cp%d\n%s\n**Resume:** r%d\n\n" % (i, ("w%d" % i) * 700, i))
PY
printf 'name = capped\nformat = xml\nsession_chunks = 1\n' > "$HARN/capped/manifest"
runp() {
    set +e
    OUT="$(MEMORY_DIR="$MEM" AI_MEMORY_HARNESSES_DIR="$HARN" "$@" bash "$CHECK" --payload proj 2>&1)"
    RC=$?
    set -e
}
runp env
assert_exit 0 "$RC" "--payload: slim render of 29 large checkpoints fits a 1-chunk cap"

finish
