#!/usr/bin/env bash
# RCAN Games OS - QEMU test runner (Module 1 + 2)
#
# Boots a built ISO in UEFI mode.
#
#   ./os/scripts/run-qemu.sh out/rcan-games-os-*.iso              # graphical (GTK)
#   ./os/scripts/run-qemu.sh out/rcan-games-os-*.iso --headless   # serial console
#   ./os/scripts/run-qemu.sh ... --memory 16G --cpus 6
#
# What this proves and what it does not:
#   + the ISO boots through UEFI, systemd reaches multi-user, greetd starts and
#     the session script runs; this is visible in the journal over the serial
#     console.
#   - it does NOT prove GPU compatibility. QEMU's virtio-gpu cannot run the
#     gamescope DRM backend reliably and Steam/Proton need a real GPU. Hardware
#     validation happens on the test bench (docs/testing.md).

set -euo pipefail

ISO=""
HEADLESS=0
MEMORY="8G"
CPUS="4"
DISK=""

while (( $# )); do
    case "$1" in
        --headless) HEADLESS=1; shift ;;
        --memory)   MEMORY="${2:?}"; shift 2 ;;
        --cpus)     CPUS="${2:?}"; shift 2 ;;
        --disk)     DISK="${2:?}"; shift 2 ;;
        -h|--help)
            sed -n '2,16p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            exit 0 ;;
        -*) printf 'unknown option: %s\n' "$1" >&2; exit 2 ;;
        *)  ISO="$1"; shift ;;
    esac
done

[[ -n "$ISO" ]] || { printf 'usage: %s <iso> [--headless]\n' "$0" >&2; exit 2; }
[[ -f "$ISO" ]] || { printf 'ISO not found: %s\n' "$ISO" >&2; exit 1; }
command -v qemu-system-x86_64 >/dev/null 2>&1 \
    || { printf 'qemu-system-x86_64 not found (pacman -S qemu-full)\n' >&2; exit 1; }

# ---- accelerator -----------------------------------------------------------
ACCEL=()
if [[ -w /dev/kvm ]]; then
    ACCEL=(-enable-kvm -cpu host)
    printf '[qemu] KVM acceleration enabled\n'
else
    ACCEL=(-cpu max)
    printf '[qemu] /dev/kvm not writable: running without acceleration (slow)\n'
fi

# ---- UEFI firmware ---------------------------------------------------------
OVMF_CODE=""
for candidate in \
    /usr/share/edk2/x64/OVMF_CODE.4m.fd \
    /usr/share/edk2-ovmf/x64/OVMF_CODE.fd \
    /usr/share/OVMF/OVMF_CODE.fd \
    /usr/share/edk2/ovmf/OVMF_CODE.fd; do
    [[ -f "$candidate" ]] && { OVMF_CODE="$candidate"; break; }
done

[[ -n "$OVMF_CODE" ]] || { printf 'UEFI firmware not found (pacman -S edk2-ovmf)\n' >&2; exit 1; }

VARS_TEMPLATE="$(dirname "$OVMF_CODE")/OVMF_VARS.4m.fd"
[[ -f "$VARS_TEMPLATE" ]] || VARS_TEMPLATE="$(dirname "$OVMF_CODE")/OVMF_VARS.fd"
[[ -f "$VARS_TEMPLATE" ]] || { printf 'UEFI variable store template not found next to %s\n' "$OVMF_CODE" >&2; exit 1; }

VARS_COPY="$(mktemp --suffix=.fd)"
cp -- "$VARS_TEMPLATE" "$VARS_COPY"
trap 'rm -f -- "$VARS_COPY"' EXIT
printf '[qemu] firmware: %s\n' "$OVMF_CODE"

# ---- display ---------------------------------------------------------------
DISPLAY_ARGS=()
if (( HEADLESS )); then
    DISPLAY_ARGS=(-display none -serial mon:stdio)
    printf '[qemu] headless: serial console on stdio (Ctrl-a x to quit)\n'
else
    # shellcheck disable=SC2054 # the comma belongs to QEMU's -display syntax
    DISPLAY_ARGS=(-device virtio-vga-gl -display gtk,gl=on)
    printf '[qemu] graphical: virtio-vga-gl + GTK\n'
fi

EXTRA_DISK=()
if [[ -n "$DISK" ]]; then
    [[ -f "$DISK" ]] || { printf 'disk image not found: %s\n' "$DISK" >&2; exit 1; }
    EXTRA_DISK=(-drive "file=${DISK},format=raw,if=virtio")
    printf '[qemu] extra disk: %s\n' "$DISK"
fi

printf '[qemu] memory=%s cpus=%s iso=%s\n' "$MEMORY" "$CPUS" "$ISO"

exec qemu-system-x86_64 \
    -machine q35 \
    "${ACCEL[@]}" \
    -m "$MEMORY" -smp "$CPUS" \
    -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
    -drive if=pflash,format=raw,file="$VARS_COPY" \
    -drive "file=${ISO},media=cdrom,readonly=on" \
    "${EXTRA_DISK[@]}" \
    "${DISPLAY_ARGS[@]}" \
    -netdev user,id=net0 -device virtio-net-pci,netdev=net0 \
    -usb -device qemu-xhci -device usb-tablet \
    -rtc base=utc \
    -no-reboot
