#!/usr/bin/env bash
# Regression: psql reads the globals dump of the source in restricted mode.
#   bash tests/regress/upgrade-globals-restricted.sh   (T_PGSQL_BIN overrides ./t-pgsql)
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BIN="${T_PGSQL_BIN:-$ROOT/t-pgsql}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "ok - $1"; }
nok() { echo "not ok - $1"; FAIL=1; }
grep -v '^main "\$@"$' "$BIN" > "$TMP/lib.sh"
mkdir -p "$TMP/bin"
export PATH="$TMP/bin:$PATH"

# Fake ssh: run the script it gets on stdin with a local shell.
printf '#!/usr/bin/env bash\nexec bash\n' > "$TMP/bin/ssh"
# Fake psql: record what it would read (stdin or -f), print $PSQL_STDERR.
cat > "$TMP/bin/psql" <<'EOS'
#!/usr/bin/env bash
f=""
while [ $# -gt 0 ]; do [ "$1" = -f ] && f="$2"; shift; done
if [ -n "$f" ]; then cat "$f" > "$PSQL_INPUT"; else cat > "$PSQL_INPUT"; fi
[ -z "$PSQL_STDERR" ] || { printf '%s\n' "$PSQL_STDERR" >&2; exit 3; }
EOS
chmod +x "$TMP/bin/ssh" "$TMP/bin/psql"
export PSQL_INPUT="$TMP/psql.in" PSQL_STDERR=""

printf '%s\n' '\restrict SourceToken1' 'CREATE ROLE a;' "COMMENT ON ROLE a IS 'x';" '\unrestrict SourceToken1' > "$TMP/globals.sql"

# shellcheck disable=SC1090
source "$TMP/lib.sh" >/dev/null 2>&1
TO_SSH_HOST=192.0.2.10 TO_SSH_PORT=22 TO_SSH_USER=ops SUDO=false
TO_DB_HOST=localhost TO_DB_PORT=5432 TO_DB_USER=postgres TO_DB_PASSWORD=secret

tokens=""
for TO_TYPE in tcp ssh; do
    rm -f "$PSQL_INPUT"
    apply_globals_to_target "$TMP/globals.sql" >/dev/null 2>&1; rc=$?
    [ "$rc" -eq 0 ] && ok "$TO_TYPE: globals applied" || nok "$TO_TYPE: rc=$rc"
    first_sql=$(grep -n '^CREATE ROLE a;$' "$PSQL_INPUT" | head -1 | cut -d: -f1)
    last=$(head -n "$((${first_sql:-1} - 1))" "$PSQL_INPUT" | tail -n 1)
    [[ "$last" =~ ^\\restrict\ [0-9a-f]{64}$ ]] && ok "$TO_TYPE: restricted mode is on before the first statement" || nok "$TO_TYPE: not restricted: '$last'"
    tokens+="$last"$'\n'
    grep -q 'SourceToken1' "$PSQL_INPUT" && nok "$TO_TYPE: restrict lines of the dump are still there" || ok "$TO_TYPE: restrict lines of the dump are dropped"
    grep -qx "COMMENT ON ROLE a IS 'x';" "$PSQL_INPUT" && ok "$TO_TYPE: all statements are kept" || nok "$TO_TYPE: statements lost"
done
[ "$(printf '%s' "$tokens" | sort -u | wc -l | tr -d ' ')" = 2 ] && ok "the token is new on every call" || nok "token reused"

# A psql without \restrict stops at the first lines: a clear error, not a success.
export PSQL_STDERR='invalid command \restrict'
TO_TYPE=tcp
out=$(apply_globals_to_target "$TMP/globals.sql" 2>&1); rc=$?
[ "$rc" -ne 0 ] && ok "a psql that is too old is a failure" || nok "old psql reported as success"
case "$out" in *"too old"*) ok "the error says that psql is too old" ;; *) nok "no clear error: $out" ;; esac
export PSQL_STDERR='backslash commands are restricted; only \unrestrict is allowed'
out=$(apply_globals_to_target "$TMP/globals.sql" 2>&1); rc=$?
[ "$rc" -ne 0 ] && ok "psql commands in the dump are reported as a failure" || nok "psql commands in the dump reported as success"
exit $FAIL
