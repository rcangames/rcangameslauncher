# shellcheck shell=bash
# RCAN Games OS - shared shell helpers.
#
# Sourced by every RCAN script. Never executed directly, so it has no shebang
# and no side effects beyond defining functions.

if [[ -n "${RCAN_COMMON_SH:-}" ]]; then
    return 0
fi
RCAN_COMMON_SH=1

# ---------------------------------------------------------------------------
# Logging
# ---------------------------------------------------------------------------
rcan_log() {
    local tag="${RCAN_LOG_TAG:-rcan}"
    printf '%s [%s] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$tag" "$*" >&2
}

rcan_warn() { rcan_log "WARN: $*"; }
rcan_err()  { rcan_log "ERROR: $*"; }
rcan_die()  { rcan_log "FATAL: $*"; exit 1; }

# ---------------------------------------------------------------------------
# Environment helpers
# ---------------------------------------------------------------------------
rcan_have() {
    command -v -- "$1" >/dev/null 2>&1
}

rcan_is_root() {
    (( EUID == 0 ))
}

rcan_require_root() {
    rcan_is_root || rcan_die "this operation requires root"
}

# rcan_require_user <name> - refuses to run when the current uid has another name.
rcan_require_user() {
    local want="${1:?user name required}" have
    have="$(id -un 2>/dev/null || echo unknown)"
    [[ "$have" == "$want" ]] || rcan_die "must run as '$want' (currently '$have')"
}

# ---------------------------------------------------------------------------
# Machine facts used by the status screen and by the support report
# ---------------------------------------------------------------------------
# MemAvailable in MiB (MemFree alone is misleading: page cache is reclaimable).
rcan_mem_available_mb() {
    awk '/^MemAvailable:/ { printf "%d", $2 / 1024; found = 1 } END { if (!found) print 0 }' /proc/meminfo 2>/dev/null || echo 0
}

rcan_mem_total_mb() {
    awk '/^MemTotal:/ { printf "%d", $2 / 1024; found = 1 } END { if (!found) print 0 }' /proc/meminfo 2>/dev/null || echo 0
}

# Portal / session type of the running process.
rcan_session_type() {
    printf '%s' "${XDG_SESSION_TYPE:-unknown}"
}

rcan_gpu_summary() {
    if ! rcan_have lspci; then
        printf 'unknown (pciutils missing)'
        return 0
    fi
    local line
    line="$(lspci -nn 2>/dev/null | awk -F': ' '/VGA compatible controller|3D controller|Display controller/ { print $2; exit }')"
    printf '%s' "${line:-unknown}"
}

# "overlay", "read-only" or "READ-WRITE" (the last one is a security failure).
rcan_root_state() {
    local fstype opts
    fstype="$(findmnt -no FSTYPE / 2>/dev/null || echo unknown)"
    opts="$(findmnt -no OPTIONS / 2>/dev/null || echo '')"
    case "$fstype" in
        overlay)
            printf 'overlay (squashfs lower + volatile upper)'
            ;;
        *)
            if [[ ",${opts}," == *",ro,"* ]]; then
                printf 'read-only (%s)' "$fstype"
            else
                printf 'READ-WRITE (%s)' "$fstype"
            fi
            ;;
    esac
}

# Number of joydev nodes = number of controllers the kernel has bound.
rcan_controller_count() {
    local n=0 f
    for f in /dev/input/js*; do
        [[ -e "$f" ]] && n=$(( n + 1 ))
    done
    printf '%s' "$n"
}

# PipeWire is the audio stack; report whether it is actually running.
rcan_audio_state() {
    if pgrep -x pipewire >/dev/null 2>&1; then
        if pgrep -x wireplumber >/dev/null 2>&1; then
            printf 'PipeWire + WirePlumber'
        else
            printf 'PipeWire (WirePlumber not running)'
        fi
    else
        printf 'not running'
    fi
}

rcan_network_state() {
    if rcan_have nmcli; then
        local state
        state="$(nmcli -t -f STATE general 2>/dev/null | head -n1)"
        printf '%s' "${state:-unknown}"
    else
        printf 'NetworkManager not installed'
    fi
}

rcan_is_live() {
    # archiso mounts its media below /run/archiso.
    [[ -d /run/archiso ]]
}

rcan_is_installed() {
    [[ -e /opt/rcan/installed ]]
}

rcan_version_string() {
    if [[ -r /usr/local/share/rcan/version ]]; then
        head -n1 /usr/local/share/rcan/version
    else
        printf 'RCAN Games OS (version file missing)'
    fi
}

# Echo the failures recorded by rcan-security-check.service, if any.
rcan_security_state_line() {
    local file=/run/rcan/security.state
    if [[ ! -r "$file" ]]; then
        printf 'not available (rcan-security-check.service has not run)'
        return 0
    fi
    local status failures
    status="$(awk -F= '$1 == "status" { print $2 }' "$file" | head -n1)"
    failures="$(awk -F= '$1 == "failures" { print $2 }' "$file" | head -n1)"
    case "$status" in
        pass) printf 'all invariants hold' ;;
        fail) printf '%s invariant(s) FAILED - see `rcan-maintenance security`' "${failures:-?}" ;;
        *)    printf 'unknown (%s)' "$status" ;;
    esac
}
