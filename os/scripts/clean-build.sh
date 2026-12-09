#!/usr/bin/env bash
# RCAN Games OS - remove build output (Module 5)
#
# Deletes only paths this project creates: the mkarchiso work directory, the
# output directory and the staged Hub artefacts. It never touches the profile,
# the git tree or a user directory.
#
#   ./os/scripts/clean-build.sh              # work directory + Hub artefacts
#   ./os/scripts/clean-build.sh --out        # + out/*.iso and build logs
#   ./os/scripts/clean-build.sh --dry-run    # print what would be removed

set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
PROFILE_DIR="${REPO_DIR}/os/profile"
AIROOTFS="${PROFILE_DIR}/airootfs"

WORK_DIR="/var/tmp/rcan-archiso-work"
OUT_DIR="${REPO_DIR}/out"
CLEAN_OUT=0
DRY_RUN=0

for arg in "$@"; do
    case "$arg" in
        --out)     CLEAN_OUT=1 ;;
        --dry-run) DRY_RUN=1 ;;
        -h|--help)
            printf 'Usage: %s [--out] [--dry-run]\n' "$0"
            exit 0
            ;;
        *) printf 'unknown option: %s\n' "$arg" >&2; exit 2 ;;
    esac
done

remove() {
    local path="$1"
    [[ -e "$path" ]] || return 0
    if (( DRY_RUN )); then
        printf 'would remove: %s\n' "$path"
        return 0
    fi
    printf 'removing: %s\n' "$path"
    rm -rf -- "$path" || { printf 'cannot remove %s\n' "$path" >&2; return 1; }
}

status=0
remove "$WORK_DIR" || status=1

# Hub artefacts are copied into the profile by build-hub.sh; they are not
# tracked in git, so a stale binary must not survive a clean build.
remove "${AIROOTFS}/usr/local/bin/rcan-hub" || status=1
remove "${AIROOTFS}/usr/local/lib/rcan/rcan-helper" || status=1
remove "${AIROOTFS}/usr/local/share/rcan/hub" || status=1

if (( CLEAN_OUT )); then
    if [[ -d "$OUT_DIR" ]]; then
        find "$OUT_DIR" -maxdepth 1 -type f \
            \( -name 'rcan-games-os-*.iso' -o -name 'rcan-games-os-*.iso.sha256' \
               -o -name 'build-*.log' \) -print0 2>/dev/null \
            | while IFS= read -r -d '' file; do remove "$file" || exit 1; done || status=1
    fi
fi

exit "$status"
