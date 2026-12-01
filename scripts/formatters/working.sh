#!/usr/bin/env bash
# formatters/working.sh — render_working <path>: print working.md with the
# newest `### ` entry of `## Checkpoints` (the last one: entries are ordered
# last-touched) cut to its heading, its `**Resume:**` line and a pointer to the
# file, and every older entry dropped. Sourced by xml.sh and md.sh. Read-only; any
# filter failure or no checkpoint entry prints the file unchanged.

render_working() {
    local path="$1" out rc body
    out=$(WORKING_PATH="$path" awk '
        function fenceline(s,   t, c, k) {
            t = s; sub(/^ ? ? ?/, "", t)
            if (fence) {
                sub(/[ \t]+$/, "", t)
                if (substr(t, 1, 1) == fch && t ~ /^(`+|~+)$/ && length(t) >= flen) fence = 0
                return 1
            }
            if (t !~ /^```+[^`]*$/ && t !~ /^~~~+/) return 0
            fch = substr(t, 1, 1); k = 0
            while (substr(t, k + 1, 1) == fch) k++
            flen = k; fence = 1
            return 1
        }
        {
            line[NR] = $0
            r = $0; sub(/\r$/, "", r)
            if (fenceline(r) || fence) { ent[NR] = insec ? n : 0; next }
            if (r ~ /^## /) { insec = (r ~ /^## Checkpoints[ \t]*$/); ent[NR] = 0; next }
            if (insec && r ~ /^### /) { n++; start[n] = NR; resume[n] = "" }
            else if (insec && n > 0 && resume[n] == "" && r ~ /^\*\*Resume:\*\*/) resume[n] = $0
            ent[NR] = insec ? n : 0
        }
        END {
            if (n == 0) exit 3
            for (i = 1; i <= NR; i++) {
                if (ent[i] > 0 && ent[i] < n) continue
                if (ent[i] == n) {
                    if (i == start[n]) {
                        print line[i]
                        if (resume[n] != "") print resume[n]
                        printf "_(full entry in %s)_\n", ENVIRON["WORKING_PATH"]
                    }
                    continue
                }
                if (ent[i - 1] == n && n > 0) print ""
                print line[i]
            }
        }
    ' "$path" 2>/dev/null; printf 'x%s' "$?")
    rc="${out##*x}"
    body="${out%x*}"
    if [ "$rc" = 0 ]; then printf '%s' "$body"; else cat "$path"; fi
}
