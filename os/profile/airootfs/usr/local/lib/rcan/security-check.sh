#!/usr/bin/env bash
# RCAN Games OS - security invariant check (Module 2)
#
# Run at boot by rcan-security-check.service and on demand by
# `rcan-maintenance security`. Each invariant is a fact about the running
# system, not a wish: the answer is read from /proc, /sys, systemd and the
# filesystem.
#
# Exit status: 0 = every invariant holds, 1 = at least one failure.
# Boot never depends on this (the unit ignores the exit status), because an
# unbootable console would be a worse outcome than a reported failure.

set -uo pipefail

export RCAN_LOG_TAG="rcan-security"

# shellcheck source=/usr/local/lib/rcan/common.sh
. /usr/local/lib/rcan/common.sh

STATE_FILE="/run/rcan/security.state"
PLAYER_USER="gamer"
WRITE_STATE=0

for arg in "$@"; do
    case "$arg" in
        --write-state) WRITE_STATE=1 ;;
        -h|--help)
            printf 'Usage: %s [--write-state]\n' "$0"
            exit 0
            ;;
        *) rcan_warn "ignoring unknown argument: $arg" ;;
    esac
done

RCAN_FAILURES=0
RCAN_RESULTS=()

# record <name> <pass|fail|skip> <detail>
record() {
    local name="$1" status="$2" detail="$3"
    RCAN_RESULTS+=("${name}=${status}|${detail}")
    case "$status" in
        pass) rcan_log "PASS ${name}: ${detail}" ;;
        skip) rcan_log "SKIP ${name}: ${detail}" ;;
        fail)
            RCAN_FAILURES=$(( RCAN_FAILURES + 1 ))
            rcan_err "FAIL ${name}: ${detail}"
            ;;
    esac
}

check_root_locked() {
    local state
    state="$(rcan_root_state)"
    if [[ "$state" == READ-WRITE* ]]; then
        record root_filesystem fail "$state"
    else
        record root_filesystem pass "$state"
    fi
}

check_player_account() {
    if ! id -u "$PLAYER_USER" >/dev/null 2>&1; then
        record player_account fail "account '$PLAYER_USER' does not exist"
        return
    fi
    record player_account pass "uid=$(id -u "$PLAYER_USER") home=$(getent passwd "$PLAYER_USER" | cut -d: -f6)"
}

check_player_not_admin() {
    local group bad=""
    for group in wheel sudo root docker libvirt; do
        if id -nG "$PLAYER_USER" 2>/dev/null | tr ' ' '\n' | grep -qx "$group"; then
            bad="$bad $group"
        fi
    done
    if [[ -n "$bad" ]]; then
        record player_admin_groups fail "member of:$bad"
    else
        record player_admin_groups pass "not a member of wheel/sudo/root/docker/libvirt"
    fi
}

check_sudo_denied() {
    if ! rcan_have sudo; then
        record sudo_lockout skip "sudo is not installed"
        return
    fi
    local out
    out="$(sudo -l -U "$PLAYER_USER" 2>&1 || true)"
    if printf '%s' "$out" | grep -qiE 'not allowed|not in the sudoers'; then
        record sudo_lockout pass "'$PLAYER_USER' is not allowed to run sudo"
    else
        record sudo_lockout fail "sudo -l -U '$PLAYER_USER' did not report a lockout: $(printf '%s' "$out" | head -n1)"
    fi
}

check_sudoers_file() {
    local file=/etc/sudoers.d/90-rcan-lock
    if [[ ! -f "$file" ]]; then
        record sudoers_rule fail "$file is missing"
        return
    fi
    local mode
    mode="$(stat -c '%a' "$file")"
    if [[ "$mode" != "440" ]]; then
        record sudoers_rule fail "$file has mode $mode, expected 440"
        return
    fi
    record sudoers_rule pass "$file present with mode 440"
}

check_getty_masked() {
    local unit link target bad=""
    for unit in getty@tty1.service getty@tty2.service getty@tty3.service console-getty.service; do
        link="/etc/systemd/system/${unit}"
        if [[ -L "$link" ]]; then
            target="$(readlink -f "$link" 2>/dev/null || true)"
            [[ "$target" == "/dev/null" ]] || bad="$bad ${unit}->${target}"
        elif systemctl is-enabled --quiet "$unit" 2>/dev/null; then
            bad="$bad ${unit}(enabled)"
        fi
    done
    if [[ -n "$bad" ]]; then
        record console_logins fail "reachable:$bad"
    else
        record console_logins pass "getty/console-getty are masked"
    fi
}

check_apparmor() {
    local enabled_file=/sys/module/apparmor/parameters/enabled
    if [[ ! -r "$enabled_file" ]]; then
        record apparmor fail "AppArmor kernel module is not loaded (check lsm=/security= kernel parameters)"
        return
    fi
    local enabled
    enabled="$(cat "$enabled_file")"
    if [[ "$enabled" != "Y" ]]; then
        record apparmor fail "AppArmor module present but not enabled (enabled=$enabled)"
        return
    fi

    local profiles=/sys/kernel/security/apparmor/profiles
    if [[ -r "$profiles" ]]; then
        if grep -q '^rcan-hub' "$profiles"; then
            record apparmor pass "enabled and the rcan-hub profile is loaded"
        else
            record apparmor fail "enabled but the rcan-hub profile is NOT loaded"
        fi
    else
        record apparmor pass "enabled (securityfs not mounted, profile list unavailable)"
    fi
}

check_polkit_rule() {
    local rule=/etc/polkit-1/rules.d/50-rcan-lockdown.rules
    if [[ -r "$rule" ]]; then
        record polkit_rule pass "$rule is present"
    else
        record polkit_rule fail "$rule is missing"
    fi
}

check_session_config() {
    local conf=/etc/greetd/config.toml
    if [[ ! -r "$conf" ]]; then
        record session_config fail "$conf is missing"
        return
    fi
    if ! grep -q 'rcan-session' "$conf"; then
        record session_config fail "$conf does not start rcan-session"
        return
    fi
    if ! grep -qE '^user[[:space:]]*=[[:space:]]*"gamer"' "$conf"; then
        record session_config fail "$conf does not run the session as 'gamer'"
        return
    fi
    record session_config pass "greetd starts rcan-session as gamer"
}

check_no_greeter() {
    local found=""
    local candidate
    for candidate in tuigreet gtkgreet regreet agreety wlogout; do
        if command -v "$candidate" >/dev/null 2>&1; then
            found="$found $candidate"
        fi
    done
    if [[ -n "$found" ]]; then
        record no_greeter fail "greeter binaries installed:$found (pam.d/greetd permits any password, see docs)"
    else
        record no_greeter pass "no graphical/text greeter installed"
    fi
}

check_hub_permissions() {
    local hub=/usr/local/bin/rcan-hub
    if [[ ! -e "$hub" ]]; then
        record hub_permissions skip "$hub not installed yet (Module 3)"
        return
    fi
    local line owner mode
    line="$(stat -L -c '%U %a' "$hub")"
    owner="${line% *}"
    mode="${line#* }"
    if [[ "$owner" != "root" ]]; then
        record hub_permissions fail "$hub owned by $owner, expected root"
    elif [[ "${mode: -2:2}" =~ [2367]$ || "${mode: -2:1}" =~ [2367] ]]; then
        record hub_permissions fail "$hub mode $mode is writable by group/other"
    else
        record hub_permissions pass "$hub root-owned mode $mode"
    fi
}

check_session_conf_permissions() {
    local file=/etc/rcan/session.conf
    if [[ ! -f "$file" ]]; then
        record session_conf fail "$file is missing"
        return
    fi
    local line owner mode
    line="$(stat -L -c '%U %a' "$file")"
    owner="${line% *}"
    mode="${line#* }"
    if [[ "$owner" != "root" ]]; then
        record session_conf fail "$file owned by $owner, expected root"
    elif [[ "${mode: -2:2}" =~ [2367]$ || "${mode: -2:1}" =~ [2367] ]]; then
        record session_conf fail "$file mode $mode is writable by group/other"
    else
        record session_conf pass "$file root-owned mode $mode"
    fi
}

check_installed_dev_console() {
    if ! rcan_is_installed; then
        record dev_console skip "live media: the developer console boot entry is expected to exist"
        return
    fi
    local bad=""
    local f
    for f in /boot/loader/entries/*.conf; do
        [[ -e "$f" ]] || continue
        if grep -q 'rcan.dev.console=1' "$f" 2>/dev/null; then
            bad="$bad $f"
        fi
    done
    if [[ -n "$bad" ]]; then
        record dev_console fail "installed system still has an unlocked developer entry:$bad"
    else
        record dev_console pass "no unlocked developer console entry on the installed system"
    fi
}

write_state() {
    (( WRITE_STATE )) || return 0
    mkdir -p /run/rcan 2>/dev/null || true
    {
        printf 'timestamp=%s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
        if (( RCAN_FAILURES == 0 )); then
            printf 'status=pass\n'
        else
            printf 'status=fail\n'
        fi
        printf 'failures=%d\n' "$RCAN_FAILURES"
        local entry
        for entry in "${RCAN_RESULTS[@]}"; do
            printf 'check:%s\n' "$entry"
        done
    } > "$STATE_FILE" 2>/dev/null || rcan_warn "cannot write $STATE_FILE"
    chmod 0644 "$STATE_FILE" 2>/dev/null || true
}

main() {
    rcan_log "security invariant check start"

    check_root_locked
    check_player_account
    check_player_not_admin
    check_sudo_denied
    check_sudoers_file
    check_getty_masked
    check_apparmor
    check_polkit_rule
    check_session_config
    check_no_greeter
    check_hub_permissions
    check_session_conf_permissions
    check_installed_dev_console

    write_state

    if (( RCAN_FAILURES == 0 )); then
        rcan_log "all security invariants hold (${#RCAN_RESULTS[@]} checks)"
        return 0
    fi

    rcan_err "$RCAN_FAILURES security invariant(s) FAILED"

    # Boot-time invocation is a reporting gate, not a boot gate. The systemd
    # unit uses --write-state so a failed invariant is recorded for support
    # and maintenance without marking the boot dependency failed. Interactive
    # invocations (without --write-state) retain a non-zero status for scripts.
    if (( WRITE_STATE )); then
        return 0
    fi
    return 1
}

main "$@"
