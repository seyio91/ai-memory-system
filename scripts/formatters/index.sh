#!/usr/bin/env bash
# formatters/index.sh — index_drop_triggers: stdin filter that drops the Triggers
# column from `| Topic|File | Triggers | Summary |` tables (header, separator and
# data rows). Everything else passes through unchanged. Escaped `\|` is not a
# cell boundary. index_render <path> applies it to a file, printing the raw file
# if the filter fails. Sourced by xml.sh and md.sh.

index_drop_triggers() {
    awk '
        function dropcol(s,   i, n, c, p, prev) {
            n = 0; prev = ""
            for (i = 1; i <= length(s); i++) {
                c = substr(s, i, 1)
                if (c == "|" && prev != "\\") p[++n] = i
                prev = c
            }
            if (n < 4) return s
            return substr(s, 1, p[2]) substr(s, p[3] + 1)
        }
        {
            r = $0; sub(/\r$/, "", r)
            if (r ~ /^\| *(Topic|File) *\| *Triggers *\| *Summary *\|[ \t]*$/) intbl = 1
            else if (intbl && r !~ /^\|/) intbl = 0
            print (intbl ? dropcol($0) : $0)
        }
    '
}

index_render() {
    local out rc
    out=$(index_drop_triggers < "$1" 2>/dev/null; printf 'x%s' "$?")
    rc="${out##*x}"
    if [ "$rc" = 0 ]; then printf '%s' "${out%x*}"; else cat "$1"; fi
}
