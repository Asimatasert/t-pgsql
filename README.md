# t-pgsql

[![CI](https://github.com/Asimatasert/t-pgsql/actions/workflows/ci.yml/badge.svg)](https://github.com/Asimatasert/t-pgsql/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/Asimatasert/t-pgsql)](https://github.com/Asimatasert/t-pgsql/releases/latest)
[![License: MIT](https://img.shields.io/github/license/Asimatasert/t-pgsql)](LICENSE)

Advanced CLI tool for backing up, restoring, and synchronizing PostgreSQL databases.

See also: [Security policy](SECURITY.md) · [Contributing](CONTRIBUTING.md) · [Changelog](CHANGELOG.md)

## Features

### Core Operations
- **Dump**: Backup from local or remote database
- **Restore**: Restore backup to local or remote database (default-safe on `--force`)
- **Clone**: Single command dump + restore (full sync)
- **Upgrade**: Logical major-version migration (e.g. PG16 → PG18) with globals
- **Fetch**: Download existing dump from remote server
- **Streaming**: Direct pipe clone without temp files (`--stream`)

### Batch & Automation
- **Batch Jobs**: Run multiple jobs from `jobs.yaml`
- **Parallel Execution**: Run jobs concurrently (`--parallel N`)
- **Job Filtering**: Run specific jobs (`--only-jobs`) or skip jobs (`--exclude-jobs`)
- **Telegram Bot**: Trigger and monitor backups from a chat (`bot` command)
- **Notifications**: Telegram, Slack, Webhook, Email with summary support
- **Heartbeat Ping**: Dead-man's-switch ping to healthchecks.io / Uptime Kuma style monitors (`--ping`)
- **Run History & Status**: `status` shows the last run of every job; `status --max-age` is a cron-friendly freshness check
- **Run Lock**: Two runs never work on the same dump or target at once (`--lock-wait`, `--no-lock`)

### Data Management
- **Data Masking**: Anonymize sensitive data after restore (`--mask`)
- **Table Filtering**: Include/exclude tables or schemas
- **GFS Retention**: Grandfather-Father-Son backup rotation policy
- **Encoding-safe**: Preserves the source database's encoding/locale on restore

### Security & Reliability
- **Safe restore**: `--force` restores into a temp database and swaps it in only on success — a failed/corrupt restore never destroys the existing data
- **Health Checks**: Verify connections before operations
- **SSH Tunnel**: Secure access to remote databases
- **Password Security**: Kept out of process argv (`.pgpass`/env); read from files or environment
- **Transfer control**: Bandwidth limit (`--bwlimit`) and retries (`--retries`) for large/flaky links
- **Metadata**: Track timing, source, and operation details

## Installation

### Quick Install (Recommended)

```bash
curl -fsSL https://raw.githubusercontent.com/Asimatasert/t-pgsql/master/install.sh | bash
```

### Homebrew (macOS/Linux)

```bash
brew tap Asimatasert/t-pgsql
brew install t-pgsql
```

### Debian/Ubuntu

```bash
# Download latest .deb package
curl -LO https://github.com/Asimatasert/t-pgsql/releases/latest/download/t-pgsql_latest_all.deb
sudo dpkg -i t-pgsql_latest_all.deb
```

### Arch Linux (AUR)

```bash
# Using yay
yay -S t-pgsql

# Or manually
git clone https://github.com/Asimatasert/t-pgsql.git
cd t-pgsql/arch
makepkg -si
```

### Manual Installation

```bash
# Clone the repository
git clone https://github.com/Asimatasert/t-pgsql
cd t-pgsql

# Install with make
sudo make install

# Or manual install
chmod +x t-pgsql
sudo ln -s $(pwd)/t-pgsql /usr/local/bin/t-pgsql
```

### Shell Completions

Completions are installed automatically with package managers. For manual setup:

```bash
# Zsh
cp completions/_t-pgsql ~/.zsh/completions/

# Bash
cp completions/t-pgsql.bash /etc/bash_completion.d/t-pgsql

# Fish
cp completions/t-pgsql.fish ~/.config/fish/completions/
```

### Man Page

```bash
man t-pgsql
```

### Requirements

- PostgreSQL client (`pg_dump`, `pg_restore`, `psql`)
- SSH client (for remote operations)
- Bash 4.0+
- Optional: `pv` (for streaming buffer)

## Docker

A `Dockerfile` is included. The PostgreSQL client major version is a build arg —
set it to your **target** server's version so cross-version dumps use the right
tools (e.g. dumping a PG16 server for restore into PG18 → build with `PG_MAJOR=18`).
Without the build arg, the image defaults to the latest PostgreSQL major.

```bash
# Build with the desired client version
docker build --build-arg PG_MAJOR=18 -t t-pgsql:18 .

# One-off dump (mount a dumps volume)
docker run --rm -v "$PWD/dumps:/data/dumps" \
  t-pgsql:18 dump --from "postgres@db.example.com/mydb" --output /data/dumps -y

# Run the Telegram bot as a service (see docker-compose.yml)
docker compose up -d --build
```

Mount your `jobs.yaml`, password files and SSH key into `/data` (and the SSH key
under `/home/tpgsql/.ssh`). The image runs as a non-root user.

## Major-version upgrades (logical)

The `upgrade` command performs a **logical** major-version migration (e.g. PG16 → PG18):
it migrates cluster globals (roles, tablespaces), checks that the target is not an older
major version, then clones the database.

```bash
# Run from a host/container whose pg_dump matches the TARGET version (18 here).
t-pgsql upgrade \
  --from "postgres@old-16-host:5432/appdb" \
  --to   "postgres@new-18-host:5432/appdb" -y

# Or add globals to a plain clone, and pick client tools explicitly:
t-pgsql clone --from ... --to ... --globals --pg-bindir /usr/lib/postgresql/18/bin
```

**Honest scope:** this is the dump/restore path, suitable for small/medium databases or
a clean logical rebuild. For large clusters or minimal-downtime cutovers, `pg_upgrade`
(in-place) and logical replication remain the better-established tools — this command
does not replace them. Globals migration works for local/TCP and SSH sources, and is
applied to every `--to` target.

## Development (modular sources)

`t-pgsql` is a **generated single file** assembled from small modules under `src/`
(header, globals, logging, dump, restore, clone, upgrade, batch, bot, args, main, …),
concatenated in the order listed in `src/build.manifest`.

```bash
# Edit a module, then rebuild the single file:
$EDITOR src/55-dump.sh
./build.sh            # or: make build

# Verify the committed t-pgsql is in sync with src/ (CI runs this):
./build.sh --check    # or: make check-build
```

Do **not** hand-edit `t-pgsql` — changes belong in `src/`. Distribution is unchanged:
one executable file is still installed/shipped (packaging, completions and `SCRIPT_DIR`
behaviour are identical). Because everything runs in a single Bash process with one
shared global namespace, splitting the file is purely a code-organisation change — there
is no runtime coupling or synchronisation concern.

## Quick Start

```bash
# Dump from local database
./t-pgsql dump --from "postgres@localhost/mydb" --password-file .secrets/db.pass

# Dump from remote server
./t-pgsql dump --from "ssh://user@192.0.2.20/postgres@localhost/mydb" --from-password-file .secrets/remote.pass

# Restore a dump
./t-pgsql restore --file ./dumps/mydb_20250101.tar.gz --to "postgres@localhost/mydb_copy" --to-password-file .secrets/local.pass

# Clone with single command (dump + restore)
./t-pgsql clone --from "ssh://user@server/postgres@localhost/prod" --to "postgres@localhost/dev" --from-password-file .secrets/prod.pass --to-password-file .secrets/local.pass --force
```

---

## Connection Formats

### Local Connection

```
[db_user@]host[:port]/database
```

| Example | Description |
|---------|-------------|
| `localhost/mydb` | Default user with localhost |
| `postgres@localhost/mydb` | With postgres user |
| `postgres@localhost:5432/mydb` | With explicit port |
| `dbadmin@localhost/test123` | Custom user |

### SSH (Remote) Connection

```
ssh://[ssh_user@]ssh_host[:ssh_port]/[db_user@]db_host[:db_port]/database
```

| Example | Description |
|---------|-------------|
| `ssh://ubuntu@192.0.2.20/mydb` | Simple format (db: localhost, user: postgres) |
| `ssh://ubuntu@192.0.2.20/postgres@localhost/mydb` | With DB user specified |
| `ssh://dbadmin@192.0.2.10/postgres@localhost/appdb` | Full format |
| `ssh://dbadmin@server:2222/postgres@localhost:5433/prod` | Custom ports |

### Connection Structure

```
ssh://dbadmin@192.0.2.10/postgres@localhost/appdb
       |        |            |        |       |
       |        |            |        |       +-- Database name
       |        |            |        +---------- DB host (inside SSH)
       |        |            +------------------- DB user
       |        +-------------------------------- SSH server IP
       +----------------------------------------- SSH user
```

---

## Commands

### dump

Creates a database backup.

```bash
./t-pgsql dump --from <connection> [options]
```

**Examples:**

```bash
# Simple dump
./t-pgsql dump --from "postgres@localhost/mydb" --password-file .secrets/db.pass

# Dump from remote server
./t-pgsql dump \
  --from "ssh://dbadmin@192.0.2.10/postgres@localhost/appdb" \
  --from-password-file .secrets/from.pass \
  --output ./dumps

# Exclude specific tables
./t-pgsql dump \
  --from "postgres@localhost/mydb" \
  --password-file .secrets/db.pass \
  --exclude-table "logs,sessions,temp_data"

# Include only specific tables
./t-pgsql dump \
  --from "postgres@localhost/mydb" \
  --password-file .secrets/db.pass \
  --only-table "users,orders,products"

# Exclude data only (keep structure)
./t-pgsql dump \
  --from "postgres@localhost/mydb" \
  --password-file .secrets/db.pass \
  --exclude-data "logs,audit_trail"

# Clean old dumps on source
./t-pgsql dump \
  --from "ssh://user@server/postgres@localhost/prod" \
  --from-password-file .secrets/prod.pass \
  --from-keep 3  # Keep last 3 dumps

# Slow uplink? Compress on the source host, then transfer the small file
./t-pgsql dump \
  --from "ssh://user@server/postgres@localhost/prod" \
  --from-password-file .secrets/prod.pass \
  --compress zstd \
  --compress-where source  # 20 GB raw dump can shrink to ~1 GB before the copy

# Custom dump name
./t-pgsql dump \
  --from "postgres@localhost/mydb" \
  --password-file .secrets/db.pass \
  --dump-name myapp-backup  # Creates: myapp-backup_YYYYMMDD_HHMMSS.dump
```

**Output:** `<script dir>/../data/dumps/database_YYYYMMDD_HHMMSS.tar.gz` (default output directory; override with `--output`)

The tar archive contains:
- `database_YYYYMMDD_HHMMSS.dump` - PostgreSQL dump file (or custom name)
- `metadata.yaml` - Operation information

With `--compress zstd|xz|bzip2` the dump is kept as a standalone `database_YYYYMMDD_HHMMSS.dump.zst|xz|bz2` file and its metadata is written next to it as a `.meta` sidecar (disable with `--no-meta`).

---

### restore

Restores a dump file to a database.

```bash
./t-pgsql restore --to <connection> [--file <file>] [options]
```

**Examples:**

```bash
# Restore latest dump (auto-find)
./t-pgsql restore --to "postgres@localhost/mydb" --to-password-file .secrets/local.pass

# Restore specific file
./t-pgsql restore \
  --file ./dumps/mydb_20250130.tar.gz \
  --to "postgres@localhost/mydb_copy" \
  --to-password-file .secrets/local.pass

# Replace an existing target database (restores into a temporary database first, swapped in only on success)
./t-pgsql restore \
  --file ./dumps/prod_backup.tar.gz \
  --to "postgres@localhost/test_db" \
  --to-password-file .secrets/local.pass \
  --force
```

> **Note:** If `--file` is not specified, automatically finds the newest dump file (`.tar.gz`, `.dump`, `.dump.zst`, `.dump.xz` or `.dump.bz2`) in the `--output` directory.

---

### clone

Performs dump + restore in a single command.

```bash
./t-pgsql clone --from <source> --to <target> [options]
```

**Examples:**

```bash
# Clone from remote to local
./t-pgsql clone \
  --from "ssh://dbadmin@192.0.2.10/postgres@localhost/appdb" \
  --to "dbadmin@localhost/test123" \
  --from-password-file .secrets/from.pass \
  --to-password-file .secrets/to.pass \
  --force

# Push from local to remote
./t-pgsql clone \
  --from "postgres@localhost/dev" \
  --to "ssh://user@server/postgres@localhost/staging" \
  --from-password-file .secrets/local.pass \
  --to-password-file .secrets/remote.pass

# Clone to multiple targets
./t-pgsql clone \
  --from "ssh://user@prod/postgres@localhost/app" \
  --to "postgres@localhost/dev1" \
  --to "postgres@localhost/dev2" \
  --to "postgres@localhost/test" \
  --from-password-file .secrets/prod.pass \
  --to-password-file .secrets/local.pass \
  --force

# Streaming clone (no temp files, direct pipe)
./t-pgsql clone \
  --from "ssh://user@prod/postgres@localhost/app" \
  --to "postgres@localhost/dev" \
  --from-password-file .secrets/prod.pass \
  --to-password-file .secrets/local.pass \
  --stream \
  --force

# Streaming with custom buffer size
./t-pgsql clone \
  --from "postgres@localhost/prod" \
  --to "postgres@localhost/dev" \
  --stream \
  --stream-buffer 128 \
  --force
```

---

### fetch

Downloads an existing dump file from remote (without creating a new dump).

```bash
./t-pgsql fetch --from <connection> --from-file [pattern] [options]
```

**Examples:**

```bash
# Download latest dump
./t-pgsql fetch \
  --from "ssh://user@server/postgres@localhost/mydb" \
  --from-file \
  --output ./dumps

# Download with specific pattern
./t-pgsql fetch \
  --from "ssh://user@server/postgres@localhost/mydb" \
  --from-file "mydb_20250130*.dump" \
  --output ./dumps
```

---

### list

Lists dump files.

```bash
./t-pgsql list [--output <directory>]
```

**Example output:**

```
Dumps in: /opt/t-pgsql/data/dumps

FILE                                      SIZE DATE
---------------------------------------------------------------------------
appdb_20251230_225325.tar.gz     39MiB 2025-12-30 22:54
mydb_20251229_143022.tar.gz              15MiB 2025-12-29 14:30
```

---

### meta

Displays metadata information for a dump (the newest one in `--output` if `--file` is omitted).

```bash
./t-pgsql meta [--file <archive>]
```

**Example output:**

```yaml
timing:
  started_at: "2025-12-30 22:53:25"
  finished_at: "2025-12-30 22:54:39"
  elapsed: "1m 14s"
  elapsed_seconds: 74

source:
  type: ssh
  host: 192.0.2.10
  port: 5432
  database: appdb
  user: postgres

file:
  name: appdb_20251230_225325.dump
  size: "41M"
  compression: gzip
  compress_level: 6

operation:
  command: dump
  status: success
  exit_code: 0

environment:
  script_version: "3.12.1"
  executed_by: dbadmin
  executed_on: macbookair
  working_dir: /opt/t-pgsql/t-pgsql
```

---

### clean

Cleans old dump files for one database or dump name. A target is required (a positional database name, `--from <connection>` or `--dump-name`), together with `--keep <N>` or `--retention`. The newest dump is always kept; add `--dry-run` to preview.

```bash
./t-pgsql clean <db> [--output <directory>] --keep <N>
./t-pgsql clean --from <connection> --keep <N>
./t-pgsql clean --dump-name <name> --retention
```

---

### doctor

Runs local, read-only health checks and prints `✓ / ! / ✗` findings: required and optional tools, the output directory and free disk space, how fresh each database's newest dump is, whether the newest archives are readable, and the jobs file. Add `--from`/`--to` to also test connectivity. Exits non-zero if it finds a problem — handy in CI or a cron pre-flight.

```bash
./t-pgsql doctor
./t-pgsql doctor --from "ssh://user@host/postgres@localhost/appdb"
./t-pgsql doctor --output /backups --yaml daily.yaml --yaml weekly.yaml
```

A database whose newest dump is 2 days old or older gets a warning. A job that runs less often can set its own limit with `max_age` in the jobs file:

```yaml
jobs:
  weekly-full:
    command: dump
    dump_name: appdb-full
    max_age: 8d          # weekly job: warn only after 8 days
```

The limit applies to dumps in the directory `doctor` checks (`--output`). If several jobs write the same dump name, the strictest `max_age` wins. `--yaml` can be given more than once for `doctor`; every file is read.

---

### status

Shows the last run of each job from the run history that `dump`, `clone`, `restore`, `upgrade` and `fetch` write. Read-only: it creates nothing. Needs bash 4+ (on an older bash it prints a message and exits `2`). See [Run history and `status`](#run-history-and-status).

```bash
./t-pgsql status --yaml jobs.yaml                       # table: one row per job
./t-pgsql status --name nightly --limit 10              # last 10 runs of one name
./t-pgsql status --yaml jobs.yaml --max-age 26h --json  # exit 3 if a job has no fresh success
```

---

### explain

Explains what a command is for and when to use it, with key options and examples — a built-in, offline reference.

```bash
./t-pgsql explain                 # list all topics
./t-pgsql explain clone           # focused help for a command
./t-pgsql explain masking         # also: stream, retention, doctor, status, ping, lock, ...
```

---

### jobs

Lists saved batch jobs.

```bash
./t-pgsql jobs
```

---

## Batch System

Save repetitive operations and run them with a single command.

### Saving a Job

Save any command with `--save <name>`:

```bash
./t-pgsql clone \
  --from "ssh://dbadmin@192.0.2.10/postgres@localhost/appdb" \
  --to "dbadmin@localhost/test123" \
  --from-password-file .secrets/from.pass \
  --to-password-file .secrets/to.pass \
  --force \
  --save nightly-sync
```

### Running Jobs

```bash
# Run a single job
./t-pgsql batch nightly-sync

# Run all jobs sequentially
./t-pgsql batch all

# Use different YAML file
./t-pgsql batch all --yaml sync-30     # bare name -> <script-dir>/sync-30.yaml
./t-pgsql batch all --yaml /path/to/custom.yaml   # path or *.yaml -> used as-is

# Run jobs in parallel (3 concurrent jobs)
./t-pgsql batch all --parallel 3

# Parallel with error handling
./t-pgsql batch all --parallel 4 --continue-on-error

# Run only specific jobs
./t-pgsql batch all --only-jobs "job1,job2,job3"

# Exclude specific jobs
./t-pgsql batch all --exclude-jobs "slow_job,optional_job"

# Send summary notification after batch
./t-pgsql batch all --notify telegram:TOKEN:CHAT --notify-summary

# Combined: parallel with filtering and notifications
./t-pgsql batch all \
  --yaml sync-myproductions \
  --parallel 3 \
  --exclude-jobs "slow_backup" \
  --continue-on-error \
  --notify-summary
```

### Listing Jobs

```bash
# List jobs from default jobs.yaml
./t-pgsql jobs
./t-pgsql jobs list

# List jobs from custom YAML file
./t-pgsql jobs list --yaml sync-30                 # -> <script-dir>/sync-30.yaml
./t-pgsql jobs list --yaml /path/to/custom.yaml

# Show specific job details
./t-pgsql jobs show nightly-sync
./t-pgsql jobs show nightly-sync --yaml sync-30

# Remove a job
./t-pgsql jobs remove old_job
./t-pgsql jobs remove old_job --yaml sync-30

# Output:
# Available jobs:
# ===============
#   - nightly-sync
#   - appdb_sync
#   - daily_backup
```

---

### bot

Runs a long-lived Telegram bot that lets you trigger and monitor backups from a chat. It long-polls Telegram (`getUpdates`) and only acts on the **configured chat** (fail-closed — with no chat configured it ignores every command).

```bash
# Token from --token, or defaults.notify.telegram in the YAML, or $TELEGRAM_BOT_TOKEN
./t-pgsql bot --yaml sync-30 --token "123456:ABC..." --cooldown 1h
```

**Chat commands:**

| Command | Action |
|---------|--------|
| `/help` | Show available commands |
| `/list` | List YAML files in the script directory |
| `/list <yaml>` | List the jobs defined in a YAML |
| `/backup <yaml> <job>` | Start a backup job in the background and report the result |

Failure notifications include an inline **"Re-run Backup"** button. `--cooldown` (default `1h`, format `<N>[h|m|d]`) throttles how often the same job can be re-triggered by the button or `/backup`. The chat id and (optional) forum thread are read from the YAML's `defaults.notify.telegram` or `TELEGRAM_CHAT_ID` / `TELEGRAM_THREAD_ID`.

> Run it under a process manager (systemd, `docker compose`, `tmux`) — see the [Docker](#docker) section for a compose service.

---

### jobs.yaml Format

t-pgsql supports three job formats: profile-based, connection string, and legacy args.

#### Profile-Based Format (Recommended)

Define reusable connection profiles and defaults to reduce repetition:

```yaml
# Profiles - reusable connection configurations
profiles:
  production:
    type: ssh
    ssh_user: deploy
    ssh_host: prod.example.com
    db_user: postgres
    db_host: localhost
    db_port: 5432
    password_file: ~/.secrets/prod.pass

  local:
    type: local
    db_user: postgres
    db_host: localhost
    password_file: ~/.secrets/local.pass

# Defaults - inherited by all jobs
defaults:
  output: ~/data/dumps
  from_keep: 1
  skip_if_recent: 24h
  force: true
  compress: gzip
  compress_level: 6
  stream_buffer: 256
  exclude_data: "audit.*,public.sessionlog"
  parallel: 4
  continue_on_error: true
  notify:
    telegram:
      chat_id: "-123456789"
      token: "BOT_TOKEN"
      message_thread_id: 12345  # Optional: for forum topics

# Jobs using profiles (inherit defaults)
jobs:
  prod-to-local:
    command: clone
    dump_name: myapp-backup  # Custom dump name (optional)
    from:
      profile: production
      database: myapp
    to:
      profile: local
      database: myapp_dev
    # force, output, exclude_data etc. inherited from defaults
```

#### Connection String Format

Use direct connection strings for simpler jobs:

```yaml
jobs:
  quick-backup:
    command: dump
    from: ssh://user@server/postgres@localhost/mydb
    from_password_file: ~/.secrets/prod.pass
    output: ./dumps
    keep: 7
```

#### Legacy Args Format (Backward Compatible)

Old format still works for backward compatibility:

```yaml
jobs:
  legacy_job:
    command: clone
    args: --from 'ssh://user@server/postgres@localhost/db' --to 'postgres@localhost/db' --force
```

#### Job Options

| Option | Description |
|--------|-------------|
| `force` | Overwrite an existing database (restore into a temporary database, swapped in only on success) |
| `verbose` | Show detailed output |
| `from_keep` | Number of dumps to keep on source |
| `min_size_ratio` | Shrink guard percent (0-100, default 50, 0 disables) |
| `keep` | Number of local dumps to keep |
| `dump_name` | Custom dump filename (without timestamp) |
| `skip_if_recent` | Skip if dump exists within timeframe (e.g., `24h`, `1d`, `today`) |
| `max_age` | Age at which `doctor` warns about the newest dump of this job (e.g. `26h`, `8d`; a bare number is seconds, `0` = no age check, default 2 days) |
| `output` | Output directory for dumps |
| `exclude_table` | Tables to exclude completely |
| `exclude_data` | Tables to exclude data only (supports `schema.*` wildcard) |
| `exclude_schema` | Schemas to exclude |
| `ping` | Heartbeat monitor URL: start `<url>/start`, success `<url>`, failure `<url>/fail` |
| `ping_start` | Explicit heartbeat start URL (wins over `<ping>/start`) |
| `ping_fail` | Explicit heartbeat failure URL (wins over `<ping>/fail`) |
| `lock_wait` | Seconds to wait for a held run lock before skipping (default `0`) |
| `no_lock` | `true` takes no run lock |

`max_age`, `ping`, `ping_start`, `ping_fail`, `lock_wait` and `no_lock` may also be set under `defaults:`; a job value wins. `batch` itself takes no `--ping*` options (they are rejected with exit `1`); each job pings on its own run.

---

## Advanced Features

### GFS Retention (Grandfather-Father-Son)

Automated backup rotation policy that keeps daily, weekly, monthly, and yearly backups:

```bash
# Enable GFS retention with defaults (7 daily, 4 weekly, 12 monthly, 3 yearly)
./t-pgsql dump \
  --from "postgres@localhost/prod" \
  --password-file .secrets/db.pass \
  --retention

# Custom retention periods
./t-pgsql dump \
  --from "postgres@localhost/prod" \
  --password-file .secrets/db.pass \
  --retention \
  --retention-daily 14 \
  --retention-weekly 8 \
  --retention-monthly 24 \
  --retention-yearly 5

# In jobs.yaml
jobs:
  daily-backup:
    command: dump
    from: postgres@localhost/prod
    from_password_file: .secrets/prod.pass
    output: /backups
    retention: true
    retention_daily: 7
    retention_weekly: 4
```

### Shrink guard

A backup that suddenly comes out much smaller than the last one is usually broken
(empty schema, wrong database, truncated output), and rotating it in would replace the
last good copy. `--min-size-ratio <percent>` (0-100, default `50`, `0` disables) compares
the size of the new dump, after compression, with the newest previous dump of the same
name in the output directory (`prod` and `prod_v2` are separate). It also works as
`min_size_ratio` in a jobs.yaml job or a `--config` file. A new dump passes when
`new_size * 100 >= previous_size * percent`; the first dump of a name always passes.

When the check fails:

- the new dump is kept as `<name>.suspect` (never deleted; no keep, retention, restore,
  list or fetch pattern matches it);
- no older dump is rotated, archived or deleted, locally or on the SSH source
  (`--from-keep`), and no metadata is written;
- the command exits non-zero and a failure notification with both sizes is sent.

```text
[ERROR] Shrink guard: the new dump is much smaller than the previous one
[ERROR]   new:      /backups/prod_20260301_020000.dump (1.2 MB, 1258291 bytes)
[ERROR]   previous: /backups/prod_20260228_020000.dump (48.0 MB, 50331648 bytes)
[ERROR]   ratio 2% is below the --min-size-ratio threshold of 50%
[ERROR]   If the shrink is expected, run once with --min-size-ratio 0; the next dump then becomes the baseline
```

If the shrink is expected (data purge, a different `--compress`, an `--exclude-data`
change), run once with `--min-size-ratio 0`; the next dump is then the baseline. Sizes
are compared as stored, so switching `--compress` can trigger the guard once. `clone`
uses the same dump step and is guarded too. `t-pgsql doctor` prints the active ratio,
warns when the newest dump is below the threshold and reports `.suspect` files.

### Heartbeat ping (dead-man's switch)

A failure notification only helps when the run actually started. If the host is down, cron never fires or the job hangs, nobody is told. A heartbeat monitor (healthchecks.io, Uptime Kuma push monitors, ...) inverts this: it alerts when the expected ping does **not** arrive.

`dump`, `clone`, `restore`, `upgrade` and `fetch` send an HTTP POST to the monitor: `<url>/start` when work begins (after validation and after the lock was taken), then exactly one of `<url>` (exit `0`) or `<url>/fail` (any other exit, including Ctrl-C and SIGTERM). The final ping is sent after the lock is released.

```bash
# healthchecks.io style: one base URL, /start and /fail are derived
./t-pgsql dump --from "postgres@localhost/app" --output /backups \
  --ping https://hc.example.com/ping/UUID

# Uptime Kuma push monitor: explicit URLs
./t-pgsql dump --from "postgres@localhost/app" \
  --ping 'https://kuma.example.com/api/push/TOKEN?status=up' \
  --ping-fail 'https://kuma.example.com/api/push/TOKEN?status=down'
```

```yaml
# jobs.yaml - each job pings on its own run
defaults:
  ping_fail: https://hc.example.com/ping/UUID/fail
jobs:
  nightly:
    command: dump
    from: postgres@db.example.com/app
    ping: https://hc.example.com/ping/UUID
```

- `/start` and `/fail` are inserted before a `?query` or `#fragment`. `--ping-start` / `--ping-fail` give explicit URLs and win over the derived ones. Without `--ping`, only the start and failure pings are sent (nothing on success).
- Only `http://` and `https://` URLs; anything else is a startup error (exit `1`). `batch` does not accept `--ping*`: put `ping:` on the job instead.
- Never sent with `--dry-run`, and **never for a run skipped by the lock (exit `75`)** — a job that is skipped for days shows up as "no ping" on the monitor, which is intended. A `--skip-if-recent` skip (exit `0`) is a healthy state: it sends start and success, and the success body gets an extra line `skipped (recent dump)` so the run is recognisable in the monitor history.
- A ping that cannot be delivered only prints a warning; it never changes the exit status. Each ping is a `curl` POST with a 10 s limit and two retries, so an unresponsive monitor can delay a run by up to about 30 s per ping. The URL goes to `curl` on stdin, never on the command line, and is shown as `https://host/***` in logs and `jobs show`.
- `-q/--quiet` does not disable pings; `T_PGSQL_PING_DISABLE=1` does. A SIGKILL or power loss cannot send a failure ping: the monitor's own "no ping" alert covers it.

### Run history and `status`

Every `dump`, `clone`, `restore`, `upgrade` and `fetch` run (not `--dry-run`) appends one line to `history.tsv` in the state directory (`${XDG_STATE_HOME:-$HOME/.local/state}/t-pgsql`, or `T_PGSQL_STATE_DIR`; mode `0700`, file `0600`): time, command, name, result (`ok`, `failed`, `suspect`, `skipped`, `locked`), exit code, duration, size and a short message. Error messages are one line, at most 200 bytes, with passwords, URLs and `user@host` words removed. The file is cut to the newest 1000 lines once it passes 2000. A SIGKILL, power loss or OOM kill leaves no line. A run under another `HOME` (for example through `sudo`) has its own state directory.

```bash
./t-pgsql status --yaml jobs.yaml              # one row per job
./t-pgsql status --name nightly --limit 5      # last 5 runs, newest first
./t-pgsql status --yaml jobs.yaml --json       # machine-readable
```

The table columns are `NAME LAST RUN RESULT DURATION SIZE DUMPS KEPT NOTE`. `--yaml FILE` lists exactly the jobs of that file (a job that never ran shows `never`); without it the names come from the history and from the dump files in `--output`. With nothing recorded it prints `No runs recorded yet.` (`[]` with `--json`) and exits `0`.

**Stale-backup check for cron.** `--max-age DURATION` turns `status` into a check (integer plus optional `s`/`m`/`h`/`d`; a bare number is seconds): exit `3` when a listed name has no fresh successful run, has never run, or nothing is listed. Only `ok` and `skipped` (from `--skip-if-recent`) count as fresh; `failed`, `suspect` and `locked` runs do not, so a stuck holder cannot hide a backup that never completed.

```bash
# crontab: alert at 08:00 if any job in jobs.yaml has no good run in the last 26 hours
0 8 * * * /path/to/t-pgsql status --yaml /path/to/jobs.yaml --max-age 26h --json >/dev/null || /path/to/alert.sh
```

`status` is read-only and creates nothing. Exit codes: `0` report printed, `2` usage error (also an unknown option or stray argument, and a bash older than 4, which prints `status needs bash 4 or newer`), `3` stale (only with `--max-age`).

### Run lock

Two overlapping runs (a slow dump still going when cron fires again, a manual run next to the nightly job) can corrupt rotation or fill the disk. `dump`, `fetch`, `restore`, `clone` and `upgrade` therefore take a lock first:

- `dump` and `fetch` lock the output directory plus the dump name; `restore`, `clone` and `upgrade` lock every `--to` database (a non-streaming clone or upgrade also locks the dump name it writes). Not taken with `--dry-run`, and not by `batch` itself, `list`, `meta`, `clean`, `doctor` or `bot`.
- If the lock is held, the run prints `Skipping: another run is already working on ...` and exits **`75`** (EX_TEMPFAIL). That is not a failure: no failure notification, no heartbeat ping, and the history records `locked`. A cron wrapper should treat `75` as success or retry later.
- `--lock-wait N` waits up to N seconds (polling every second) before skipping; default `0`. `--no-lock` takes no lock.
- Stale locks are taken over automatically: the owner process is gone, its process id was reused, or the lock is older than `T_PGSQL_LOCK_MAX_AGE` seconds (default `86400`). A lock written by another host is taken over only after that maximum age. After a SIGKILL the lock directory stays and the next run takes it over; the killed run's child (for example `pg_dump`) may still be running.
- The lock is released on every exit path (success, failure, Ctrl-C, SIGTERM) and held for the whole run, including retention. If the state directory cannot be used, t-pgsql warns `Run lock disabled ... continuing without a lock` and carries on.
- In `batch`, a job that exits `75` is reported as `Skipped (locked): <job>`; it does not stop the batch and does not change its exit status. When every job was skipped the summary says `All N of M jobs were skipped (locked ...); nothing ran` and `--notify-summary` sends a warning (`Batch skipped: all M jobs were skipped (locked)`), never a success notification. `batch --lock-wait N` and `batch --no-lock` are forwarded to every job. Parallel jobs with different targets run together; two with the same target run one after the other.

```bash
./t-pgsql dump --from "postgres@localhost/app" --output /backups --lock-wait 120
```

### Data Masking

Anonymize sensitive data after restore for development/testing environments. Masking runs **after** the restore (so it is not supported with `--stream`). It is fail-safe: if `--mask` matched **nothing** — or any masking statement errors — the operation **fails** rather than reporting an unmasked copy as success.

- `--mask-tables` auto-masks a fixed set of known-sensitive columns (`email`, `phone`, `password`, `password_hash`, `address`, `ssn`, `credit_card`) — but only the columns that actually **exist** in each named updatable base table. A bare table name matching several schemas masks the table in each schema (schema-qualified). Identifiers are always quoted, so reserved-word / mixed-case table names work.
- `--mask-rules` applies your own SQL expressions from a JSON file (see below).

```bash
# Auto-mask common fields in specified tables
./t-pgsql clone \
  --from "ssh://user@prod/postgres@localhost/app" \
  --to "postgres@localhost/dev" \
  --mask \
  --mask-tables "users,customers,orders" \
  --force

# Use custom masking rules file
./t-pgsql clone \
  --from "postgres@localhost/prod" \
  --to "postgres@localhost/dev" \
  --mask \
  --mask-rules mask-rules.json \
  --force
```

**mask-rules.json format:**

```json
{
  "users.email": "CONCAT(LEFT(email, 2), '***@example.com')",
  "users.phone": "'555-***-****'",
  "users.name": "CONCAT('User_', id)",
  "customers.address": "'[REDACTED]'",
  "orders.notes": "NULL"
}
```

**Auto-masked fields** (when using `--mask-tables`):
- `email` → `ab***@***.com`
- `phone` → `***-***-****`
- `password` / `password_hash` → `********` / `MASKED`
- `address` → `[MASKED]`
- `ssn` → `***-**-****`
- `credit_card` → `****-****-****-****`

### Health Checks

Verify database connections before operations:

```bash
# Enable health check (verify connection before operation)
./t-pgsql clone \
  --from "ssh://user@prod/postgres@localhost/app" \
  --to "postgres@localhost/dev" \
  --health-check \
  --force

# Abort if health check fails
./t-pgsql clone \
  --from "ssh://user@prod/postgres@localhost/app" \
  --to "postgres@localhost/dev" \
  --health-check \
  --health-check-fail \
  --force

# Disable health checks
./t-pgsql clone \
  --from "postgres@localhost/prod" \
  --to "postgres@localhost/dev" \
  --no-health-check \
  --force
```

### Streaming Mode

Direct pipe transfer without creating temporary files (faster, less disk space):

```bash
# Stream clone (pg_dump | pg_restore)
./t-pgsql clone \
  --from "ssh://user@prod/postgres@localhost/app" \
  --to "postgres@localhost/dev" \
  --stream \
  --force

# With custom buffer size (requires pv installed)
./t-pgsql clone \
  --from "postgres@localhost/prod" \
  --to "postgres@localhost/dev" \
  --stream \
  --stream-buffer 256 \
  --force
```

> **Note:** Streaming mode doesn't create local dump files. Use regular clone if you need to keep backups.

---

## Password Management

Passwords should not appear in bash history. There are 3 methods:

### 1. Password File (Recommended)

#### Setting Up .secrets Directory

```bash
# Create .secrets directory
mkdir -p .secrets
chmod 700 .secrets

# Add to .gitignore (IMPORTANT!)
echo ".secrets/" >> .gitignore
```

#### Creating Password Files

```bash
# IMPORTANT: Use -n flag to avoid newline at end of file
echo -n "your_password_here" > .secrets/db.pass

# Set secure permissions (read/write only for owner)
chmod 600 .secrets/db.pass

# Verify no newline exists
cat .secrets/db.pass | xxd | tail -1
# Should NOT end with '0a' (newline character)
```

#### Recommended .secrets Structure

```
.secrets/
├── from.pass      # Source database password
├── to.pass        # Target database password
├── prod.pass      # Production database password
├── dev.pass       # Development database password
└── ssh.key        # SSH private key (optional)
```

#### Password File Format

| Requirement | Description |
|-------------|-------------|
| **No newline** | Use `echo -n` to avoid trailing newline |
| **Plain text** | Just the password, nothing else |
| **UTF-8** | Use UTF-8 encoding |
| **Permissions** | `chmod 600` (owner read/write only) |

#### Usage Examples

```bash
# Single password file for both connections
./t-pgsql dump --from "postgres@localhost/mydb" --password-file .secrets/db.pass

# Separate password files for source and target
./t-pgsql clone \
  --from "ssh://user@server/postgres@localhost/prod" \
  --to "postgres@localhost/dev" \
  --from-password-file .secrets/prod.pass \
  --to-password-file .secrets/dev.pass
```

### 2. Environment Variable

```bash
# Single password for both connections
export T_PGSQL_PASSWORD="supersecret"
./t-pgsql dump --from "postgres@localhost/mydb"

# Separate passwords for source and target
export T_PGSQL_FROM_PASSWORD="prod_pass"
export T_PGSQL_TO_PASSWORD="local_pass"
./t-pgsql clone --from "..." --to "..."

# Using in scripts (password not visible in ps)
T_PGSQL_PASSWORD="secret" ./t-pgsql dump --from "postgres@localhost/mydb"
```

| Environment Variable | Description |
|---------------------|-------------|
| `T_PGSQL_PASSWORD` | Password for both connections |
| `T_PGSQL_FROM_PASSWORD` | Source connection password |
| `T_PGSQL_TO_PASSWORD` | Target connection password |

### 3. Interactive Prompt

If no password is specified, prompts securely from terminal:

```bash
./t-pgsql dump --from "postgres@localhost/mydb"
# FROM password: ********  (input is hidden)
```

> **Note:** Interactive prompt only works in terminal (TTY). For scripts and cron jobs, use password files or environment variables.

### Password Priority Order

When multiple password sources are available, t-pgsql uses this priority:

1. **Direct parameter** (`--password`, `--from-password`, `--to-password`)
2. **Environment variable** (`T_PGSQL_PASSWORD`, etc.)
3. **Password file** (`--password-file`, etc.)
4. **Interactive prompt** (if TTY available)

### Security Best Practices

| Practice | Description |
|----------|-------------|
| Use `.gitignore` | Never commit password files to git |
| Use `chmod 600` | Restrict file access to owner only |
| Use `chmod 700` | Restrict directory access to owner only |
| Avoid `--password` | Don't use direct password in command line |
| Use separate files | Use different files for prod/dev environments |
| Rotate passwords | Regularly update password files |

---

## Config File (`--config`)

`--config <file>` loads **per-run defaults** for a single command (distinct from the jobs YAML set via `--yaml`). It is a simple `key: value` file; **CLI flags and environment variables always win** over the file.

```yaml
# db.conf — loaded with:  t-pgsql dump --config db.conf
from: "ssh://user@prod/postgres@localhost/app"
to: "postgres@localhost/dev"
from_password_file: ~/.secrets/prod.pass    # ~ expands for PATH keys only
output: ~/backups
keep: 7
compress: zstd
exclude_table: "logs,sessions"
notify: "telegram:TOKEN:CHAT"               # repeatable
verbose: true
```

Supported keys mirror the flags: `from`, `to`, `password`/`from_password`/`to_password`, `password_file`/`from_password_file`/`to_password_file`, `output`, `keep`, `from_keep`, `min_size_ratio`, `from_stale`, `from_staging_dir`/`to_staging_dir`, `archive_output`, `archive_keep`, `compress`, `compress_where`, `bwlimit`, `retries`, `exclude_table`/`exclude_data`/`exclude_schema`, `only_table`/`only_schema`, `notify` (repeatable), `ping`, `ping_start`, `ping_fail`, `lock_wait`, and booleans `verbose`/`force`/`sudo`/`no_lock`. Dashes work in place of underscores (e.g. `from-keep`). `~` is expanded only for path-type keys — never for passwords or connection strings.

---

## Complete Parameter Reference

### Connection Parameters

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `--from <conn>` | Source database connection string | - | Yes (dump/clone) | `postgres@localhost/mydb` |
| `--to <conn>` | Target database connection string (repeatable for multiple targets) | - | Yes (restore/clone) | `ssh://user@host/db` |

**Connection String Formats:**
- Local: `[user@]host[:port]/database`
- SSH: `ssh://[ssh_user@]ssh_host[:ssh_port]/[db_user@]db_host[:db_port]/database`

### Password Parameters

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `--password <pass>` | Password for both source and target | - | No | `mysecret` |
| `--from-password <pass>` | Password for source connection only | - | No | `srcpass` |
| `--to-password <pass>` | Password for target connection only | - | No | `dstpass` |
| `--password-file <file>` | Read password from file (both connections) | - | No | `.secrets/db.pass` |
| `--from-password-file <file>` | Read source password from file | - | No | `.secrets/from.pass` |
| `--to-password-file <file>` | Read target password from file. Repeatable — matched to each `--to` by position, or given once to apply to all targets. | - | No | `.secrets/to.pass` |
| `--config <file>` | Per-run defaults file (see [Config File](#config-file---config)) | - | No | `db.conf` |

**Environment Variables:**
- `T_PGSQL_PASSWORD` - Password for both connections
- `T_PGSQL_FROM_PASSWORD` - Source password
- `T_PGSQL_TO_PASSWORD` - Target password

### Filtering Parameters

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `--exclude-table <tables>` | Comma-separated tables to exclude | - | No | `logs,sessions,temp` |
| `--exclude-schema <schemas>` | Comma-separated schemas to exclude | - | No | `audit,temp` |
| `--exclude-data <tables>` | Exclude data but keep structure (supports `schema.*` wildcard) | - | No | `audit.*,logs` |
| `--only-table <tables>` | Include only these tables | - | No | `users,orders` |
| `--only-schema <schemas>` | Include only these schemas | - | No | `public,app` |

### Compression Parameters

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `--compress <type>` | Compression algorithm | `gzip` | No | `zstd`, `xz`, `bzip2`, `none` |
| `--compress-level <1-9>` | Compression level | `6` | No | `9` |
| `--pg-compress-level <0-9>` | pg_dump internal compression | `6` | No | `0` (no compression) |
| `--compress-where <where>` | For SSH dumps: run zstd/xz/bzip2 on the `source` host before the copy, or on the `target` after it. `source` moves a much smaller file over slow uplinks; falls back to `target` if the tool is missing on the source | `target` | No | `source` |

### Storage Parameters

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `--output <dir>` | Output directory for dumps | `<script dir>/../data/dumps` | No | `/backups/daily` |
| `--keep <N>` | Number of local dumps to keep | `-1` (all) | No | `7`, `0` (delete), `-1` (all) |
| `--archive-output <dir>` | When a dump ages out of `--keep`, move it here instead of deleting (a second, e.g. cheaper/less redundant, tier) | - | No | `/backups/archive` |
| `--archive-keep <N>` | Number of dumps to keep in `--archive-output` | `-1` (all) | No | `23`, `0` (delete immediately), `-1` (all) |
| `--from-keep <N>` | Number of dumps to keep on source | `1` | No | `3`, `0` (delete), `-1` (all) |
| `--min-size-ratio <percent>` | Shrink guard: fail when the new dump is smaller than this percent of the previous dump of the same name; see [Shrink guard](#shrink-guard) | `50` | No | `0` (off), `30`, `100` |
| `--from-stale <time>` | With `--from-keep 0`: purge this job's leftover dumps older than `<time>` from the source staging dir before dumping (failed runs never reach the normal cleanup) | `72h` | No | `48h`, `2d`, `0` (off) |
| `--from-staging-dir <dir>` | Directory on an SSH source where the dump is written before the transfer (`dump`, `fetch`); must be a real directory owned by the ssh user. Use a disk path when `/tmp` is a tmpfs smaller than the raw dump | `/tmp/t-pgsql` | No | `/var/tmp/t-pgsql` |
| `--to-staging-dir <dir>` | Same for an SSH restore target | `/tmp/t-pgsql` | No | `/var/tmp/t-pgsql` |
| `--dump-name <name>` | Custom dump filename (without timestamp) | Database name | No | `myapp-backup` |
| `--skip-if-recent <time>` | Skip if dump exists within timeframe | - | No | `24h`, `12h`, `1d`, `today` |
| `--file <path>` | Specific dump file for restore | - | No | `./dumps/backup.tar.gz` |
| `--from-file [pattern]` | Fetch existing dump (no value = latest) | - | No | `mydb_*.dump` |

### Retention Parameters (GFS - Grandfather-Father-Son)

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `--retention` | Enable GFS retention policy | `false` | No | - |
| `--retention-daily <N>` | Daily backups to keep | `7` | No | `14` |
| `--retention-weekly <N>` | Weekly backups to keep | `4` | No | `8` |
| `--retention-monthly <N>` | Monthly backups to keep | `12` | No | `24` |
| `--retention-yearly <N>` | Yearly backups to keep | `3` | No | `5` |

### Health Check Parameters

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `--health-check` | Check database before operation | `true` | No | - |
| `--health-check-after` | Check database after operation | `false` | No | - |
| `--no-health-check` | Disable all health checks | `false` | No | - |
| `--health-check-fail` | Abort on health check failure | `false` | No | - |

### Notification Parameters

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `--notify <channel>` | Notification channel (repeatable) | - | No | `telegram:TOKEN:CHAT` |
| `--notify-on-error` | Only notify on errors | `false` | No | - |
| `--notify-summary` | Send summary after batch | `false` | No | - |

**Supported Channels:** `telegram`, `slack:URL`, `webhook:URL`, `email:ADDRESS`

### Data Masking Parameters

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `--mask` | Enable data masking | `false` | No | - |
| `--mask-rules <file>` | JSON file with masking rules | - | No | `mask-rules.json` |
| `--mask-tables <tables>` | Tables to apply masking | - | No | `users,customers` |

### Streaming Parameters

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `--stream` | Stream mode (no temp files); pipes `pg_dump \| pg_restore` directly | `false` | No | - |
| `--stream-buffer <MB>` | In-flight buffer size in megabytes (`pv`) | `64` | No | `128` |

> **Security note:** Unlike every other path, `--stream` carries the remote `pg_restore` command (with its `.pgpass` preamble) in the ssh argv, so the credential is briefly visible to `ps` on the remote host for the duration of the stream. Use `--sudo` (peer auth) or the non-stream clone if that matters. `--mask` is not supported with `--stream` (masking runs after a full restore).

### Transfer & Reliability Parameters

Apply to SSH/scp transfers (and the `--stream` pipe when `pv` is installed).

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `--bwlimit <rate>` | Throttle transfer bandwidth. `10m` = 10 MB/s, `500k` = 500 KB/s, bare number = KB/s. scp uses its `-l`; streaming uses `pv -L` (requires `pv`). | unlimited | No | `10m` |
| `--retries <N>` | Extra retry attempts for a failed scp transfer (exponential-ish backoff) | `0` | No | `3` |

### Heartbeat Ping Parameters

Sent by `dump`, `clone`, `restore`, `upgrade` and `fetch` (see [Heartbeat ping](#heartbeat-ping-dead-mans-switch)).

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `--ping <url>` | Monitor base URL (`http://` or `https://`): `<url>/start` at the start, `<url>` on success, `<url>/fail` on failure. Config/jobs key `ping` | - | No | `https://hc.example.com/ping/UUID` |
| `--ping-start <url>` | Explicit start URL (wins over `<url>/start`). Key `ping_start` | - | No | `https://hc.example.com/ping/UUID/start` |
| `--ping-fail <url>` | Explicit failure URL (wins over `<url>/fail`). Key `ping_fail` | - | No | `https://hc.example.com/ping/UUID/fail` |

### Run Lock Parameters

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `--lock-wait <seconds>` | Wait up to N seconds for a held lock, then skip (exit `75`). Key `lock_wait` | `0` | No | `120` |
| `--no-lock` | Take no run lock. Key `no_lock` | `false` | No | - |

### Status Parameters

Used by the `status` command.

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `--yaml <file>` | List exactly the jobs of this jobs file | names from the history | No | `jobs.yaml` |
| `--output <dir>` | Dump directory (dumps kept, `.suspect` / `.invalid` counts) | as for `dump` | No | `/backups` |
| `--name <name>` | Only this job / dump name | all | No | `nightly` |
| `--limit <N>` | Last N runs of `--name`, newest first (needs `--name`, not with `--max-age`) | - | No | `10` |
| `--json` | JSON output | table | No | - |
| `--max-age <duration>` | Exit `3` if a listed name has no fresh successful run within the duration. Integer with optional `s`/`m`/`h`/`d`; a bare number is seconds | - | No | `26h`, `90m`, `1d` |

### Batch Parameters

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `--yaml <name>` | Jobs YAML file. A bare name resolves to `<script-dir>/<name>.yaml`; a value containing `/` or ending in `.yaml` is used as-is. `doctor` accepts it more than once; other commands use the last one | `<script-dir>/jobs.yaml` | No | `sync-30`, `./jobs/prod.yaml` |
| `--save <name>` | Save the current command + flags as a job (instead of running) | - | No | `daily_backup` |
| `--batch <name\|all>` | Run saved job(s); equivalent to `t-pgsql batch <name\|all>` | - | No | `daily_backup`, `all` |
| `--parallel <N>` | Number of jobs to run in parallel | `1` | No | `4` |
| `--continue-on-error` | Continue the batch even if a job fails | `false` | No | - |
| `--only-jobs <jobs>` | Run only these jobs (comma-separated) | - | No | `job1,job2` |
| `--exclude-jobs <jobs>` | Skip these jobs (comma-separated) | - | No | `slow_job` |
| `--only <jobs>` | Deprecated alias for `--only-jobs` | - | No | `job1,job2` |
| `--exclude <jobs>` | Deprecated alias for `--exclude-jobs` | - | No | `slow_job` |
| `--skip-if-recent <time>` | Skip a job if a dump exists within the window | - | No | `24h`, `30m`, `2d`, `today` |

### Migration Parameters (`upgrade` / `clone`)

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `--globals` | Also migrate cluster globals (roles, tablespaces) via `pg_dumpall --globals-only`; pre-existing roles are tolerated. Needs psql 13.22, 14.19, 15.14, 16.10, 17.6 or newer where the globals are applied. Forced on by `upgrade`. | `false` | No | - |
| `--pg-bindir <dir>` | Prepend `<dir>` to `PATH` to pick a specific PostgreSQL client version for **local** `pg_dump`/`pg_restore`/`psql`/`createdb`/`pg_dumpall` (not SSH-remote) | - | No | `/usr/lib/postgresql/18/bin` |

### Bot Parameters

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `--token <token>` | Telegram bot token (else read from `defaults.notify.telegram` in the YAML, or `TELEGRAM_BOT_TOKEN`) | - | No | `123:ABC...` |
| `--cooldown <time>` | Minimum interval between button/`/backup`-triggered runs of the same job. Format `<N>[h\|m\|d]`. | `1h` | No | `30m`, `2d` |

### General Parameters

| Parameter | Description | Default | Required | Example |
|-----------|-------------|---------|----------|---------|
| `-f, --force` | Overwrite an existing target database. The restore goes into a temporary database that is swapped in only on success; without `--force`, an existing target is an error | `false` | No | - |
| `-v, --verbose` | Show detailed output | `false` | No | - |
| `-q, --quiet` | Minimal console output; success notifications are suppressed, failures are still notified | `false` | No | - |
| `-y, --yes` | Skip all confirmations | `false` | No | - |
| `--dry-run` | Show what would be done without executing | `false` | No | - |
| `--sudo` | On SSH sources, run `pg_dump` (and `pg_dumpall` for `--globals`) via `sudo -u <db user>` instead of password auth (peer authentication) | `false` | No | - |
| `--log <file>` | Write logs to file | - | No | `/var/log/t-pgsql.log` |
| `--log-level <level>` | Log verbosity level | `info` | No | `debug`, `warn`, `error` |
| `--no-meta` | Don't write metadata to archives | `false` | No | - |
| `-h, --help` | Show help message | - | No | - |
| `--version` | Show version number | - | No | - |

### Environment Variables

| Variable | Description |
|----------|-------------|
| `T_PGSQL_PASSWORD` | Password for both source and target |
| `T_PGSQL_FROM_PASSWORD` | Source connection password |
| `T_PGSQL_TO_PASSWORD` | Target connection password |
| `T_PGSQL_OUTPUT_DIR` | Default output directory for dumps (overridden by `--output`) |
| `T_PGSQL_STATE_DIR` | State directory for `history.tsv` and `locks/` (default `${XDG_STATE_HOME:-$HOME/.local/state}/t-pgsql`, mode `0700`) |
| `T_PGSQL_LOCK_MAX_AGE` | Seconds after which a run lock counts as stale and is taken over (default `86400`) |
| `T_PGSQL_PING_DISABLE` | Set to `1` to turn off all heartbeat pings |
| `PGCONNECT_TIMEOUT` | libpq connection timeout in seconds (default `10`) |
| `TELEGRAM_BOT_TOKEN` | Resolves the bare `--notify telegram` channel and the `bot` token |
| `TELEGRAM_CHAT_ID` | Chat id for the bare `--notify telegram` channel |
| `TELEGRAM_THREAD_ID` | Optional forum-topic thread id for Telegram notifications |

> Passwords passed via environment variables (or scoped inline, e.g. `T_PGSQL_PASSWORD=secret t-pgsql ...`) are never placed on a process argv, so they are not visible to `ps`.

### Internal Default Values

| Variable | Default Value | Description |
|----------|---------------|-------------|
| `FROM_DB_USER` | `postgres` | Default database user |
| `FROM_DB_HOST` | `localhost` | Default database host |
| `FROM_DB_PORT` | `5432` | Default PostgreSQL port |
| `FROM_SSH_PORT` | `22` | Default SSH port |

---

## Practical Examples

### Daily Backup

```bash
# For cron job
0 2 * * * /path/to/t-pgsql dump \
  --from "ssh://user@prod/postgres@localhost/app" \
  --from-password-file /path/to/.secrets/prod.pass \
  --output /backups/daily \
  --keep 7 \
  --from-keep 1 \
  >> /var/log/t-pgsql.log 2>&1
```

### Development Environment Sync

```bash
# Clone from prod to dev
./t-pgsql clone \
  --from "ssh://dbadmin@prod.example.com/postgres@localhost/production" \
  --to "postgres@localhost/development" \
  --from-password-file .secrets/prod.pass \
  --to-password-file .secrets/local.pass \
  --exclude-table "logs,sessions,audit_trail" \
  --force

# Save as job
./t-pgsql clone ... --save prod_to_dev

# Repeat with single command
./t-pgsql --batch prod_to_dev
```

### Deploy to Multiple Environments

```bash
./t-pgsql clone \
  --from "ssh://dbadmin@prod/postgres@localhost/app" \
  --to "postgres@localhost/dev" \
  --to "postgres@localhost/staging" \
  --to "postgres@localhost/test" \
  --from-password-file .secrets/prod.pass \
  --to-password-file .secrets/local.pass \
  --force
```

### Exclude Large Tables

```bash
./t-pgsql dump \
  --from "postgres@localhost/analytics" \
  --password-file .secrets/db.pass \
  --exclude-data "raw_events,page_views,click_stream" \
  --output ./dumps
```

---

## Exit codes

t-pgsql exits `0` on success and non-zero on failure (in practice `1`), so cron jobs and CI can rely on the status. Two other codes have a fixed meaning: `3` (stale backup, from `status --max-age`) and `75` (skipped by the run lock, not a failure):

| Situation | Exit status |
|-----------|-------------|
| Command completed | `0` |
| Invalid option, missing value, unknown command or invalid numeric/time value (also an invalid `--ping` URL or `--lock-wait`, and `--ping*` given to `batch`) | `1` |
| A dump, restore, clone, fetch or upgrade step failed | non-zero (`1`) |
| `batch` with at least one failed job | `1` (also with `--continue-on-error`); jobs skipped by the lock do not count as failed |
| `doctor` found a problem | `1` (warnings alone give `0`) |
| `--help`, `--version`, `explain` (known topic) | `0` |
| `status`: usage error (bad `--max-age` / `--limit`, `--limit` without `--name`, missing `--yaml` file, unknown option or stray argument, bash older than 4) | `2` |
| `status --max-age`: a listed name has no fresh successful run, never ran, or nothing is listed | `3` |
| Run skipped because another run holds the lock | `75` |

## Security

t-pgsql handles database credentials, SSH access and, for notifications and the bot, a Telegram bot token. Prefer password files or environment variables over `--password`. To report a vulnerability, see [SECURITY.md](SECURITY.md) — please do not open a public issue.

---

## File Structure

```
t-pgsql/
├── t-pgsql              # Main script
├── jobs.yaml           # Batch job definitions
├── README.md           # This document
├── .secrets/           # Password files
│   ├── from.pass
│   └── to.pass
└── dumps/              # Dump files
    ├── mydb_20251230_143022.tar.gz
    └── prod_20251229_090000.tar.gz
```

---

## Troubleshooting

### SSH Connection Error

```bash
# Test SSH access
ssh dbadmin@192.0.2.10 "echo ok"

# Run with verbose mode
./t-pgsql dump --from "ssh://..." -v
```

### Password Error

```bash
# Check password file
cat .secrets/db.pass | xxd  # Should have no newline

# Fix it
echo -n "password" > .secrets/db.pass
```

### Database Already Exists Error

```bash
# Use --force to replace the existing DB (restored via a temporary database, swapped in only on success)
./t-pgsql restore --to "..." --force
```

### Permission Denied

```bash
# Password file permissions
chmod 600 .secrets/*.pass
```

---

## License

MIT License

## Contributing

Pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for the development workflow (sources live in `src/`, the single-file `t-pgsql` is generated by `./build.sh`).
