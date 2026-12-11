#!/usr/bin/env bash
# Build RCAN SVG cursor artwork into native Xcursor themes.
#
# Usage: build-cursors.sh <cursor-source-dir> <icon-theme-output-dir>
# Build-host requirements: librsvg (rsvg-convert), xorg-xcursorgen.
set -euo pipefail

SOURCE_DIR="${1:?usage: build-cursors.sh SOURCE_DIR OUTPUT_ICON_DIR}"
OUTPUT_DIR="${2:?usage: build-cursors.sh SOURCE_DIR OUTPUT_ICON_DIR}"

for tool in rsvg-convert xcursorgen; do
    command -v "$tool" >/dev/null 2>&1 || {
        printf '[build-cursors] ERROR: %s is required (Arch packages: librsvg xorg-xcursorgen)\n' "$tool" >&2
        exit 1
    }
done

[[ -d "$SOURCE_DIR" ]] || {
    printf '[build-cursors] ERROR: cursor source directory not found: %s\n' "$SOURCE_DIR" >&2
    exit 1
}

TEMP_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEMP_DIR"' EXIT

# Hotspots are expressed in the 64x64 source coordinate space. The pointer
# tip and pointing-finger tip are deliberately kept at their actual artwork
# tips; centred symbols use the canvas centre.
hotspot_for() {
    case "$1" in
        left_ptr) printf '8 5' ;;
        hand2) printf '30 8' ;;
        *) printf '32 32' ;;
    esac
}

for colour in cyan red yellow; do
    source_theme="${SOURCE_DIR}/${colour}"
    [[ -d "$source_theme" ]] || {
        printf '[build-cursors] ERROR: missing colour source: %s\n' "$source_theme" >&2
        exit 1
    }

    theme_name="RCAN-${colour^}"
    theme_dir="${OUTPUT_DIR}/${theme_name}"
    cursor_dir="${theme_dir}/cursors"
    mkdir -p "$cursor_dir"

    for svg in "$source_theme"/*.svg; do
        [[ -f "$svg" ]] || continue
        cursor_name="$(basename "$svg" .svg)"
        read -r hot_x hot_y < <(hotspot_for "$cursor_name")
        config="${TEMP_DIR}/${colour}-${cursor_name}.conf"
        : > "$config"

        for size in 32 48 64; do
            png="${TEMP_DIR}/${colour}-${cursor_name}-${size}.png"
            rsvg-convert --format=png --width="$size" --height="$size" "$svg" > "$png"
            printf '%s %s %s %s\n' "$size" \
                "$(( hot_x * size / 64 ))" "$(( hot_y * size / 64 ))" "$png" >> "$config"
        done

        xcursorgen "$config" "${cursor_dir}/${cursor_name}"
    done

    # Standard Xcursor names used by Wayland clients and toolkits. The source
    # artwork stays canonical; aliases only map standard cursor roles to it.
    for alias in default arrow; do ln -sfn left_ptr "${cursor_dir}/${alias}"; done
    for alias in pointer pointing_hand; do ln -sfn hand2 "${cursor_dir}/${alias}"; done
    ln -sfn wait "${cursor_dir}/watch"
    ln -sfn text "${cursor_dir}/ibeam"
    ln -sfn cross "${cursor_dir}/crosshair"
    ln -sfn size_hor "${cursor_dir}/ew-resize"
    ln -sfn size_hor "${cursor_dir}/col-resize"
    ln -sfn size_ver "${cursor_dir}/ns-resize"
    ln -sfn size_ver "${cursor_dir}/row-resize"
    ln -sfn size_fdiag "${cursor_dir}/nwse-resize"
    ln -sfn size_fdiag "${cursor_dir}/nesw-resize"
    ln -sfn horizontal_drag "${cursor_dir}/ew-scroll"
    ln -sfn vertical_drag "${cursor_dir}/ns-scroll"
    ln -sfn not-allowed "${cursor_dir}/no-drop"
    ln -sfn grabbing "${cursor_dir}/closedhand"

    cat > "${theme_dir}/index.theme" <<EOF
[Icon Theme]
Name=RCAN ${colour^}
Comment=RCAN Games OS metallic cursor theme with ${colour} accents
EOF

    [[ -s "${cursor_dir}/left_ptr" ]] || {
        printf '[build-cursors] ERROR: failed to create %s left_ptr cursor\n' "$theme_name" >&2
        exit 1
    }
    printf '[build-cursors] built %s (%s cursor files)\n' "$theme_name" \
        "$(find "$cursor_dir" -maxdepth 1 -type f | wc -l | tr -d ' ')"
done

printf '[build-cursors] all three native Xcursor themes are ready\n'
