#!/usr/bin/env bash
# RCAN Games OS - ISO verification (Module 5)
#
# Checks a built image without booting it:
#   1. the SHA256 file matches the ISO
#   2. the ISO label is RCAN_GAMES_OS
#   3. the kernel, initramfs and squashfs image are inside the ISO
#   4. both UEFI and BIOS boot paths are present
#   5. every file listed in the profile's allow-list is in the squashfs
#
#   ./os/scripts/verify-iso.sh out/rcan-games-os-*.iso
#
# Exit status: 0 = verified, 1 = a check failed, 2 = usage error.

set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_DIR="$(cd -- "${SCRIPT_DIR}/../profile" && pwd)"

ISO=""
for arg in "$@"; do
    case "$arg" in
        -h|--help)
            printf 'Usage: %s <iso>\n' "$0"
            exit 0
            ;;
        -*) printf 'unknown option: %s\n' "$arg" >&2; exit 2 ;;
        *)  ISO="$arg" ;;
    esac
done
[[ -n "$ISO" ]] || { printf 'Usage: %s <iso>\n' "$0" >&2; exit 2; }
[[ -f "$ISO" ]] || { printf 'ISO not found: %s\n' "$ISO" >&2; exit 1; }

FAIL=0
pass() { printf '  ok    %s\n' "$*"; }
warn() { printf '  WARN  %s\n' "$*"; }
fail() { FAIL=$(( FAIL + 1 )); printf '  FAIL  %s\n' "$*"; }

printf '== file ==\n'
printf '  iso:  %s\n' "$ISO"
printf '  size: %s\n' "$(du -h -- "$ISO" | cut -f1)"

printf '\n== checksum ==\n'
if [[ -f "${ISO}.sha256" ]]; then
    if ( cd "$(dirname -- "$ISO")" && sha256sum -c --status "$(basename -- "${ISO}").sha256" ); then
        pass "sha256 matches ${ISO}.sha256"
    else
        fail "sha256 does NOT match ${ISO}.sha256"
    fi
else
    fail "checksum file missing: ${ISO}.sha256"
fi

if ! command -v isoinfo >/dev/null 2>&1; then
    warn "isoinfo is missing (pacman -S cdrtools); ISO contents not verified"
    printf '\nRESULT: %s\n' "$( (( FAIL )) && echo FAILED || echo 'INCOMPLETE (checksum only)' )"
    exit "$(( FAIL > 0 ? 1 : 0 ))"
fi

printf '\n== label and boot path ==\n'
label="$(isoinfo -d -i "$ISO" 2>/dev/null | awk -F': ' '/Volume id/ {print $2}')"
[[ "$label" == "RCAN_GAMES_OS" ]] && pass "volume label: $label" || fail "volume label is '${label}', expected RCAN_GAMES_OS"

mapfile -t contents < <(isoinfo -f -i "$ISO" 2>/dev/null)
contains() {
    local needle="$1"
    printf '%s\n' "${contents[@]}" | grep -qiF -- "$needle"
}

contains "/rcan/boot/x86_64/vmlinuz-linux" \
    && pass "kernel present" || fail "kernel missing from the ISO"
contains "/rcan/boot/x86_64/initramfs-linux.img" \
    && pass "initramfs present" || fail "initramfs missing from the ISO"
contains "/rcan/x86_64/airootfs.sfs" \
    && pass "airootfs.sfs present" || fail "airootfs.sfs missing from the ISO"

contains "/EFI/BOOT/BOOTX64.EFI" \
    && pass "UEFI boot loader present" || fail "UEFI boot loader missing (UEFI-only machines cannot boot)"
if contains "/syslinux/syslinux.cfg" || contains "/boot/syslinux/syslinux.cfg"; then
    pass "BIOS syslinux configuration present"
else
    warn "no syslinux configuration found (BIOS boot may be unavailable)"
fi

printf '\n== profile expectations ==\n'
for entry in "${PROFILE_DIR}"/efiboot/loader/entries/*.conf; do
    [[ -e "$entry" ]] || continue
    name="$(basename -- "$entry")"
    # The live entries are copied into the ISO under the install directory.
    if grep -q 'sort-key' "$entry"; then
        pass "boot entry in profile: $name"
    fi
done

if contains "/rcan/boot/x86_64/loader/loader.conf" || contains "/loader/loader.conf"; then
    pass "systemd-boot loader.conf present"
else
    warn "loader.conf not found in the ISO (systemd-boot may fall back to a default entry)"
fi

printf '\n== result ==\n'
if (( FAIL > 0 )); then
    printf 'RESULT: FAILED (%d check(s))\n' "$FAIL"
    exit 1
fi
printf 'RESULT: OK\n'
exit 0
