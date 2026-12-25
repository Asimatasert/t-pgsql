#!/usr/bin/env bash
# Regression: `fetch` checks the file name the source returns against the request.
#   bash tests/regress/staging-fetch-names.sh   (T_PGSQL_BIN overrides ./t-pgsql)
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BIN="${T_PGSQL_BIN:-$ROOT/t-pgsql}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "ok - $1"; }
nok() { echo "not ok - $1"; FAIL=1; }

FAKE="$TMP/fake"; OUT="$TMP/out"
mkdir -p "$FAKE" "$OUT" "$TMP/home"
# Fake ssh: answers the directory listing with $ANSWER, everything else as a healthy host.
cat > "$FAKE/ssh" <<'EOF'
#!/usr/bin/env bash
in=$(cat)
case "$in" in
    *"ls -t"*) printf '%s\n' "$ANSWER" ;;
    *"echo yes"*) echo yes ;;
esac
exit 0
EOF
cat > "$FAKE/scp" <<'EOF'
#!/usr/bin/env bash
printf 'PGDMP-new\n' > "${!#}"
EOF
for t in psql pg_restore pg_dump pg_isready createdb dropdb pg_dumpall; do
    printf '#!/usr/bin/env bash\nexit 0\n' > "$FAKE/$t"
done
chmod +x "$FAKE"/*
export PATH="$FAKE:$PATH" HOME="$TMP/home" T_PGSQL_FROM_PASSWORD=x ANSWER=""
fetch() { "$BIN" fetch --from "ssh://u@192.0.2.1/postgres@localhost/app.db" --output "$OUT" "$@" </dev/null 2>&1; }

OTHER="billing_20200101_000000.dump"
reset() { rm -rf "${OUT:?}"/*; printf 'PGDMP-old\n' > "$OUT/$OTHER"; }
untouched() { [ "$(cat "$OUT/$OTHER")" = "PGDMP-old" ] && [ "$(find "$OUT" -type f | wc -l | tr -d ' ')" = 1 ]; }

reset; ANSWER="$OTHER"; out=$(fetch); rc=$?
[ "$rc" -ne 0 ] && untouched && ok "latest: a dump of another database is refused" || nok "latest: rc=$rc $out"
case "$out" in *"refusing to fetch"*) ok "latest: clear error" ;; *) nok "latest: no clear error: $out" ;; esac
reset; ANSWER="$OTHER"; out=$(fetch --from-file 'app*.dump'); rc=$?
[ "$rc" -ne 0 ] && untouched && ok "pattern: a name that does not match is refused" || nok "pattern: rc=$rc $out"
reset; ANSWER="app/../$OTHER"; out=$(fetch --from-file 'app*.dump'); rc=$?
[ "$rc" -ne 0 ] && untouched && ok "pattern: a name with '/' is refused" || nok "pattern with /: rc=$rc $out"

GOOD="app.db_20200101_000000.dump"
reset; ANSWER="$GOOD"; out=$(fetch); rc=$?
[ "$rc" -eq 0 ] && ls "$OUT"/app.db_20200101_000000* >/dev/null 2>&1 && ok "latest: a matching dump is fetched" || nok "latest: rc=$rc $out"
reset; ANSWER="$GOOD"; out=$(fetch --from-file 'app.db_2020????_*.dump'); rc=$?
[ "$rc" -eq 0 ] && ls "$OUT"/app.db_20200101_000000* >/dev/null 2>&1 && ok "pattern: a matching dump is fetched" || nok "pattern: rc=$rc $out"
ANSWER="app[1](x)|y_1.dump"; reset; out=$(fetch --from-file 'app[1](x)|y_*.dump'); rc=$?
[ "$rc" -eq 0 ] && ok "pattern: other special characters are literal" || nok "pattern special: rc=$rc $out"
exit $FAIL
