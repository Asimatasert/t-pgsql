#!/usr/bin/env bash
# Regression: the name of the dump inside a .tar.gz is data, never a tar option.
#   bash tests/regress/restore-archive-names.sh   (T_PGSQL_BIN overrides ./t-pgsql)
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BIN="${T_PGSQL_BIN:-$ROOT/t-pgsql}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "ok - $1"; }
nok() { echo "not ok - $1"; FAIL=1; }
# Source the CLI without running main (drop the final 'main "$@"' call).
grep -v '^main "\$@"$' "$BIN" > "$TMP/lib.sh"
# shellcheck disable=SC1090
source "$TMP/lib.sh" >/dev/null 2>&1

mkdir -p "$TMP/in" "$TMP/x1" "$TMP/x2"
printf 'PGDMP-fake\n' > "$TMP/in/-verbose.dump"
printf 'PGDMP-fake\n' > "$TMP/in/app db.dump"
(cd "$TMP/in" && tar -czf "$TMP/dash.tar.gz" -- "-verbose.dump" && tar -czf "$TMP/plain.tar.gz" -- "app db.dump")

out=$(extract_dump "$TMP/dash.tar.gz" "$TMP/x1" 2>"$TMP/err"); rc=$?
[ "$rc" -ne 0 ] && [ ! -e "$TMP/x1/-verbose.dump" ] && ok "a member name that starts with '-' is refused" || nok "dash name not refused (rc=$rc, out=$out)"
grep -q "Unsafe archive member" <<< "$out$(cat "$TMP/err")" && ok "the refusal names the reason" || nok "no clear error: $(cat "$TMP/err")"

out=$(extract_dump "$TMP/plain.tar.gz" "$TMP/x2" 2>/dev/null); rc=$?
[ "$rc" -eq 0 ] && [ -s "$out" ] && ok "a plain name (with a space) is still extracted" || nok "plain name not extracted (rc=$rc, out=$out)"

# Every tar call that gets a member name ends its options first.
bad=$(declare -f extract_dump meta_update_target | grep -E 'tar -(xzf|czf).*(\$dump_name|\$\{tar_args)' | grep -vc -- ' -- ')
[ "$bad" -eq 0 ] && ok "tar options are ended before member names" || nok "$bad tar call(s) without --"

# Writing the restore info back into an archive keeps the dump readable.
printf 'PGDMP-fake\n' > "$TMP/in/app.dump"
(cd "$TMP/in" && tar -czf "$TMP/meta.tar.gz" -- "app.dump")
META_ENABLED=true META_START_EPOCH=$(date +%s) TO_TYPE=local TO_DB_HOST=localhost TO_DB_PORT=5432 TO_DATABASE=app TO_DB_USER=u
meta_update_target "$TMP/meta.tar.gz" success 1 >/dev/null 2>&1
[ "$(tar -tzf "$TMP/meta.tar.gz" 2>/dev/null | sort | tr '\n' ' ')" = "app.dump metadata.yaml " ] && ok "the restore info is added next to the dump" || nok "archive wrong after the update"
exit $FAIL
