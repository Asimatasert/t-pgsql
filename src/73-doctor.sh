# ==============================================================================
# DOCTOR — environment & backup-health checks
# ==============================================================================
# Local, read-only diagnostics: required/optional tools, output dir + free disk,
# per-database backup freshness, newest-archive readability, and the jobs file.
# With --from/--to it also tests connectivity. Exits non-zero if a problem is found.

DOCTOR_WARN=0
DOCTOR_FAIL=0
_dok_ok()   { echo -e "  ${GREEN}\xE2\x9C\x93${NC} $1"; }
_dok_warn() { echo -e "  ${YELLOW}!${NC} $1"; DOCTOR_WARN=$((DOCTOR_WARN+1)); }
_dok_fail() { echo -e "  ${RED}\xE2\x9C\x97${NC} $1"; DOCTOR_FAIL=$((DOCTOR_FAIL+1)); }
_dok_note() { echo -e "    ${CYAN}\xE2\x86\xB3${NC} $1"; }
_dok_head() { echo; echo -e "${BOLD}$1${NC}"; }

# Cross-platform file mtime (GNU stat -c, then BSD stat -f).
_dok_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null; }

# Human-friendly age from a number of seconds.
_dok_age() {
    local s=$1
    if [ "$s" -lt 3600 ]; then echo "$((s/60))m"
    elif [ "$s" -lt 86400 ]; then echo "$((s/3600))h $(((s%3600)/60))m"
    else echo "$((s/86400))d $(((s%86400)/3600))h"; fi
}

# Distinct dump base names present in the output directory.
_dok_bases() {
    ls -1 "$OUTPUT_DIR"/*.tar.gz "$OUTPUT_DIR"/*.dump "$OUTPUT_DIR"/*.dump.zst \
          "$OUTPUT_DIR"/*.dump.xz "$OUTPUT_DIR"/*.dump.bz2 2>/dev/null \
        | while IFS= read -r f; do basename "$f"; done \
        | sed -E 's/_[0-9]{8}_[0-9]{6}(_[0-9]+)?\.(tar\.gz|dump\.zst|dump\.xz|dump\.bz2|dump)$//' \
        | sort -u
}

_dok_tool() {
    local name="$1" req="$2" why="$3"
    if command -v "$name" >/dev/null 2>&1; then
        _dok_ok "$name"
    elif [ "$req" = "req" ]; then
        _dok_fail "$name not found (required)"
    else
        _dok_warn "$name not found — ${why:-optional}"
    fi
}

# Freshness limits from the jobs files: DOK_LIMITS gets one "base<TAB>seconds<TAB>value"
# line per job that sets max_age (on the job or under defaults:) and writes to OUTPUT_DIR.
# Bad values are warned about and skipped, so the built-in limit stays in force.
DOK_DEFAULT_MAX_AGE=172800   # 2 days
DOK_LIMITS=""
_dok_load_limits() {
    local f job raw secs here
    DOK_LIMITS=""
    here=$(_lock_norm_dir "$OUTPUT_DIR")
    for f in "$@"; do
        [ -f "$f" ] || continue
        while IFS= read -r job; do
            [ -z "$job" ] && continue
            raw=$(JOBS_FILE="$f" get_job_value "$job" "max_age")
            [ -z "$raw" ] && continue
            if ! secs=$(max_age_seconds "$raw"); then
                _dok_warn "job $(pq "$job"): invalid max_age $(pq "$raw") ignored (use 90, 90s, 30m, 26h, 8d; 0 = off)"
                continue
            fi
            JOBS_FILE="$f" status_job_base "$job"
            [ "$(_lock_norm_dir "$J_DIR")" = "$here" ] || continue
            DOK_LIMITS+="${J_BASE}"$'\t'"${secs}"$'\t'"${raw}"$'\n'
        done < <(status_job_names "$f")
    done
}

# Limit of one dump base: DOK_MAX_S (seconds) and DOK_MAX_RAW (as written, empty when it is
# the built-in one). With several jobs for one base the strictest wins; 0 (off) is weakest.
_dok_limit_for() {
    local want="$1" b s r
    DOK_MAX_S=""; DOK_MAX_RAW=""
    while IFS=$'\t' read -r b s r; do
        [ "$b" = "$want" ] && [ -n "$s" ] || continue
        if [ -z "$DOK_MAX_S" ] || { [ "$s" -gt 0 ] && { [ "$DOK_MAX_S" -eq 0 ] || [ "$s" -lt "$DOK_MAX_S" ]; }; }; then
            DOK_MAX_S="$s"; DOK_MAX_RAW="$r"
        fi
    done <<< "$DOK_LIMITS"
    [ -n "$DOK_MAX_S" ] || DOK_MAX_S="$DOK_DEFAULT_MAX_AGE"
}

cmd_doctor() {
    DOCTOR_WARN=0; DOCTOR_FAIL=0
    local -a yamls=("$JOBS_FILE")
    [ "${#YAML_FILES[@]}" -gt 0 ] && yamls=("${YAML_FILES[@]}")
    echo -e "${BOLD}t-pgsql doctor${NC} — environment & backup health"

    # ---- Toolchain --------------------------------------------------------
    _dok_head "Toolchain"
    _dok_tool pg_dump    req
    _dok_tool pg_restore req
    _dok_tool psql       req
    _dok_tool createdb   req
    _dok_tool dropdb     req
    _dok_tool pg_dumpall opt "needed for --globals / upgrade"
    _dok_tool ssh        opt "needed for ssh:// connections"
    _dok_tool scp        opt "needed for SSH transfers"
    _dok_tool pv         opt "needed for --stream buffering / --bwlimit"
    _dok_tool zstd       opt "needed for --compress zstd"
    _dok_tool xz         opt "needed for --compress xz"
    _dok_tool bzip2      opt "needed for --compress bzip2"
    _dok_tool curl       opt "needed for notifications / bot"
    _dok_tool python3    opt "improves the Telegram bot update parsing"

    # ---- Storage ----------------------------------------------------------
    _dok_head "Backup storage"
    if [ -d "$OUTPUT_DIR" ]; then
        _dok_ok "output directory: $OUTPUT_DIR"
        [ -w "$OUTPUT_DIR" ] || _dok_warn "output directory is not writable"
        local dfline avail usep availh
        dfline=$(df -Pk "$OUTPUT_DIR" 2>/dev/null | awk 'NR==2{print $4","$5}')
        if [ -n "$dfline" ]; then
            avail=${dfline%,*}; usep=${dfline#*,}; usep=${usep%\%}
            availh=$(awk -v k="$avail" 'BEGIN{ if(k>1048576) printf "%.1f GB", k/1048576; else printf "%.0f MB", k/1024 }')
            if   [ "${usep:-0}" -ge 90 ]; then _dok_fail "disk ${usep}% used — only ${availh} free"
            elif [ "${usep:-0}" -ge 85 ]; then _dok_warn "disk ${usep}% used — ${availh} free"
            else _dok_ok "disk ${usep}% used — ${availh} free"; fi
        fi
    else
        _dok_note "output directory does not exist yet: $OUTPUT_DIR (created on first dump)"
    fi

    # ---- Freshness --------------------------------------------------------
    _dok_head "Backup freshness"
    local bases; bases=$(_dok_bases)
    if [ -z "$bases" ]; then
        _dok_note "no dumps found in $OUTPUT_DIR"
    else
        local now base newest mt age count info
        now=$(date +%s)
        _dok_load_limits "${yamls[@]}"
        while IFS= read -r base; do
            [ -z "$base" ] && continue
            newest=$(list_dumps_for_base "$OUTPUT_DIR" "$base" | head -1)
            [ -z "$newest" ] && continue
            mt=$(_dok_mtime "$newest"); [ -z "$mt" ] && continue
            age=$((now - mt))
            count=$(list_dumps_for_base "$OUTPUT_DIR" "$base" | wc -l | tr -d ' ')
            _dok_limit_for "$base"
            info="${count} kept"
            if [ "$DOK_MAX_S" -eq 0 ]; then info="$info, age check off"
            elif [ -n "$DOK_MAX_RAW" ]; then info="$info, max_age $DOK_MAX_RAW"; fi
            if [ "$DOK_MAX_S" -gt 0 ] && [ "$age" -ge "$DOK_MAX_S" ]; then
                _dok_warn "$base — newest dump is $(_dok_age "$age") old (${info})"
            else
                _dok_ok "$base — newest $(_dok_age "$age") ago (${info})"
            fi
        done <<< "$bases"
    fi

    # ---- Integrity (newest archive per base) ------------------------------
    if [ -n "$bases" ]; then
        _dok_head "Archive integrity (newest per database)"
        local newest bn
        while IFS= read -r base; do
            [ -z "$base" ] && continue
            newest=$(list_dumps_for_base "$OUTPUT_DIR" "$base" | head -1)
            [ -z "$newest" ] && continue
            bn=$(basename "$newest")
            case "$newest" in
                *.tar.gz)
                    if tar -tzf "$newest" 2>/dev/null | head -1 | grep -q .; then _dok_ok "$bn — readable archive"
                    else _dok_fail "$bn — unreadable tar.gz"; fi ;;
                *.dump)
                    if command -v pg_restore >/dev/null 2>&1 && pg_restore -l "$newest" >/dev/null 2>&1; then _dok_ok "$bn — valid dump archive"
                    else _dok_warn "$bn — could not validate (pg_restore)"; fi ;;
                *.dump.zst)
                    if command -v zstd >/dev/null 2>&1 && zstd -l "$newest" >/dev/null 2>&1; then _dok_ok "$bn — valid zstd"
                    else _dok_warn "$bn — could not validate (zstd)"; fi ;;
                *.dump.xz)
                    if command -v xz >/dev/null 2>&1 && xz -l "$newest" >/dev/null 2>&1; then _dok_ok "$bn — valid xz"
                    else _dok_warn "$bn — could not validate (xz)"; fi ;;
                *)
                    if [ -s "$newest" ]; then _dok_ok "$bn — present"; else _dok_fail "$bn — empty file"; fi ;;
            esac
        done <<< "$bases"
    fi

    # ---- Shrink guard (newest vs previous dump per base) ------------------
    if [ -n "$bases" ]; then
        _dok_head "Shrink guard (newest vs previous dump)"
        if [ "$MIN_SIZE_RATIO" -eq 0 ]; then
            _dok_note "disabled (--min-size-ratio 0)"
        else
            _dok_note "active ratio: a new dump must be at least ${MIN_SIZE_RATIO}% of the previous one"
            local pnew pprev pns pps psus sf
            while IFS= read -r base; do
                [ -z "$base" ] && continue
                pnew=$(list_dumps_for_base "$OUTPUT_DIR" "$base" | sed -n 1p)
                pprev=$(list_dumps_for_base "$OUTPUT_DIR" "$base" | sed -n 2p)
                psus=0
                for sf in "$OUTPUT_DIR"/"$base"_[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]_[0-9][0-9][0-9][0-9][0-9][0-9]*.suspect; do
                    [ -e "$sf" ] && psus=$((psus + 1))
                done
                [ "$psus" -gt 0 ] && _dok_warn "$base — ${psus} dump(s) set aside as .suspect by the shrink guard"
                if [ -z "$pnew" ] || [ -z "$pprev" ]; then
                    _dok_ok "$base — only one dump, nothing to compare"
                    continue
                fi
                pns=$(file_size_bytes "$pnew") && pps=$(file_size_bytes "$pprev") || { _dok_note "$base — could not read the dump sizes"; continue; }
                if [ "${#pns}" -gt 15 ] || [ "${#pps}" -gt 15 ] || [ "$pps" -eq 0 ]; then
                    _dok_ok "$base — nothing to compare"
                elif [ $((pns * 100)) -lt $((pps * MIN_SIZE_RATIO)) ]; then
                    _dok_warn "$base — newest dump is ${pns} bytes, only $((pns * 100 / pps))% of the previous ${pps} bytes (minimum ${MIN_SIZE_RATIO}%)"
                else
                    _dok_ok "$base — newest dump is $((pns * 100 / pps))% of the previous one"
                fi
            done <<< "$bases"
        fi
    fi

    # ---- Jobs configuration ----------------------------------------------
    _dok_head "Jobs configuration"
    local yf jc pf exp
    for yf in "${yamls[@]}"; do
        if [ ! -f "$yf" ]; then
            _dok_note "no jobs file at $yf (optional)"
            continue
        fi
        jc=$(awk '/^jobs:/{f=1;next} /^[a-zA-Z]/{if($0!~/^jobs:/)f=0} f&&/^  [a-zA-Z0-9_-]+:/{c++} END{print c+0}' "$yf")
        _dok_ok "jobs file: $yf (${jc} job(s))"
        while IFS= read -r pf; do
            [ -z "$pf" ] && continue
            exp="${pf/#\~/$HOME}"
            [ -f "$exp" ] || _dok_warn "job password file not found: $pf"
        done < <(grep -hoE 'password_file:[[:space:]]*"?[^"]+' "$yf" 2>/dev/null | sed -E 's/.*password_file:[[:space:]]*"?//')
    done

    # ---- Connections (only if a connection was supplied) ------------------
    if [ -n "$FROM_CONNECTION" ] || [ "${#TO_CONNECTIONS[@]}" -gt 0 ]; then
        _dok_head "Connections"
        if [ -n "$FROM_CONNECTION" ]; then
            if parse_connection "$FROM_CONNECTION" "FROM"; then
                get_password "FROM"
                if health_check "FROM" "Source" >/dev/null 2>&1; then _dok_ok "source reachable: $FROM_CONNECTION"
                else _dok_fail "source NOT reachable: $FROM_CONNECTION"; fi
            else _dok_fail "invalid source connection: $FROM_CONNECTION"; fi
        fi
        local i=0 conn
        for conn in "${TO_CONNECTIONS[@]}"; do
            if parse_connection "$conn" "TO"; then
                get_password "TO" "$i"
                if health_check "TO" "Target" >/dev/null 2>&1; then _dok_ok "target reachable: $conn"
                else _dok_fail "target NOT reachable: $conn"; fi
            else _dok_fail "invalid target connection: $conn"; fi
            i=$((i+1))
        done
    fi

    # ---- Summary ----------------------------------------------------------
    echo
    if [ "$DOCTOR_FAIL" -gt 0 ]; then
        echo -e "${RED}\xE2\x9C\x97 ${DOCTOR_FAIL} problem(s), ${DOCTOR_WARN} warning(s)${NC}"
        return 1
    elif [ "$DOCTOR_WARN" -gt 0 ]; then
        echo -e "${YELLOW}! ${DOCTOR_WARN} warning(s), no blocking problems${NC}"
        return 0
    else
        echo -e "${GREEN}\xE2\x9C\x93 all checks passed${NC}"
        return 0
    fi
}
