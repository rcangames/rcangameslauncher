#!/usr/bin/env bash
# RCAN Games OS - provisioning (runs on every boot, idempotent)
#
# Started by rcan-firstboot.service before greetd. It repairs state that can be
# lost when the root filesystem is volatile (live media, or a rebuilt overlay):
# account groups, the player home directory, root-owned state directories and
# the root account lock.
#
# Nothing here may fail the boot: every step logs and continues when the
# underlying resource is missing (for example no data partition on live media).

set -uo pipefail

export RCAN_LOG_TAG="rcan-firstboot"

# shellcheck source=/usr/local/lib/rcan/common.sh
. /usr/local/lib/rcan/common.sh

rcan_require_root

PLAYER_USER="gamer"
PLAYER_HOME="/home/gamer"
REQUIRED_GROUPS=(video render input audio)

ensure_groups() {
    local group
    for group in "${REQUIRED_GROUPS[@]}"; do
        if ! getent group "$group" >/dev/null 2>&1; then
            if groupadd --system "$group" 2>/dev/null; then
                rcan_log "created missing group '$group'"
            else
                rcan_warn "cannot create group '$group'"
            fi
        fi
    done
}

ensure_player_account() {
    if ! id -u "$PLAYER_USER" >/dev/null 2>&1; then
        rcan_err "account '$PLAYER_USER' is missing (systemd-sysusers did not run)"
        return 1
    fi

    # -aG is additive and idempotent; it never removes existing membership.
    local groups_csv
    groups_csv="$(IFS=,; echo "${REQUIRED_GROUPS[*]}")"
    if ! usermod -aG "$groups_csv" "$PLAYER_USER" 2>/dev/null; then
        rcan_warn "could not apply group membership to '$PLAYER_USER'"
    fi

    # The player account must never be an administrator.
    local admin_group
    for admin_group in wheel sudo root docker; do
        if id -nG "$PLAYER_USER" 2>/dev/null | tr ' ' '\n' | grep -qx "$admin_group"; then
            rcan_err "'$PLAYER_USER' is a member of '$admin_group'; removing"
            gpasswd -d "$PLAYER_USER" "$admin_group" >/dev/null 2>&1 \
                || rcan_warn "failed to remove '$PLAYER_USER' from '$admin_group'"
        fi
    done

    return 0
}

ensure_player_home() {
    if [[ ! -d "$PLAYER_HOME" ]]; then
        install -d -m 0750 -o "$PLAYER_USER" -g "$PLAYER_USER" "$PLAYER_HOME" \
            || rcan_warn "cannot create $PLAYER_HOME"
    fi

    # Wrong ownership here breaks Steam (it writes to $HOME on first start).
    if [[ -d "$PLAYER_HOME" ]]; then
        local owner
        owner="$(stat -c '%U' "$PLAYER_HOME")"
        if [[ "$owner" != "$PLAYER_USER" ]]; then
            rcan_warn "$PLAYER_HOME is owned by '$owner'; correcting"
            chown "$PLAYER_USER:$PLAYER_USER" "$PLAYER_HOME" 2>/dev/null || true
        fi
        chmod 0750 "$PLAYER_HOME" 2>/dev/null || true
    fi

    # Standard XDG locations used by games and stores.
    local sub
    for sub in .config .local/share .local/state .cache .steam .wine; do
        install -d -m 0750 -o "$PLAYER_USER" -g "$PLAYER_USER" "$PLAYER_HOME/$sub" 2>/dev/null || true
    done
}

ensure_state_dirs() {
    local dir
    for dir in /var/lib/rcan /var/lib/rcan/session /var/lib/rcan/updates \
               /var/lib/rcan/overlay /var/log/rcan /run/rcan /opt/rcan; do
        install -d -m 0755 -o root -g root "$dir" 2>/dev/null || true
    done
}

# Live media has no root password. Locking an *empty* password prevents a
# console login from ever succeeding with a blank password. A password that
# was set deliberately (installed system, Module 5) is left untouched.
enforce_root_lock() {
    local hash
    hash="$(getent shadow root 2>/dev/null | cut -d: -f2)"
    if [[ -z "$hash" ]]; then
        rcan_warn "root has an empty password; locking the account"
        passwd -l root >/dev/null 2>&1 || rcan_warn "could not lock root"
    fi
}

report_storage_layout() {
    if findmnt -no TARGET /home/gamer >/dev/null 2>&1; then
        rcan_log "/home/gamer is a persistent partition (game data survives updates)"
    else
        rcan_warn "/home/gamer is NOT mounted from persistent storage: home is EPHEMERAL on this boot"
    fi

    if findmnt -no TARGET /var/lib/rcan >/dev/null 2>&1; then
        rcan_log "/var/lib/rcan is on persistent storage"
    else
        rcan_log "/var/lib/rcan is volatile (expected on live media)"
    fi
}

main() {
    rcan_log "provisioning start (kernel $(uname -r))"
    ensure_groups
    ensure_player_account || true
    ensure_player_home
    ensure_state_dirs
    enforce_root_lock
    report_storage_layout

    if [[ -r /usr/local/share/rcan/version ]]; then
        cp -f /usr/local/share/rcan/version /var/lib/rcan/version 2>/dev/null || true
    fi

    rcan_log "provisioning complete"
    return 0
}

main "$@"
