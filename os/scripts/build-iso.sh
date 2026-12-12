#!/usr/bin/env bash
# RCAN Games OS - ISO build driver (Module 1)
#
# Wraps mkarchiso. It must run on an Arch Linux host as root, because mkarchiso
# needs loop mounts, a chroot and pacman. It is NOT run inside the ISO.
#
#   sudo ./os/scripts/build-iso.sh                  # normal build
#   sudo ./os/scripts/build-iso.sh --keep           # keep the work directory
#   sudo ./os/scripts/build-iso.sh --work /srv/b --out /srv/out
#
# Output: <out>/rcan-games-os-<version>-x86_64.iso + .sha256

set -euo pipefail

export RCAN_LOG_TAG="build-iso"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_DIR="$(cd -- "${SCRIPT_DIR}/../profile" && pwd)"

WORK_DIR="/rcan-archiso-work"
OUT_DIR="${SCRIPT_DIR}/../../out"
KEEP=0
MIN_FREE_GB=4
BUILD_HUB=1

log()  { printf '[build-iso] %s\n' "$*" >&2; }
die()  { printf '[build-iso] ERROR: %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'EOF'
Usage: sudo ./os/scripts/build-iso.sh [options]

  --work DIR     mkarchiso work directory (default /var/tmp/rcan-archiso-work)
  --out DIR      output directory (default <repo>/out)
  --keep         keep the work directory after a successful build
  --clean-only   remove the work directory and exit
  -h, --help     this message
EOF
}

while (( $# )); do
    case "$1" in
        --work)       WORK_DIR="${2:?--work needs a directory}"; shift 2 ;;
        --out)        OUT_DIR="${2:?--out needs a directory}"; shift 2 ;;
        --keep)       KEEP=1; shift ;;
        --no-hub)     BUILD_HUB=0; shift ;;
        --clean-only) CLEAN_ONLY=1; shift ;;
        -h|--help)    usage; exit 0 ;;
        *)            die "unknown option: $1" ;;
    esac
done
CLEAN_ONLY="${CLEAN_ONLY:-0}"

if (( EUID != 0 )); then
    if command -v sudo >/dev/null 2>&1; then
        log "not root; re-running with sudo"
        exec sudo bash "$0" "$@"
    fi
    die "mkarchiso requires root (loop mount + chroot) and sudo is not available"
fi

if (( CLEAN_ONLY )); then
    log "removing ${WORK_DIR}"
    rm -rf -- "$WORK_DIR"
    exit 0
fi

# ---- preflight -------------------------------------------------------------
[[ -f /etc/arch-release ]] || die "this script must run on Arch Linux (pacman/mkarchiso required)"
command -v mkarchiso >/dev/null 2>&1 || die "mkarchiso not found: pacman -S archiso"
command -v pacman   >/dev/null 2>&1 || die "pacman not found"

# One dependency report, shared with the developer workflow (make check).
log "checking build host dependencies"
if ! "${SCRIPT_DIR}/check-dependencies.sh" --require-root; then
    die "build host is not ready; fix the FAIL lines above"
fi

# Run the complete offline profile gate before compiling assets or invoking
# mkarchiso. This catches broken units, boot flags, shell syntax and packaging
# paths before an expensive image build begins.
log "validating the complete OS profile"
if ! bash "${SCRIPT_DIR}/validate-profile.sh"; then
    die "profile validation failed; no ISO was built"
fi

for required in profiledef.sh packages.x86_64 pacman.conf airootfs efiboot syslinux; do
    [[ -e "${PROFILE_DIR}/${required}" ]] || die "profile is incomplete: missing ${required}"
done

if ! grep -qE '^\[multilib\]' "${PROFILE_DIR}/pacman.conf"; then
    die "pacman.conf must enable [multilib] (Steam and 32-bit drivers live there)"
fi

# Steam alone pulls several gigabytes; a half-built ISO is worse than a clear
# early failure.
# df implementations and container overlay filesystems differ. Disk-space
# reporting is advisory only; an unavailable measurement must never abort ISO
# creation under `set -euo pipefail`.
free_gb="$(df -Pk "$(dirname -- "$WORK_DIR")" 2>/dev/null | awk 'NR == 2 { if ($4 ~ /^[0-9]+$/) printf "%d", $4 / 1048576 }' || true)"
if [[ -n "$free_gb" ]] && (( free_gb > 0 )) && (( free_gb < MIN_FREE_GB )); then
    log "WARNING: only ${free_gb} GiB free in $(dirname -- "$WORK_DIR"); ${MIN_FREE_GB} GiB recommended"
fi

# ---- Hub (Module 3) --------------------------------------------------------
# The session runs /usr/local/bin/rcan-hub, so the ISO is only useful with it
# built. --no-hub exists for debugging a broken Hub build.
if (( BUILD_HUB )); then
    log "building RCAN Games Hub, graphical installer and rcan-helper"
    "${SCRIPT_DIR}/build-hub.sh" || die "Hub build failed; the session would have no client"
else
    log "WARNING: --no-hub given, the ISO will boot into the diagnostic status screen"
fi

mkdir -p -- "$WORK_DIR" "$OUT_DIR"
LOG_FILE="${OUT_DIR}/build-$(date -u +%Y%m%dT%H%M%SZ).log"
log "profile:    ${PROFILE_DIR}"
log "work dir:   ${WORK_DIR}"
log "output dir: ${OUT_DIR}"
log "build log:  ${LOG_FILE}"

# ---- build -----------------------------------------------------------------
set +e
mkarchiso -v -w "$WORK_DIR" -o "$OUT_DIR" "$PROFILE_DIR" 2>&1 | tee "$LOG_FILE"
status=${PIPESTATUS[0]}
set -e

if (( status != 0 )); then
    log "mkarchiso failed with status ${status}; see ${LOG_FILE}"
    log "the work directory is kept at ${WORK_DIR} for inspection"
    exit "$status"
fi

# ---- post-build verification ----------------------------------------------
mapfile -t isos < <(find "$OUT_DIR" -maxdepth 1 -name 'rcan-games-os-*.iso' -type f | sort)
(( ${#isos[@]} > 0 )) || die "mkarchiso reported success but no ISO was produced in ${OUT_DIR}"

iso="${isos[${#isos[@]}-1]}"
log "ISO:        ${iso} ($(du -h -- "$iso" | cut -f1))"

if command -v isoinfo >/dev/null 2>&1; then
    log "ISO label:  $(isoinfo -d -i "$iso" 2>/dev/null | awk -F': ' '/Volume id/ {print $2}')"
else
    log "isoinfo not installed (pacman -S cdrtools); label not verified"
fi

# Use Rock Ridge names: plain ISO9660 listings shorten names to 8.3 aliases
# (for example VMLINUZ_LINUX.;1), which are not the real boot-file paths.
# Capture the listing before grep so pipefail cannot turn grep's early exit
# into a false failure from isoinfo receiving SIGPIPE.
if command -v isoinfo >/dev/null 2>&1; then
    iso_contents="$(isoinfo -R -f -i "$iso" 2>/dev/null)" || die "could not read Rock Ridge ISO directory listing"
    iso_contains() {
        local needle="$1"
        grep -qiF -- "$needle" <<< "$iso_contents"
    }

    if iso_contains "/rcan/boot/x86_64/vmlinuz-linux"; then
        log "kernel present inside ISO: yes"
    else
        log "Rock Ridge ISO directory listing (first 120 entries) for diagnosis:"
        printf '%s\n' "$iso_contents" | sed -n '1,120p' >&2
        die "kernel not found inside the ISO (broken profile)"
    fi
    if iso_contains "/rcan/x86_64/airootfs.sfs"; then
        log "airootfs.sfs present inside ISO: yes"
    else
        die "airootfs.sfs not found inside the ISO"
    fi
fi

( cd "$OUT_DIR" && sha256sum -- "$(basename -- "$iso")" > "$(basename -- "$iso").sha256" )
log "checksum:   ${iso}.sha256"

log "verifying the image"
if ! bash "${SCRIPT_DIR}/verify-iso.sh" "$iso"; then
    die "ISO verification failed; the image is not finished"
fi

if (( KEEP == 0 )); then
    log "removing work directory ${WORK_DIR} (use --keep to keep it)"
    rm -rf -- "$WORK_DIR"
fi

log "done"
