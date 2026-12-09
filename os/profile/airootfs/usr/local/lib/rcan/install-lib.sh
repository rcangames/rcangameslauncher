# shellcheck shell=bash
# RCAN Games OS - installer helpers (Module 5)
#
# Sourced by rcan-install. Every function works on the live media's own tooling
# (parted, mkfs, rsync, unsquashfs) and never assumes a network connection.

if [[ -n "${RCAN_INSTALL_SH:-}" ]]; then
    return 0
fi
RCAN_INSTALL_SH=1

RCAN_MEDIA_ROOT="/run/archiso/bootmnt"
RCAN_STAGE_NAME=".rcan-stage"

rcan_install_live_squashfs() {
    # archiso mounts the ISO at /run/archiso/bootmnt before any unit runs.
    local candidate
    for candidate in \
        "${RCAN_MEDIA_ROOT}/rcan/x86_64/airootfs.sfs" \
        "${RCAN_MEDIA_ROOT}/rcan/airootfs.sfs"; do
        if [[ -f "$candidate" ]]; then
            printf '%s' "$candidate"
            return 0
        fi
    done
    return 1
}

# rcan_install_refuse_device <device> <iso-device>
# The disk that carries the live medium must never be the target.
rcan_install_refuse_device() {
    local disk="$1" media="$2" part
    [[ -b "$disk" ]] || { rcan_err "$disk is not a block device"; return 1; }

    for part in "$disk"*; do
        [[ -b "$part" ]] || continue
        if findmnt -S "$part" >/dev/null 2>&1; then
            rcan_err "$part is mounted; unmount it before installing"
            return 1
        fi
        if [[ -n "$media" && "$part" == "$media"* ]]; then
            rcan_err "$disk carries the live medium; choose another disk"
            return 1
        fi
    done
    return 0
}

rcan_install_uuid() {
    blkid -s UUID -o value -- "$1"
}

# Waits for udev to publish the new partitions. mkfs on a stale node fails.
rcan_install_wait_parts() {
    local disk="$1" expected="$2" tries=0
    while (( tries < 40 )); do
        if [[ "$(lsblk -lnpo NAME -- "$disk" | wc -l)" -ge $(( expected + 1 )) ]]; then
            udevadm settle --timeout=10 >/dev/null 2>&1 || true
            return 0
        fi
        sleep 0.25
        tries=$(( tries + 1 ))
    done
    rcan_err "partitions on $disk did not appear"
    return 1
}

# rcan_install_chroot <root> <command...>
rcan_install_chroot() {
    local root="$1"
    shift
    mount --bind /dev "$root/dev"
    mount --bind /dev/pts "$root/dev/pts"
    mount -t proc proc "$root/proc"
    mount -t sysfs sys "$root/sys"
    cp -f /etc/resolv.conf "$root/etc/resolv.conf" 2>/dev/null || true

    local status=0
    chroot "$root" /usr/bin/env -i \
        HOME=/root TERM="${TERM:-linux}" PATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/usr/sbin:/sbin \
        "$@" || status=$?

    umount -R "$root/sys" 2>/dev/null || true
    umount -R "$root/proc" 2>/dev/null || true
    umount -R "$root/dev" 2>/dev/null || true
    return "$status"
}
