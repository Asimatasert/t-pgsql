# ==============================================================================
# EXPLAIN — teach what each command is for and when to use it
# ==============================================================================
# `t-pgsql explain`          lists the topics
# `t-pgsql explain <topic>`  prints a focused, example-driven explanation

_ex_title() { echo -e "${BOLD}t-pgsql $1${NC} — $2"; echo; }
_ex_sec()   { echo -e "${CYAN}$1${NC}"; }
_ex_see()   { echo; echo -e "${MAGENTA}See also:${NC} $1"; }

_explain_overview() {
    echo -e "${BOLD}t-pgsql — what each command is for${NC}"
    echo
    echo -e "  ${CYAN}dump${NC}      Back up one database to a compressed -Fc file"
    echo -e "  ${CYAN}restore${NC}   Load a dump back into a database (safe on --force)"
    echo -e "  ${CYAN}clone${NC}     Dump + restore in one step (full sync)"
    echo -e "  ${CYAN}upgrade${NC}   Logical major-version migration (e.g. 16 → 18) with globals"
    echo -e "  ${CYAN}fetch${NC}     Download an existing remote dump (no new dump)"
    echo -e "  ${CYAN}batch${NC}     Run saved jobs from a jobs.yaml"
    echo -e "  ${CYAN}bot${NC}       Telegram bot to trigger/monitor backups from a chat"
    echo -e "  ${CYAN}list${NC} / ${CYAN}meta${NC} / ${CYAN}clean${NC}   Inspect dumps, show metadata, prune old dumps"
    echo -e "  ${CYAN}doctor${NC}    Check the environment and backup health"
    echo -e "  ${CYAN}status${NC}    Last run of each job from the run history; stale-backup check"
    echo
    echo -e "  Extra topics: ${CYAN}ping${NC}, ${CYAN}lock${NC}, ${CYAN}stream${NC}, ${CYAN}masking${NC}, ${CYAN}retention${NC}"
    echo
    echo -e "Run ${BOLD}t-pgsql explain <topic>${NC} for details, e.g. ${BOLD}t-pgsql explain clone${NC}."
}

_explain_dump() {
    _ex_title "dump" "point-in-time backup of one database"
    _ex_sec "What it does"
    echo "  Runs pg_dump in the custom format (-Fc) and writes a timestamped file"
    echo "  to the output directory. Works against a local/TCP database or, with an"
    echo "  ssh:// source, dumps on the remote host and transfers the file back."
    echo
    _ex_sec "When to use"
    echo "  • Scheduled backups (cron / batch jobs)"
    echo "  • A safety snapshot before a risky migration or deploy"
    echo "  • Archiving a database for later"
    echo
    _ex_sec "Key options"
    echo "  --from <conn>          source database"
    echo "  --output <dir>         where to write (default: <script>/../data/dumps)"
    echo "  --compress <type>      zstd | gzip | xz | bzip2 | none"
    echo "  --keep <N>             keep only the newest N dumps locally"
    echo "  --retention            GFS rotation (daily/weekly/monthly/yearly)"
    echo "  --min-size-ratio <%>   shrink guard (default 50, 0 = off)"
    echo "  --exclude-table/-data  filter what is dumped"
    echo "  --skip-if-recent <t>   skip if a dump already exists within the window"
    echo
    _ex_sec "Shrink guard"
    echo "  A new dump smaller than --min-size-ratio percent of the previous dump of"
    echo "  the same database (default 50) is treated as suspect: nothing is rotated"
    echo "  or deleted, the new file is kept as <name>.suspect (no keep/retention/"
    echo "  restore/list pattern matches it), the job fails and a notification is sent."
    echo "  If the shrink is expected, run once with --min-size-ratio 0; the next dump"
    echo "  then becomes the baseline. Rename or remove the .suspect file when done."
    echo "  Switching --compress can trigger the guard once. 'doctor' shows the ratio."
    echo
    _ex_sec "Examples"
    echo "  t-pgsql dump --from \"postgres@localhost/appdb\" --compress zstd --keep 7"
    echo "  t-pgsql dump --from \"ssh://user@host/postgres@localhost/db\" \\"
    echo "               --from-password-file .secrets/db.pass --retention"
    _ex_see "explain restore · explain retention · explain masking"
}

_explain_restore() {
    _ex_title "restore" "load a dump back into a database"
    _ex_sec "What it does"
    echo "  Runs pg_restore from a dump file (any of .tar.gz/.dump/.dump.zst/.xz/.bz2,"
    echo "  auto-picking the newest if --file is omitted) into one or more --to targets."
    echo
    _ex_sec "Why it is safe with --force"
    echo "  --force does NOT drop the target first. t-pgsql restores into a temporary"
    echo "  database and swaps it in only when the restore fully succeeds — a corrupt or"
    echo "  truncated dump can never destroy the existing data. It also preserves the"
    echo "  source encoding/locale."
    echo
    _ex_sec "When to use"
    echo "  • Recovering a database from a backup"
    echo "  • Spinning up a copy on another host"
    echo
    _ex_sec "Key options"
    echo "  --to <conn>            target (repeatable for multiple targets)"
    echo "  --file <path>          dump to restore (default: newest in --output)"
    echo "  --force               overwrite an existing target (safe temp-swap)"
    echo "  --mask                anonymize sensitive columns after restore"
    echo
    _ex_sec "Examples"
    echo "  t-pgsql restore --to \"postgres@localhost/appdb\" --force -y"
    echo "  t-pgsql restore --file dumps/appdb_20260706.tar.gz --to \"postgres@localhost/dev\""
    _ex_see "explain clone · explain masking"
}

_explain_clone() {
    _ex_title "clone" "dump + restore in one step"
    _ex_sec "What it does"
    echo "  A full sync: dumps --from and restores it into --to. With --globals it also"
    echo "  migrates cluster roles/tablespaces first. Refuses source == target."
    echo
    _ex_sec "When to use"
    echo "  • Refreshing dev/staging from production"
    echo "  • One-shot copy of a database between hosts"
    echo
    _ex_sec "Key options"
    echo "  --from / --to <conn>   source and target (--to repeatable)"
    echo "  --stream               pipe directly, no temp files (see: explain stream)"
    echo "  --mask                 anonymize data after restore (not with --stream)"
    echo "  --force                overwrite the target (safe temp-swap)"
    echo
    _ex_sec "Example"
    echo "  t-pgsql clone --from \"ssh://user@prod/postgres@localhost/appdb\" \\"
    echo "                --to \"postgres@localhost/appdb_dev\" \\"
    echo "                --from-password-file .secrets/prod.pass --force -y"
    _ex_see "explain stream · explain dump · explain restore"
}

_explain_stream() {
    _ex_title "clone --stream" "pipe dump→restore with no temp files"
    _ex_sec "What it does"
    echo "  Streams pg_dump directly into pg_restore over a pipe — nothing is staged to"
    echo "  disk. Use --stream-buffer <MB> and --bwlimit to shape the flow (needs 'pv')."
    echo
    _ex_sec "When to use"
    echo "  • Very large databases"
    echo "  • Hosts that don't have room for a temporary dump file"
    echo
    _ex_sec "Trade-offs"
    echo "  • --mask is NOT supported (masking runs after a full restore)"
    echo "  • The remote command rides briefly in the ssh argv during the stream"
    echo
    _ex_sec "Example"
    echo "  t-pgsql clone --stream --from \"...\" --to \"...\" --bwlimit 50m --force -y"
    _ex_see "explain clone"
}

_explain_upgrade() {
    _ex_title "upgrade" "logical major-version migration"
    _ex_sec "What it does"
    echo "  A clone that also migrates cluster globals and refuses to restore into an"
    echo "  OLDER major version. It is a logical dump+restore — NOT a pg_upgrade or"
    echo "  logical-replication replacement for large, low-downtime migrations."
    echo
    _ex_sec "Important"
    echo "  Run it where pg_dump matches the TARGET major version (e.g. PG18), or point"
    echo "  --pg-bindir at that version's client tools."
    echo
    _ex_sec "Example"
    echo "  t-pgsql upgrade --from \"postgres@old-16:5432/appdb\" \\"
    echo "                  --to \"postgres@new-18:5432/appdb\" \\"
    echo "                  --pg-bindir /usr/lib/postgresql/18/bin -y"
    _ex_see "explain clone"
}

_explain_fetch() {
    _ex_title "fetch" "download an existing remote dump"
    _ex_sec "What it does"
    echo "  Downloads a dump that already exists on an ssh:// source (from its"
    echo "  staging dir, /tmp/t-pgsql unless --from-staging-dir is set) without"
    echo "  creating a new one."
    echo
    _ex_sec "Example"
    echo "  t-pgsql fetch --from \"ssh://user@host/postgres@localhost/appdb\" --from-file latest"
    _ex_see "explain dump"
}

_explain_batch() {
    _ex_title "batch / jobs" "run saved jobs from a jobs.yaml"
    _ex_sec "What it does"
    echo "  Saved jobs live in a YAML file. 'batch <job>' runs one; 'batch all' runs all"
    echo "  (with --only-jobs/--exclude-jobs filters, optional --parallel N). Save the"
    echo "  current command as a job with --save <name>."
    echo
    _ex_sec "Key options"
    echo "  --yaml <name>          jobs file (bare name → <script>/<name>.yaml)"
    echo "  --parallel <N>         run N jobs concurrently"
    echo "  --continue-on-error    keep going if a job fails"
    echo "  --notify-summary       send one summary after the batch"
    echo
    _ex_sec "Examples"
    echo "  t-pgsql clone --from ... --to ... --save nightly     # save it"
    echo "  t-pgsql batch nightly --yaml jobs.yaml -y            # run it"
    echo "  t-pgsql jobs list                                   # see saved jobs"
    _ex_see "explain doctor · README (jobs.yaml format)"
}

_explain_bot() {
    _ex_title "bot" "control backups from a Telegram chat"
    _ex_sec "What it does"
    echo "  A long-running poller that only obeys the configured chat (fail-closed)."
    echo "  Chat commands: /help, /list, /list <yaml>, /backup <yaml> <job>, plus a"
    echo "  'Re-run Backup' button on failure notifications."
    echo
    _ex_sec "Key options"
    echo "  --token <token>        bot token (or TELEGRAM_BOT_TOKEN / YAML defaults)"
    echo "  --cooldown <t>         throttle re-triggered runs (default 1h)"
    echo
    _ex_sec "Example"
    echo "  t-pgsql bot --yaml jobs.yaml --token \"123:ABC...\" --cooldown 30m"
    _ex_see "explain batch"
}

_explain_maint() {
    _ex_title "list / meta / clean" "inspect and prune dumps"
    _ex_sec "list"
    echo "  Show dump files in --output, newest first, with size and date."
    echo
    _ex_sec "meta"
    echo "  Show the metadata sidecar for a dump (timing, source, target)."
    echo
    _ex_sec "clean"
    echo "  Delete old dumps for a base name per --keep or --retention (GFS). The single"
    echo "  newest dump is always kept. Supports --dry-run."
    echo
    _ex_sec "Examples"
    echo "  t-pgsql list"
    echo "  t-pgsql clean appdb --retention --dry-run"
    _ex_see "explain retention · explain doctor"
}

_explain_doctor() {
    _ex_title "doctor" "check the environment and backup health"
    _ex_sec "What it does"
    echo "  Runs local checks and prints ✓/!/✗ findings: required and optional tools,"
    echo "  the output directory and free disk space, how fresh each database's newest"
    echo "  dump is, whether the newest archives are readable, and the jobs file. Add"
    echo "  --from/--to to also test connectivity. Exits non-zero if it finds a problem."
    echo
    _ex_sec "Backup age"
    echo "  A database whose newest dump is 2 days old or older gets a warning. For a job"
    echo "  that runs less often, set max_age on the job (or under defaults:) in the jobs"
    echo "  file: 8d, 26h, 90m; 0 turns the age check off. Repeat --yaml to read several"
    echo "  jobs files."
    echo
    _ex_sec "Example"
    echo "  t-pgsql doctor"
    echo "  t-pgsql doctor --output /backups --yaml daily.yaml --yaml weekly.yaml"
    echo "  t-pgsql doctor --from \"ssh://user@host/postgres@localhost/appdb\""
    _ex_see "explain list"
}

_explain_status() {
    _ex_title "status" "last run of each job, and a stale-backup check"
    _ex_sec "What it does"
    echo "  dump, clone, restore, upgrade and fetch append one line per run to a history"
    echo "  file (<state dir>/history.tsv). 'status' reads it and prints, per name, the"
    echo "  last run, result (ok, failed, suspect, skipped, locked, never), duration,"
    echo "  size and how many dumps are kept. It is read-only and creates nothing."
    echo "  Error messages in the history are shortened and stripped of passwords/URLs."
    echo
    _ex_sec "Monitoring check"
    echo "  --max-age <time> turns it into a check: exit 3 if a listed name has no"
    echo "  successful run within <time> (26h, 90m, 1d; a bare number is seconds), has"
    echo "  never run, or nothing is listed. Only ok and skipped (--skip-if-recent) count"
    echo "  as fresh; failed, suspect and locked runs do not. Exit 2 is a usage error."
    echo
    _ex_sec "Key options"
    echo "  --yaml <file>          list exactly the jobs of this jobs file"
    echo "  --output <dir>         dump directory (counts dumps, .suspect, .invalid)"
    echo "  --name <name>          only this name; with --limit <N> the last N runs"
    echo "  --json                 machine-readable output"
    echo
    _ex_sec "Examples"
    echo "  t-pgsql status --yaml jobs.yaml"
    echo "  t-pgsql status --yaml jobs.yaml --max-age 26h --json >/dev/null || alert"
    echo "  t-pgsql status --name nightly --limit 10"
    _ex_see "explain lock · explain ping · explain batch"
}

_explain_ping() {
    _ex_title "--ping" "heartbeat to a monitoring service (dead-man's switch)"
    _ex_sec "What it does"
    echo "  Sends an HTTP POST to a monitor (healthchecks.io, Uptime Kuma push, ...):"
    echo "  <url>/start when a run starts, <url> on success, <url>/fail on any failure."
    echo "  If the monitor hears nothing, it alerts - which also covers a host that is"
    echo "  down or a cron job that never started. Applies to dump, clone, restore,"
    echo "  upgrade and fetch; never to --dry-run, batch, list, doctor or status."
    echo
    _ex_sec "Key options"
    echo "  --ping <url>           base URL (http:// or https:// only)"
    echo "  --ping-start <url>     explicit start URL (wins over <url>/start)"
    echo "  --ping-fail <url>      explicit failure URL (wins over <url>/fail)"
    echo "  Without --ping, only start and failure pings are sent."
    echo
    _ex_sec "Good to know"
    echo "  • A run skipped by the lock (exit 75) sends no ping at all"
    echo "  • A ping that cannot be delivered only warns; it never changes the exit code"
    echo "  • batch takes no --ping; set ping: on the job in the jobs file instead"
    echo "  • T_PGSQL_PING_DISABLE=1 turns all pings off"
    echo
    _ex_sec "Example"
    echo "  t-pgsql dump --from \"postgres@localhost/appdb\" --ping https://hc.example.com/ping/UUID"
    _ex_see "explain status · explain lock"
}

_explain_lock() {
    _ex_title "run lock" "never run the same backup twice at once"
    _ex_sec "What it does"
    echo "  dump, fetch, restore, clone and upgrade take a lock before working: dump and"
    echo "  fetch lock the output directory + dump name, restore/clone/upgrade lock each"
    echo "  --to database. If another run holds it, this run prints a warning and exits"
    echo "  with status 75 (skipped, not a failure: no failure notification, no ping)."
    echo
    _ex_sec "Key options"
    echo "  --lock-wait <seconds>  wait up to N seconds for the lock before skipping (default 0)"
    echo "  --no-lock              take no lock"
    echo "  T_PGSQL_LOCK_MAX_AGE   locks older than this many seconds are stale (default 86400)"
    echo "  T_PGSQL_STATE_DIR      where locks/ and history.tsv live"
    echo
    _ex_sec "Good to know"
    echo "  • A crashed run's lock is taken over by the next run (dead owner, reused pid or too old)"
    echo "  • Released on every exit path, including Ctrl-C and SIGTERM"
    echo "  • In a batch a locked job is 'Skipped (locked)' and does not stop the batch"
    echo "  • If the state directory is unusable, the run continues without a lock"
    echo "  • Cron wrappers should treat exit 75 as success or retry later"
    echo
    _ex_sec "Example"
    echo "  t-pgsql dump --from \"postgres@localhost/appdb\" --lock-wait 120"
    _ex_see "explain status · explain ping · explain batch"
}

_explain_mask() {
    _ex_title "masking" "anonymize sensitive data after restore"
    _ex_sec "What it does"
    echo "  With --mask, after a restore/clone t-pgsql overwrites sensitive columns."
    echo "  --mask-tables auto-masks known columns (email, phone, password, ssn, ...)"
    echo "  that actually exist; --mask-rules applies your own SQL from a JSON file."
    echo "  Fail-safe: if nothing was masked, or a statement errors, the op FAILS rather"
    echo "  than reporting an unmasked copy as success. Not supported with --stream."
    echo
    _ex_sec "Example"
    echo "  t-pgsql clone --from ... --to ... --mask --mask-tables \"users,customers\" --force"
    _ex_see "explain clone · explain restore"
}

_explain_retention() {
    _ex_title "retention" "Grandfather-Father-Son dump rotation"
    _ex_sec "What it does"
    echo "  With --retention, t-pgsql keeps the newest dump per day/week/month/year up"
    echo "  to the configured counts and prunes the rest. The single newest dump is"
    echo "  always kept, so retention can never leave a base with nothing. A new dump"
    echo "  that fails the shrink guard (--min-size-ratio) stops retention from running."
    echo
    _ex_sec "Key options"
    echo "  --retention                 enable GFS"
    echo "  --retention-daily <N>       (default 7)"
    echo "  --retention-weekly <N>      (default 4)"
    echo "  --retention-monthly <N>     (default 12)"
    echo "  --retention-yearly <N>      (default 3)"
    echo
    _ex_sec "Example"
    echo "  t-pgsql dump --from ... --retention --retention-daily 14 --retention-monthly 24"
    _ex_see "explain dump · explain clean"
}

cmd_explain() {
    local topic
    topic=$(printf '%s' "${EXPLAIN_TARGET:-}" | tr '[:upper:]' '[:lower:]')
    case "$topic" in
        "")                     _explain_overview ;;
        dump)                   _explain_dump ;;
        restore)                _explain_restore ;;
        clone)                  _explain_clone ;;
        stream|streaming)       _explain_stream ;;
        upgrade)                _explain_upgrade ;;
        fetch)                  _explain_fetch ;;
        batch|jobs|job)         _explain_batch ;;
        bot|telegram)           _explain_bot ;;
        list|meta|clean)        _explain_maint ;;
        doctor)                 _explain_doctor ;;
        status|history)         _explain_status ;;
        ping|heartbeat)         _explain_ping ;;
        lock|locking)           _explain_lock ;;
        mask|masking)           _explain_mask ;;
        retention|gfs)          _explain_retention ;;
        *)
            log_error "No explanation for '$topic'. Run 't-pgsql explain' to see the topics."
            return 1
            ;;
    esac
}
