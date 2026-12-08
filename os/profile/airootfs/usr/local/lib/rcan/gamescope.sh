# shellcheck shell=bash
# RCAN Games OS - gamescope argument builder.
#
# The installed gamescope version is the authority on which options exist.
# Nothing here is assumed: --help is parsed once and every option is added
# only when the binary advertises it. This is what keeps the session bootable
# on Arch's rolling gamescope, where flags are added and removed between
# releases.

if [[ -n "${RCAN_GAMESCOPE_SH:-}" ]]; then
    return 0
fi
RCAN_GAMESCOPE_SH=1

RCAN_GS_HELP=""

rcan_gs_load_help() {
    if [[ -n "$RCAN_GS_HELP" ]]; then
        return 0
    fi
    if ! rcan_have gamescope; then
        return 1
    fi
    RCAN_GS_HELP="$(gamescope --help 2>&1 || true)"
    [[ -n "$RCAN_GS_HELP" ]]
}

# rcan_gs_supports <option-as-printed-by---help>
# Matches the long option name textually, e.g. "--adaptive-sync".
rcan_gs_supports() {
    local needle="${1:?option required}"
    rcan_gs_load_help || return 1
    printf '%s\n' "$RCAN_GS_HELP" | grep -Fq -- "$needle"
}

rcan_gs_version() {
    if ! rcan_have gamescope; then
        printf 'not installed'
        return 0
    fi
    gamescope --version 2>&1 | head -n1
}

# Chooses the backend, then appends each optional flag only if supported.
# Result is stored in the global array RCAN_GS_ARGS (never echoed, so that
# arguments containing spaces stay intact).
rcan_gs_build_args() {
    RCAN_GS_ARGS=()

    if ! rcan_gs_load_help; then
        rcan_err "gamescope is not installed or 'gamescope --help' failed"
        return 1
    fi

    # ---- backend ----------------------------------------------------------
    local backend="${RCAN_GAMESCOPE_BACKEND:-auto}"
    if [[ "${RCAN_NESTED:-0}" == "1" ]]; then
        backend="wayland"
    elif [[ "$backend" == "auto" ]]; then
        if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
            backend="wayland"
        else
            backend="drm"
        fi
    fi

    if rcan_gs_supports "--backend"; then
        case "$backend" in
            drm|wayland)
                RCAN_GS_ARGS+=(--backend "$backend")
                ;;
            *)
                rcan_warn "unknown gamescope backend '${backend}', using the built-in default"
                ;;
        esac
    else
        rcan_warn "installed gamescope has no --backend option; using its default backend"
    fi

    # ---- xwayland ---------------------------------------------------------
    # Not every release exposes --xwayland (newer ones always start it).
    if rcan_gs_supports "--xwayland"; then
        RCAN_GS_ARGS+=(--xwayland)
    fi

    # ---- output resolution ------------------------------------------------
    local width="${RCAN_DISPLAY_WIDTH:-0}"
    local height="${RCAN_DISPLAY_HEIGHT:-0}"
    if (( width > 0 && height > 0 )); then
        if rcan_gs_supports "--output-width" && rcan_gs_supports "--output-height"; then
            RCAN_GS_ARGS+=(--output-width "$width" --output-height "$height")
        else
            rcan_warn "configured ${width}x${height} ignored: installed gamescope has no --output-width/--output-height"
        fi
    fi

    # ---- refresh rate -----------------------------------------------------
    # In DRM/embedded mode the refresh rate is part of the display mode that
    # gamescope picks; -r/--nested-refresh only exists for nested testing and
    # must not be used, because in embedded mode -r means "frame rate limit"
    # and would cap the game.
    local refresh="${RCAN_REFRESH_RATE:-0}"
    if (( refresh > 0 )); then
        if [[ "$backend" == "wayland" ]] && rcan_gs_supports "--nested-refresh"; then
            RCAN_GS_ARGS+=(--nested-refresh "$refresh")
        else
            rcan_log "refresh rate ${refresh}Hz: embedded mode follows the display's preferred mode; value not applied"
        fi
    fi

    # ---- variable refresh rate -------------------------------------------
    local vrr="${RCAN_ADAPTIVE_SYNC:-auto}"
    if [[ "$vrr" != "off" && "$vrr" != "0" ]]; then
        if rcan_gs_supports "--adaptive-sync"; then
            RCAN_GS_ARGS+=(--adaptive-sync)
        elif [[ "$vrr" == "on" || "$vrr" == "1" ]]; then
            rcan_warn "adaptive sync requested but this gamescope has no --adaptive-sync"
        fi
    fi

    # ---- HDR --------------------------------------------------------------
    local hdr="${RCAN_HDR:-auto}"
    if [[ "$hdr" == "on" || "$hdr" == "1" ]]; then
        if rcan_gs_supports "--hdr-enabled"; then
            RCAN_GS_ARGS+=(--hdr-enabled)
        else
            rcan_warn "HDR requested but this gamescope has no --hdr-enabled"
        fi
    fi

    # ---- scaler -----------------------------------------------------------
    case "${RCAN_SCALER:-none}" in
        fsr)
            if rcan_gs_supports "--filter"; then
                RCAN_GS_ARGS+=(--filter fsr)
            else
                rcan_warn "FSR requested but this gamescope has no --filter"
            fi
            ;;
        nis)
            if rcan_gs_supports "--filter"; then
                RCAN_GS_ARGS+=(--filter nis)
            else
                rcan_warn "NIS requested but this gamescope has no --filter"
            fi
            ;;
        integer|stretch)
            if rcan_gs_supports "--scaler"; then
                RCAN_GS_ARGS+=(--scaler "${RCAN_SCALER}")
            else
                rcan_warn "scaler '${RCAN_SCALER}' requested but this gamescope has no --scaler"
            fi
            ;;
        none|off|"") ;;
        *)
            rcan_warn "unknown scaler '${RCAN_SCALER}', ignoring"
            ;;
    esac

    # ---- Steam integration ------------------------------------------------
    # --steam changes focus handling for the Steam client only; the Hub must
    # not use it. rcan-launch adds it for store launches (Module 4).
    if [[ "${RCAN_GS_STEAM:-0}" == "1" ]] && rcan_gs_supports "--steam"; then
        RCAN_GS_ARGS+=(--steam)
    fi

    return 0
}
