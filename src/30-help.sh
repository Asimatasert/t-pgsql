# ==============================================================================
# HELP
# ==============================================================================
show_help() {
    cat << 'EOF'
t-pgsql - PostgreSQL Database Sync & Clone Tool

USAGE:
    t-pgsql <command> [options]

COMMANDS:
    dump        Create database backup
    restore     Restore backup to database
    clone       Dump + Restore (full sync)
    upgrade     Logical major-version migration (clone + cluster globals)
    fetch       Fetch existing dump from remote (no new dump)
    batch       Run multiple jobs from config
    bot         Telegram bot (listen for commands + inline button callbacks)
                  bot [--yaml <file>] [--token <token>] [--cooldown <time>]
    jobs        Manage saved jobs
                  jobs [list] [--yaml <file>]  List all jobs
                  jobs show <name> [--yaml <file>]  Show job details
                  jobs remove <name> [--yaml <file>] Remove a job
    list        List dump files
    meta        Show metadata from archive
    clean       Clean old dumps (requires a target + retention)
                  clean <db> --keep <N>        Clean by database name
                  clean --from <conn> --keep <N>
                  clean --dump-name <name> --retention
    doctor      Check the environment and backup health (add --from/--to to test connectivity)
                  doctor [--output <dir>] [--yaml <file>]...  (job key max_age sets the age limit)
    status      Show the last run of each job from the run history (read-only);
                with --max-age it is a monitoring check (exit 3 when stale)
                  status [--yaml <file>] [--output <dir>] [--name <name>] [--json]
                         [--max-age <time>] [--limit <N>]
    explain     Explain what a command is for: explain [dump|restore|clone|upgrade|status|ping|lock|...]
    version     Show version

CONNECTION:
    --from <connection>           Source connection
    --to <connection>             Target connection (repeatable)

    Format:
      Local:  [user@]host[:port]/database
      Remote: ssh://[ssh_user@]host[:port]/[db_user@]host[:port]/database

    Examples:
      localhost/mydb
      postgres@localhost:5432/mydb
      ssh://ubuntu@192.0.2.20/mydb
      ssh://ubuntu@192.0.2.20:22/postgres@localhost:5432/mydb

PASSWORD:
    --password <pass>             Password for both connections
    --from-password <pass>        Source password
    --to-password <pass>          Target password
    --password-file <file>        Read password from file
    --from-password-file <file>   Source password file
    --to-password-file <file>     Target password file (repeatable for multiple targets)
    --config <file>               Defaults file (connections/credentials) for a single run.
                                  This is NOT the batch jobs file — use --yaml for jobs.

    Env vars: T_PGSQL_PASSWORD, T_PGSQL_FROM_PASSWORD, T_PGSQL_TO_PASSWORD
    Tip: prefer password files or env vars over --password (CLI args are visible in `ps`).

FILTER (dump content — which tables/schemas go into the dump):
    --exclude-table <t1,t2>       Exclude tables
    --exclude-schema <s1,s2>      Exclude schemas
    --exclude-data <t1,t2>        Exclude data only (keep structure, supports schema.* wildcard)
    --only-table <t1,t2>          Include only these tables
    --only-schema <s1,s2>         Include only these schemas
    (For selecting which batch JOBS run, see --only-jobs/--exclude-jobs under BATCH.)

COMPRESSION:
    --compress <type>             gzip|zstd|xz|bzip2|none (default: gzip)
    --compress-level <N>          Level for the active compressor (default: 6).
                                  Valid range depends on the type: gzip/xz/bzip2 1-9,
                                  zstd 1-19. With zstd/xz/bzip2, pg_dump's built-in
                                  compression is disabled so data is compressed once.
    --pg-compress-level <0-9>     Advanced: override pg_dump's built-in -Z level
                                  (only affects the gzip type; default: 6)
    --compress-where <where>      For SSH dumps with zstd/xz/bzip2 (default: target):
                                  target = copy the raw dump, compress locally
                                  source = compress on the source host first, then
                                  copy the much smaller file (best on slow uplinks).
                                  Falls back to target if the tool is missing there.
                                  gzip is unaffected (pg_dump -Z compresses in-place).

STORAGE:
    --output <dir>                Output directory (default: env T_PGSQL_OUTPUT_DIR,
                                  else <script dir>/../data/dumps)
    --dump-name <name>            Custom dump filename (without timestamp)
    --keep <N>                    Keep last N local dumps (-1=all, 0=none)
    --archive-output <dir>        When a dump ages out of --keep, MOVE it here
                                  instead of deleting it (e.g. a cheaper/less
                                  redundant disk kept for extended history).
    --archive-keep <N>            Keep last N dumps in --archive-output
                                  (-1=keep all, 0=delete immediately; default: -1)
    --from-keep <N>               For SSH sources: how many dumps to keep in the remote
                                  staging dir (default: 1, -1=all, 0=delete)
    --min-size-ratio <percent>    Shrink guard: fail when the new dump is smaller than
                                  this percent of the previous dump of the same name
                                  (0-100, default: 50, 0 disables). The new file is
                                  kept as <name>.suspect and nothing is rotated.
    --from-stale <time>           With --from-keep 0: before dumping, purge this job's
                                  leftover dumps older than <time> from the remote
                                  staging dir — failed runs never reach the normal
                                  cleanup and would pile up there (default: 72h,
                                  0 disables). Examples: 48h, 2d
    --from-staging-dir <dir>      Directory on an SSH source where the dump is written
                                  before the transfer (dump, fetch). Default:
                                  /tmp/t-pgsql. Use a disk path (e.g. /var/tmp/t-pgsql)
                                  when /tmp is a tmpfs smaller than the raw dump.
                                  Must be a real directory owned by the ssh user.
    --to-staging-dir <dir>        Same for an SSH restore target (default: /tmp/t-pgsql)
    --skip-if-recent <time>       Skip if dump exists within timeframe
                                  Examples: 24h, 12h, 1d, today
    --from-file [pattern]         Fetch existing dump (for fetch command)
                                  No value = latest dump for database
                                  Pattern: filename or glob (e.g., mydb_*.dump)

RETENTION (GFS):
    --retention                   Enable GFS retention
    --retention-daily <N>         Daily backups (default: 7)
    --retention-weekly <N>        Weekly backups (default: 4)
    --retention-monthly <N>       Monthly backups (default: 12)
    --retention-yearly <N>        Yearly backups (default: 3)

HEALTH CHECK:
    --health-check                Check before operation (default)
    --health-check-after          Check after operation
    --no-health-check             Disable checks
    --health-check-fail           Abort on check failure

NOTIFY:
    --notify <channel>            Notification channel (repeatable)
                                  telegram|telegram:TOKEN:CHAT
                                  webhook:URL|email:ADDR|slack:URL
    --notify-on-error             Only notify on error
    -q, --quiet                   Minimal console output; success notifications are
                                  suppressed, failures are still notified

HEARTBEAT PING (dead-man's switch; dump/clone/restore/upgrade/fetch only):
    --ping <url>                  Monitor URL: <url>/start when the run starts,
                                  <url> on success, <url>/fail on failure
                                  (http:// or https:// only)
    --ping-start <url>            Explicit start URL (wins over <url>/start)
    --ping-fail <url>             Explicit failure URL (wins over <url>/fail)
                                  Without --ping, only start and failure pings are sent.
                                  Never sent with --dry-run, and never for a run skipped
                                  by the lock. batch does not take these options: put
                                  ping:/ping_start:/ping_fail: on the job in the jobs file.
                                  A failed ping only warns; it never changes the exit code.
    Env var: T_PGSQL_PING_DISABLE=1 turns all pings off.

RUN LOCK (one run per output directory + dump name / per target database):
    --lock-wait <seconds>         Wait up to N seconds for a held lock, then skip
                                  (default: 0 = skip at once)
    --no-lock                     Do not take the lock
                                  A run skipped by the lock exits 75 (not a failure).
                                  Stale locks (dead owner, too old) are taken over.
    Env vars: T_PGSQL_LOCK_MAX_AGE (seconds, default 86400)

STATUS (run history; also written by dump/clone/restore/upgrade/fetch):
    --name <name>                 Only this job/dump name
    --limit <N>                   Last N runs of --name, newest first (needs --name)
    --json                        JSON output
    --max-age <time>              Exit 3 if any listed name has no successful run
                                  within <time> (e.g. 26h, 90m, 1d; bare number = seconds)
    --yaml <file> lists exactly the jobs of that file; --output <dir> is the dump
    directory. Env var: T_PGSQL_STATE_DIR (default: $XDG_STATE_HOME/t-pgsql or
    ~/.local/state/t-pgsql; holds history.tsv and locks/).

MASKING:
    --mask                        Enable data masking
    --mask-rules <file>           Masking rules JSON
    --mask-tables <t1,t2>         Tables to mask

STREAMING:
    --stream                      Stream without temp files
    --stream-buffer <MB>          Buffer size (default: 64)

BATCH:
    --yaml <name>                 Use <name>.yaml instead of jobs.yaml
                                  Example: --yaml prod (uses prod.yaml)
    --parallel <N>                Parallel jobs (default: 1)
    --continue-on-error           Don't stop on error
    --only-jobs <j1,j2>           Run only these jobs   (alias: --only)
    --exclude-jobs <j1,j2>        Skip these jobs       (alias: --exclude)
    --notify-summary              Summary notification
    --save <name>                 Save the current command line as job <name> in the
                                  jobs file instead of running it
    --batch <job|all>             Run saved job(s); same as: batch <job|all>

MIGRATION / UPGRADE:
    --sudo                        On SSH sources, run pg_dump via sudo -u <db user>
                                  instead of password auth (peer authentication)
    --globals                     Also migrate cluster globals (roles, tablespaces)
                                  from source to every target (local/TCP or SSH)
    --pg-bindir <dir>             Use PostgreSQL client tools from <dir> for local
                                  operations (e.g. dump an old server with the target
                                  major version's pg_dump). Does not affect SSH sources.

    The 'upgrade' command = clone + --globals + a version preflight (it refuses to
    restore into an OLDER major version). This is the logical (dump/restore) path;
    for large clusters or minimal downtime prefer pg_upgrade or logical replication.

TRANSFER (SSH scp + streaming clone):
    --bwlimit <rate>              Cap transfer bandwidth. Accepts 10m (MByte/s),
                                  500k (KByte/s) or a bare number (KByte/s).
                                  Applies to scp copies and the streaming pipe (pv).
    --retries <N>                 Retry a failed scp transfer N extra times (backoff).
    (SSH transfers also use ConnectTimeout + ServerAlive keepalive so a stalled
     link fails within ~60s instead of hanging.)

BOT:
    --token <token>               Telegram bot token (or auto-detect from YAML)
    --cooldown <time>             Min interval between button-triggered backups (default: 1h)

RESTORE:
    --file <path>                 Dump file to restore

GENERAL:
    --log <file>                  Log file
    --log-level <level>           debug|info|warn|error
    -v, --verbose                 Verbose output
    -q, --quiet                   Minimal console output; success notifications are
                                  suppressed, failures are still notified
    -y, --yes                     Skip confirmations
    -f, --force                   Overwrite an existing target database (restore into a
                                  temporary database, swapped in only on success)
    --dry-run                     Show actions without executing
    --no-meta                     Don't write .meta files
    -h, --help                    Show help
    --version                     Show version

EXAMPLES:
    # Remote to local
    t-pgsql clone \
      --from ssh://ubuntu@192.0.2.20/prod_db \
      --to localhost/dev_db \
      --from-password-file ~/.secrets/prod.pass \
      --to-password-file ~/.secrets/local.pass

    # Local to remote (push)
    t-pgsql clone \
      --from localhost/mydb \
      --to ssh://ubuntu@192.0.2.20/backup_db \
      --password-file ~/.secrets/db.pass

    # Dump with retention
    t-pgsql dump \
      --from ssh://ubuntu@192.0.2.20/prod \
      --from-password-file ~/.secrets/prod.pass \
      --compress zstd \
      --retention

    # Restore
    t-pgsql restore \
      --file ./dumps/prod_20250130.dump \
      --to localhost/test_db \
      --to-password-file ~/.secrets/local.pass

    # Batch
    t-pgsql batch all --yaml prod --parallel 2

    # Major-version logical migration (e.g. PG16 -> PG18), with roles/tablespaces.
    # Run from a host/container whose pg_dump matches the TARGET version.
    t-pgsql upgrade \
      --from "postgres@old-16-host:5432/appdb" \
      --to   "postgres@new-18-host:5432/appdb" -y

    # Telegram bot (token from YAML), custom cooldown
    t-pgsql bot --yaml prod --cooldown 30m
    #   /list              - list all YAML files
    #   /list prod         - list jobs in prod.yaml
    #   /backup prod nightly - run the "nightly" job (respects cooldown)

    # Fetch latest dump for database (auto-find)
    t-pgsql fetch --from ssh://ubuntu@192.0.2.20/prod --from-file

    # Fetch with specific pattern
    t-pgsql fetch \
      --from ssh://ubuntu@192.0.2.20/prod \
      --from-file "prod_20250130*.dump"

    # Heartbeat to a monitor, no overlapping runs, freshness check from cron
    t-pgsql dump --from localhost/prod --ping https://hc.example.com/ping/UUID --lock-wait 60
    t-pgsql status --yaml jobs.yaml --max-age 26h --json >/dev/null || echo "backup stale"

EXIT STATUS:
    0   success
    1   error (invalid option or value, failed run)
    2   usage error of status (bad --max-age/--limit, unknown option, missing file)
    3   status --max-age: a listed name has no fresh successful run
    75  run skipped because another run holds the lock (not a failure)

More info: https://github.com/Asimatasert/t-pgsql
EOF
}

show_version() {
    echo "${SCRIPT_NAME} v${VERSION}"
}

