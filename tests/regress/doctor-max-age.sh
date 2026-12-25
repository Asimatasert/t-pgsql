#!/usr/bin/env bash
# Regression: `doctor` takes the freshness limit of a dump from the job key max_age (job or
# defaults), keeps the built-in 2 days for everything else, and reads every --yaml it is given.
# Hermetic: no database is contacted; tools are faked.
#   bash tests/regress/doctor-max-age.sh   (T_PGSQL_BIN overrides ./t-pgsql)
if [ "${BASH_VERSINFO[0]}" -lt 4 ] && [ -x /opt/homebrew/bin/bash ]; then exec /opt/homebrew/bin/bash "$0" "$@"; fi
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BIN_SRC="${T_PGSQL_BIN:-$ROOT/t-pgsql}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAILS=0
ok()  { echo "ok - $1"; }
nok() { echo "not ok - $1"; FAILS=$((FAILS + 1)); }

mkdir -p "$TMP/bin"
sed '1s|.*|#!/usr/bin/env bash|' "$BIN_SRC" > "$TMP/bin/t-pgsql"; chmod +x "$TMP/bin/t-pgsql"
ln -s "$BASH" "$TMP/bin/bash"
for t in psql pg_dump pg_isready; do printf '#!/bin/sh\nexit 0\n' > "$TMP/bin/$t"; chmod +x "$TMP/bin/$t"; done
. "$ROOT/tests/regress/lib/fakes.sh"; fake_pg_tools "$TMP/bin"
export PATH="$TMP/bin:$PATH" HOME="$TMP/home" NO_COLOR=1; mkdir -p "$HOME"

OUT="$TMP/out"; mkdir -p "$OUT" "$TMP/other"
now=$(date +%s)
# mk <base> <age in hours>: one dump whose mtime is that old (GNU date, then BSD date)
mk() {
    local at=$((now - $2 * 3600)) f="$OUT/${1}_20200101_000000.dump"
    printf 'PGDMPxxxxxxxxxx' > "$f"
    touch -t "$(date -d "@$at" +%Y%m%d%H%M.%S 2>/dev/null || date -r "$at" +%Y%m%d%H%M.%S)" "$f"
}
job() { printf '  %s:\n    command: dump\n    from: postgres@localhost/%s\n    dump_name: %s\n' "$1" "$2" "$2"; }
doc() { ( cd "$TMP" && t-pgsql doctor --output "$OUT" "$@" 2>&1 </dev/null ); }
has() { case "$out" in *"$1"*) ok "$2" ;; *) nok "$2: $(printf '%s\n' "$out" | grep -E 'max_age|newest' | head -12)" ;; esac; }
hasnt() { case "$out" in *"$1"*) nok "$2" ;; *) ok "$2" ;; esac; }

mk weekly 124; mk late 220; mk plain 60; mk tight 10; mk off 900; mk bad 60; mk both 30; mk elsewhere 60

{ echo 'jobs:'
  job j-weekly weekly;  echo '    max_age: 8d'
  job j-late late;      echo '    max_age: 8D   # weekly'
  job j-plain plain
  job j-tight tight;    echo '    max_age: 6h'
  job j-off off;        echo '    max_age: 0'
  job j-bad bad;        echo '    max_age: 8 days'
  job j-both1 both;     echo '    max_age: 8d'
  job j-both2 both;     echo '    max_age: 26h'
  job j-else elsewhere; printf '    output: %s\n    max_age: 8d\n' "$TMP/other"
} > "$TMP/a.yaml"

out=$(doc --yaml "$TMP/a.yaml")
has "weekly — newest 5d 4h ago (1 kept, max_age 8d)" "a weekly dump within its max_age is fine"
has "late — newest dump is 9d 4h old (1 kept, max_age 8D)" "a dump older than its max_age is warned about"
has "plain — newest dump is 2d 12h old (1 kept)" "a job without max_age keeps the 2 day limit"
has "tight — newest dump is 10h 0m old (1 kept, max_age 6h)" "max_age can be stricter than the default"
has "off — newest 37d 12h ago (1 kept, age check off)" "max_age 0 turns the check off"
has "invalid max_age" "a bad max_age is reported"
has "bad — newest dump is 2d 12h old (1 kept)" "a bad max_age falls back to the 2 day limit"
has "both — newest dump is 1d 6h old (1 kept, max_age 26h)" "the strictest of several jobs wins"
has "elsewhere — newest dump is 2d 12h old (1 kept)" "a job with another output directory does not count"

# without the jobs file everything uses the built-in limit
out=$(doc --yaml "$TMP/none.yaml")
has "weekly — newest dump is 5d 4h old (1 kept)" "no jobs file: built-in limit"

# defaults: apply to the jobs of that file, a job value wins
{ echo 'defaults:'; echo '  max_age: 3d'; echo 'jobs:'; job p plain; job w weekly; echo '    max_age: 8d'; } > "$TMP/d.yaml"
out=$(doc --yaml "$TMP/d.yaml")
has "plain — newest 2d 12h ago (1 kept, max_age 3d)" "defaults: max_age applies to the job"
has "weekly — newest 5d 4h ago (1 kept, max_age 8d)" "the job value wins over defaults:"

# several --yaml: every file counts, in any order
{ echo 'jobs:'; job x tight; } > "$TMP/b.yaml"
for order in "a b" "b a"; do
    # shellcheck disable=SC2086
    set -- $order
    out=$(doc --yaml "$TMP/$1.yaml" --yaml "$TMP/$2.yaml")
    has "weekly — newest 5d 4h ago (1 kept, max_age 8d)" "two --yaml ($order): limits of both files are used"
    has "$TMP/a.yaml (9 job(s))" "two --yaml ($order): first file is checked"
    has "$TMP/b.yaml (1 job(s))" "two --yaml ($order): second file is checked"
done

# other commands still use the last --yaml
out=$( ( cd "$TMP" && t-pgsql jobs list --yaml "$TMP/a.yaml" --yaml "$TMP/b.yaml" 2>&1 </dev/null ) )
hasnt "j-weekly" "jobs list still uses only the last --yaml"

# a known key: running such a job must not warn
{ echo 'jobs:'; job r run1; printf '    password: x\n    output: %s\n    max_age: 8d\n    bogus_key: 1\n' "$TMP/other"; } > "$TMP/r.yaml"
out=$( ( cd "$TMP" && t-pgsql batch r --yaml "$TMP/r.yaml" --dry-run 2>&1 </dev/null ) )
has "unknown key 'bogus_key'" "the unknown-key check ran"
hasnt "unknown key 'max_age'" "max_age is a known job key"

[ "$FAILS" -eq 0 ]
