#!/usr/bin/env bash
# RCAN Games OS - build the Hub, graphical installer and privileged helper (Module 3)
#
# Compiles os/hub into the archiso profile so that mkarchiso packages prebuilt
# binaries. Building on the host (instead of inside the ISO chroot) keeps gcc,
# cmake and Qt headers out of the shipped image and makes the build cacheable.
#
# Requirements (Arch host):
#   pacman -S --needed base-devel cmake ninja pkgconf qt6-base qt6-declarative sdl3 librsvg xorg-xcursorgen
#
# Output (git-ignored build artifacts inside the profile):
#   os/profile/airootfs/usr/local/bin/rcan-hub
#   os/profile/airootfs/usr/local/bin/rcan-installer
#   os/profile/airootfs/usr/local/lib/rcan/rcan-helper
#   os/profile/airootfs/usr/local/share/rcan/hub/*.qml

set -euo pipefail

export RCAN_LOG_TAG="build-hub"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
HUB_SRC="$(cd -- "${SCRIPT_DIR}/../hub" && pwd)"
AIROOTFS="$(cd -- "${SCRIPT_DIR}/../profile/airootfs" && pwd)"
BUILD_DIR="${RCAN_HUB_BUILD_DIR:-/rcan-hub-build}"
STAGE_DIR="${BUILD_DIR}/stage"
CLEAN=0

log() { printf '[build-hub] %s\n' "$*" >&2; }
die() { printf '[build-hub] ERROR: %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'EOF'
Usage: ./os/scripts/build-hub.sh [--clean] [--build-dir DIR]

  --clean          remove the build directory first
  --build-dir DIR  CMake build directory (default /var/tmp/rcan-hub-build)
EOF
}

while (( $# )); do
    case "$1" in
        --clean)     CLEAN=1; shift ;;
        --build-dir) BUILD_DIR="${2:?--build-dir needs a path}"; STAGE_DIR="${BUILD_DIR}/stage"; shift 2 ;;
        -h|--help)   usage; exit 0 ;;
        *)           die "unknown option: $1" ;;
    esac
done

# ---- preflight -------------------------------------------------------------
for tool in cmake pkg-config rsvg-convert xcursorgen; do
    command -v "$tool" >/dev/null 2>&1 || {
        case "$tool" in
            rsvg-convert) die "rsvg-convert is missing; install the Arch package librsvg" ;;
            xcursorgen)   die "xcursorgen is missing; install the Arch package xorg-xcursorgen" ;;
            *)            die "$tool is not installed" ;;
        esac
    }
done

if ! command -v ninja >/dev/null 2>&1 && ! command -v make >/dev/null 2>&1; then
    die "neither ninja nor make is installed"
fi

if ! pkg-config --exists sdl3; then
    die "SDL3 development files not found. Install: pacman -S sdl3"
fi

if ! pkg-config --exists Qt6Core 2>/dev/null \
   && [[ ! -f /usr/lib/cmake/Qt6/Qt6Config.cmake ]] \
   && [[ ! -f /usr/lib64/cmake/Qt6/Qt6Config.cmake ]]; then
    die "Qt6 development files not found. Install: pacman -S qt6-base qt6-declarative"
fi

[[ -f "${HUB_SRC}/CMakeLists.txt" ]] || die "missing ${HUB_SRC}/CMakeLists.txt"
[[ -d "${HUB_SRC}/qml" ]] || die "missing ${HUB_SRC}/qml"

for qml in Main.qml Theme.qml Card.qml; do
    [[ -f "${HUB_SRC}/qml/${qml}" ]] || die "missing QML file: qml/${qml}"
done

(( CLEAN )) && rm -rf -- "$BUILD_DIR"
mkdir -p -- "$BUILD_DIR" "$STAGE_DIR"

GENERATOR=()
if command -v ninja >/dev/null 2>&1; then
    GENERATOR=(-G Ninja)
fi

log "source:  ${HUB_SRC}"
log "build:   ${BUILD_DIR}"

# ---- configure and build ---------------------------------------------------
cmake -S "$HUB_SRC" -B "$BUILD_DIR" "${GENERATOR[@]}" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX=/usr/local \
    -DRCAN_QML_DIR=/usr/local/share/rcan/hub

cmake --build "$BUILD_DIR" --parallel "$(nproc)"

# ---- stage -----------------------------------------------------------------
rm -rf -- "${STAGE_DIR:?}"
mkdir -p -- "$STAGE_DIR"

DESTDIR="$STAGE_DIR" cmake --install "$BUILD_DIR" --strip

for artifact in usr/local/bin/rcan-hub usr/local/bin/rcan-installer usr/local/lib/rcan/rcan-helper; do
    [[ -x "${STAGE_DIR}/${artifact}" ]] || die "build produced no ${artifact}"
done

[[ -f "${STAGE_DIR}/usr/local/share/rcan/hub/Main.qml" ]] \
    || die "build did not install the QML files"

[[ -s "${STAGE_DIR}/usr/local/share/rcan/hub/Installer.qml" ]] \
    || die "build did not install Installer.qml"

for logo in steam.svg epic.svg gog.svg xbox.svg; do
    [[ -s "${STAGE_DIR}/usr/local/share/rcan/logos/${logo}" ]] \
        || die "build did not install platform logo: ${logo}"
done

# ---- compile native Xcursor themes ----------------------------------------
# SVG files are editable source artwork; the live session needs Xcursor binary
# files. Compile all three accents into the staging tree on the build host.
bash "${SCRIPT_DIR}/build-cursors.sh" \
    "${HUB_SRC}/assets/cursors" \
    "${STAGE_DIR}/usr/share/icons"

# ---- copy into the profile -------------------------------------------------
install -Dm0755 "${STAGE_DIR}/usr/local/bin/rcan-hub"     "${AIROOTFS}/usr/local/bin/rcan-hub"
install -Dm0755 "${STAGE_DIR}/usr/local/bin/rcan-installer" "${AIROOTFS}/usr/local/bin/rcan-installer"
install -Dm0755 "${STAGE_DIR}/usr/local/lib/rcan/rcan-helper" "${AIROOTFS}/usr/local/lib/rcan/rcan-helper"

install -d -m0755 "${AIROOTFS}/usr/local/share/rcan/hub"
for qml in "${STAGE_DIR}"/usr/local/share/rcan/hub/*.qml; do
    install -Dm0644 "$qml" "${AIROOTFS}/usr/local/share/rcan/hub/$(basename -- "$qml")"
done

install -d -m0755 "${AIROOTFS}/usr/local/share/rcan/logos"
for logo in "${STAGE_DIR}"/usr/local/share/rcan/logos/*.svg; do
    install -Dm0644 "$logo" "${AIROOTFS}/usr/local/share/rcan/logos/$(basename -- "$logo")"
done

# Keep the RCAN identity and all cursor colour variants in the actual image
# root filesystem, not only in CMake's temporary staging directory.
for asset_dir in branding cursor-source; do
    source_dir="${STAGE_DIR}/usr/local/share/rcan/${asset_dir}"
    target_dir="${AIROOTFS}/usr/local/share/rcan/${asset_dir}"
    [[ -d "${source_dir}" ]] || die "build did not stage RCAN asset directory: ${asset_dir}"
    install -d -m0755 "${target_dir}"
    cp -a "${source_dir}/." "${target_dir}/"
done

# Install the compiled cursor themes where Xcursor and Wayland toolkits look
# for system icon themes. Keep SVG sources separately for future edits.
install -d -m0755 "${AIROOTFS}/usr/share/icons"
cp -a "${STAGE_DIR}/usr/share/icons/RCAN-"* "${AIROOTFS}/usr/share/icons/"

[[ -s "${AIROOTFS}/usr/share/icons/RCAN-Cyan/cursors/left_ptr" ]] \
    || die "native RCAN-Cyan Xcursor theme was not installed"
[[ -s "${AIROOTFS}/usr/share/icons/RCAN-Red/cursors/left_ptr" ]] \
    || die "native RCAN-Red Xcursor theme was not installed"
[[ -s "${AIROOTFS}/usr/share/icons/RCAN-Yellow/cursors/left_ptr" ]] \
    || die "native RCAN-Yellow Xcursor theme was not installed"

[[ -s "${AIROOTFS}/usr/local/share/rcan/branding/rcan-games-os-horizontal.svg" ]] \
    || die "RCAN Games OS horizontal logo was not copied into the image"
[[ -s "${AIROOTFS}/usr/local/share/rcan/branding/rcan-os-app-icon.svg" ]] \
    || die "RCAN Games OS app icon was not copied into the image"

for colour in cyan red yellow; do
    [[ -s "${AIROOTFS}/usr/local/share/rcan/cursor-source/${colour}/left_ptr.svg" ]] \
        || die "RCAN ${colour} cursor artwork was not copied into the image"
    [[ -s "${AIROOTFS}/usr/local/share/rcan/cursor-source/${colour}/index.theme" ]] \
        || die "RCAN ${colour} cursor theme metadata was not copied into the image"
done

# ---- verify ----------------------------------------------------------------
file "${AIROOTFS}/usr/local/bin/rcan-hub" | grep -q 'ELF 64-bit' \
    || die "rcan-hub is not a 64-bit ELF binary"
file "${AIROOTFS}/usr/local/bin/rcan-installer" | grep -q 'ELF 64-bit' \
    || die "rcan-installer is not a 64-bit ELF binary"

log "installed: rcan-hub, rcan-installer, rcan-helper, $(ls -1 "${AIROOTFS}/usr/local/share/rcan/hub" | wc -l) QML files, $(find "${AIROOTFS}/usr/local/share/rcan/logos" -maxdepth 1 -name '*.svg' | wc -l) platform logos"

if command -v qmllint >/dev/null 2>&1; then
    log "validating staged QML files with qmllint"
    for qml in "${AIROOTFS}/usr/local/share/rcan/hub/"*.qml; do
        [[ -f "$qml" ]] || continue
        qmllint "$qml" || die "QML validation failed: $qml"
    done
else
    warn "qmllint is not installed; QML syntax validation was skipped"
fi

log "done"
