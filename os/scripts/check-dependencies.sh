#!/usr/bin/env bash
# RCAN Games OS - build host dependency check (Module 5)
#
# Verifies that this host can build the ISO. Runs without root: it only reads
# the system. build-iso.sh calls it before mkarchiso starts, so a missing tool
# is reported in seconds instead of after a failed pacstrap.
#
#   ./os/scripts/check-dependencies.sh
#   ./os/scripts/check-dependencies.sh --require-root   # refuse to run as non-root

set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_DIR="$(cd -- "${SCRIPT_DIR}/../profile" && pwd)"

REQUIRE_ROOT=0
MIN_FREE_GB=4

for arg in "$@"; do
    case "$arg" in
        --require-root) REQUIRE_ROOT=1 ;;
        -h|--help)
            printf 'Usage: %s [--require-root]\n' "$0"
            exit 0
            ;;
        *) printf 'unknown option: %s\n' "$arg" >&2; exit 2 ;;
    esac
done

FAIL=0
WARN=0

pass() { printf '  ok    %s\n' "$*"; }
warn() { WARN=$(( WARN + 1 )); printf '  WARN  %s\n' "$*"; }
fail() { FAIL=$(( FAIL + 1 )); printf '  FAIL  %s\n' "$*"; }

printf '== host ==\n'
if [[ -f /etc/arch-release ]]; then
    pass "Arch Linux host"
else
    fail "not an Arch Linux host (/etc/arch-release is missing); mkarchiso cannot run here"
fi

if (( EUID == 0 )); then
    pass "running as root"
elif (( REQUIRE_ROOT )); then
    fail "root is required for mkarchiso"
else
    warn "not root: a dry check is fine, the real build needs sudo"
fi

if [[ -w /dev/kvm ]]; then
    pass "/dev/kvm is usable (QEMU tests will be fast)"
else
    warn "/dev/kvm is not writable (QEMU tests will be slow)"
fi

printf '\n== required tools ==\n'
for tool in mkarchiso pacman makepkg rsync unsquashfs mksquashfs xorriso isoinfo sha256sum rsvg-convert xcursorgen cmake pkg-config; do
    if command -v "$tool" >/dev/null 2>&1; then
        pass "$tool: $(command -v "$tool")"
    else
        case "$tool" in
            mkarchiso) fail "$tool missing (pacman -S archiso)" ;;
            isoinfo)   warn "$tool missing (pacman -S cdrtools): ISO contents will not be verified" ;;
            xorriso)   warn "$tool missing (pacman -S libisoburn): some mkarchiso paths need it" ;;
            rsvg-convert) fail "$tool missing (pacman -S librsvg): RCAN SVG cursors cannot be rasterized" ;;
            xcursorgen) fail "$tool missing (pacman -S xorg-xcursorgen): native cursor themes cannot be compiled" ;;
            *)         fail "$tool missing" ;;
        esac
    fi
done

printf '\n== Hub build dependencies ==\n'
if command -v ninja >/dev/null 2>&1 || command -v make >/dev/null 2>&1; then
    pass "a CMake build backend is available (Ninja or Make)"
else
    fail "neither ninja nor make is installed (required by build-hub.sh)"
fi

if command -v pkg-config >/dev/null 2>&1; then
    if pkg-config --exists sdl3; then
        pass "SDL3 development metadata is available"
    else
        fail "SDL3 development files missing (pacman -S sdl3)"
    fi
    if pkg-config --exists Qt6Core Qt6Gui Qt6Qml Qt6Quick Qt6DBus; then
        pass "Qt 6 Core/Gui/Qml/Quick/DBus development modules are available"
    elif [[ -f /usr/lib/cmake/Qt6/Qt6Config.cmake || -f /usr/lib64/cmake/Qt6/Qt6Config.cmake ]]; then
        pass "Qt 6 CMake package configuration is available"
    else
        fail "Qt 6 development modules missing (pacman -S qt6-base qt6-declarative)"
    fi
fi

printf '\n== optional tools ==\n'
for tool in qemu-system-x86_64 shellcheck qmllint; do
    if command -v "$tool" >/dev/null 2>&1; then
        pass "$tool: $(command -v "$tool")"
    else
        case "$tool" in
            qmllint) warn "$tool missing (QML syntax checks will be skipped by build-hub.sh)" ;;
            qemu-system-x86_64) warn "$tool missing (virtual-machine boot tests cannot run)" ;;
            shellcheck) warn "$tool missing (shell static analysis is unavailable)" ;;
        esac
    fi
done

printf '\n== profile ==\n'
for required in profiledef.sh packages.x86_64 pacman.conf airootfs efiboot syslinux \
                airootfs/usr/local/bin/rcan-session airootfs/usr/local/bin/rcan-install; do
    if [[ -e "$PROFILE_DIR/$required" ]]; then
        pass "present: $required"
    else
        fail "missing: $required"
    fi
done

if grep -qE '^\[multilib\]' "$PROFILE_DIR/pacman.conf" 2>/dev/null; then
    pass "pacman.conf enables [multilib]"
else
    fail "pacman.conf has no [multilib] section (Steam and 32-bit drivers)"
fi

if grep -qE '^SigLevel[[:space:]]*=[[:space:]]*Required' "$PROFILE_DIR/pacman.conf" 2>/dev/null; then
    pass "pacman.conf requires package signatures"
else
    fail "pacman.conf does not set SigLevel = Required (unsigned packages would be accepted)"
fi

printf '\n== disk space ==\n'
FREE_GB="$(df -Pk --output=avail / 2>/dev/null | tail -n1 | awk '{printf "%d", $1/1048576}')"
if [[ -z "$FREE_GB" ]] || (( FREE_GB == 0 )); then
    warn "/ free space could not be measured (container filesystem); skipping disk check"
elif (( FREE_GB >= MIN_FREE_GB )); then
    pass "/ has ${FREE_GB} GiB free (>= ${MIN_FREE_GB} GiB)"
else
    warn "/ has ${FREE_GB} GiB free; ${MIN_FREE_GB} GiB recommended for the work directory"
fi

printf '\n== summary ==\n'
printf '  warning: %d\n  failed:  %d\n' "$WARN" "$FAIL"
if (( FAIL > 0 )); then
    printf '\nRESULT: FAILED\n'
    exit 1
fi
printf '\nRESULT: OK\n'
exit 0
