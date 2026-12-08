#!/usr/bin/env bash
# Regression: --from-staging-dir / --to-staging-dir (and the jobs-file keys
# staging_dir, from_staging_dir, to_staging_dir) move the remote staging
# directory off /tmp/t-pgsql, keep the safety check, and reject unsafe values.
# Run from the repo root:
#   bash tests/regress/staging-dir-custom.sh   (T_PGSQL_BIN overrides ./t-pgsql)
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BIN="${T_PGSQL_BIN:-$ROOT/t-pgsql}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "ok - $1"; }
nok() { echo "not ok - $1"; FAIL=1; }

SB="$TMP/sandbox"; FAKE="$TMP/fake"; REC="$TMP/rec"
mkdir -p "$SB" "$FAKE" "$REC" "$TMP/out"
CUSTOM=/var/tmp/tpg-custom

# Fake ssh/scp: run locally; both the default and the custom staging path are
# redirected into the sandbox (commands and the ssh_exec script on stdin).
cat > "$FAKE/ssh" <<'EOF'
#!/usr/bin/env bash
cmd="${!#}"
echo "$cmd" >> "$REC/ssh.log"
cmd="${cmd//\/tmp\/t-pgsql/$SB/t-pgsql}"
cmd="${cmd//\/var\/tmp\/tpg-custom/$SB/custom}"
sed -e "s#/tmp/t-pgsql#$SB/t-pgsql#g" -e "s#/var/tmp/tpg-custom#$SB/custom#g" | sh -c "$cmd"
EOF
cat > "$FAKE/scp" <<'EOF'
#!/usr/bin/env bash
a=("$@"); src="${a[$((${#a[@]}-2))]}"; dst="${a[$((${#a[@]}-1))]}"
echo "scp $src $dst" >> "$REC/scp.log"
src="${src#*@*:}"; dst="${dst#*@*:}"
for v in src dst; do
    p="${!v}"; p="${p//\/tmp\/t-pgsql/$SB/t-pgsql}"; p="${p//\/var\/tmp\/tpg-custom/$SB/custom}"
    printf -v "$v" '%s' "$p"
done
cp "$src" "$dst"
EOF
cat > "$FAKE/pg_dump" <<'EOF'
#!/usr/bin/env bash
echo "pg_dump $*" >> "$REC/pg_dump.log"
while [ $# -gt 0 ]; do [ "$1" = -f ] && { printf 'PGDMP-fake\n' > "$2"; }; shift; done
exit 0
EOF
cat > "$FAKE/pg_restore" <<'EOF'
#!/usr/bin/env bash
echo "pg_restore $*" >> "$REC/pg_restore.log"; exit 0
EOF
cat > "$FAKE/psql" <<'EOF'
#!/usr/bin/env bash
echo "psql $*" >> "$REC/psql.log"; exit 0
EOF
for t in pg_isready createdb dropdb pg_dumpall; do
    printf '#!/usr/bin/env bash\nexit 0\n' > "$FAKE/$t"
done
chmod +x "$FAKE"/*
export SB REC
export PATH="$FAKE:$PATH"
export T_PGSQL_FROM_PASSWORD=x T_PGSQL_TO_PASSWORD=x
export HOME="$TMP/home"; mkdir -p "$HOME"

FROM="ssh://u@192.0.2.1/postgres@localhost/appdb"
reset() { rm -rf "$SB/t-pgsql" "$SB/custom" "$SB/evil" "${REC:?}"/* "${TMP:?}/out"/*; }
dump()  { "$BIN" dump --from "$FROM" --output "$TMP/out" --from-keep 1 --min-size-ratio 0 "$@" </dev/null 2>&1; }

# --- 1. custom dir is used for the whole dump; /tmp/t-pgsql is untouched ----
reset
out=$(dump --from-staging-dir "$CUSTOM"); rc=$?
[ $rc -eq 0 ] && ok "dump succeeds with --from-staging-dir" || nok "dump failed rc=$rc: $out"
ls "$SB/custom"/appdb_*.dump >/dev/null 2>&1 && ok "dump staged in the custom dir" || nok "no staged dump in the custom dir"
[ ! -e "$SB/t-pgsql" ] && ok "default staging dir not created" || nok "default staging dir was created"
[ "$(ls -ld "$SB/custom" | cut -c1-10)" = "drwx------" ] && ok "custom dir is mode 700" || nok "custom dir mode: $(ls -ld "$SB/custom")"
grep -q '/tmp/t-pgsql' "$REC/ssh.log" && nok "a remote command still used /tmp/t-pgsql" || ok "no remote command used /tmp/t-pgsql"
ls "$TMP/out"/appdb_* >/dev/null 2>&1 && ok "dump transferred to output" || nok "nothing transferred"

# --- 2. fetch reads the custom dir -------------------------------------------
rm -f "$TMP/out"/*; : > "$REC/scp.log"
out=$("$BIN" fetch --from "$FROM" --output "$TMP/out" --from-staging-dir "$CUSTOM" --from-file latest </dev/null 2>&1); rc=$?
[ $rc -eq 0 ] && ok "fetch succeeds from the custom dir" || nok "fetch failed rc=$rc: $out"
grep -q "$CUSTOM/appdb_" "$REC/scp.log" && ok "fetch copied from the custom dir" || nok "fetch scp: $(cat "$REC/scp.log")"

# --- 3. trailing slash is normalised -----------------------------------------
reset
out=$(dump --from-staging-dir "$CUSTOM/"); rc=$?
[ $rc -eq 0 ] && ok "trailing slash accepted" || nok "trailing slash rejected: $out"
grep -q "$CUSTOM//" "$REC/ssh.log" && nok "double slash reached the remote" || ok "trailing slash removed"

# --- 4. unsafe values are rejected before any ssh ----------------------------
for bad in "relative/dir" "/" "/var/../etc" "/var/tmp/./x" "/var/tmp/a b" '/var/tmp/x;id' '/var/tmp/$(id)' "/var//tmp" ""; do
    reset
    out=$(dump --from-staging-dir "$bad"); rc=$?
    if [ $rc -ne 0 ] && [ ! -s "$REC/ssh.log" ]; then ok "rejected: '$bad'"; else nok "accepted '$bad' (rc=$rc)"; fi
done
reset
out=$("$BIN" restore --file "$TMP/x_20260101_000000.dump" --to "$FROM" --to-staging-dir "tmp" </dev/null 2>&1); rc=$?
[ $rc -ne 0 ] && [ ! -s "$REC/ssh.log" ] && ok "invalid --to-staging-dir rejected" || nok "invalid --to-staging-dir accepted"

# --- 5. safety check still applies to the custom dir (symlink) ---------------
reset; mkdir "$SB/evil"; ln -s "$SB/evil" "$SB/custom"
out=$(dump --from-staging-dir "$CUSTOM"); rc=$?
[ $rc -ne 0 ] && ok "symlinked custom dir is refused" || nok "dump went through a symlinked custom dir"
[ -z "$(ls -A "$SB/evil")" ] && ok "nothing written through the symlink" || nok "files landed in the symlink target"

# --- 6. restore --to ssh:// uploads into --to-staging-dir --------------------
reset
printf 'PGDMP-fake\n' > "$TMP/in_20260101_000000.dump"
out=$("$BIN" restore --file "$TMP/in_20260101_000000.dump" --to "$FROM" --to-staging-dir "$CUSTOM" --force </dev/null 2>&1); rc=$?
grep -q "$CUSTOM/in_20260101_000000.dump" "$REC/scp.log" && ok "restore uploads into the custom dir" || nok "restore scp: $(cat "$REC/scp.log" 2>/dev/null) / $out"
[ ! -e "$SB/t-pgsql" ] && ok "restore did not use /tmp/t-pgsql" || nok "restore created /tmp/t-pgsql"

# --- 7. default stays /tmp/t-pgsql -------------------------------------------
reset
out=$(dump); rc=$?
[ $rc -eq 0 ] && [ -d "$SB/t-pgsql" ] && [ ! -e "$SB/custom" ] && ok "default staging dir unchanged" || nok "default changed: $out"

# --- 8. jobs file: profile staging_dir, job override, defaults ---------------
cat > "$TMP/jobs.yaml" <<'EOF'
profiles:
  src:
    type: ssh
    ssh_user: u
    ssh_host: 192.0.2.1
    db_user: postgres
    db_host: localhost
    staging_dir: /var/tmp/from-profile
  plain:
    type: ssh
    ssh_user: u
    ssh_host: 192.0.2.2
    db_user: postgres
    db_host: localhost
defaults:
  from_staging_dir: /var/tmp/from-defaults
jobs:
  byprofile:
    command: dump
    from:
      profile: src
      database: appdb
  byjob:
    command: dump
    from_staging_dir: /var/tmp/from-job
    from:
      profile: src
      database: appdb
  byblock:
    command: dump
    from:
      profile: src
      database: appdb
      staging_dir: /var/tmp/from-block
  bydefaults:
    command: dump
    from:
      profile: plain
      database: appdb
EOF
show() { "$BIN" jobs show "$1" --yaml "$TMP/jobs" </dev/null 2>&1; }
case "$(show byprofile)"  in *"--from-staging-dir /var/tmp/from-profile"*)  ok "profile staging_dir used" ;; *) nok "profile: $(show byprofile)" ;; esac
case "$(show byjob)"      in *"--from-staging-dir /var/tmp/from-job"*)      ok "job from_staging_dir wins over the profile" ;; *) nok "job: $(show byjob)" ;; esac
case "$(show byblock)"    in *"--from-staging-dir /var/tmp/from-block"*)    ok "from: block staging_dir wins over the profile" ;; *) nok "block: $(show byblock)" ;; esac
case "$(show bydefaults)" in *"--from-staging-dir /var/tmp/from-defaults"*) ok "defaults from_staging_dir used" ;; *) nok "defaults: $(show bydefaults)" ;; esac
case "$(show byprofile)"  in *"--to-staging-dir"*) nok "to-staging-dir emitted without a to side" ;; *) ok "no --to-staging-dir without a value" ;; esac
"$BIN" batch byjob --yaml "$TMP/jobs" --dry-run </dev/null >"$TMP/batch.out" 2>&1
grep -qi "unknown key 'from_staging_dir'" "$TMP/batch.out" && nok "from_staging_dir flagged as unknown job key" || ok "from_staging_dir is a known job key"

# --- 9. --save keeps a non-default staging dir --------------------------------
rm -f "$TMP/saved.yaml"; printf 'jobs:\n' > "$TMP/saved.yaml"
"$BIN" dump --from "$FROM" --from-staging-dir "$CUSTOM" --save savedjob --yaml "$TMP/saved" </dev/null >/dev/null 2>&1
grep -q -- "--from-staging-dir $CUSTOM" "$TMP/saved.yaml" && ok "--save records --from-staging-dir" || nok "--save dropped it: $(cat "$TMP/saved.yaml")"

exit $FAIL
