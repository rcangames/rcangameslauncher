# shellcheck shell=bash
# RCAN Games OS - Wine / Proton compatibility helpers (Module 4)
#
# Sourced by rcan-compat, rcan-launch and rcan-install helpers. Never executed
# directly: no shebang, no side effects beyond function definitions.
#
# Layout (all inside the player's own data, never in system directories):
#
#   $RCAN_COMPAT_HOME/                      = $XDG_DATA_HOME/rcan
#     prefixes/<name>/prefix/               = WINEPREFIX
#     prefixes/<name>/prefix.conf           = engine, version, arguments
#     prefixes/<name>/backup.tar.zst        = last backup
#     proton-ge/<tag>/                      = user Proton-GE install
#     games/<name>.conf                     = per application launch arguments
#
# Nothing here needs root. A prefix is owned by the player, so a game that
# writes into its own prefix cannot touch system files.

if [[ -n "${RCAN_COMPAT_SH:-}" ]]; then
    return 0
fi
RCAN_COMPAT_SH=1

RCAN_COMPAT_COMPONENTS="/usr/local/share/rcan/compat-components.conf"

rcan_compat_home() {
    local base="${XDG_DATA_HOME:-${HOME}/.local/share}"
    printf '%s/rcan' "$base"
}

rcan_compat_prefix_root() {
    printf '%s/prefixes' "$(rcan_compat_home)"
}

rcan_compat_proton_root() {
    printf '%s/proton-ge' "$(rcan_compat_home)"
}

# A prefix name becomes a directory name and a JSON key, so it is restricted
# to a small alphabet. No dots: ".." must never be a valid name.
rcan_compat_valid_name() {
    [[ "${1:-}" =~ ^[a-z0-9][a-z0-9_-]{0,31}$ ]]
}

rcan_compat_prefix_dir() {
    printf '%s/%s/prefix' "$(rcan_compat_prefix_root)" "$1"
}

rcan_compat_conf_path() {
    printf '%s/%s/prefix.conf' "$(rcan_compat_prefix_root)" "$1"
}

# rcan_compat_read_conf <name> <key>
rcan_compat_read_conf() {
    local file
    file="$(rcan_compat_conf_path "$1")"
    [[ -r "$file" ]] || return 1
    awk -F= -v k="$2" '$1 == k { print substr($0, length(k) + 2); exit }' "$file"
}

rcan_compat_write_conf() {
    local name="$1" engine="$2" version="$3" created="$4" args="$5"
    local file
    file="$(rcan_compat_conf_path "$name")"
    {
        printf '# RCAN Games OS compatibility prefix (written by rcan-compat)\n'
        printf 'engine=%s\n' "$engine"
        printf 'version=%s\n' "$version"
        printf 'created=%s\n' "$created"
        printf 'args=%s\n' "$args"
    } > "$file"
}

# Absolute path of the wine binary for an engine selection, or nothing.
rcan_compat_wine_binary() {
    if ! rcan_have wine; then
        return 1
    fi
    command -v wine
}

# Absolute path of a user Proton-GE build, or nothing.
# rcan_compat_proton_binary <tag>
rcan_compat_proton_binary() {
    local tag="${1:-}" root
    root="$(rcan_compat_proton_root)"
    [[ -n "$tag" ]] || return 1
    [[ -x "$root/$tag/proton" ]] || return 1
    printf '%s' "$root/$tag/proton"
}

# Installed Proton-GE tags, newest name last (sorted by version).
rcan_compat_proton_tags() {
    local root
    root="$(rcan_compat_proton_root)"
    [[ -d "$root" ]] || return 0
    find "$root" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | sort -V
}

# Prefixes, one per line: name|engine|version|created
rcan_compat_list() {
    local root dir name engine version created
    root="$(rcan_compat_prefix_root)"
    [[ -d "$root" ]] || return 0
    for dir in "$root"/*/; do
        [[ -d "$dir" ]] || continue
        name="$(basename "$dir")"
        rcan_compat_valid_name "$name" || continue
        engine="$(rcan_compat_read_conf "$name" engine || true)"
        version="$(rcan_compat_read_conf "$name" version || true)"
        created="$(rcan_compat_read_conf "$name" created || true)"
        printf '%s|%s|%s|%s\n' "$name" "${engine:-unknown}" "${version:-unknown}" "${created:-unknown}"
    done
}

# DXVK and VKD3D-Proton live inside the Proton build. Report the real files
# that make a Direct3D 9/10/11/12 title start; never a guessed version string.
rcan_compat_dxvk_state() {
    local tag root file found=""
    root="$(rcan_compat_proton_root)"
    while IFS= read -r tag; do
        [[ -n "$tag" ]] || continue
        for file in "files/lib64/wine/dxvk/d3d11.dll" "files/lib/wine/dxvk/d3d11.dll"; do
            if [[ -f "$root/$tag/$file" ]]; then
                printf '%s (DXVK, %s)\n' "$tag" "$file"
                found=1
                break 2
            fi
        done
    done < <(rcan_compat_proton_tags)
    [[ -n "$found" ]] && return 0

    if [[ -d /usr/share/dxvk ]]; then
        printf 'system DXVK present in /usr/share/dxvk\n'
        return 0
    fi
    printf 'not installed\n'
    return 1
}

rcan_compat_vkd3d_state() {
    local tag root file
    root="$(rcan_compat_proton_root)"
    while IFS= read -r tag; do
        [[ -n "$tag" ]] || continue
        for file in "files/lib64/wine/vkd3d-proton/d3d12.dll" "files/lib/wine/vkd3d-proton/d3d12.dll"; do
            if [[ -f "$root/$tag/$file" ]]; then
                printf '%s (VKD3D-Proton, %s)\n' "$tag" "$file"
                return 0
            fi
        done
    done < <(rcan_compat_proton_tags)
    printf 'not installed\n'
    return 1
}

rcan_compat_steam_state() {
    if [[ -x /usr/bin/steam ]]; then
        printf 'installed (/usr/bin/steam)\n'
    else
        printf 'not installed\n'
    fi
}

rcan_compat_heroic_state() {
    if ! rcan_have flatpak; then
        printf 'flatpak not installed\n'
        return 1
    fi
    if flatpak info --user com.heroicgameslauncher.hgl >/dev/null 2>&1; then
        printf 'installed (flatpak, user)\n'
        return 0
    fi
    if flatpak info --system com.heroicgameslauncher.hgl >/dev/null 2>&1; then
        printf 'installed (flatpak, system)\n'
        return 0
    fi
    printf 'not installed\n'
    return 1
}

# Environment for one prefix. Sets WINEPREFIX and, for Proton, the Steam
# compatibility variables Proton itself reads. Echo-free: callers use `eval`.
# rcan_compat_export_env <name>
rcan_compat_export_env() {
    local name="$1" engine version dir
    engine="$(rcan_compat_read_conf "$name" engine || true)"
    version="$(rcan_compat_read_conf "$name" version || true)"
    dir="$(rcan_compat_prefix_dir "$name")"

    export WINEPREFIX="$dir"
    export WINEARCH="win64"
    export WINEDEBUG="${WINEDEBUG:--all}"
    export WINEDLLOVERRIDES="${WINEDLLOVERRIDES:-mscoree,mshtml=}"
    export RCAN_PREFIX="$name"

    case "$engine" in
        proton)
            export STEAM_COMPAT_CLIENT_INSTALL_PATH="${STEAM_COMPAT_CLIENT_INSTALL_PATH:-$HOME/.steam/steam}"
            export STEAM_COMPAT_DATA_PATH="$dir"
            export PROTON_VERSION="$version"
            ;;
        wine) ;;
        *)
            return 1
            ;;
    esac
    return 0
}
