save_job() {
    local job_name="$1"
    shift
    local job_command="$1"

    [ -z "$job_name" ] && { log_error "Job name required"; return 1; }
    [ -z "$job_command" ] && { log_error "Command required"; return 1; }

    # Build args string from current settings (use single quotes for values with special chars)
    local args=""
    [ -n "$FROM_CONNECTION" ] && args="$args --from $(pq "$FROM_CONNECTION")"
    for to in "${TO_CONNECTIONS[@]}"; do
        args="$args --to $(pq "$to")"
    done
    [ -n "$FROM_PASSWORD_FILE" ] && args="$args --from-password-file $(pq "$FROM_PASSWORD_FILE")"
    for pf in "${TO_PASSWORD_FILES[@]}"; do
        args="$args --to-password-file $(pq "$pf")"
    done
    [ -n "$PASSWORD_FILE" ] && args="$args --password-file $(pq "$PASSWORD_FILE")"
    [ -n "$OUTPUT_DIR" ] && args="$args --output $(pq "$OUTPUT_DIR")"
    [ "$KEEP" -ge 0 ] && args="$args --keep $KEEP"
    [ "$FROM_KEEP" -gt 0 ] && args="$args --from-keep $FROM_KEEP"
    { [ "$MIN_SIZE_RATIO_SET" = true ] || [ "$MIN_SIZE_RATIO" != 50 ]; } && args="$args --min-size-ratio $MIN_SIZE_RATIO"
    [ -n "$EXCLUDE_TABLES" ] && args="$args --exclude-table $(pq "$EXCLUDE_TABLES")"
    [ -n "$EXCLUDE_SCHEMAS" ] && args="$args --exclude-schema $(pq "$EXCLUDE_SCHEMAS")"
    [ -n "$EXCLUDE_DATA" ] && args="$args --exclude-data $(pq "$EXCLUDE_DATA")"
    [ -n "$ONLY_TABLES" ] && args="$args --only-table $(pq "$ONLY_TABLES")"
    [ -n "$ONLY_SCHEMAS" ] && args="$args --only-schema $(pq "$ONLY_SCHEMAS")"

    # Naming / skip
    [ -n "$DUMP_NAME" ] && args="$args --dump-name $(pq "$DUMP_NAME")"
    [ -n "$SKIP_IF_RECENT" ] && args="$args --skip-if-recent $(pq "$SKIP_IF_RECENT")"

    # Compression (only when changed from defaults)
    [ "$COMPRESS" != "gzip" ] && args="$args --compress $(pq "$COMPRESS")"
    [ "$COMPRESS_LEVEL" != 6 ] && args="$args --compress-level $COMPRESS_LEVEL"
    [ "$PG_COMPRESS_LEVEL_SET" = true ] && args="$args --pg-compress-level $PG_COMPRESS_LEVEL"
    [ "$COMPRESS_WHERE" != "target" ] && args="$args --compress-where $(pq "$COMPRESS_WHERE")"
    [ "$FROM_STALE" != "72h" ] && args="$args --from-stale $(pq "$FROM_STALE")"
    [ "$FROM_STAGING_DIR" != "/tmp/t-pgsql" ] && args="$args --from-staging-dir $(pq "$FROM_STAGING_DIR")"
    [ "$TO_STAGING_DIR" != "/tmp/t-pgsql" ] && args="$args --to-staging-dir $(pq "$TO_STAGING_DIR")"

    # Streaming
    [ "$STREAM" = true ] && args="$args --stream"
    [ "$STREAM_BUFFER" != 64 ] && args="$args --stream-buffer $STREAM_BUFFER"

    # Transfer
    [ -n "$BWLIMIT" ] && args="$args --bwlimit $(pq "$BWLIMIT")"
    [ "$RETRIES" != 0 ] && args="$args --retries $RETRIES"

    # Retention (GFS)
    if [ "$RETENTION" = true ]; then
        args="$args --retention"
        [ "$RETENTION_DAILY" != 7 ] && args="$args --retention-daily $RETENTION_DAILY"
        [ "$RETENTION_WEEKLY" != 4 ] && args="$args --retention-weekly $RETENTION_WEEKLY"
        [ "$RETENTION_MONTHLY" != 12 ] && args="$args --retention-monthly $RETENTION_MONTHLY"
        [ "$RETENTION_YEARLY" != 3 ] && args="$args --retention-yearly $RETENTION_YEARLY"
    fi

    # Masking
    [ "$MASK" = true ] && args="$args --mask"
    [ -n "$MASK_RULES" ] && args="$args --mask-rules $(pq "$MASK_RULES")"
    [ -n "$MASK_TABLES" ] && args="$args --mask-tables $(pq "$MASK_TABLES")"

    # Health checks
    [ "$HEALTH_CHECK_FAIL" = true ] && args="$args --health-check-fail"

    # Notifications
    for n in "${NOTIFY[@]}"; do
        args="$args --notify $(pq "$n")"
    done
    [ "$NOTIFY_ON_ERROR" = true ] && args="$args --notify-on-error"
    [ -n "$PING_URL" ] && args="$args --ping $(pq "$PING_URL")"
    [ -n "$PING_START_URL" ] && args="$args --ping-start $(pq "$PING_START_URL")"
    [ -n "$PING_FAIL_URL" ] && args="$args --ping-fail $(pq "$PING_FAIL_URL")"

    # Batch job filters
    [ -n "$ONLY_JOBS" ] && args="$args --only $(pq "$ONLY_JOBS")"
    [ -n "$EXCLUDE_JOBS" ] && args="$args --exclude $(pq "$EXCLUDE_JOBS")"

    [ "$LOCK_WAIT" != 0 ] && args="$args --lock-wait $(pq "$LOCK_WAIT")"
    [ "$NO_LOCK" = true ] && args="$args --no-lock"
    [ "$SUDO" = true ] && args="$args --sudo"
    [ "$FORCE" = true ] && args="$args --force"
    [ "$VERBOSE" = true ] && args="$args --verbose"

    # A dry run must not write anything
    if [ "$DRY_RUN" = true ]; then
        log_info "[DRY-RUN] Would save job '$job_name' to $JOBS_FILE"
        return 0
    fi

    # Create jobs file if not exists
    [ ! -f "$JOBS_FILE" ] && echo "jobs:" > "$JOBS_FILE"

    # Check if job exists
    if grep -q "^  $job_name:" "$JOBS_FILE" 2>/dev/null; then
        # Update existing job
        # Pass args via ENVIRON (NOT awk -v, which interprets backslash escapes and would
        # mangle pq's \" / \\), and serialize it IDENTICALLY to the append path below
        # (bare "    args:" + raw value, no double-quote wrapping which clean_value would
        # truncate at the first embedded quote).
        local tmp_file=$(mktemp)
        JOBARGS="$args" awk -v name="$job_name" -v cmd="$job_command" '
        BEGIN { skip=0 }
        {
            if ($0 ~ /^  [a-zA-Z0-9_-]+:/ && $1 == name":") {
                print "  " name ":"
                print "    command: " cmd
                print "    args:" ENVIRON["JOBARGS"]
                skip=1
                next
            }
            if (skip==1) {
                # Skip only the old job body (indented deeper than the 2-space job
                # key). Stop at the next 2-space job key OR any top-level (0-indent)
                # line such as a "defaults:" section header — which the old code
                # deleted, reparenting its keys and corrupting the file.
                if ($0 ~ /^  [a-zA-Z0-9_-]+:/ || $0 ~ /^[^ ]/) { skip=0; print }
                next
            }
            print
        }
        ' "$JOBS_FILE" > "$tmp_file"
        mv "$tmp_file" "$JOBS_FILE"
        log_success "Updated job: $job_name"
    else
        # Add new job
        cat >> "$JOBS_FILE" << EOF
  $job_name:
    command: $job_command
    args:$args
EOF
        log_success "Saved job: $job_name"
    fi

    log_info "Jobs file: $JOBS_FILE"
}

list_jobs() {
    if [ ! -f "$JOBS_FILE" ]; then
        log_warn "No jobs file found: $JOBS_FILE"
        return 1
    fi

    echo ""
    echo "Available jobs:"
    echo "==============="
    # Only list jobs under the 'jobs:' section
    awk '
    /^jobs:/ { in_jobs=1; next }
    /^[a-zA-Z]/ { if ($0 !~ /^jobs:/) in_jobs=0 }
    in_jobs && /^  [a-zA-Z0-9_-]+:/ {
        gsub(/^ +/, "")
        gsub(/:.*/, "")
        print
    }
    ' "$JOBS_FILE" | while read -r job; do
        if [[ "$job" == *"-to-local"* ]]; then
            echo -e "  • ${MAGENTA}${job}${NC}"
        elif [[ "$job" == *"-to-30"* ]]; then
            echo -e "  • ${CYAN}${job}${NC}"
        else
            echo "  • $job"
        fi
    done
    echo ""
    echo "Usage: t-pgsql jobs [list|show|remove] <name>"
    echo ""
}

show_job() {
    local job_name="$1"

    if [ -z "$job_name" ]; then
        log_error "Job name required. Usage: t-pgsql jobs show <name>"
        return 1
    fi

    if [ ! -f "$JOBS_FILE" ]; then
        log_error "Jobs file not found: $JOBS_FILE"
        return 1
    fi

    # Check if job exists
    local job_cmd=$(get_job_field "$job_name" "command")
    if [ -z "$job_cmd" ]; then
        log_error "Job not found: $job_name"
        return 1
    fi

    # Parse job args (supports both old and new format)
    local job_args=$(parse_job_to_args "$job_name")

    echo ""
    echo -e "Job: ${BOLD}$job_name${NC}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo -e "${CYAN}Command:${NC} $job_cmd"
    echo -e "${CYAN}Arguments:${NC}"

    # Parse and display args nicely (handle quoted values)
    echo "$(redact_notify_args "$job_args")" | sed "s/' --/'\n--/g" | while read -r arg; do
        [ -n "$arg" ] && echo -e "  ${GREEN}${arg}${NC}"
    done
    echo ""
}

remove_job() {
    local job_name="$1"

    if [ -z "$job_name" ]; then
        log_error "Job name required. Usage: t-pgsql jobs remove <name>"
        return 1
    fi

    if [ ! -f "$JOBS_FILE" ]; then
        log_error "Jobs file not found: $JOBS_FILE"
        return 1
    fi

    # Check if job exists
    if ! grep -q "^  $job_name:" "$JOBS_FILE" 2>/dev/null; then
        log_error "Job not found: $job_name"
        return 1
    fi

    # Remove job using awk (a dry run only reports what would happen)
    if [ "$DRY_RUN" = true ]; then
        log_info "[DRY-RUN] Would remove job '$job_name' from $JOBS_FILE"
        return 0
    fi

    local tmp_file=$(mktemp)
    awk -v name="$job_name" '
    BEGIN { skip=0 }
    {
        if ($0 ~ /^  [a-zA-Z0-9_-]+:/ && $1 == name":") { skip=1; next }
        if (skip==1) {
            # Skip only the removed job body; stop at the next 2-space job key OR any
            # top-level (0-indent) line (e.g. a "defaults:" header) — preserving it.
            if ($0 ~ /^  [a-zA-Z0-9_-]+:/ || $0 ~ /^[^ ]/) { skip=0; print }
            next
        }
        print
    }
    ' "$JOBS_FILE" > "$tmp_file"

    mv "$tmp_file" "$JOBS_FILE"
    log_success "Removed job: $job_name"
}

# Keys a job may carry in jobs.yaml (everything parse_job_to_args / run_job reads, plus the
# command itself). Anything else is silently ignored by the parser, so run_job warns.
_JOB_KNOWN_KEYS=" command args from to password from_password to_password from_password_file to_password_file
 force verbose quiet dry_run no_meta sudo stream notify notify_on_error output dump_name keep from_keep min_size_ratio max_age
 archive_output archive_keep from_stale from_staging_dir to_staging_dir skip_if_recent exclude_table exclude_data exclude_schema
 only_table only_schema compress compress_level pg_compress_level compress_where stream_buffer bwlimit
 retries health_check health_check_after no_health_check health_check_fail retention retention_daily
 retention_weekly retention_monthly retention_yearly mask mask_rules mask_tables log log_level ping ping_start ping_fail lock_wait no_lock "

# Warn (once per key) about job keys the tool does not know, naming the closest valid key
# when it is just a hyphen/underscore or case difference. Warning only, never an error.
# Usage: warn_unknown_job_keys "job_name"
warn_unknown_job_keys() {
    local job="$1" key norm lower
    [ -f "$JOBS_FILE" ] || return 0
    while IFS= read -r key; do
        [ -z "$key" ] && continue
        [[ "$_JOB_KNOWN_KEYS" == *[[:space:]]"$key"[[:space:]]* ]] && continue
        norm="${key//-/_}"
        lower="$(printf '%s' "$norm" | tr '[:upper:]' '[:lower:]')"
        if [[ "$_JOB_KNOWN_KEYS" == *[[:space:]]"$lower"[[:space:]]* ]]; then
            log_warn "Job '$job': unknown key '$key' is ignored (did you mean '$lower'?)"
        else
            log_warn "Job '$job': unknown key '$key' is ignored"
        fi
    done < <(JOB="$job" awk '
        /^  [a-zA-Z0-9_-]+:/ { k=$1; sub(/:.*/, "", k); in_job = (k == ENVIRON["JOB"]); next }
        in_job && /^    [a-zA-Z0-9_-]+:/ { k=$1; sub(/:.*/, "", k); if (!(k in seen)) { seen[k]=1; print k } }
    ' "$JOBS_FILE")
}

run_job() {
    local job_name="$1"

    if [ ! -f "$JOBS_FILE" ]; then
        log_error "Jobs file not found: $JOBS_FILE"
        return 1
    fi

    # Extract command
    local job_cmd=$(get_job_field "$job_name" "command")

    if [ -z "$job_cmd" ]; then
        log_error "Job $(pq "$job_name") not found or missing a 'command:' field"
        return 1
    fi

    # The command word is re-exec'd via bash -c, so it MUST be one of the known
    # subcommands — never an arbitrary string like "dump; rm -rf ...".
    case "$job_cmd" in
        dump|restore|clone|upgrade|fetch|batch|list|meta|clean) ;;
        *) log_error "Job $(pq "$job_name") has an invalid command: $(pq "$job_cmd")"; return 1 ;;
    esac

    warn_unknown_job_keys "$job_name"

    # Parse job args (supports both old and new format). Inline passwords are NOT in here
    # (parse_job_to_args deliberately omits them); they travel via the environment below.
    local job_args=$(parse_job_to_args "$job_name")

    # The job is re-exec'd below as a BRAND NEW process, so the parent's runtime
    # --dry-run flag (only a shell variable in THIS process) would otherwise be lost —
    # the child would run for real even though the operator asked for a dry run.
    # Force it through unless the job's own yaml already set dry_run: true.
    if [ "$DRY_RUN" = true ] && [[ "$job_args" != *"--dry-run"* ]]; then
        job_args="$job_args --dry-run"
    fi
    # Same for the lock options given to batch on the command line (a later option wins in
    # the child, so these override the job's own lock_wait / no_lock keys).
    if [ "$LOCK_WAIT_SET" = true ]; then
        job_args="$job_args --lock-wait $(pq "$LOCK_WAIT")"
    fi
    if [ "$NO_LOCK" = true ] && [[ "$job_args" != *"--no-lock"* ]]; then
        job_args="$job_args --no-lock"
    fi

    # Read inline passwords to hand to the child via the ENVIRONMENT (not argv, so they stay
    # off the child's process argv / ps). Empty values are treated as unset by get_password.
    local _pw_both _pw_from _pw_to
    _pw_both=$(get_job_value "$job_name" "password")
    _pw_from=$(get_job_field "$job_name" "from" "password"); [ -z "$_pw_from" ] && _pw_from=$(get_job_value "$job_name" "from_password")
    _pw_to=$(get_job_field "$job_name" "to" "password");     [ -z "$_pw_to" ]   && _pw_to=$(get_job_value "$job_name" "to_password")

    # A legacy "args:" job (what --save writes) carries --ping/--ping-start/--ping-fail in its
    # argument string; the URLs are a secret, so they move to the environment hand-over below
    # (like the "ping:" keys) instead of staying on the child's command line.
    ping_extract_args "$job_args"
    job_args="$_PA_ARGS"
    local _ping_url="${_PA_URL:-$(get_job_value "$job_name" "ping")}"
    local _ping_start="${_PA_START:-$(get_job_value "$job_name" "ping_start")}"
    local _ping_fail="${_PA_FAIL:-$(get_job_value "$job_name" "ping_fail")}"

    log_info "Running job: $job_name"
    log_debug "Command: $job_cmd $(redact_notify_args "$(redact_args "$job_args")")"

    # Notification specs (they contain the bot token) travel via the environment, like the
    # passwords: they must not appear in the argv of the re-exec'd process.
    local _notify_specs
    _notify_specs=$(get_job_notify_specs "$job_name")

    # Export so the re-exec'd child (which runs the dump and sends notifications)
    # can attach a job-specific "re-run" button to a failure notification.
    export CURRENT_JOB_NAME="$job_name"
    export JOBS_FILE

    # Execute via bash -c. Job passwords are passed as scoped env assignments (not argv).
    # Fall back to any INHERITED T_PGSQL_*_PASSWORD when the job has none, so a passwordless
    # job does not get an empty assignment that would shadow the documented ambient env var.
    T_PGSQL_NOTIFY_SPECS="$_notify_specs" \
    T_PGSQL_PING_URL="$_ping_url" \
    T_PGSQL_PING_START_URL="$_ping_start" \
    T_PGSQL_PING_FAIL_URL="$_ping_fail" \
    T_PGSQL_PASSWORD="${_pw_both:-$T_PGSQL_PASSWORD}" \
    T_PGSQL_FROM_PASSWORD="${_pw_from:-$T_PGSQL_FROM_PASSWORD}" \
    T_PGSQL_TO_PASSWORD="${_pw_to:-$T_PGSQL_TO_PASSWORD}" \
        bash -c "'$0' $job_cmd $job_args"
}

