# ==============================================================================
# DEFAULT VALUES
# ==============================================================================

# Colours (defined in the header) are switched off when NO_COLOR is set to a non-empty value
# (https://no-color.org) or when stdout is not a terminal (cron mail, pipes, redirected logs).
# shellcheck disable=SC2034  # colour palette; not every colour is used
if [ -n "${NO_COLOR:-}" ] || [ ! -t 1 ]; then
    RED=''; GREEN=''; YELLOW=''; BLUE=''; CYAN=''; MAGENTA=''; BOLD=''; NC=''
fi

# Command
COMMAND=""

# Connection
FROM_CONNECTION=""
TO_CONNECTIONS=()

# Password
FROM_PASSWORD=""
TO_PASSWORD=""
PASSWORD=""
FROM_PASSWORD_FILE=""
TO_PASSWORD_FILES=()
PASSWORD_FILE=""

# Config
CONFIG_FILE=""

# Filtering
EXCLUDE_TABLES=""
EXCLUDE_SCHEMAS=""
EXCLUDE_DATA=""
ONLY_TABLES=""
ONLY_SCHEMAS=""

# Compression
COMPRESS="gzip"
COMPRESS_LEVEL=6
PG_COMPRESS_LEVEL=6
PG_COMPRESS_LEVEL_SET=false  # true if --pg-compress-level passed on CLI

# Storage
OUTPUT_DIR="${T_PGSQL_OUTPUT_DIR:-${SCRIPT_DIR}/../data/dumps}"
OUTPUT_DIR_SET=false          # true once --output is given on the CLI (beats config/env)
KEEP_SET=false                # true once --keep given on CLI (beats config)
FROM_KEEP_SET=false           # true once --from-keep given on CLI
COMPRESS_SET=false            # true once --compress given on CLI
KEEP=-1
FROM_KEEP=1  # 0=delete, N=keep last N, -1=keep all (default: 1)
MIN_SIZE_RATIO=50             # shrink guard: new dump must be at least this % of the previous one (0=off)
MIN_SIZE_RATIO_SET=false      # true once --min-size-ratio given on CLI (beats config)
SKIP_IF_RECENT=""  # Skip if dump exists within timeframe (e.g., 24h, 12h, today)

# Archive tier: when set, dumps aged out by --keep are MOVED here instead of
# deleted (e.g. a cheaper/less redundant disk kept for extended history).
ARCHIVE_OUTPUT=""
ARCHIVE_OUTPUT_SET=false      # true once --archive-output given on CLI
ARCHIVE_KEEP=-1               # keep last N dumps in ARCHIVE_OUTPUT (-1=keep all, 0=delete immediately)
ARCHIVE_KEEP_SET=false        # true once --archive-keep given on CLI

# Retention (GFS)
RETENTION=false
RETENTION_DAILY=7
RETENTION_WEEKLY=4
RETENTION_MONTHLY=12
RETENTION_YEARLY=3

# Health Check
HEALTH_CHECK=true
HEALTH_CHECK_AFTER=false
HEALTH_CHECK_FAIL=false

# Notifications
NOTIFY=()
NOTIFY_ON_ERROR=false
NOTIFY_FAILURE_SENT=false     # true once a failure notification was attempted in this run

# Heartbeat ping (dead-man's switch), see src/27-heartbeat.sh
PING_URL=""                   # base URL: <url>/start, <url> on success, <url>/fail
PING_START_URL=""             # explicit override for the start ping
PING_FAIL_URL=""              # explicit override for the failure ping

# Masking
MASK=false
MASK_RULES=""
MASK_TABLES=""

# Streaming
STREAM=false
STREAM_BUFFER=64

# Sudo
SUDO=false

# Common SSH options for transfers: fail fast on connect, and detect a stalled
# link (e.g. a dropped Tailscale route) within ~60s instead of hanging forever.
SSH_OPTS=(-o ConnectTimeout=10 -o ServerAliveInterval=15 -o ServerAliveCountMax=4)

# Transfer resilience / throttling (SSH scp + streaming)
BWLIMIT=""                    # human rate: 10m (MByte/s), 500k (KByte/s), or bare KByte/s
BWLIMIT_KBIT=""               # derived: scp -l wants Kbit/s
PV_RATE=""                    # derived: pv -L rate for streaming clone
RETRIES=0                     # extra retries for scp transfers on failure

# Where external compression (zstd/xz/bzip2) runs for SSH dumps:
#   target (default) = copy the raw dump, compress locally (old behavior)
#   source           = compress on the source host first, then copy the small
#                      file — a 20x+ transfer saving on slow uplinks
COMPRESS_WHERE="target"
COMPRESS_WHERE_SET=false      # true if --compress-where passed on CLI

# Before an SSH dump with --from-keep 0, purge leftover dumps of the same job
# older than this from the source temp dir. Failed or interrupted runs never
# reach the post-transfer cleanup, so their dumps would otherwise pile up in
# /tmp forever. 0 disables.
FROM_STALE="72h"
FROM_STALE_SET=false          # true if --from-stale passed on CLI

# Remote staging directory: where an SSH source writes the dump before the
# transfer (dump, fetch) and where an SSH target receives it before pg_restore.
# It must be a real directory owned by the ssh user (created with mode 700 when
# missing). Move it off /tmp when /tmp is a small tmpfs, e.g. /var/tmp/t-pgsql.
FROM_STAGING_DIR="/tmp/t-pgsql"
FROM_STAGING_DIR_SET=false    # true if --from-staging-dir passed on CLI
TO_STAGING_DIR="/tmp/t-pgsql"
TO_STAGING_DIR_SET=false      # true if --to-staging-dir passed on CLI

# Migration / upgrade
GLOBALS=false                 # also migrate cluster globals (roles, tablespaces)
PG_BINDIR=""                  # dir prepended to PATH so a specific PostgreSQL
                              # client version is used (e.g. dump an old server
                              # with the target major version's tools)

# Batch
PARALLEL=1
PARALLEL_SET=false            # true if --parallel passed on CLI
CONTINUE_ON_ERROR=false
CONTINUE_ON_ERROR_SET=false   # true if --continue-on-error passed on CLI
ONLY_JOBS=""
EXCLUDE_JOBS=""
NOTIFY_SUMMARY=false
SAVE_JOB=""
BATCH_JOB=""
BOT_TOKEN=""
BOT_COOLDOWN="1h"
# Name of the job currently running; inherited from the environment when a job
# re-execs the script, so failure notifications can attach a "re-run" button
# targeting the specific job.
CURRENT_JOB_NAME="${CURRENT_JOB_NAME:-}"
JOBS_FILE="${JOBS_FILE:-${SCRIPT_DIR}/jobs.yaml}"
YAML_FILES=()                 # every --yaml given, in order (doctor reads all; other commands use the last)
JOBS_ACTION=""
JOBS_TARGET=""

# General
VERBOSE=false
QUIET=false
DRY_RUN=false
YES=false
FORCE=false
LOG_FILE=""
LOG_LEVEL="info"

# Restore
FILE=""

# Clean (optional positional database/base-name for the "clean" command)
CLEAN_DB=""
EXPLAIN_TARGET=""

# Custom dump base name (also usable by "clean")
DUMP_NAME=""

# Fetch (existing dump from source)
FROM_FILE=""

# Metadata & Timing
META_ENABLED=true
META_START_TIME=""
META_START_EPOCH=""
META_STATUS="unknown"
# shellcheck disable=SC2034  # reserved metadata field
META_EXIT_CODE=0

# ==============================================================================
# PARSED CONNECTION VARIABLES
# ==============================================================================
FROM_TYPE=""
FROM_SSH_USER=""
FROM_SSH_HOST=""
FROM_SSH_PORT="22"
FROM_DB_USER="postgres"
FROM_DB_HOST="localhost"
FROM_DB_PORT="5432"
FROM_DB_PASSWORD=""
FROM_DATABASE=""

TO_TYPE=""
TO_SSH_USER=""
TO_SSH_HOST=""
TO_SSH_PORT="22"
TO_DB_USER="postgres"
TO_DB_HOST="localhost"
TO_DB_PORT="5432"
TO_DB_PASSWORD=""
TO_DATABASE=""

# ==============================================================================
# SOURCE MODULES
# ==============================================================================
source_module() {
    local module="$1"
    local module_path="${SCRIPT_DIR}/modules/${module}.sh"
    if [ -f "$module_path" ]; then
        # shellcheck disable=SC1090  # module path is resolved at runtime
        source "$module_path"
    fi
}

