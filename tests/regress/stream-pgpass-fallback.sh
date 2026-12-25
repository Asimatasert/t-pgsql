#!/usr/bin/env bash
# Regression: without mktemp on the remote host, the password file is created exclusively
# and the script stops when that is not possible.
#   bash tests/regress/stream-pgpass-fallback.sh   (T_PGSQL_BIN overrides ./t-pgsql)
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BIN="${T_PGSQL_BIN:-$ROOT/t-pgsql}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "ok - $1"; }
nok() { echo "not ok - $1"; FAIL=1; }
grep -v '^main "\$@"$' "$BIN" > "$TMP/lib.sh"
# shellcheck disable=SC1090
source "$TMP/lib.sh" >/dev/null 2>&1
mkdir -p "$TMP/t" "$TMP/bin"
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/mktemp"; chmod +x "$TMP/bin/mktemp"

# The preamble as the remote shell would run it, with /tmp moved into the sandbox.
pre="$(remote_pgpass_preamble appuser 'not-a-real-password')"
pre="${pre//\/tmp\//$TMP/t/}"
for sh in bash sh; do
    rm -f "$TMP/t"/.tpg.*
    out=$(PATH="$TMP/bin:$PATH" "$sh" -c "$pre"'ls -l "$PGPASSFILE"; cat "$PGPASSFILE"')
    case "$out" in -rw-------*appuser:not-a-real-password*) ok "$sh: the fallback file is private and used" ;; *) nok "$sh: fallback file: $out" ;; esac
    [ -z "$(find "$TMP/t" -type f)" ] && ok "$sh: the file is removed at exit" || nok "$sh: file left behind"

    out=$(PATH="$TMP/bin:$PATH" "$sh" -c ': > '"$TMP/t"'/.tpg.$$; chmod 644 '"$TMP/t"'/.tpg.$$; '"$pre"'echo REACHED' 2>/dev/null); rc=$?
    [ "$rc" -ne 0 ] && [ -z "$out" ] && ok "$sh: an existing file stops the script" || nok "$sh: continued with an existing file (rc=$rc)"
    grep -rqs 'not-a-real-password' "$TMP/t" && nok "$sh: password written to an existing file" || ok "$sh: no password in the existing file"
done
exit $FAIL
