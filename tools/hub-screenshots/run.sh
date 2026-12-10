#!/usr/bin/env bash
# Capture every RCAN Games Hub screen at 1920x1080.
#
# Headless: Qt "offscreen" platform with the software renderer, so no GPU, no
# display server and no gamepad are needed. Output goes to the directory given
# as the first argument (default: out/hub-screenshots).
#
# Requirements: cmake, ninja (or make), pkg-config, Qt 6 base + declarative,
# SDL3 development files.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
OUT_DIR="${1:-${REPO_ROOT}/out/hub-screenshots}"
BUILD_DIR="${RCAN_SCREENSHOT_BUILD_DIR:-${REPO_ROOT}/out/hub-screenshots-build}"
LOG_DIR="${REPO_ROOT}/out/logs"

mkdir -p "$OUT_DIR" "$LOG_DIR"

GENERATOR=()
if command -v ninja >/dev/null 2>&1; then
    GENERATOR=(-G Ninja)
fi

cmake -S "$SCRIPT_DIR" -B "$BUILD_DIR" "${GENERATOR[@]}" -DCMAKE_BUILD_TYPE=Release
cmake --build "$BUILD_DIR" --parallel "$(nproc)"

export QT_QPA_PLATFORM=offscreen
export QT_QUICK_BACKEND=software
export QT_ENABLE_HIGHDPI_SCALING=0

set +e
"$BUILD_DIR/rcan-hub-screenshots" "$OUT_DIR" "${REPO_ROOT}/os/hub/qml" \
    2>&1 | tee "${LOG_DIR}/hub-screenshots.log"
rc=${PIPESTATUS[0]}
set -e

echo "screenshots: ${OUT_DIR}"
echo "log:         ${LOG_DIR}/hub-screenshots.log"
exit "$rc"
