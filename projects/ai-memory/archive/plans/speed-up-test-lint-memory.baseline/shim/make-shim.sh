#!/bin/bash
# Generate wrappers + real-paths.sh. Run once: bash make-shim.sh
# Resolves real binaries by absolute path (PATH minus this dir), once.
D="$(cd "$(dirname "$0")" && pwd)"
CMDS="awk grep sed head tail tr cut stat date dirname basename find sort wc cat cp mv rm mkdir mktemp bash"
EXTRA="cmp diff git"
clean=""; IFS=:; for p in $PATH; do [ "$p" = "$D" ] || clean="$clean:$p"; done; unset IFS
PATH="${clean#:}"
: > "$D/real-paths.sh"
for c in $CMDS $EXTRA; do
    r="$(type -P "$c")"
    [ -n "$r" ] || { echo "missing $c" >&2; exit 1; }
    printf 'REAL_%s=%s\n' "$c" "$r" >> "$D/real-paths.sh"
    case " $CMDS " in *" $c "*)
        [ "$c" = bash ] && continue
        printf '#!/bin/bash\n. "${BASH_SOURCE[0]%%/*}/_common.sh"\nshim_exec %s "$@"\n' "$c" > "$D/$c"
        chmod +x "$D/$c";;
    esac
done
cat "$D/real-paths.sh"
