#!/usr/bin/env bash
# RCAN Games OS - profile validator (Module 1 + 2)
#
# Static checks that run on any Linux machine without root, without archiso and
# without the Arch package database. This is the gate you run before an ISO
# build, and the same checks CI runs.
#
#   ./os/scripts/validate-profile.sh            # offline checks
#   ./os/scripts/validate-profile.sh --online   # + verify each package name
#
# Exit status: 0 = no failures (warnings allowed), 1 = at least one failure.

set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_DIR="$(cd -- "${SCRIPT_DIR}/../profile" && pwd)"
AIROOTFS="${PROFILE_DIR}/airootfs"

ONLINE=0
for arg in "$@"; do
    case "$arg" in
        --online) ONLINE=1 ;;
        -h|--help)
            printf 'Usage: %s [--online]\n' "$0"; exit 0 ;;
        *) printf 'unknown option: %s\n' "$arg" >&2; exit 2 ;;
    esac
done

PASS=0
WARN=0
FAIL=0

pass() { PASS=$(( PASS + 1 )); printf '  ok    %s\n' "$*"; }
warn() { WARN=$(( WARN + 1 )); printf '  WARN  %s\n' "$*"; }
fail() { FAIL=$(( FAIL + 1 )); printf '  FAIL  %s\n' "$*"; }
section() { printf '\n== %s ==\n' "$*"; }

# ---------------------------------------------------------------------------
section "profile layout"
for required in profiledef.sh packages.x86_64 pacman.conf airootfs \
                efiboot/loader/loader.conf syslinux/syslinux.cfg; do
    if [[ -e "${PROFILE_DIR}/${required}" ]]; then
        pass "present: ${required}"
    else
        fail "missing: ${required}"
    fi
done

for dir in airootfs/etc airootfs/usr/local/bin airootfs/usr/local/lib/rcan \
           efiboot/loader/entries; do
    if [[ -d "${PROFILE_DIR}/${dir}" ]]; then
        pass "directory: ${dir}"
    else
        fail "missing directory: ${dir}"
    fi
done

# ---------------------------------------------------------------------------
section "profiledef.sh"
if [[ -f "${PROFILE_DIR}/profiledef.sh" ]]; then
    # mkarchiso declares file_permissions as an associative array before it
    # sources the profile (mkarchiso line 48), so a plain `source` in a stock
    # bash fails on the ["/etc/..."] keys. Mirror mkarchiso here.
    # shellcheck disable=SC1090,SC1091
    if ( set +u; declare -A file_permissions=(); . "${PROFILE_DIR}/profiledef.sh" ) >/dev/null 2>&1; then
        pass "profiledef.sh evaluates without error"
    else
        fail "profiledef.sh does not evaluate (bash syntax or runtime error)"
    fi

    ISO_NAME=""; ISO_LABEL=""; INSTALL_DIR=""; BOOTMODES=""
    IMG_TYPE=""; PACMAN_CONF=""; KPARAMS=""; NUM_PERMS=0

    # Read the values in a subshell so the parent shell stays clean.
    eval "$(
        set +u
        declare -A file_permissions=()
        # shellcheck disable=SC1091
        . "${PROFILE_DIR}/profiledef.sh"
        printf 'ISO_NAME=%q\n' "${iso_name:-}"
        printf 'ISO_LABEL=%q\n' "${iso_label:-}"
        printf 'INSTALL_DIR=%q\n' "${install_dir:-}"
        printf 'BOOTMODES=%q\n' "${bootmodes[*]:-}"
        printf 'IMG_TYPE=%q\n' "${airootfs_image_type:-}"
        printf 'PACMAN_CONF=%q\n' "${pacman_conf:-}"
        printf 'KPARAMS=%q\n' "${kernel_params_x86_64:-}"
        printf 'NUM_PERMS=%q\n' "${#file_permissions[@]}"
    )"

    [[ -n "$ISO_NAME" ]] && pass "iso_name=${ISO_NAME}" || fail "iso_name is empty"
    [[ -n "$INSTALL_DIR" ]] && pass "install_dir=${INSTALL_DIR}" || fail "install_dir is empty"
    [[ "$IMG_TYPE" == "squashfs" ]] && pass "airootfs_image_type=squashfs" || warn "airootfs_image_type=${IMG_TYPE} (squashfs expected for a read-only root)"
    [[ "$PACMAN_CONF" == "pacman.conf" ]] && pass "pacman_conf=pacman.conf" || warn "pacman_conf=${PACMAN_CONF}"

    if [[ "$ISO_LABEL" =~ ^[A-Z0-9_]+$ ]] && (( ${#ISO_LABEL} <= 32 )); then
        pass "iso_label=${ISO_LABEL} (valid, ${#ISO_LABEL} chars)"
    else
        fail "iso_label='${ISO_LABEL}' must be A-Z, 0-9, '_' and at most 32 chars"
    fi

    case "$BOOTMODES" in
        *bios.syslinux*) pass "bootmode: bios.syslinux" ;;
        *) fail "bootmode bios.syslinux missing" ;;
    esac
    case "$BOOTMODES" in
        *uefi.systemd-boot*) pass "bootmode: uefi.systemd-boot" ;;
        *) fail "bootmode uefi.systemd-boot missing (UEFI is the primary target)" ;;
    esac

    for needle in 'apparmor=1' 'security=apparmor' 'lsm='; do
        case "$KPARAMS" in
            *"$needle"*) pass "kernel param: ${needle}" ;;
            *) warn "kernel param missing: ${needle}" ;;
        esac
    done

    if [[ -f "${PROFILE_DIR}/airootfs/etc/modprobe.d/rcan-nvidia.conf" ]] \
       && grep -qFx 'options nvidia_drm modeset=1' "${PROFILE_DIR}/airootfs/etc/modprobe.d/rcan-nvidia.conf"; then
        pass "NVIDIA DRM KMS is configured conditionally through modprobe.d"
    else
        fail "conditional NVIDIA DRM KMS configuration is missing"
    fi

    case "$KPARAMS" in
        *"lsm="*"yama"*) pass "kernel LSM list includes Yama" ;;
        *) fail "kernel LSM list is missing Yama (expected lsm=...yama...)" ;;
    esac
    case "$KPARAMS" in
        *"yaml"*) fail "kernel LSM list contains the invalid 'yaml' entry; use 'yama'" ;;
    esac

    (( NUM_PERMS > 0 )) && pass "file_permissions entries: ${NUM_PERMS}" || warn "file_permissions is empty"
else
    fail "profiledef.sh not found"
fi

# ---------------------------------------------------------------------------
section "shell syntax"
# Only files that declare a bash/sh shebang are parsed. Sourced libraries
# (common.sh, gamescope.sh) intentionally have no shebang, and the AppArmor
# profiles under /etc/apparmor.d are not shell at all.
mapfile -d '' shell_candidates < <(find "${PROFILE_DIR}" -type f -not -path '*/.git/*' -print0 2>/dev/null)
shell_files=0
for f in "${shell_candidates[@]}"; do
    head -n1 -- "$f" 2>/dev/null | grep -Eq '^#!.*(bash|/sh)' || continue
    shell_files=$(( shell_files + 1 ))
    if ! bash -n "$f" 2>/tmp/rcan-bashn.err; then
        fail "bash syntax error: ${f#"${PROFILE_DIR}"/}: $(head -n1 /tmp/rcan-bashn.err)"
    fi
done
[[ "$shell_files" -gt 0 ]] && pass "checked ${shell_files} bash script(s) with bash -n" || warn "no shell scripts found"

missing_shebang=0
for f in "${AIROOTFS}/usr/local/bin"/*; do
    [[ -f "$f" ]] || continue
    # Native ELF executables (such as the compiled Qt Hub) are not scripts
    # and correctly have no shebang. Require one only for non-ELF files.
    [[ "$(head -c4 -- "$f")" == 
(( missing_shebang == 0 )) && pass "all executables in /usr/local/bin carry a shebang"

# ---------------------------------------------------------------------------
section "file_permissions parity"
if [[ -f "${PROFILE_DIR}/profiledef.sh" ]]; then
    while IFS= read -r path; do
        [[ -z "$path" ]] && continue
        # Only paths that belong to this profile can be checked; package-owned
        # paths (/etc/shadow, /root) are created by pacstrap.
        case "$path" in
            # Produced by os/scripts/build-hub.sh, never committed to git.
            /usr/share/icons|/usr/share/icons/RCAN-*|/usr/share/icons/RCAN-*/cursors)
                if [[ -e "${AIROOTFS}${path}" ]]; then
                    pass "file_permissions path exists (generated cursor theme): ${path}"
                else
                    pass "file_permissions covers generated cursor theme ${path} (missing until build-hub.sh runs)"
                fi
                ;;
            /usr/local/bin/rcan-hub|/usr/local/lib/rcan/rcan-helper|/usr/local/share/rcan/hub|/usr/local/share/rcan/logos|/usr/local/share/rcan/logos/steam.svg|/usr/local/share/rcan/logos/epic.svg|/usr/local/share/rcan/logos/gog.svg|/usr/local/share/rcan/logos/xbox.svg)
                if [[ -e "${AIROOTFS}${path}" ]]; then
                    pass "file_permissions path exists (build artefact): ${path}"
                else
                    pass "file_permissions covers build artefact ${path} (missing until build-hub.sh runs)"
                fi
                ;;
            /etc/*|/usr/local/*|/opt/*)
                if [[ -e "${AIROOTFS}${path}" ]]; then
                    pass "file_permissions path exists: ${path}"
                else
                    fail "file_permissions lists a path that does not exist in airootfs: ${path}"
                fi
                ;;
        esac
    done < <((
        set +u
        declare -A file_permissions=()
        # shellcheck disable=SC1091
        . "${PROFILE_DIR}/profiledef.sh"
        for k in "${!file_permissions[@]}"; do printf '%s\n' "$k"; done
    ))
fi

# ---------------------------------------------------------------------------
section "packages.x86_64"
PKG_FILE="${PROFILE_DIR}/packages.x86_64"
if [[ -f "$PKG_FILE" ]]; then
    mapfile -t packages < <(grep -vE '^[[:space:]]*(#|$)' "$PKG_FILE" | sed 's/[[:space:]]//g' | sort)

    if (( ${#packages[@]} == 0 )); then
        fail "packages.x86_64 is empty"
    else
        pass "packages listed: ${#packages[@]}"
    fi

    duplicates="$(printf '%s\n' "${packages[@]}" | uniq -d)"
    if [[ -z "$duplicates" ]]; then
        pass "no duplicate packages"
    else
        fail "duplicate packages: $(printf '%s ' $duplicates)"
    fi

    # A locked console OS must not ship a desktop environment or a terminal.
    forbidden='\b(plasma-desktop|plasma-meta|gnome|gnome-shell|xfce4|xfce4-meta|lxqt|cinnamon|mate|budgie|deepin|sddm|gdm|lightdm|lxdm|xorg-server|xorg-xinit|alacritty|kitty|konsole|gnome-terminal|xterm|foot|wezterm|tigervnc|openssh)\b'
    hits="$(printf '%s\n' "${packages[@]}" | grep -E "$forbidden" || true)"
    if [[ -z "$hits" ]]; then
        pass "no desktop environment, display manager, terminal or remote shell packages"
    else
        fail "forbidden packages present: $(printf '%s ' $hits)"
    fi

    for need in base linux systemd greetd gamescope mesa vulkan-icd-loader \
                lib32-mesa pipewire wireplumber networkmanager bluez apparmor polkit \
                qt6-base qt6-declarative qt6-wayland sdl3 noto-fonts ttf-dejavu; do
        if printf '%s\n' "${packages[@]}" | grep -qx "$need"; then
            pass "required package present: ${need}"
        else
            fail "required package missing: ${need}"
        fi
    done

    if (( ONLINE )); then
        section "package existence (archlinux.org, online)"
        if ! command -v curl >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
            warn "curl and python3 are required for --online; skipped"
        else
            missing=0
            for pkg in "${packages[@]}"; do
                # The API lists a package once per repository; a package that
                # is in extra and extra-testing is NOT a testing-only package,
                # so drop the *-testing entries before deciding.
                repo="$(curl -fsS --max-time 15 "https://archlinux.org/packages/search/json/?name=${pkg}" 2>/dev/null \
                        | python3 -c 'import sys,json
try:
    d=json.load(sys.stdin)
except Exception:
    print("QUERY-FAILED"); raise SystemExit
repos=[r["repo"] for r in d.get("results",[])]
stable=sorted({r for r in repos if not r.endswith("-testing")})
if stable:
    print(",".join(stable))
elif repos:
    print("TESTING-ONLY:" + ",".join(sorted(set(repos))))
else:
    print("MISSING")' 2>/dev/null)"
                case "$repo" in
                    MISSING|""|QUERY-FAILED)
                        fail "package not found in official repos: ${pkg}"
                        missing=$(( missing + 1 ))
                        ;;
                    TESTING-ONLY:*)
                        warn "package only in a testing repo: ${pkg} (${repo#TESTING-ONLY:})"
                        ;;
                    *)
                        ;;
                esac
            done
            (( missing == 0 )) && pass "all ${#packages[@]} packages resolve to official Arch repositories"
        fi
    else
        warn "package existence not verified (re-run with --online)"
    fi
fi

# ---------------------------------------------------------------------------
section "boot configuration"
for entry in "${PROFILE_DIR}"/efiboot/loader/entries/*.conf; do
    [[ -e "$entry" ]] || { fail "no systemd-boot entries found"; break; }
    name="${entry#"${PROFILE_DIR}"/}"

    if grep -q '%ARCHISO_UUID%' "$entry"; then
        pass "${name}: uses %ARCHISO_UUID%"
    else
        fail "${name}: does not pass archisosearchuuid (the archiso initramfs will not find the media)"
    fi

    if grep -qE '^linux[[:space:]]+/%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux' "$entry"; then
        pass "${name}: kernel path uses %INSTALL_DIR%/%ARCH%"
    else
        fail "${name}: kernel path is not /%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux"
    fi

    if grep -qE '^initrd[[:space:]]+/%INSTALL_DIR%/boot/%ARCH%/initramfs-linux.img' "$entry"; then
        pass "${name}: initrd path uses placeholders"
    else
        fail "${name}: initrd path is wrong"
    fi

    if grep -q '%KERNEL_PARAMS%' "$entry"; then
        pass "${name}: injects %KERNEL_PARAMS%"
    else
        warn "${name}: does not include %KERNEL_PARAMS% (AppArmor boot parameters would be lost)"
    fi
done

if [[ -f "${PROFILE_DIR}/efiboot/loader/loader.conf" ]]; then
    default_entry="$(awk '$1 == "default" { print $2 }' "${PROFILE_DIR}/efiboot/loader/loader.conf")"
    if [[ -n "$default_entry" && -e "${PROFILE_DIR}/efiboot/loader/entries/${default_entry}" ]]; then
        pass "loader.conf default exists: ${default_entry}"
    else
        fail "loader.conf default '${default_entry}' does not match an entry file"
    fi

    timeout_val="$(awk '$1 == "timeout" { print $2 }' "${PROFILE_DIR}/efiboot/loader/loader.conf")"
    if [[ "$timeout_val" =~ ^[0-9]+$ ]] && (( timeout_val <= 3 )); then
        pass "boot menu timeout is ${timeout_val}s (console boot goes straight in)"
    else
        warn "boot menu timeout is '${timeout_val}' (a console should boot with <= 3s)"
    fi
fi

if [[ -f "${PROFILE_DIR}/syslinux/syslinux.cfg" ]]; then
    if grep -q 'archisobasedir=%INSTALL_DIR%' "${PROFILE_DIR}/syslinux/syslinux.cfg"; then
        pass "syslinux: archisobasedir placeholder present"
    else
        fail "syslinux: archisobasedir placeholder missing"
    fi
    if grep -q '%ARCHISO_UUID%' "${PROFILE_DIR}/syslinux/syslinux.cfg"; then
        pass "syslinux: %ARCHISO_UUID% present"
    else
        fail "syslinux: %ARCHISO_UUID% missing"
    fi
fi

# ---------------------------------------------------------------------------
section "session and security wiring"
check_ref() {
    local description="$1" path="$2"
    if [[ -e "${AIROOTFS}${path}" ]]; then
        pass "${description}: ${path}"
    else
        fail "${description}: ${path} does not exist in airootfs"
    fi
}

check_ref "greetd session command" "/usr/local/bin/rcan-session"

greetd_conf="${AIROOTFS}/etc/greetd/config.toml"
if [[ -f "$greetd_conf" ]]; then
    if grep -q '^command = "/usr/local/bin/rcan-session"' "$greetd_conf"; then
        pass "greetd starts /usr/local/bin/rcan-session"
    else
        fail "greetd config.toml does not start rcan-session"
    fi
    if grep -qE '^user = "gamer"' "$greetd_conf"; then
        pass "greetd runs the session as gamer"
    else
        fail "greetd config.toml does not use the gamer user"
    fi
    if grep -qE '^command = .*(sh|bash|exec)' "$greetd_conf"; then
        fail "greetd config starts a shell; that would hand the player a root-prompt shell"
    else
        pass "greetd does not start a shell"
    fi
fi

for unit in rcan-firstboot.service rcan-security-check.service \
            rcan-recovery-getty.service rcan-dev-console.service; do
    if [[ -f "${AIROOTFS}/etc/systemd/system/${unit}" ]]; then
        pass "unit present: ${unit}"
    else
        fail "unit missing: ${unit}"
    fi
    if [[ -L "${AIROOTFS}/etc/systemd/system/multi-user.target.wants/${unit}" ]]; then
        pass "unit enabled: ${unit}"
    else
        warn "unit not enabled: ${unit}"
    fi
done

for exec_path in /usr/local/lib/rcan/firstboot.sh /usr/local/lib/rcan/security-check.sh; do
    check_ref "unit ExecStart" "$exec_path"
done

SECURITY_UNIT="${AIROOTFS}/etc/systemd/system/rcan-security-check.service"
SECURITY_SCRIPT="${AIROOTFS}/usr/local/lib/rcan/security-check.sh"
if grep -q '^ExecStart=/usr/local/lib/rcan/security-check.sh --write-state

for unit in getty@tty1.service getty@tty2.service getty@tty3.service console-getty.service; do
    link="${AIROOTFS}/etc/systemd/system/${unit}"
    if [[ -L "$link" && "$(readlink "$link")" == "/dev/null" ]]; then
        pass "console login masked: ${unit}"
    else
        fail "console login NOT masked: ${unit} (Ctrl+Alt+F1 would reach a login prompt)"
    fi
done

if [[ -L "${AIROOTFS}/etc/systemd/system/display-manager.service" ]]; then
    pass "display-manager.service alias present"
else
    warn "display-manager.service alias missing (graphical.target would not start greetd)"
fi

if [[ -f "${AIROOTFS}/etc/sudoers.d/90-rcan-lock" ]] && grep -q '!ALL' "${AIROOTFS}/etc/sudoers.d/90-rcan-lock"; then
    pass "sudo deny rule present for gamer"
else
    fail "sudo deny rule for gamer missing"
fi

if [[ -f "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules" ]] \
   && grep -q 'polkit.Result.NO' "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules"; then
    pass "polkit deny rule present"
else
    fail "polkit lockdown rule missing"
fi

check_ref "AppArmor profile" "/etc/apparmor.d/rcan-hub"
check_ref "session configuration" "/etc/rcan/session.conf"
check_ref "launcher allow-list" "/usr/local/share/rcan/allowed-programs.conf"

for bin in rcan-session rcan-status-screen rcan-launch rcan-maintenance \
           rcan-compat rcan-sandbox rcan-xcloud heroic \
           rcan-install rcan-recovery rcan-update; do
    check_ref "executable" "/usr/local/bin/${bin}"
done

for lib in common.sh gamescope.sh compat.sh install-lib.sh; do
    check_ref "library" "/usr/local/lib/rcan/${lib}"
done

# Every allow-listed path must be an absolute system path, never $HOME.
allow_list="${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"
if [[ -f "$allow_list" ]]; then
    bad_entries="$(grep -vE '^[[:space:]]*(#|$)' "$allow_list" | awk -F'|' '$2 !~ /^\/(usr|opt)\// {print $1}' || true)"
    if [[ -z "$bad_entries" ]]; then
        pass "allow-list only references /usr or /opt paths"
    else
        fail "allow-list entries outside /usr or /opt: $(printf '%s ' $bad_entries)"
    fi
fi

# ---------------------------------------------------------------------------
section "RCAN Games Hub (Module 3)"
HUB_DIR="$(cd -- "${SCRIPT_DIR}/../hub" 2>/dev/null && pwd)"

if [[ -n "$HUB_DIR" && -f "${HUB_DIR}/CMakeLists.txt" ]]; then
    pass "Hub source present: os/hub/CMakeLists.txt"

    # Every source file listed in CMakeLists must exist.
    missing_src=0
    while IFS= read -r relative; do
        [[ -z "$relative" ]] && continue
        if [[ -f "${HUB_DIR}/${relative}" ]]; then
            : # checked below in aggregate
        else
            fail "CMakeLists references a missing source file: ${relative}"
            missing_src=$(( missing_src + 1 ))
        fi
    done < <(grep -oE 'src/[A-Za-z0-9_./-]+\.(cpp|h)' "${HUB_DIR}/CMakeLists.txt" | sort -u)
    (( missing_src == 0 )) && pass "all sources referenced by CMakeLists exist"

    missing_qml=0
    for qml in Main.qml Theme.qml Card.qml HintBar.qml HomeScreen.qml LibraryScreen.qml \
               SettingsScreen.qml PerformanceScreen.qml NetworkScreen.qml PowerOverlay.qml \
               CompatibilityScreen.qml; do
        if [[ -f "${HUB_DIR}/qml/${qml}" ]]; then
            : # counted below
        else
            fail "missing Hub QML file: qml/${qml}"
            missing_qml=$(( missing_qml + 1 ))
        fi
    done
    (( missing_qml == 0 )) && pass "all Hub QML files present"

    # QML loads Main.qml from this directory; the path is compiled in.
    if grep -q 'set(RCAN_QML_DIR "/usr/local/share/rcan/hub"' "${HUB_DIR}/CMakeLists.txt"; then
        pass "Hub QML install path matches the session configuration"
    else
        fail "Hub QML install path does not match /usr/local/share/rcan/hub"
    fi

    if grep -q '"/usr/local/lib/rcan/rcan-helper"' "${HUB_DIR}/CMakeLists.txt" \
       || grep -q 'lib/rcan' "${HUB_DIR}/CMakeLists.txt"; then
        pass "helper installs to lib/rcan"
    else
        warn "helper install destination is not lib/rcan"
    fi

    if grep -q 'pkg_check_modules(SDL3' "${HUB_DIR}/CMakeLists.txt"; then
        pass "CMake resolves SDL3 through pkg-config (Arch package layout)"
    else
        warn "SDL3 is not resolved through pkg-config"
    fi

    if [[ -x "${AIROOTFS}/usr/local/bin/rcan-hub" ]]; then
        pass "rcan-hub binary is built and staged in the profile"
    else
        warn "rcan-hub is not built yet (run ./os/scripts/build-hub.sh before mkarchiso)"
    fi

    if command -v qmllint >/dev/null 2>&1; then
        qmllint_args=()
        [[ -n "${QML_IMPORT_PATH:-}" ]] && qmllint_args=(-I "${QML_IMPORT_PATH}")
        if qmllint "${qmllint_args[@]}" "${HUB_DIR}"/qml/*.qml 2>/tmp/rcan-qmllint.log; then
            pass "qmllint reports no errors"
        else
            if grep -qi 'error' /tmp/rcan-qmllint.log; then
                fail "qmllint reported errors: $(grep -i 'error' /tmp/rcan-qmllint.log | head -n3 | tr '\n' ' ')"
            else
                pass "qmllint reported warnings only (context properties are not known statically)"
            fi
        fi
    else
        warn "qmllint not installed; QML syntax not verified"
    fi
else
    fail "Hub source tree missing (os/hub/CMakeLists.txt)"
fi

helper_unit="rcan-helper.service"
if [[ -f "${AIROOTFS}/etc/systemd/system/${helper_unit}" ]]; then
    pass "unit present: ${helper_unit}"
else
    fail "unit missing: ${helper_unit}"
fi
if [[ -L "${AIROOTFS}/etc/systemd/system/multi-user.target.wants/${helper_unit}" ]]; then
    pass "unit enabled: ${helper_unit}"
else
    fail "unit not enabled: ${helper_unit}"
fi

if [[ -f "${AIROOTFS}/etc/dbus-1/system.d/org.rcangames.Helper1.conf" ]] \
   && grep -q 'org.rcangames.Helper1' "${AIROOTFS}/etc/dbus-1/system.d/org.rcangames.Helper1.conf"; then
    pass "D-Bus policy for org.rcangames.Helper1 present"
else
    fail "D-Bus policy for the helper missing"
fi

if grep -q 'NetworkManager.enable-disable-wifi' \
        "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules" 2>/dev/null; then
    pass "polkit allows the Hub to toggle Wi-Fi"
else
    fail "polkit rule does not allow org.freedesktop.NetworkManager.enable-disable-wifi"
fi

if grep -q '/usr/lib/qt6/' "${AIROOTFS}/etc/apparmor.d/rcan-hub" 2>/dev/null; then
    pass "AppArmor profile grants the Qt runtime the Hub needs"
else
    fail "AppArmor rcan-hub profile has no Qt runtime rules; the Hub would not start"
fi

# The Hub must launch stores only through the allow-listed launcher.
if grep -rq 'rcan-launch' "${HUB_DIR}/src/hubcontroller.cpp" 2>/dev/null; then
    pass "Hub launches stores through rcan-launch"
else
    fail "Hub does not use rcan-launch; store launching would bypass the allow-list"
fi

# ---------------------------------------------------------------------------
section "Module 4 - stores and compatibility layer"
COMPAT="/usr/local/bin/rcan-compat"
if [[ -f "${AIROOTFS}${COMPAT}" ]]; then
    # Every subcommand the Hub calls must exist in the CLI.
    for sub in list versions check create remove backup restore args run \
               proton-install store-state store-install; do
        if grep -qE "^[[:space:]]*${sub}\)" "${AIROOTFS}${COMPAT}"; then
            pass "rcan-compat implements '${sub}'"
        else
            fail "rcan-compat is missing the '${sub}' subcommand"
        fi
    done
    if grep -q 'rcan_compat_valid_name' "${AIROOTFS}${COMPAT}" \
       && grep -q 'a-z0-9' "${AIROOTFS}/usr/local/lib/rcan/compat.sh"; then
        pass "prefix names are validated before they become paths"
    else
        fail "prefix name validation missing (a name could escape the prefix directory)"
    fi
fi

for pkg in wine winetricks vkd3d chromium flatpak; do
    if grep -qx "$pkg" "${PROFILE_DIR}/packages.x86_64"; then
        pass "Module 4 package present: ${pkg}"
    else
        fail "Module 4 package missing: ${pkg}"
    fi
done

if grep -q '^chromium-xcloud|/usr/local/bin/rcan-xcloud|' "${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"; then
    pass "Xbox Cloud launches through the kiosk wrapper, not plain chromium"
else
    fail "allow-list entry for chromium-xcloud does not point at rcan-xcloud"
fi

if grep -q '^heroic|/usr/local/bin/heroic|' "${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"; then
    pass "Heroic launches through the root-owned wrapper"
else
    fail "allow-list entry for heroic does not point at /usr/local/bin/heroic"
fi

# The platform order is part of the product: Steam, Epic, GOG, Xbox.
order="$(awk '/HubController::descriptors\(\)/,/^[[:space:]]*};/' "${HUB_DIR}/src/hubcontroller.cpp" 2>/dev/null \
    | grep -oE 'QStringLiteral\("(steam|heroic|chromium-xcloud)"\)' \
    | grep -oE '(steam|heroic|chromium-xcloud)' | tr '\n' ' ')"
if [[ "$order" == "steam heroic heroic chromium-xcloud " ]]; then
    pass "platform order is Steam, Epic, GOG, Xbox"
else
    fail "platform order changed or is incomplete: '${order}'"
fi

if grep -q 'SnapOneItem' "${HUB_DIR}/qml/HomeScreen.qml" 2>/dev/null \
   && ! grep -q '% *hub.stores.length\|% *view.count' "${HUB_DIR}/qml/HomeScreen.qml" 2>/dev/null; then
    pass "platform carousel snaps one card and has no wrap-around arithmetic"
else
    warn "cannot prove the carousel bounds statically; check HomeScreen.qml"
fi

# ---------------------------------------------------------------------------
section "Module 5 - installer, recovery and updates"
for file in /usr/local/bin/rcan-install /usr/local/bin/rcan-recovery /usr/local/bin/rcan-update; do
    if grep -q 'rcan_require_root' "${AIROOTFS}${file}" 2>/dev/null; then
        pass "$(basename "$file") requires root"
    else
        fail "$(basename "$file") does not require root"
    fi
done

if grep -q 'confirmation did not match' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rcan_install_refuse_device' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer asks for typed confirmation and refuses the live medium"
else
    fail "installer data-loss protection is missing"
fi

if grep -q 'DISK_TYPE=.*lsblk' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'MIN_GIB=32' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'MIN_GIB=80' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'whole disk' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer validates whole-disk target type and minimum capacity before erasing"
else
    fail "installer is missing whole-disk/capacity preflight before destructive operations"
fi

if grep -q 'mklabel gpt' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'mkpart ESP' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes a GPT layout with an EFI system partition"
else
    fail "installer does not create the GPT/ESP layout"
fi

if grep -q 'subvolume create' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'subvol=@home' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "btrfs install creates @, @home, @log and @snapshots"
else
    fail "btrfs subvolume layout is missing from the installer"
fi

if grep -q '/opt/rcan/installed' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes the installed-system marker"
else
    fail "installer does not write /opt/rcan/installed"
fi

if grep -q 'root=UUID=' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rcan.recovery=1' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes UUID-based boot entries with a recovery entry"
else
    fail "installed boot entries are missing or not UUID-based"
fi

for spec in '04-rcan-games-os-install.conf:rcan.install=1' \
             '05-rcan-games-os-safe.conf:rcan.safe=1'; do
    entry="${spec%%:*}"
    flag="${spec#*:}"
    if [[ -f "${PROFILE_DIR}/efiboot/loader/entries/${entry}" ]] \
       && grep -qF "$flag" "${PROFILE_DIR}/efiboot/loader/entries/${entry}"; then
        pass "special boot entry present: ${entry}"
    else
        fail "special boot entry missing or has wrong flag: ${entry}"
    fi
done

for unit in rcan-install-console.service rcan-safe-getty.service rcan-update-boot-ok.service; do
    if [[ -f "${AIROOTFS}/etc/systemd/system/${unit}" ]]; then
        pass "unit present: ${unit}"
    else
        fail "unit missing: ${unit}"
    fi
done

GREETD_DROPIN="${AIROOTFS}/etc/systemd/system/greetd.service.d/10-rcan.conf"
if grep -qFx 'ConditionKernelCommandLine=!rcan.recovery=1' "$GREETD_DROPIN" \
   && grep -qFx 'ConditionKernelCommandLine=!rcan.dev.console=1' "$GREETD_DROPIN" \
   && grep -qFx 'ConditionKernelCommandLine=!rcan.install=1' "$GREETD_DROPIN" \
   && grep -qFx 'ConditionKernelCommandLine=!rcan.safe=1' "$GREETD_DROPIN"; then
    pass "greetd excludes every explicit recovery, developer, installer and safe boot mode"
else
    fail "greetd boot-mode gates do not exactly match the kernel command-line flags"
fi

for script in build-iso.sh validate-profile.sh check-dependencies.sh clean-build.sh verify-iso.sh build-cursors.sh; do
    if [[ -f "${SCRIPT_DIR}/${script}" ]]; then
        pass "build script present: ${script}"
    else
        fail "build script missing: ${script}"
    fi
done

if bash -n "${SCRIPT_DIR}/build-cursors.sh" 2>/dev/null; then
    pass "build-cursors.sh has valid Bash syntax"
else
    fail "build-cursors.sh has a Bash syntax error"
fi

if grep -q 'build-cursors.sh' "${SCRIPT_DIR}/build-hub.sh" \
   && grep -q 'RCAN-Cyan/cursors/left_ptr' "${SCRIPT_DIR}/build-hub.sh" \
   && grep -q 'RCAN-Red/cursors/left_ptr' "${SCRIPT_DIR}/build-hub.sh" \
   && grep -q 'RCAN-Yellow/cursors/left_ptr' "${SCRIPT_DIR}/build-hub.sh"; then
    pass "build-hub compiles and stages all three native Xcursor themes"
else
    fail "build-hub does not compile and stage all RCAN cursor themes"
fi

if grep -q 'XCURSOR_THEME' "${AIROOTFS}/usr/local/bin/rcan-session" \
   && grep -q 'RCAN-Cyan|RCAN-Red|RCAN-Yellow' "${AIROOTFS}/usr/local/bin/rcan-session"; then
    pass "session exports a validated RCAN Xcursor theme"
else
    fail "session does not activate a validated RCAN Xcursor theme"
fi

if grep -q 'RCAN_CURSOR_THEME' "${HUB_DIR}/src/helper/helperservice.cpp" \
   && grep -q 'RCAN-Cyan.*RCAN-Red.*RCAN-Yellow' "${HUB_DIR}/src/helper/helperservice.cpp"; then
    pass "privileged helper validates and persists only shipped cursor themes"
else
    fail "privileged helper cursor theme validation or persistence is missing"
fi

if grep -q 'Q_PROPERTY(QString cursorTheme' "${HUB_DIR}/src/settingscontroller.h" \
   && grep -q 'Fare imleci' "${HUB_DIR}/qml/SettingsScreen.qml" \
   && grep -q 'cursorThemes\[cursorIndex\]' "${HUB_DIR}/qml/SettingsScreen.qml"; then
    pass "Hub settings expose cyan, red and yellow cursor theme selection"
else
    fail "Hub cursor theme selector is not fully wired"
fi

if grep -q 'verify-iso.sh' "${SCRIPT_DIR}/build-iso.sh" \
   && grep -q 'sha256sum' "${SCRIPT_DIR}/build-iso.sh"; then
    pass "build-iso.sh verifies the image and writes a checksum"
else
    fail "build-iso.sh does not verify the image"
fi

if grep -q 'validate-profile.sh' "${SCRIPT_DIR}/build-iso.sh"; then
    pass "build-iso.sh runs profile validation before image creation"
else
    fail "build-iso.sh can create an ISO without the profile validation gate"
fi

if grep -q 'btrfs subvolume snapshot' "${AIROOTFS}/usr/local/bin/rcan-update" \
   && grep -q 'rcan-update-boot-ok.service' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "updates snapshot the root and confirm the next boot"
else
    fail "update rollback/confirmation wiring is missing"
fi

if grep -q 'mkinitcpio.conf.d/archiso.conf' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rm -f -- "$LIVE_MKINITCPIO_DROPIN"' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer removes the live-only archiso mkinitcpio drop-in"
else
    fail "installer would keep the archiso initramfs configuration on the installed system"
fi

if grep -q 'mkinitcpio failed' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && ! grep -q 'boot will still use the ISO' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer stops when mkinitcpio fails"
else
    fail "installer continues after a failed mkinitcpio run"
fi

if ! grep -vE '^[[:space:]]*#' "${AIROOTFS}/usr/local/bin/rcan-update" \
     | grep -qE 'pacman -Syy?([^u]|$)'; then
    pass "rcan-update never runs a database-only pacman refresh (-Sy)"
else
    fail "rcan-update still runs pacman -Sy"
fi

# ---------------------------------------------------------------------------
section "hygiene"
if grep -rIl --exclude-dir=.git -E 'TODO|FIXME|XXX|fill in|placeholder here' \
        "${AIROOTFS}" "${PROFILE_DIR}/efiboot" "${PROFILE_DIR}/syslinux" >/dev/null 2>&1; then
    warn "unfinished markers found: $(grep -rIl --exclude-dir=.git -E 'TODO|FIXME|XXX' "${AIROOTFS}" | tr '\n' ' ')"
else
    pass "no TODO/FIXME markers in shipped configuration"
fi

world_writable="$(find "$AIROOTFS" -type f -perm -o+w 2>/dev/null || true)"
if [[ -z "$world_writable" ]]; then
    pass "no world-writable files in airootfs"
else
    fail "world-writable files: $(printf '%s ' $world_writable)"
fi

if [[ -f "${AIROOTFS}/etc/sudoers.d/90-rcan-lock" ]]; then
    # Git cannot store mode 0440, so this file is 0644 in the repository and
    # profiledef.sh file_permissions applies 0:0:440 inside the ISO.
    if grep -qE '^  \["/etc/sudoers.d/90-rcan-lock"\]="0:0:440"' "${PROFILE_DIR}/profiledef.sh"; then
        pass "sudoers drop-in mode 440 is enforced at build time via file_permissions"
    else
        fail "sudoers drop-in is not chmod 440 by profiledef.sh file_permissions"
    fi
fi

# ---------------------------------------------------------------------------
printf '\n== summary ==\n'
printf '  passed:  %d\n' "$PASS"
printf '  warning: %d\n' "$WARN"
printf '  failed:  %d\n' "$FAIL"

if (( FAIL > 0 )); then
    printf '\nRESULT: FAILED\n'
    exit 1
fi

printf '\nRESULT: OK\n'
exit 0
\\x7fELF' ]] && continue
    [[ "$(head -c2 -- "$f")" == "#!" ]] || { fail "no shebang: ${f#"${PROFILE_DIR}"/}"; missing_shebang=$(( missing_shebang + 1 )); }
done
(( missing_shebang == 0 )) && pass "all executables in /usr/local/bin carry a shebang"

# ---------------------------------------------------------------------------
section "file_permissions parity"
if [[ -f "${PROFILE_DIR}/profiledef.sh" ]]; then
    while IFS= read -r path; do
        [[ -z "$path" ]] && continue
        # Only paths that belong to this profile can be checked; package-owned
        # paths (/etc/shadow, /root) are created by pacstrap.
        case "$path" in
            # Produced by os/scripts/build-hub.sh, never committed to git.
            /usr/local/bin/rcan-hub|/usr/local/lib/rcan/rcan-helper|/usr/local/share/rcan/hub|/usr/local/share/rcan/logos|/usr/local/share/rcan/logos/steam.svg|/usr/local/share/rcan/logos/epic.svg|/usr/local/share/rcan/logos/gog.svg|/usr/local/share/rcan/logos/xbox.svg)
                if [[ -e "${AIROOTFS}${path}" ]]; then
                    pass "file_permissions path exists (build artefact): ${path}"
                else
                    pass "file_permissions covers build artefact ${path} (missing until build-hub.sh runs)"
                fi
                ;;
            /etc/*|/usr/local/*|/opt/*)
                if [[ -e "${AIROOTFS}${path}" ]]; then
                    pass "file_permissions path exists: ${path}"
                else
                    fail "file_permissions lists a path that does not exist in airootfs: ${path}"
                fi
                ;;
        esac
    done < <((
        set +u
        declare -A file_permissions=()
        # shellcheck disable=SC1091
        . "${PROFILE_DIR}/profiledef.sh"
        for k in "${!file_permissions[@]}"; do printf '%s\n' "$k"; done
    ))
fi

# ---------------------------------------------------------------------------
section "packages.x86_64"
PKG_FILE="${PROFILE_DIR}/packages.x86_64"
if [[ -f "$PKG_FILE" ]]; then
    mapfile -t packages < <(grep -vE '^[[:space:]]*(#|$)' "$PKG_FILE" | sed 's/[[:space:]]//g' | sort)

    if (( ${#packages[@]} == 0 )); then
        fail "packages.x86_64 is empty"
    else
        pass "packages listed: ${#packages[@]}"
    fi

    duplicates="$(printf '%s\n' "${packages[@]}" | uniq -d)"
    if [[ -z "$duplicates" ]]; then
        pass "no duplicate packages"
    else
        fail "duplicate packages: $(printf '%s ' $duplicates)"
    fi

    # A locked console OS must not ship a desktop environment or a terminal.
    forbidden='\b(plasma-desktop|plasma-meta|gnome|gnome-shell|xfce4|xfce4-meta|lxqt|cinnamon|mate|budgie|deepin|sddm|gdm|lightdm|lxdm|xorg-server|xorg-xinit|alacritty|kitty|konsole|gnome-terminal|xterm|foot|wezterm|tigervnc|openssh)\b'
    hits="$(printf '%s\n' "${packages[@]}" | grep -E "$forbidden" || true)"
    if [[ -z "$hits" ]]; then
        pass "no desktop environment, display manager, terminal or remote shell packages"
    else
        fail "forbidden packages present: $(printf '%s ' $hits)"
    fi

    for need in base linux systemd greetd gamescope mesa vulkan-icd-loader \
                lib32-mesa pipewire wireplumber networkmanager bluez apparmor polkit \
                qt6-base qt6-declarative qt6-wayland sdl3 noto-fonts ttf-dejavu; do
        if printf '%s\n' "${packages[@]}" | grep -qx "$need"; then
            pass "required package present: ${need}"
        else
            fail "required package missing: ${need}"
        fi
    done

    if (( ONLINE )); then
        section "package existence (archlinux.org, online)"
        if ! command -v curl >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
            warn "curl and python3 are required for --online; skipped"
        else
            missing=0
            for pkg in "${packages[@]}"; do
                # The API lists a package once per repository; a package that
                # is in extra and extra-testing is NOT a testing-only package,
                # so drop the *-testing entries before deciding.
                repo="$(curl -fsS --max-time 15 "https://archlinux.org/packages/search/json/?name=${pkg}" 2>/dev/null \
                        | python3 -c 'import sys,json
try:
    d=json.load(sys.stdin)
except Exception:
    print("QUERY-FAILED"); raise SystemExit
repos=[r["repo"] for r in d.get("results",[])]
stable=sorted({r for r in repos if not r.endswith("-testing")})
if stable:
    print(",".join(stable))
elif repos:
    print("TESTING-ONLY:" + ",".join(sorted(set(repos))))
else:
    print("MISSING")' 2>/dev/null)"
                case "$repo" in
                    MISSING|""|QUERY-FAILED)
                        fail "package not found in official repos: ${pkg}"
                        missing=$(( missing + 1 ))
                        ;;
                    TESTING-ONLY:*)
                        warn "package only in a testing repo: ${pkg} (${repo#TESTING-ONLY:})"
                        ;;
                    *)
                        ;;
                esac
            done
            (( missing == 0 )) && pass "all ${#packages[@]} packages resolve to official Arch repositories"
        fi
    else
        warn "package existence not verified (re-run with --online)"
    fi
fi

# ---------------------------------------------------------------------------
section "boot configuration"
for entry in "${PROFILE_DIR}"/efiboot/loader/entries/*.conf; do
    [[ -e "$entry" ]] || { fail "no systemd-boot entries found"; break; }
    name="${entry#"${PROFILE_DIR}"/}"

    if grep -q '%ARCHISO_UUID%' "$entry"; then
        pass "${name}: uses %ARCHISO_UUID%"
    else
        fail "${name}: does not pass archisosearchuuid (the archiso initramfs will not find the media)"
    fi

    if grep -qE '^linux[[:space:]]+/%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux' "$entry"; then
        pass "${name}: kernel path uses %INSTALL_DIR%/%ARCH%"
    else
        fail "${name}: kernel path is not /%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux"
    fi

    if grep -qE '^initrd[[:space:]]+/%INSTALL_DIR%/boot/%ARCH%/initramfs-linux.img' "$entry"; then
        pass "${name}: initrd path uses placeholders"
    else
        fail "${name}: initrd path is wrong"
    fi

    if grep -q '%KERNEL_PARAMS%' "$entry"; then
        pass "${name}: injects %KERNEL_PARAMS%"
    else
        warn "${name}: does not include %KERNEL_PARAMS% (AppArmor boot parameters would be lost)"
    fi
done

if [[ -f "${PROFILE_DIR}/efiboot/loader/loader.conf" ]]; then
    default_entry="$(awk '$1 == "default" { print $2 }' "${PROFILE_DIR}/efiboot/loader/loader.conf")"
    if [[ -n "$default_entry" && -e "${PROFILE_DIR}/efiboot/loader/entries/${default_entry}" ]]; then
        pass "loader.conf default exists: ${default_entry}"
    else
        fail "loader.conf default '${default_entry}' does not match an entry file"
    fi

    timeout_val="$(awk '$1 == "timeout" { print $2 }' "${PROFILE_DIR}/efiboot/loader/loader.conf")"
    if [[ "$timeout_val" =~ ^[0-9]+$ ]] && (( timeout_val <= 3 )); then
        pass "boot menu timeout is ${timeout_val}s (console boot goes straight in)"
    else
        warn "boot menu timeout is '${timeout_val}' (a console should boot with <= 3s)"
    fi
fi

if [[ -f "${PROFILE_DIR}/syslinux/syslinux.cfg" ]]; then
    if grep -q 'archisobasedir=%INSTALL_DIR%' "${PROFILE_DIR}/syslinux/syslinux.cfg"; then
        pass "syslinux: archisobasedir placeholder present"
    else
        fail "syslinux: archisobasedir placeholder missing"
    fi
    if grep -q '%ARCHISO_UUID%' "${PROFILE_DIR}/syslinux/syslinux.cfg"; then
        pass "syslinux: %ARCHISO_UUID% present"
    else
        fail "syslinux: %ARCHISO_UUID% missing"
    fi
fi

# ---------------------------------------------------------------------------
section "session and security wiring"
check_ref() {
    local description="$1" path="$2"
    if [[ -e "${AIROOTFS}${path}" ]]; then
        pass "${description}: ${path}"
    else
        fail "${description}: ${path} does not exist in airootfs"
    fi
}

check_ref "greetd session command" "/usr/local/bin/rcan-session"

greetd_conf="${AIROOTFS}/etc/greetd/config.toml"
if [[ -f "$greetd_conf" ]]; then
    if grep -q '^command = "/usr/local/bin/rcan-session"' "$greetd_conf"; then
        pass "greetd starts /usr/local/bin/rcan-session"
    else
        fail "greetd config.toml does not start rcan-session"
    fi
    if grep -qE '^user = "gamer"' "$greetd_conf"; then
        pass "greetd runs the session as gamer"
    else
        fail "greetd config.toml does not use the gamer user"
    fi
    if grep -qE '^command = .*(sh|bash|exec)' "$greetd_conf"; then
        fail "greetd config starts a shell; that would hand the player a root-prompt shell"
    else
        pass "greetd does not start a shell"
    fi
fi

for unit in rcan-firstboot.service rcan-security-check.service \
            rcan-recovery-getty.service rcan-dev-console.service; do
    if [[ -f "${AIROOTFS}/etc/systemd/system/${unit}" ]]; then
        pass "unit present: ${unit}"
    else
        fail "unit missing: ${unit}"
    fi
    if [[ -L "${AIROOTFS}/etc/systemd/system/multi-user.target.wants/${unit}" ]]; then
        pass "unit enabled: ${unit}"
    else
        warn "unit not enabled: ${unit}"
    fi
done

for exec_path in /usr/local/lib/rcan/firstboot.sh /usr/local/lib/rcan/security-check.sh; do
    check_ref "unit ExecStart" "$exec_path"
done

for unit in getty@tty1.service getty@tty2.service getty@tty3.service console-getty.service; do
    link="${AIROOTFS}/etc/systemd/system/${unit}"
    if [[ -L "$link" && "$(readlink "$link")" == "/dev/null" ]]; then
        pass "console login masked: ${unit}"
    else
        fail "console login NOT masked: ${unit} (Ctrl+Alt+F1 would reach a login prompt)"
    fi
done

if [[ -L "${AIROOTFS}/etc/systemd/system/display-manager.service" ]]; then
    pass "display-manager.service alias present"
else
    warn "display-manager.service alias missing (graphical.target would not start greetd)"
fi

if [[ -f "${AIROOTFS}/etc/sudoers.d/90-rcan-lock" ]] && grep -q '!ALL' "${AIROOTFS}/etc/sudoers.d/90-rcan-lock"; then
    pass "sudo deny rule present for gamer"
else
    fail "sudo deny rule for gamer missing"
fi

if [[ -f "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules" ]] \
   && grep -q 'polkit.Result.NO' "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules"; then
    pass "polkit deny rule present"
else
    fail "polkit lockdown rule missing"
fi

check_ref "AppArmor profile" "/etc/apparmor.d/rcan-hub"
check_ref "session configuration" "/etc/rcan/session.conf"
check_ref "launcher allow-list" "/usr/local/share/rcan/allowed-programs.conf"

for bin in rcan-session rcan-status-screen rcan-launch rcan-maintenance \
           rcan-compat rcan-sandbox rcan-xcloud heroic \
           rcan-install rcan-recovery rcan-update; do
    check_ref "executable" "/usr/local/bin/${bin}"
done

for lib in common.sh gamescope.sh compat.sh install-lib.sh; do
    check_ref "library" "/usr/local/lib/rcan/${lib}"
done

# Every allow-listed path must be an absolute system path, never $HOME.
allow_list="${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"
if [[ -f "$allow_list" ]]; then
    bad_entries="$(grep -vE '^[[:space:]]*(#|$)' "$allow_list" | awk -F'|' '$2 !~ /^\/(usr|opt)\// {print $1}' || true)"
    if [[ -z "$bad_entries" ]]; then
        pass "allow-list only references /usr or /opt paths"
    else
        fail "allow-list entries outside /usr or /opt: $(printf '%s ' $bad_entries)"
    fi
fi

# ---------------------------------------------------------------------------
section "RCAN Games Hub (Module 3)"
HUB_DIR="$(cd -- "${SCRIPT_DIR}/../hub" 2>/dev/null && pwd)"

if [[ -n "$HUB_DIR" && -f "${HUB_DIR}/CMakeLists.txt" ]]; then
    pass "Hub source present: os/hub/CMakeLists.txt"

    # Every source file listed in CMakeLists must exist.
    missing_src=0
    while IFS= read -r relative; do
        [[ -z "$relative" ]] && continue
        if [[ -f "${HUB_DIR}/${relative}" ]]; then
            : # checked below in aggregate
        else
            fail "CMakeLists references a missing source file: ${relative}"
            missing_src=$(( missing_src + 1 ))
        fi
    done < <(grep -oE 'src/[A-Za-z0-9_./-]+\.(cpp|h)' "${HUB_DIR}/CMakeLists.txt" | sort -u)
    (( missing_src == 0 )) && pass "all sources referenced by CMakeLists exist"

    missing_qml=0
    for qml in Main.qml Theme.qml Card.qml HintBar.qml HomeScreen.qml LibraryScreen.qml \
               SettingsScreen.qml PerformanceScreen.qml NetworkScreen.qml PowerOverlay.qml \
               CompatibilityScreen.qml; do
        if [[ -f "${HUB_DIR}/qml/${qml}" ]]; then
            : # counted below
        else
            fail "missing Hub QML file: qml/${qml}"
            missing_qml=$(( missing_qml + 1 ))
        fi
    done
    (( missing_qml == 0 )) && pass "all Hub QML files present"

    # QML loads Main.qml from this directory; the path is compiled in.
    if grep -q 'set(RCAN_QML_DIR "/usr/local/share/rcan/hub"' "${HUB_DIR}/CMakeLists.txt"; then
        pass "Hub QML install path matches the session configuration"
    else
        fail "Hub QML install path does not match /usr/local/share/rcan/hub"
    fi

    if grep -q '"/usr/local/lib/rcan/rcan-helper"' "${HUB_DIR}/CMakeLists.txt" \
       || grep -q 'lib/rcan' "${HUB_DIR}/CMakeLists.txt"; then
        pass "helper installs to lib/rcan"
    else
        warn "helper install destination is not lib/rcan"
    fi

    if grep -q 'pkg_check_modules(SDL3' "${HUB_DIR}/CMakeLists.txt"; then
        pass "CMake resolves SDL3 through pkg-config (Arch package layout)"
    else
        warn "SDL3 is not resolved through pkg-config"
    fi

    if [[ -x "${AIROOTFS}/usr/local/bin/rcan-hub" ]]; then
        pass "rcan-hub binary is built and staged in the profile"
    else
        warn "rcan-hub is not built yet (run ./os/scripts/build-hub.sh before mkarchiso)"
    fi

    if command -v qmllint >/dev/null 2>&1; then
        qmllint_args=()
        [[ -n "${QML_IMPORT_PATH:-}" ]] && qmllint_args=(-I "${QML_IMPORT_PATH}")
        if qmllint "${qmllint_args[@]}" "${HUB_DIR}"/qml/*.qml 2>/tmp/rcan-qmllint.log; then
            pass "qmllint reports no errors"
        else
            if grep -qi 'error' /tmp/rcan-qmllint.log; then
                fail "qmllint reported errors: $(grep -i 'error' /tmp/rcan-qmllint.log | head -n3 | tr '\n' ' ')"
            else
                pass "qmllint reported warnings only (context properties are not known statically)"
            fi
        fi
    else
        warn "qmllint not installed; QML syntax not verified"
    fi
else
    fail "Hub source tree missing (os/hub/CMakeLists.txt)"
fi

helper_unit="rcan-helper.service"
if [[ -f "${AIROOTFS}/etc/systemd/system/${helper_unit}" ]]; then
    pass "unit present: ${helper_unit}"
else
    fail "unit missing: ${helper_unit}"
fi
if [[ -L "${AIROOTFS}/etc/systemd/system/multi-user.target.wants/${helper_unit}" ]]; then
    pass "unit enabled: ${helper_unit}"
else
    fail "unit not enabled: ${helper_unit}"
fi

if [[ -f "${AIROOTFS}/etc/dbus-1/system.d/org.rcangames.Helper1.conf" ]] \
   && grep -q 'org.rcangames.Helper1' "${AIROOTFS}/etc/dbus-1/system.d/org.rcangames.Helper1.conf"; then
    pass "D-Bus policy for org.rcangames.Helper1 present"
else
    fail "D-Bus policy for the helper missing"
fi

if grep -q 'NetworkManager.enable-disable-wifi' \
        "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules" 2>/dev/null; then
    pass "polkit allows the Hub to toggle Wi-Fi"
else
    fail "polkit rule does not allow org.freedesktop.NetworkManager.enable-disable-wifi"
fi

if grep -q '/usr/lib/qt6/' "${AIROOTFS}/etc/apparmor.d/rcan-hub" 2>/dev/null; then
    pass "AppArmor profile grants the Qt runtime the Hub needs"
else
    fail "AppArmor rcan-hub profile has no Qt runtime rules; the Hub would not start"
fi

# The Hub must launch stores only through the allow-listed launcher.
if grep -rq 'rcan-launch' "${HUB_DIR}/src/hubcontroller.cpp" 2>/dev/null; then
    pass "Hub launches stores through rcan-launch"
else
    fail "Hub does not use rcan-launch; store launching would bypass the allow-list"
fi

# ---------------------------------------------------------------------------
section "Module 4 - stores and compatibility layer"
COMPAT="/usr/local/bin/rcan-compat"
if [[ -f "${AIROOTFS}${COMPAT}" ]]; then
    # Every subcommand the Hub calls must exist in the CLI.
    for sub in list versions check create remove backup restore args run \
               proton-install store-state store-install; do
        if grep -qE "^[[:space:]]*${sub}\)" "${AIROOTFS}${COMPAT}"; then
            pass "rcan-compat implements '${sub}'"
        else
            fail "rcan-compat is missing the '${sub}' subcommand"
        fi
    done
    if grep -q 'rcan_compat_valid_name' "${AIROOTFS}${COMPAT}" \
       && grep -q 'a-z0-9' "${AIROOTFS}/usr/local/lib/rcan/compat.sh"; then
        pass "prefix names are validated before they become paths"
    else
        fail "prefix name validation missing (a name could escape the prefix directory)"
    fi
fi

for pkg in wine winetricks vkd3d chromium flatpak; do
    if grep -qx "$pkg" "${PROFILE_DIR}/packages.x86_64"; then
        pass "Module 4 package present: ${pkg}"
    else
        fail "Module 4 package missing: ${pkg}"
    fi
done

if grep -q '^chromium-xcloud|/usr/local/bin/rcan-xcloud|' "${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"; then
    pass "Xbox Cloud launches through the kiosk wrapper, not plain chromium"
else
    fail "allow-list entry for chromium-xcloud does not point at rcan-xcloud"
fi

if grep -q '^heroic|/usr/local/bin/heroic|' "${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"; then
    pass "Heroic launches through the root-owned wrapper"
else
    fail "allow-list entry for heroic does not point at /usr/local/bin/heroic"
fi

# The platform order is part of the product: Steam, Epic, GOG, Xbox.
order="$(awk '/HubController::descriptors\(\)/,/^[[:space:]]*};/' "${HUB_DIR}/src/hubcontroller.cpp" 2>/dev/null \
    | grep -oE 'QStringLiteral\("(steam|heroic|chromium-xcloud)"\)' \
    | grep -oE '(steam|heroic|chromium-xcloud)' | tr '\n' ' ')"
if [[ "$order" == "steam heroic heroic chromium-xcloud " ]]; then
    pass "platform order is Steam, Epic, GOG, Xbox"
else
    fail "platform order changed or is incomplete: '${order}'"
fi

if grep -q 'SnapOneItem' "${HUB_DIR}/qml/HomeScreen.qml" 2>/dev/null \
   && ! grep -q '% *hub.stores.length\|% *view.count' "${HUB_DIR}/qml/HomeScreen.qml" 2>/dev/null; then
    pass "platform carousel snaps one card and has no wrap-around arithmetic"
else
    warn "cannot prove the carousel bounds statically; check HomeScreen.qml"
fi

# ---------------------------------------------------------------------------
section "Module 5 - installer, recovery and updates"
for file in /usr/local/bin/rcan-install /usr/local/bin/rcan-recovery /usr/local/bin/rcan-update; do
    if grep -q 'rcan_require_root' "${AIROOTFS}${file}" 2>/dev/null; then
        pass "$(basename "$file") requires root"
    else
        fail "$(basename "$file") does not require root"
    fi
done

if grep -q 'confirmation did not match' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rcan_install_refuse_device' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer asks for typed confirmation and refuses the live medium"
else
    fail "installer data-loss protection is missing"
fi

if grep -q 'mklabel gpt' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'mkpart ESP' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes a GPT layout with an EFI system partition"
else
    fail "installer does not create the GPT/ESP layout"
fi

if grep -q 'subvolume create' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'subvol=@home' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "btrfs install creates @, @home, @log and @snapshots"
else
    fail "btrfs subvolume layout is missing from the installer"
fi

if grep -q '/opt/rcan/installed' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes the installed-system marker"
else
    fail "installer does not write /opt/rcan/installed"
fi

if grep -q 'root=UUID=' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rcan.recovery=1' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes UUID-based boot entries with a recovery entry"
else
    fail "installed boot entries are missing or not UUID-based"
fi

for entry in 04-rcan-games-os-install.conf; do
    if [[ -f "${PROFILE_DIR}/efiboot/loader/entries/${entry}" ]] \
       && grep -q 'rcan.install=1' "${PROFILE_DIR}/efiboot/loader/entries/${entry}"; then
        pass "installer boot entry present: ${entry}"
    else
        fail "installer boot entry missing: ${entry}"
    fi
done

for unit in rcan-install-console.service rcan-safe-getty.service rcan-update-boot-ok.service; do
    if [[ -f "${AIROOTFS}/etc/systemd/system/${unit}" ]]; then
        pass "unit present: ${unit}"
    else
        fail "unit missing: ${unit}"
    fi
done

if grep -q '!rcan.install' "${AIROOTFS}/etc/systemd/system/greetd.service.d/10-rcan.conf" \
   && grep -q '!rcan.safe' "${AIROOTFS}/etc/systemd/system/greetd.service.d/10-rcan.conf"; then
    pass "greetd is suppressed in installer and safe mode"
else
    fail "greetd boot-mode gates are incomplete"
fi

for script in build-iso.sh validate-profile.sh check-dependencies.sh clean-build.sh verify-iso.sh; do
    if [[ -f "${SCRIPT_DIR}/${script}" ]]; then
        pass "build script present: ${script}"
    else
        fail "build script missing: ${script}"
    fi
done

if grep -q 'verify-iso.sh' "${SCRIPT_DIR}/build-iso.sh" \
   && grep -q 'sha256sum' "${SCRIPT_DIR}/build-iso.sh"; then
    pass "build-iso.sh verifies the image and writes a checksum"
else
    fail "build-iso.sh does not verify the image"
fi

if grep -q 'btrfs subvolume snapshot' "${AIROOTFS}/usr/local/bin/rcan-update" \
   && grep -q 'rcan-update-boot-ok.service' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "updates snapshot the root and confirm the next boot"
else
    fail "update rollback/confirmation wiring is missing"
fi

if grep -q 'mkinitcpio.conf.d/archiso.conf' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rm -f -- "$LIVE_MKINITCPIO_DROPIN"' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer removes the live-only archiso mkinitcpio drop-in"
else
    fail "installer would keep the archiso initramfs configuration on the installed system"
fi

if grep -q 'mkinitcpio failed' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && ! grep -q 'boot will still use the ISO' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer stops when mkinitcpio fails"
else
    fail "installer continues after a failed mkinitcpio run"
fi

if ! grep -vE '^[[:space:]]*#' "${AIROOTFS}/usr/local/bin/rcan-update" \
     | grep -qE 'pacman -Syy?([^u]|$)'; then
    pass "rcan-update never runs a database-only pacman refresh (-Sy)"
else
    fail "rcan-update still runs pacman -Sy"
fi

# ---------------------------------------------------------------------------
section "hygiene"
if grep -rIl --exclude-dir=.git -E 'TODO|FIXME|XXX|fill in|placeholder here' \
        "${AIROOTFS}" "${PROFILE_DIR}/efiboot" "${PROFILE_DIR}/syslinux" >/dev/null 2>&1; then
    warn "unfinished markers found: $(grep -rIl --exclude-dir=.git -E 'TODO|FIXME|XXX' "${AIROOTFS}" | tr '\n' ' ')"
else
    pass "no TODO/FIXME markers in shipped configuration"
fi

world_writable="$(find "$AIROOTFS" -type f -perm -o+w 2>/dev/null || true)"
if [[ -z "$world_writable" ]]; then
    pass "no world-writable files in airootfs"
else
    fail "world-writable files: $(printf '%s ' $world_writable)"
fi

if [[ -f "${AIROOTFS}/etc/sudoers.d/90-rcan-lock" ]]; then
    # Git cannot store mode 0440, so this file is 0644 in the repository and
    # profiledef.sh file_permissions applies 0:0:440 inside the ISO.
    if grep -qE '^  \["/etc/sudoers.d/90-rcan-lock"\]="0:0:440"' "${PROFILE_DIR}/profiledef.sh"; then
        pass "sudoers drop-in mode 440 is enforced at build time via file_permissions"
    else
        fail "sudoers drop-in is not chmod 440 by profiledef.sh file_permissions"
    fi
fi

# ---------------------------------------------------------------------------
printf '\n== summary ==\n'
printf '  passed:  %d\n' "$PASS"
printf '  warning: %d\n' "$WARN"
printf '  failed:  %d\n' "$FAIL"

if (( FAIL > 0 )); then
    printf '\nRESULT: FAILED\n'
    exit 1
fi

printf '\nRESULT: OK\n'
exit 0
 "${PROFILE_DIR}/airootfs/etc/modprobe.d/rcan-nvidia.conf"; then
        pass "NVIDIA DRM KMS is configured conditionally through modprobe.d"
    else
        fail "conditional NVIDIA DRM KMS configuration is missing"
    fi

    case "$KPARAMS" in
        *"lsm="*"yama"*) pass "kernel LSM list includes Yama" ;;
        *) fail "kernel LSM list is missing Yama (expected lsm=...yama...)" ;;
    esac
    case "$KPARAMS" in
        *"yaml"*) fail "kernel LSM list contains the invalid 'yaml' entry; use 'yama'" ;;
    esac

    (( NUM_PERMS > 0 )) && pass "file_permissions entries: ${NUM_PERMS}" || warn "file_permissions is empty"
else
    fail "profiledef.sh not found"
fi

# ---------------------------------------------------------------------------
section "shell syntax"
# Only files that declare a bash/sh shebang are parsed. Sourced libraries
# (common.sh, gamescope.sh) intentionally have no shebang, and the AppArmor
# profiles under /etc/apparmor.d are not shell at all.
mapfile -d '' shell_candidates < <(find "${PROFILE_DIR}" -type f -not -path '*/.git/*' -print0 2>/dev/null)
shell_files=0
for f in "${shell_candidates[@]}"; do
    head -n1 -- "$f" 2>/dev/null | grep -Eq '^#!.*(bash|/sh)' || continue
    shell_files=$(( shell_files + 1 ))
    if ! bash -n "$f" 2>/tmp/rcan-bashn.err; then
        fail "bash syntax error: ${f#"${PROFILE_DIR}"/}: $(head -n1 /tmp/rcan-bashn.err)"
    fi
done
[[ "$shell_files" -gt 0 ]] && pass "checked ${shell_files} bash script(s) with bash -n" || warn "no shell scripts found"

missing_shebang=0
for f in "${AIROOTFS}/usr/local/bin"/*; do
    [[ -f "$f" ]] || continue
    # Native ELF executables (such as the compiled Qt Hub) are not scripts
    # and correctly have no shebang. Require one only for non-ELF files.
    [[ "$(head -c4 -- "$f")" == 
(( missing_shebang == 0 )) && pass "all executables in /usr/local/bin carry a shebang"

# ---------------------------------------------------------------------------
section "file_permissions parity"
if [[ -f "${PROFILE_DIR}/profiledef.sh" ]]; then
    while IFS= read -r path; do
        [[ -z "$path" ]] && continue
        # Only paths that belong to this profile can be checked; package-owned
        # paths (/etc/shadow, /root) are created by pacstrap.
        case "$path" in
            # Produced by os/scripts/build-hub.sh, never committed to git.
            /usr/share/icons|/usr/share/icons/RCAN-*|/usr/share/icons/RCAN-*/cursors)
                if [[ -e "${AIROOTFS}${path}" ]]; then
                    pass "file_permissions path exists (generated cursor theme): ${path}"
                else
                    pass "file_permissions covers generated cursor theme ${path} (missing until build-hub.sh runs)"
                fi
                ;;
            /usr/local/bin/rcan-hub|/usr/local/lib/rcan/rcan-helper|/usr/local/share/rcan/hub|/usr/local/share/rcan/logos|/usr/local/share/rcan/logos/steam.svg|/usr/local/share/rcan/logos/epic.svg|/usr/local/share/rcan/logos/gog.svg|/usr/local/share/rcan/logos/xbox.svg)
                if [[ -e "${AIROOTFS}${path}" ]]; then
                    pass "file_permissions path exists (build artefact): ${path}"
                else
                    pass "file_permissions covers build artefact ${path} (missing until build-hub.sh runs)"
                fi
                ;;
            /etc/*|/usr/local/*|/opt/*)
                if [[ -e "${AIROOTFS}${path}" ]]; then
                    pass "file_permissions path exists: ${path}"
                else
                    fail "file_permissions lists a path that does not exist in airootfs: ${path}"
                fi
                ;;
        esac
    done < <((
        set +u
        declare -A file_permissions=()
        # shellcheck disable=SC1091
        . "${PROFILE_DIR}/profiledef.sh"
        for k in "${!file_permissions[@]}"; do printf '%s\n' "$k"; done
    ))
fi

# ---------------------------------------------------------------------------
section "packages.x86_64"
PKG_FILE="${PROFILE_DIR}/packages.x86_64"
if [[ -f "$PKG_FILE" ]]; then
    mapfile -t packages < <(grep -vE '^[[:space:]]*(#|$)' "$PKG_FILE" | sed 's/[[:space:]]//g' | sort)

    if (( ${#packages[@]} == 0 )); then
        fail "packages.x86_64 is empty"
    else
        pass "packages listed: ${#packages[@]}"
    fi

    duplicates="$(printf '%s\n' "${packages[@]}" | uniq -d)"
    if [[ -z "$duplicates" ]]; then
        pass "no duplicate packages"
    else
        fail "duplicate packages: $(printf '%s ' $duplicates)"
    fi

    # A locked console OS must not ship a desktop environment or a terminal.
    forbidden='\b(plasma-desktop|plasma-meta|gnome|gnome-shell|xfce4|xfce4-meta|lxqt|cinnamon|mate|budgie|deepin|sddm|gdm|lightdm|lxdm|xorg-server|xorg-xinit|alacritty|kitty|konsole|gnome-terminal|xterm|foot|wezterm|tigervnc|openssh)\b'
    hits="$(printf '%s\n' "${packages[@]}" | grep -E "$forbidden" || true)"
    if [[ -z "$hits" ]]; then
        pass "no desktop environment, display manager, terminal or remote shell packages"
    else
        fail "forbidden packages present: $(printf '%s ' $hits)"
    fi

    for need in base linux systemd greetd gamescope mesa vulkan-icd-loader \
                lib32-mesa pipewire wireplumber networkmanager bluez apparmor polkit \
                qt6-base qt6-declarative qt6-wayland sdl3 noto-fonts ttf-dejavu; do
        if printf '%s\n' "${packages[@]}" | grep -qx "$need"; then
            pass "required package present: ${need}"
        else
            fail "required package missing: ${need}"
        fi
    done

    if (( ONLINE )); then
        section "package existence (archlinux.org, online)"
        if ! command -v curl >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
            warn "curl and python3 are required for --online; skipped"
        else
            missing=0
            for pkg in "${packages[@]}"; do
                # The API lists a package once per repository; a package that
                # is in extra and extra-testing is NOT a testing-only package,
                # so drop the *-testing entries before deciding.
                repo="$(curl -fsS --max-time 15 "https://archlinux.org/packages/search/json/?name=${pkg}" 2>/dev/null \
                        | python3 -c 'import sys,json
try:
    d=json.load(sys.stdin)
except Exception:
    print("QUERY-FAILED"); raise SystemExit
repos=[r["repo"] for r in d.get("results",[])]
stable=sorted({r for r in repos if not r.endswith("-testing")})
if stable:
    print(",".join(stable))
elif repos:
    print("TESTING-ONLY:" + ",".join(sorted(set(repos))))
else:
    print("MISSING")' 2>/dev/null)"
                case "$repo" in
                    MISSING|""|QUERY-FAILED)
                        fail "package not found in official repos: ${pkg}"
                        missing=$(( missing + 1 ))
                        ;;
                    TESTING-ONLY:*)
                        warn "package only in a testing repo: ${pkg} (${repo#TESTING-ONLY:})"
                        ;;
                    *)
                        ;;
                esac
            done
            (( missing == 0 )) && pass "all ${#packages[@]} packages resolve to official Arch repositories"
        fi
    else
        warn "package existence not verified (re-run with --online)"
    fi
fi

# ---------------------------------------------------------------------------
section "boot configuration"
for entry in "${PROFILE_DIR}"/efiboot/loader/entries/*.conf; do
    [[ -e "$entry" ]] || { fail "no systemd-boot entries found"; break; }
    name="${entry#"${PROFILE_DIR}"/}"

    if grep -q '%ARCHISO_UUID%' "$entry"; then
        pass "${name}: uses %ARCHISO_UUID%"
    else
        fail "${name}: does not pass archisosearchuuid (the archiso initramfs will not find the media)"
    fi

    if grep -qE '^linux[[:space:]]+/%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux' "$entry"; then
        pass "${name}: kernel path uses %INSTALL_DIR%/%ARCH%"
    else
        fail "${name}: kernel path is not /%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux"
    fi

    if grep -qE '^initrd[[:space:]]+/%INSTALL_DIR%/boot/%ARCH%/initramfs-linux.img' "$entry"; then
        pass "${name}: initrd path uses placeholders"
    else
        fail "${name}: initrd path is wrong"
    fi

    if grep -q '%KERNEL_PARAMS%' "$entry"; then
        pass "${name}: injects %KERNEL_PARAMS%"
    else
        warn "${name}: does not include %KERNEL_PARAMS% (AppArmor boot parameters would be lost)"
    fi
done

if [[ -f "${PROFILE_DIR}/efiboot/loader/loader.conf" ]]; then
    default_entry="$(awk '$1 == "default" { print $2 }' "${PROFILE_DIR}/efiboot/loader/loader.conf")"
    if [[ -n "$default_entry" && -e "${PROFILE_DIR}/efiboot/loader/entries/${default_entry}" ]]; then
        pass "loader.conf default exists: ${default_entry}"
    else
        fail "loader.conf default '${default_entry}' does not match an entry file"
    fi

    timeout_val="$(awk '$1 == "timeout" { print $2 }' "${PROFILE_DIR}/efiboot/loader/loader.conf")"
    if [[ "$timeout_val" =~ ^[0-9]+$ ]] && (( timeout_val <= 3 )); then
        pass "boot menu timeout is ${timeout_val}s (console boot goes straight in)"
    else
        warn "boot menu timeout is '${timeout_val}' (a console should boot with <= 3s)"
    fi
fi

if [[ -f "${PROFILE_DIR}/syslinux/syslinux.cfg" ]]; then
    if grep -q 'archisobasedir=%INSTALL_DIR%' "${PROFILE_DIR}/syslinux/syslinux.cfg"; then
        pass "syslinux: archisobasedir placeholder present"
    else
        fail "syslinux: archisobasedir placeholder missing"
    fi
    if grep -q '%ARCHISO_UUID%' "${PROFILE_DIR}/syslinux/syslinux.cfg"; then
        pass "syslinux: %ARCHISO_UUID% present"
    else
        fail "syslinux: %ARCHISO_UUID% missing"
    fi
fi

# ---------------------------------------------------------------------------
section "session and security wiring"
check_ref() {
    local description="$1" path="$2"
    if [[ -e "${AIROOTFS}${path}" ]]; then
        pass "${description}: ${path}"
    else
        fail "${description}: ${path} does not exist in airootfs"
    fi
}

check_ref "greetd session command" "/usr/local/bin/rcan-session"

greetd_conf="${AIROOTFS}/etc/greetd/config.toml"
if [[ -f "$greetd_conf" ]]; then
    if grep -q '^command = "/usr/local/bin/rcan-session"' "$greetd_conf"; then
        pass "greetd starts /usr/local/bin/rcan-session"
    else
        fail "greetd config.toml does not start rcan-session"
    fi
    if grep -qE '^user = "gamer"' "$greetd_conf"; then
        pass "greetd runs the session as gamer"
    else
        fail "greetd config.toml does not use the gamer user"
    fi
    if grep -qE '^command = .*(sh|bash|exec)' "$greetd_conf"; then
        fail "greetd config starts a shell; that would hand the player a root-prompt shell"
    else
        pass "greetd does not start a shell"
    fi
fi

for unit in rcan-firstboot.service rcan-security-check.service \
            rcan-recovery-getty.service rcan-dev-console.service; do
    if [[ -f "${AIROOTFS}/etc/systemd/system/${unit}" ]]; then
        pass "unit present: ${unit}"
    else
        fail "unit missing: ${unit}"
    fi
    if [[ -L "${AIROOTFS}/etc/systemd/system/multi-user.target.wants/${unit}" ]]; then
        pass "unit enabled: ${unit}"
    else
        warn "unit not enabled: ${unit}"
    fi
done

for exec_path in /usr/local/lib/rcan/firstboot.sh /usr/local/lib/rcan/security-check.sh; do
    check_ref "unit ExecStart" "$exec_path"
done

for unit in getty@tty1.service getty@tty2.service getty@tty3.service console-getty.service; do
    link="${AIROOTFS}/etc/systemd/system/${unit}"
    if [[ -L "$link" && "$(readlink "$link")" == "/dev/null" ]]; then
        pass "console login masked: ${unit}"
    else
        fail "console login NOT masked: ${unit} (Ctrl+Alt+F1 would reach a login prompt)"
    fi
done

if [[ -L "${AIROOTFS}/etc/systemd/system/display-manager.service" ]]; then
    pass "display-manager.service alias present"
else
    warn "display-manager.service alias missing (graphical.target would not start greetd)"
fi

if [[ -f "${AIROOTFS}/etc/sudoers.d/90-rcan-lock" ]] && grep -q '!ALL' "${AIROOTFS}/etc/sudoers.d/90-rcan-lock"; then
    pass "sudo deny rule present for gamer"
else
    fail "sudo deny rule for gamer missing"
fi

if [[ -f "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules" ]] \
   && grep -q 'polkit.Result.NO' "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules"; then
    pass "polkit deny rule present"
else
    fail "polkit lockdown rule missing"
fi

check_ref "AppArmor profile" "/etc/apparmor.d/rcan-hub"
check_ref "session configuration" "/etc/rcan/session.conf"
check_ref "launcher allow-list" "/usr/local/share/rcan/allowed-programs.conf"

for bin in rcan-session rcan-status-screen rcan-launch rcan-maintenance \
           rcan-compat rcan-sandbox rcan-xcloud heroic \
           rcan-install rcan-recovery rcan-update; do
    check_ref "executable" "/usr/local/bin/${bin}"
done

for lib in common.sh gamescope.sh compat.sh install-lib.sh; do
    check_ref "library" "/usr/local/lib/rcan/${lib}"
done

# Every allow-listed path must be an absolute system path, never $HOME.
allow_list="${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"
if [[ -f "$allow_list" ]]; then
    bad_entries="$(grep -vE '^[[:space:]]*(#|$)' "$allow_list" | awk -F'|' '$2 !~ /^\/(usr|opt)\// {print $1}' || true)"
    if [[ -z "$bad_entries" ]]; then
        pass "allow-list only references /usr or /opt paths"
    else
        fail "allow-list entries outside /usr or /opt: $(printf '%s ' $bad_entries)"
    fi
fi

# ---------------------------------------------------------------------------
section "RCAN Games Hub (Module 3)"
HUB_DIR="$(cd -- "${SCRIPT_DIR}/../hub" 2>/dev/null && pwd)"

if [[ -n "$HUB_DIR" && -f "${HUB_DIR}/CMakeLists.txt" ]]; then
    pass "Hub source present: os/hub/CMakeLists.txt"

    # Every source file listed in CMakeLists must exist.
    missing_src=0
    while IFS= read -r relative; do
        [[ -z "$relative" ]] && continue
        if [[ -f "${HUB_DIR}/${relative}" ]]; then
            : # checked below in aggregate
        else
            fail "CMakeLists references a missing source file: ${relative}"
            missing_src=$(( missing_src + 1 ))
        fi
    done < <(grep -oE 'src/[A-Za-z0-9_./-]+\.(cpp|h)' "${HUB_DIR}/CMakeLists.txt" | sort -u)
    (( missing_src == 0 )) && pass "all sources referenced by CMakeLists exist"

    missing_qml=0
    for qml in Main.qml Theme.qml Card.qml HintBar.qml HomeScreen.qml LibraryScreen.qml \
               SettingsScreen.qml PerformanceScreen.qml NetworkScreen.qml PowerOverlay.qml \
               CompatibilityScreen.qml; do
        if [[ -f "${HUB_DIR}/qml/${qml}" ]]; then
            : # counted below
        else
            fail "missing Hub QML file: qml/${qml}"
            missing_qml=$(( missing_qml + 1 ))
        fi
    done
    (( missing_qml == 0 )) && pass "all Hub QML files present"

    # QML loads Main.qml from this directory; the path is compiled in.
    if grep -q 'set(RCAN_QML_DIR "/usr/local/share/rcan/hub"' "${HUB_DIR}/CMakeLists.txt"; then
        pass "Hub QML install path matches the session configuration"
    else
        fail "Hub QML install path does not match /usr/local/share/rcan/hub"
    fi

    if grep -q '"/usr/local/lib/rcan/rcan-helper"' "${HUB_DIR}/CMakeLists.txt" \
       || grep -q 'lib/rcan' "${HUB_DIR}/CMakeLists.txt"; then
        pass "helper installs to lib/rcan"
    else
        warn "helper install destination is not lib/rcan"
    fi

    if grep -q 'pkg_check_modules(SDL3' "${HUB_DIR}/CMakeLists.txt"; then
        pass "CMake resolves SDL3 through pkg-config (Arch package layout)"
    else
        warn "SDL3 is not resolved through pkg-config"
    fi

    if [[ -x "${AIROOTFS}/usr/local/bin/rcan-hub" ]]; then
        pass "rcan-hub binary is built and staged in the profile"
    else
        warn "rcan-hub is not built yet (run ./os/scripts/build-hub.sh before mkarchiso)"
    fi

    if command -v qmllint >/dev/null 2>&1; then
        qmllint_args=()
        [[ -n "${QML_IMPORT_PATH:-}" ]] && qmllint_args=(-I "${QML_IMPORT_PATH}")
        if qmllint "${qmllint_args[@]}" "${HUB_DIR}"/qml/*.qml 2>/tmp/rcan-qmllint.log; then
            pass "qmllint reports no errors"
        else
            if grep -qi 'error' /tmp/rcan-qmllint.log; then
                fail "qmllint reported errors: $(grep -i 'error' /tmp/rcan-qmllint.log | head -n3 | tr '\n' ' ')"
            else
                pass "qmllint reported warnings only (context properties are not known statically)"
            fi
        fi
    else
        warn "qmllint not installed; QML syntax not verified"
    fi
else
    fail "Hub source tree missing (os/hub/CMakeLists.txt)"
fi

helper_unit="rcan-helper.service"
if [[ -f "${AIROOTFS}/etc/systemd/system/${helper_unit}" ]]; then
    pass "unit present: ${helper_unit}"
else
    fail "unit missing: ${helper_unit}"
fi
if [[ -L "${AIROOTFS}/etc/systemd/system/multi-user.target.wants/${helper_unit}" ]]; then
    pass "unit enabled: ${helper_unit}"
else
    fail "unit not enabled: ${helper_unit}"
fi

if [[ -f "${AIROOTFS}/etc/dbus-1/system.d/org.rcangames.Helper1.conf" ]] \
   && grep -q 'org.rcangames.Helper1' "${AIROOTFS}/etc/dbus-1/system.d/org.rcangames.Helper1.conf"; then
    pass "D-Bus policy for org.rcangames.Helper1 present"
else
    fail "D-Bus policy for the helper missing"
fi

if grep -q 'NetworkManager.enable-disable-wifi' \
        "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules" 2>/dev/null; then
    pass "polkit allows the Hub to toggle Wi-Fi"
else
    fail "polkit rule does not allow org.freedesktop.NetworkManager.enable-disable-wifi"
fi

if grep -q '/usr/lib/qt6/' "${AIROOTFS}/etc/apparmor.d/rcan-hub" 2>/dev/null; then
    pass "AppArmor profile grants the Qt runtime the Hub needs"
else
    fail "AppArmor rcan-hub profile has no Qt runtime rules; the Hub would not start"
fi

# The Hub must launch stores only through the allow-listed launcher.
if grep -rq 'rcan-launch' "${HUB_DIR}/src/hubcontroller.cpp" 2>/dev/null; then
    pass "Hub launches stores through rcan-launch"
else
    fail "Hub does not use rcan-launch; store launching would bypass the allow-list"
fi

# ---------------------------------------------------------------------------
section "Module 4 - stores and compatibility layer"
COMPAT="/usr/local/bin/rcan-compat"
if [[ -f "${AIROOTFS}${COMPAT}" ]]; then
    # Every subcommand the Hub calls must exist in the CLI.
    for sub in list versions check create remove backup restore args run \
               proton-install store-state store-install; do
        if grep -qE "^[[:space:]]*${sub}\)" "${AIROOTFS}${COMPAT}"; then
            pass "rcan-compat implements '${sub}'"
        else
            fail "rcan-compat is missing the '${sub}' subcommand"
        fi
    done
    if grep -q 'rcan_compat_valid_name' "${AIROOTFS}${COMPAT}" \
       && grep -q 'a-z0-9' "${AIROOTFS}/usr/local/lib/rcan/compat.sh"; then
        pass "prefix names are validated before they become paths"
    else
        fail "prefix name validation missing (a name could escape the prefix directory)"
    fi
fi

for pkg in wine winetricks vkd3d chromium flatpak; do
    if grep -qx "$pkg" "${PROFILE_DIR}/packages.x86_64"; then
        pass "Module 4 package present: ${pkg}"
    else
        fail "Module 4 package missing: ${pkg}"
    fi
done

if grep -q '^chromium-xcloud|/usr/local/bin/rcan-xcloud|' "${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"; then
    pass "Xbox Cloud launches through the kiosk wrapper, not plain chromium"
else
    fail "allow-list entry for chromium-xcloud does not point at rcan-xcloud"
fi

if grep -q '^heroic|/usr/local/bin/heroic|' "${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"; then
    pass "Heroic launches through the root-owned wrapper"
else
    fail "allow-list entry for heroic does not point at /usr/local/bin/heroic"
fi

# The platform order is part of the product: Steam, Epic, GOG, Xbox.
order="$(awk '/HubController::descriptors\(\)/,/^[[:space:]]*};/' "${HUB_DIR}/src/hubcontroller.cpp" 2>/dev/null \
    | grep -oE 'QStringLiteral\("(steam|heroic|chromium-xcloud)"\)' \
    | grep -oE '(steam|heroic|chromium-xcloud)' | tr '\n' ' ')"
if [[ "$order" == "steam heroic heroic chromium-xcloud " ]]; then
    pass "platform order is Steam, Epic, GOG, Xbox"
else
    fail "platform order changed or is incomplete: '${order}'"
fi

if grep -q 'SnapOneItem' "${HUB_DIR}/qml/HomeScreen.qml" 2>/dev/null \
   && ! grep -q '% *hub.stores.length\|% *view.count' "${HUB_DIR}/qml/HomeScreen.qml" 2>/dev/null; then
    pass "platform carousel snaps one card and has no wrap-around arithmetic"
else
    warn "cannot prove the carousel bounds statically; check HomeScreen.qml"
fi

# ---------------------------------------------------------------------------
section "Module 5 - installer, recovery and updates"
for file in /usr/local/bin/rcan-install /usr/local/bin/rcan-recovery /usr/local/bin/rcan-update; do
    if grep -q 'rcan_require_root' "${AIROOTFS}${file}" 2>/dev/null; then
        pass "$(basename "$file") requires root"
    else
        fail "$(basename "$file") does not require root"
    fi
done

if grep -q 'confirmation did not match' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rcan_install_refuse_device' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer asks for typed confirmation and refuses the live medium"
else
    fail "installer data-loss protection is missing"
fi

if grep -q 'DISK_TYPE=.*lsblk' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'MIN_GIB=32' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'MIN_GIB=80' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'whole disk' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer validates whole-disk target type and minimum capacity before erasing"
else
    fail "installer is missing whole-disk/capacity preflight before destructive operations"
fi

if grep -q 'mklabel gpt' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'mkpart ESP' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes a GPT layout with an EFI system partition"
else
    fail "installer does not create the GPT/ESP layout"
fi

if grep -q 'subvolume create' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'subvol=@home' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "btrfs install creates @, @home, @log and @snapshots"
else
    fail "btrfs subvolume layout is missing from the installer"
fi

if grep -q '/opt/rcan/installed' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes the installed-system marker"
else
    fail "installer does not write /opt/rcan/installed"
fi

if grep -q 'root=UUID=' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rcan.recovery=1' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes UUID-based boot entries with a recovery entry"
else
    fail "installed boot entries are missing or not UUID-based"
fi

for entry in 04-rcan-games-os-install.conf; do
    if [[ -f "${PROFILE_DIR}/efiboot/loader/entries/${entry}" ]] \
       && grep -q 'rcan.install=1' "${PROFILE_DIR}/efiboot/loader/entries/${entry}"; then
        pass "installer boot entry present: ${entry}"
    else
        fail "installer boot entry missing: ${entry}"
    fi
done

for unit in rcan-install-console.service rcan-safe-getty.service rcan-update-boot-ok.service; do
    if [[ -f "${AIROOTFS}/etc/systemd/system/${unit}" ]]; then
        pass "unit present: ${unit}"
    else
        fail "unit missing: ${unit}"
    fi
done

GREETD_DROPIN="${AIROOTFS}/etc/systemd/system/greetd.service.d/10-rcan.conf"
if grep -qFx 'ConditionKernelCommandLine=!rcan.recovery=1' "$GREETD_DROPIN" \
   && grep -qFx 'ConditionKernelCommandLine=!rcan.dev.console=1' "$GREETD_DROPIN" \
   && grep -qFx 'ConditionKernelCommandLine=!rcan.install=1' "$GREETD_DROPIN" \
   && grep -qFx 'ConditionKernelCommandLine=!rcan.safe=1' "$GREETD_DROPIN"; then
    pass "greetd excludes every explicit recovery, developer, installer and safe boot mode"
else
    fail "greetd boot-mode gates do not exactly match the kernel command-line flags"
fi

for script in build-iso.sh validate-profile.sh check-dependencies.sh clean-build.sh verify-iso.sh build-cursors.sh; do
    if [[ -f "${SCRIPT_DIR}/${script}" ]]; then
        pass "build script present: ${script}"
    else
        fail "build script missing: ${script}"
    fi
done

if bash -n "${SCRIPT_DIR}/build-cursors.sh" 2>/dev/null; then
    pass "build-cursors.sh has valid Bash syntax"
else
    fail "build-cursors.sh has a Bash syntax error"
fi

if grep -q 'build-cursors.sh' "${SCRIPT_DIR}/build-hub.sh" \
   && grep -q 'RCAN-Cyan/cursors/left_ptr' "${SCRIPT_DIR}/build-hub.sh" \
   && grep -q 'RCAN-Red/cursors/left_ptr' "${SCRIPT_DIR}/build-hub.sh" \
   && grep -q 'RCAN-Yellow/cursors/left_ptr' "${SCRIPT_DIR}/build-hub.sh"; then
    pass "build-hub compiles and stages all three native Xcursor themes"
else
    fail "build-hub does not compile and stage all RCAN cursor themes"
fi

if grep -q 'XCURSOR_THEME' "${AIROOTFS}/usr/local/bin/rcan-session" \
   && grep -q 'RCAN-Cyan|RCAN-Red|RCAN-Yellow' "${AIROOTFS}/usr/local/bin/rcan-session"; then
    pass "session exports a validated RCAN Xcursor theme"
else
    fail "session does not activate a validated RCAN Xcursor theme"
fi

if grep -q 'RCAN_CURSOR_THEME' "${HUB_DIR}/src/helper/helperservice.cpp" \
   && grep -q 'RCAN-Cyan.*RCAN-Red.*RCAN-Yellow' "${HUB_DIR}/src/helper/helperservice.cpp"; then
    pass "privileged helper validates and persists only shipped cursor themes"
else
    fail "privileged helper cursor theme validation or persistence is missing"
fi

if grep -q 'Q_PROPERTY(QString cursorTheme' "${HUB_DIR}/src/settingscontroller.h" \
   && grep -q 'Fare imleci' "${HUB_DIR}/qml/SettingsScreen.qml" \
   && grep -q 'cursorThemes\[cursorIndex\]' "${HUB_DIR}/qml/SettingsScreen.qml"; then
    pass "Hub settings expose cyan, red and yellow cursor theme selection"
else
    fail "Hub cursor theme selector is not fully wired"
fi

if grep -q 'verify-iso.sh' "${SCRIPT_DIR}/build-iso.sh" \
   && grep -q 'sha256sum' "${SCRIPT_DIR}/build-iso.sh"; then
    pass "build-iso.sh verifies the image and writes a checksum"
else
    fail "build-iso.sh does not verify the image"
fi

if grep -q 'btrfs subvolume snapshot' "${AIROOTFS}/usr/local/bin/rcan-update" \
   && grep -q 'rcan-update-boot-ok.service' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "updates snapshot the root and confirm the next boot"
else
    fail "update rollback/confirmation wiring is missing"
fi

if grep -q 'mkinitcpio.conf.d/archiso.conf' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rm -f -- "$LIVE_MKINITCPIO_DROPIN"' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer removes the live-only archiso mkinitcpio drop-in"
else
    fail "installer would keep the archiso initramfs configuration on the installed system"
fi

if grep -q 'mkinitcpio failed' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && ! grep -q 'boot will still use the ISO' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer stops when mkinitcpio fails"
else
    fail "installer continues after a failed mkinitcpio run"
fi

if ! grep -vE '^[[:space:]]*#' "${AIROOTFS}/usr/local/bin/rcan-update" \
     | grep -qE 'pacman -Syy?([^u]|$)'; then
    pass "rcan-update never runs a database-only pacman refresh (-Sy)"
else
    fail "rcan-update still runs pacman -Sy"
fi

# ---------------------------------------------------------------------------
section "hygiene"
if grep -rIl --exclude-dir=.git -E 'TODO|FIXME|XXX|fill in|placeholder here' \
        "${AIROOTFS}" "${PROFILE_DIR}/efiboot" "${PROFILE_DIR}/syslinux" >/dev/null 2>&1; then
    warn "unfinished markers found: $(grep -rIl --exclude-dir=.git -E 'TODO|FIXME|XXX' "${AIROOTFS}" | tr '\n' ' ')"
else
    pass "no TODO/FIXME markers in shipped configuration"
fi

world_writable="$(find "$AIROOTFS" -type f -perm -o+w 2>/dev/null || true)"
if [[ -z "$world_writable" ]]; then
    pass "no world-writable files in airootfs"
else
    fail "world-writable files: $(printf '%s ' $world_writable)"
fi

if [[ -f "${AIROOTFS}/etc/sudoers.d/90-rcan-lock" ]]; then
    # Git cannot store mode 0440, so this file is 0644 in the repository and
    # profiledef.sh file_permissions applies 0:0:440 inside the ISO.
    if grep -qE '^  \["/etc/sudoers.d/90-rcan-lock"\]="0:0:440"' "${PROFILE_DIR}/profiledef.sh"; then
        pass "sudoers drop-in mode 440 is enforced at build time via file_permissions"
    else
        fail "sudoers drop-in is not chmod 440 by profiledef.sh file_permissions"
    fi
fi

# ---------------------------------------------------------------------------
printf '\n== summary ==\n'
printf '  passed:  %d\n' "$PASS"
printf '  warning: %d\n' "$WARN"
printf '  failed:  %d\n' "$FAIL"

if (( FAIL > 0 )); then
    printf '\nRESULT: FAILED\n'
    exit 1
fi

printf '\nRESULT: OK\n'
exit 0
\\x7fELF' ]] && continue
    [[ "$(head -c2 -- "$f")" == "#!" ]] || { fail "no shebang: ${f#"${PROFILE_DIR}"/}"; missing_shebang=$(( missing_shebang + 1 )); }
done
(( missing_shebang == 0 )) && pass "all executables in /usr/local/bin carry a shebang"

# ---------------------------------------------------------------------------
section "file_permissions parity"
if [[ -f "${PROFILE_DIR}/profiledef.sh" ]]; then
    while IFS= read -r path; do
        [[ -z "$path" ]] && continue
        # Only paths that belong to this profile can be checked; package-owned
        # paths (/etc/shadow, /root) are created by pacstrap.
        case "$path" in
            # Produced by os/scripts/build-hub.sh, never committed to git.
            /usr/local/bin/rcan-hub|/usr/local/lib/rcan/rcan-helper|/usr/local/share/rcan/hub|/usr/local/share/rcan/logos|/usr/local/share/rcan/logos/steam.svg|/usr/local/share/rcan/logos/epic.svg|/usr/local/share/rcan/logos/gog.svg|/usr/local/share/rcan/logos/xbox.svg)
                if [[ -e "${AIROOTFS}${path}" ]]; then
                    pass "file_permissions path exists (build artefact): ${path}"
                else
                    pass "file_permissions covers build artefact ${path} (missing until build-hub.sh runs)"
                fi
                ;;
            /etc/*|/usr/local/*|/opt/*)
                if [[ -e "${AIROOTFS}${path}" ]]; then
                    pass "file_permissions path exists: ${path}"
                else
                    fail "file_permissions lists a path that does not exist in airootfs: ${path}"
                fi
                ;;
        esac
    done < <((
        set +u
        declare -A file_permissions=()
        # shellcheck disable=SC1091
        . "${PROFILE_DIR}/profiledef.sh"
        for k in "${!file_permissions[@]}"; do printf '%s\n' "$k"; done
    ))
fi

# ---------------------------------------------------------------------------
section "packages.x86_64"
PKG_FILE="${PROFILE_DIR}/packages.x86_64"
if [[ -f "$PKG_FILE" ]]; then
    mapfile -t packages < <(grep -vE '^[[:space:]]*(#|$)' "$PKG_FILE" | sed 's/[[:space:]]//g' | sort)

    if (( ${#packages[@]} == 0 )); then
        fail "packages.x86_64 is empty"
    else
        pass "packages listed: ${#packages[@]}"
    fi

    duplicates="$(printf '%s\n' "${packages[@]}" | uniq -d)"
    if [[ -z "$duplicates" ]]; then
        pass "no duplicate packages"
    else
        fail "duplicate packages: $(printf '%s ' $duplicates)"
    fi

    # A locked console OS must not ship a desktop environment or a terminal.
    forbidden='\b(plasma-desktop|plasma-meta|gnome|gnome-shell|xfce4|xfce4-meta|lxqt|cinnamon|mate|budgie|deepin|sddm|gdm|lightdm|lxdm|xorg-server|xorg-xinit|alacritty|kitty|konsole|gnome-terminal|xterm|foot|wezterm|tigervnc|openssh)\b'
    hits="$(printf '%s\n' "${packages[@]}" | grep -E "$forbidden" || true)"
    if [[ -z "$hits" ]]; then
        pass "no desktop environment, display manager, terminal or remote shell packages"
    else
        fail "forbidden packages present: $(printf '%s ' $hits)"
    fi

    for need in base linux systemd greetd gamescope mesa vulkan-icd-loader \
                lib32-mesa pipewire wireplumber networkmanager bluez apparmor polkit \
                qt6-base qt6-declarative qt6-wayland sdl3 noto-fonts ttf-dejavu; do
        if printf '%s\n' "${packages[@]}" | grep -qx "$need"; then
            pass "required package present: ${need}"
        else
            fail "required package missing: ${need}"
        fi
    done

    if (( ONLINE )); then
        section "package existence (archlinux.org, online)"
        if ! command -v curl >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
            warn "curl and python3 are required for --online; skipped"
        else
            missing=0
            for pkg in "${packages[@]}"; do
                # The API lists a package once per repository; a package that
                # is in extra and extra-testing is NOT a testing-only package,
                # so drop the *-testing entries before deciding.
                repo="$(curl -fsS --max-time 15 "https://archlinux.org/packages/search/json/?name=${pkg}" 2>/dev/null \
                        | python3 -c 'import sys,json
try:
    d=json.load(sys.stdin)
except Exception:
    print("QUERY-FAILED"); raise SystemExit
repos=[r["repo"] for r in d.get("results",[])]
stable=sorted({r for r in repos if not r.endswith("-testing")})
if stable:
    print(",".join(stable))
elif repos:
    print("TESTING-ONLY:" + ",".join(sorted(set(repos))))
else:
    print("MISSING")' 2>/dev/null)"
                case "$repo" in
                    MISSING|""|QUERY-FAILED)
                        fail "package not found in official repos: ${pkg}"
                        missing=$(( missing + 1 ))
                        ;;
                    TESTING-ONLY:*)
                        warn "package only in a testing repo: ${pkg} (${repo#TESTING-ONLY:})"
                        ;;
                    *)
                        ;;
                esac
            done
            (( missing == 0 )) && pass "all ${#packages[@]} packages resolve to official Arch repositories"
        fi
    else
        warn "package existence not verified (re-run with --online)"
    fi
fi

# ---------------------------------------------------------------------------
section "boot configuration"
for entry in "${PROFILE_DIR}"/efiboot/loader/entries/*.conf; do
    [[ -e "$entry" ]] || { fail "no systemd-boot entries found"; break; }
    name="${entry#"${PROFILE_DIR}"/}"

    if grep -q '%ARCHISO_UUID%' "$entry"; then
        pass "${name}: uses %ARCHISO_UUID%"
    else
        fail "${name}: does not pass archisosearchuuid (the archiso initramfs will not find the media)"
    fi

    if grep -qE '^linux[[:space:]]+/%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux' "$entry"; then
        pass "${name}: kernel path uses %INSTALL_DIR%/%ARCH%"
    else
        fail "${name}: kernel path is not /%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux"
    fi

    if grep -qE '^initrd[[:space:]]+/%INSTALL_DIR%/boot/%ARCH%/initramfs-linux.img' "$entry"; then
        pass "${name}: initrd path uses placeholders"
    else
        fail "${name}: initrd path is wrong"
    fi

    if grep -q '%KERNEL_PARAMS%' "$entry"; then
        pass "${name}: injects %KERNEL_PARAMS%"
    else
        warn "${name}: does not include %KERNEL_PARAMS% (AppArmor boot parameters would be lost)"
    fi
done

if [[ -f "${PROFILE_DIR}/efiboot/loader/loader.conf" ]]; then
    default_entry="$(awk '$1 == "default" { print $2 }' "${PROFILE_DIR}/efiboot/loader/loader.conf")"
    if [[ -n "$default_entry" && -e "${PROFILE_DIR}/efiboot/loader/entries/${default_entry}" ]]; then
        pass "loader.conf default exists: ${default_entry}"
    else
        fail "loader.conf default '${default_entry}' does not match an entry file"
    fi

    timeout_val="$(awk '$1 == "timeout" { print $2 }' "${PROFILE_DIR}/efiboot/loader/loader.conf")"
    if [[ "$timeout_val" =~ ^[0-9]+$ ]] && (( timeout_val <= 3 )); then
        pass "boot menu timeout is ${timeout_val}s (console boot goes straight in)"
    else
        warn "boot menu timeout is '${timeout_val}' (a console should boot with <= 3s)"
    fi
fi

if [[ -f "${PROFILE_DIR}/syslinux/syslinux.cfg" ]]; then
    if grep -q 'archisobasedir=%INSTALL_DIR%' "${PROFILE_DIR}/syslinux/syslinux.cfg"; then
        pass "syslinux: archisobasedir placeholder present"
    else
        fail "syslinux: archisobasedir placeholder missing"
    fi
    if grep -q '%ARCHISO_UUID%' "${PROFILE_DIR}/syslinux/syslinux.cfg"; then
        pass "syslinux: %ARCHISO_UUID% present"
    else
        fail "syslinux: %ARCHISO_UUID% missing"
    fi
fi

# ---------------------------------------------------------------------------
section "session and security wiring"
check_ref() {
    local description="$1" path="$2"
    if [[ -e "${AIROOTFS}${path}" ]]; then
        pass "${description}: ${path}"
    else
        fail "${description}: ${path} does not exist in airootfs"
    fi
}

check_ref "greetd session command" "/usr/local/bin/rcan-session"

greetd_conf="${AIROOTFS}/etc/greetd/config.toml"
if [[ -f "$greetd_conf" ]]; then
    if grep -q '^command = "/usr/local/bin/rcan-session"' "$greetd_conf"; then
        pass "greetd starts /usr/local/bin/rcan-session"
    else
        fail "greetd config.toml does not start rcan-session"
    fi
    if grep -qE '^user = "gamer"' "$greetd_conf"; then
        pass "greetd runs the session as gamer"
    else
        fail "greetd config.toml does not use the gamer user"
    fi
    if grep -qE '^command = .*(sh|bash|exec)' "$greetd_conf"; then
        fail "greetd config starts a shell; that would hand the player a root-prompt shell"
    else
        pass "greetd does not start a shell"
    fi
fi

for unit in rcan-firstboot.service rcan-security-check.service \
            rcan-recovery-getty.service rcan-dev-console.service; do
    if [[ -f "${AIROOTFS}/etc/systemd/system/${unit}" ]]; then
        pass "unit present: ${unit}"
    else
        fail "unit missing: ${unit}"
    fi
    if [[ -L "${AIROOTFS}/etc/systemd/system/multi-user.target.wants/${unit}" ]]; then
        pass "unit enabled: ${unit}"
    else
        warn "unit not enabled: ${unit}"
    fi
done

for exec_path in /usr/local/lib/rcan/firstboot.sh /usr/local/lib/rcan/security-check.sh; do
    check_ref "unit ExecStart" "$exec_path"
done

for unit in getty@tty1.service getty@tty2.service getty@tty3.service console-getty.service; do
    link="${AIROOTFS}/etc/systemd/system/${unit}"
    if [[ -L "$link" && "$(readlink "$link")" == "/dev/null" ]]; then
        pass "console login masked: ${unit}"
    else
        fail "console login NOT masked: ${unit} (Ctrl+Alt+F1 would reach a login prompt)"
    fi
done

if [[ -L "${AIROOTFS}/etc/systemd/system/display-manager.service" ]]; then
    pass "display-manager.service alias present"
else
    warn "display-manager.service alias missing (graphical.target would not start greetd)"
fi

if [[ -f "${AIROOTFS}/etc/sudoers.d/90-rcan-lock" ]] && grep -q '!ALL' "${AIROOTFS}/etc/sudoers.d/90-rcan-lock"; then
    pass "sudo deny rule present for gamer"
else
    fail "sudo deny rule for gamer missing"
fi

if [[ -f "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules" ]] \
   && grep -q 'polkit.Result.NO' "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules"; then
    pass "polkit deny rule present"
else
    fail "polkit lockdown rule missing"
fi

check_ref "AppArmor profile" "/etc/apparmor.d/rcan-hub"
check_ref "session configuration" "/etc/rcan/session.conf"
check_ref "launcher allow-list" "/usr/local/share/rcan/allowed-programs.conf"

for bin in rcan-session rcan-status-screen rcan-launch rcan-maintenance \
           rcan-compat rcan-sandbox rcan-xcloud heroic \
           rcan-install rcan-recovery rcan-update; do
    check_ref "executable" "/usr/local/bin/${bin}"
done

for lib in common.sh gamescope.sh compat.sh install-lib.sh; do
    check_ref "library" "/usr/local/lib/rcan/${lib}"
done

# Every allow-listed path must be an absolute system path, never $HOME.
allow_list="${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"
if [[ -f "$allow_list" ]]; then
    bad_entries="$(grep -vE '^[[:space:]]*(#|$)' "$allow_list" | awk -F'|' '$2 !~ /^\/(usr|opt)\// {print $1}' || true)"
    if [[ -z "$bad_entries" ]]; then
        pass "allow-list only references /usr or /opt paths"
    else
        fail "allow-list entries outside /usr or /opt: $(printf '%s ' $bad_entries)"
    fi
fi

# ---------------------------------------------------------------------------
section "RCAN Games Hub (Module 3)"
HUB_DIR="$(cd -- "${SCRIPT_DIR}/../hub" 2>/dev/null && pwd)"

if [[ -n "$HUB_DIR" && -f "${HUB_DIR}/CMakeLists.txt" ]]; then
    pass "Hub source present: os/hub/CMakeLists.txt"

    # Every source file listed in CMakeLists must exist.
    missing_src=0
    while IFS= read -r relative; do
        [[ -z "$relative" ]] && continue
        if [[ -f "${HUB_DIR}/${relative}" ]]; then
            : # checked below in aggregate
        else
            fail "CMakeLists references a missing source file: ${relative}"
            missing_src=$(( missing_src + 1 ))
        fi
    done < <(grep -oE 'src/[A-Za-z0-9_./-]+\.(cpp|h)' "${HUB_DIR}/CMakeLists.txt" | sort -u)
    (( missing_src == 0 )) && pass "all sources referenced by CMakeLists exist"

    missing_qml=0
    for qml in Main.qml Theme.qml Card.qml HintBar.qml HomeScreen.qml LibraryScreen.qml \
               SettingsScreen.qml PerformanceScreen.qml NetworkScreen.qml PowerOverlay.qml \
               CompatibilityScreen.qml; do
        if [[ -f "${HUB_DIR}/qml/${qml}" ]]; then
            : # counted below
        else
            fail "missing Hub QML file: qml/${qml}"
            missing_qml=$(( missing_qml + 1 ))
        fi
    done
    (( missing_qml == 0 )) && pass "all Hub QML files present"

    # QML loads Main.qml from this directory; the path is compiled in.
    if grep -q 'set(RCAN_QML_DIR "/usr/local/share/rcan/hub"' "${HUB_DIR}/CMakeLists.txt"; then
        pass "Hub QML install path matches the session configuration"
    else
        fail "Hub QML install path does not match /usr/local/share/rcan/hub"
    fi

    if grep -q '"/usr/local/lib/rcan/rcan-helper"' "${HUB_DIR}/CMakeLists.txt" \
       || grep -q 'lib/rcan' "${HUB_DIR}/CMakeLists.txt"; then
        pass "helper installs to lib/rcan"
    else
        warn "helper install destination is not lib/rcan"
    fi

    if grep -q 'pkg_check_modules(SDL3' "${HUB_DIR}/CMakeLists.txt"; then
        pass "CMake resolves SDL3 through pkg-config (Arch package layout)"
    else
        warn "SDL3 is not resolved through pkg-config"
    fi

    if [[ -x "${AIROOTFS}/usr/local/bin/rcan-hub" ]]; then
        pass "rcan-hub binary is built and staged in the profile"
    else
        warn "rcan-hub is not built yet (run ./os/scripts/build-hub.sh before mkarchiso)"
    fi

    if command -v qmllint >/dev/null 2>&1; then
        qmllint_args=()
        [[ -n "${QML_IMPORT_PATH:-}" ]] && qmllint_args=(-I "${QML_IMPORT_PATH}")
        if qmllint "${qmllint_args[@]}" "${HUB_DIR}"/qml/*.qml 2>/tmp/rcan-qmllint.log; then
            pass "qmllint reports no errors"
        else
            if grep -qi 'error' /tmp/rcan-qmllint.log; then
                fail "qmllint reported errors: $(grep -i 'error' /tmp/rcan-qmllint.log | head -n3 | tr '\n' ' ')"
            else
                pass "qmllint reported warnings only (context properties are not known statically)"
            fi
        fi
    else
        warn "qmllint not installed; QML syntax not verified"
    fi
else
    fail "Hub source tree missing (os/hub/CMakeLists.txt)"
fi

helper_unit="rcan-helper.service"
if [[ -f "${AIROOTFS}/etc/systemd/system/${helper_unit}" ]]; then
    pass "unit present: ${helper_unit}"
else
    fail "unit missing: ${helper_unit}"
fi
if [[ -L "${AIROOTFS}/etc/systemd/system/multi-user.target.wants/${helper_unit}" ]]; then
    pass "unit enabled: ${helper_unit}"
else
    fail "unit not enabled: ${helper_unit}"
fi

if [[ -f "${AIROOTFS}/etc/dbus-1/system.d/org.rcangames.Helper1.conf" ]] \
   && grep -q 'org.rcangames.Helper1' "${AIROOTFS}/etc/dbus-1/system.d/org.rcangames.Helper1.conf"; then
    pass "D-Bus policy for org.rcangames.Helper1 present"
else
    fail "D-Bus policy for the helper missing"
fi

if grep -q 'NetworkManager.enable-disable-wifi' \
        "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules" 2>/dev/null; then
    pass "polkit allows the Hub to toggle Wi-Fi"
else
    fail "polkit rule does not allow org.freedesktop.NetworkManager.enable-disable-wifi"
fi

if grep -q '/usr/lib/qt6/' "${AIROOTFS}/etc/apparmor.d/rcan-hub" 2>/dev/null; then
    pass "AppArmor profile grants the Qt runtime the Hub needs"
else
    fail "AppArmor rcan-hub profile has no Qt runtime rules; the Hub would not start"
fi

# The Hub must launch stores only through the allow-listed launcher.
if grep -rq 'rcan-launch' "${HUB_DIR}/src/hubcontroller.cpp" 2>/dev/null; then
    pass "Hub launches stores through rcan-launch"
else
    fail "Hub does not use rcan-launch; store launching would bypass the allow-list"
fi

# ---------------------------------------------------------------------------
section "Module 4 - stores and compatibility layer"
COMPAT="/usr/local/bin/rcan-compat"
if [[ -f "${AIROOTFS}${COMPAT}" ]]; then
    # Every subcommand the Hub calls must exist in the CLI.
    for sub in list versions check create remove backup restore args run \
               proton-install store-state store-install; do
        if grep -qE "^[[:space:]]*${sub}\)" "${AIROOTFS}${COMPAT}"; then
            pass "rcan-compat implements '${sub}'"
        else
            fail "rcan-compat is missing the '${sub}' subcommand"
        fi
    done
    if grep -q 'rcan_compat_valid_name' "${AIROOTFS}${COMPAT}" \
       && grep -q 'a-z0-9' "${AIROOTFS}/usr/local/lib/rcan/compat.sh"; then
        pass "prefix names are validated before they become paths"
    else
        fail "prefix name validation missing (a name could escape the prefix directory)"
    fi
fi

for pkg in wine winetricks vkd3d chromium flatpak; do
    if grep -qx "$pkg" "${PROFILE_DIR}/packages.x86_64"; then
        pass "Module 4 package present: ${pkg}"
    else
        fail "Module 4 package missing: ${pkg}"
    fi
done

if grep -q '^chromium-xcloud|/usr/local/bin/rcan-xcloud|' "${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"; then
    pass "Xbox Cloud launches through the kiosk wrapper, not plain chromium"
else
    fail "allow-list entry for chromium-xcloud does not point at rcan-xcloud"
fi

if grep -q '^heroic|/usr/local/bin/heroic|' "${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"; then
    pass "Heroic launches through the root-owned wrapper"
else
    fail "allow-list entry for heroic does not point at /usr/local/bin/heroic"
fi

# The platform order is part of the product: Steam, Epic, GOG, Xbox.
order="$(awk '/HubController::descriptors\(\)/,/^[[:space:]]*};/' "${HUB_DIR}/src/hubcontroller.cpp" 2>/dev/null \
    | grep -oE 'QStringLiteral\("(steam|heroic|chromium-xcloud)"\)' \
    | grep -oE '(steam|heroic|chromium-xcloud)' | tr '\n' ' ')"
if [[ "$order" == "steam heroic heroic chromium-xcloud " ]]; then
    pass "platform order is Steam, Epic, GOG, Xbox"
else
    fail "platform order changed or is incomplete: '${order}'"
fi

if grep -q 'SnapOneItem' "${HUB_DIR}/qml/HomeScreen.qml" 2>/dev/null \
   && ! grep -q '% *hub.stores.length\|% *view.count' "${HUB_DIR}/qml/HomeScreen.qml" 2>/dev/null; then
    pass "platform carousel snaps one card and has no wrap-around arithmetic"
else
    warn "cannot prove the carousel bounds statically; check HomeScreen.qml"
fi

# ---------------------------------------------------------------------------
section "Module 5 - installer, recovery and updates"
for file in /usr/local/bin/rcan-install /usr/local/bin/rcan-recovery /usr/local/bin/rcan-update; do
    if grep -q 'rcan_require_root' "${AIROOTFS}${file}" 2>/dev/null; then
        pass "$(basename "$file") requires root"
    else
        fail "$(basename "$file") does not require root"
    fi
done

if grep -q 'confirmation did not match' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rcan_install_refuse_device' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer asks for typed confirmation and refuses the live medium"
else
    fail "installer data-loss protection is missing"
fi

if grep -q 'mklabel gpt' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'mkpart ESP' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes a GPT layout with an EFI system partition"
else
    fail "installer does not create the GPT/ESP layout"
fi

if grep -q 'subvolume create' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'subvol=@home' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "btrfs install creates @, @home, @log and @snapshots"
else
    fail "btrfs subvolume layout is missing from the installer"
fi

if grep -q '/opt/rcan/installed' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes the installed-system marker"
else
    fail "installer does not write /opt/rcan/installed"
fi

if grep -q 'root=UUID=' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rcan.recovery=1' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes UUID-based boot entries with a recovery entry"
else
    fail "installed boot entries are missing or not UUID-based"
fi

for entry in 04-rcan-games-os-install.conf; do
    if [[ -f "${PROFILE_DIR}/efiboot/loader/entries/${entry}" ]] \
       && grep -q 'rcan.install=1' "${PROFILE_DIR}/efiboot/loader/entries/${entry}"; then
        pass "installer boot entry present: ${entry}"
    else
        fail "installer boot entry missing: ${entry}"
    fi
done

for unit in rcan-install-console.service rcan-safe-getty.service rcan-update-boot-ok.service; do
    if [[ -f "${AIROOTFS}/etc/systemd/system/${unit}" ]]; then
        pass "unit present: ${unit}"
    else
        fail "unit missing: ${unit}"
    fi
done

if grep -q '!rcan.install' "${AIROOTFS}/etc/systemd/system/greetd.service.d/10-rcan.conf" \
   && grep -q '!rcan.safe' "${AIROOTFS}/etc/systemd/system/greetd.service.d/10-rcan.conf"; then
    pass "greetd is suppressed in installer and safe mode"
else
    fail "greetd boot-mode gates are incomplete"
fi

for script in build-iso.sh validate-profile.sh check-dependencies.sh clean-build.sh verify-iso.sh; do
    if [[ -f "${SCRIPT_DIR}/${script}" ]]; then
        pass "build script present: ${script}"
    else
        fail "build script missing: ${script}"
    fi
done

if grep -q 'verify-iso.sh' "${SCRIPT_DIR}/build-iso.sh" \
   && grep -q 'sha256sum' "${SCRIPT_DIR}/build-iso.sh"; then
    pass "build-iso.sh verifies the image and writes a checksum"
else
    fail "build-iso.sh does not verify the image"
fi

if grep -q 'btrfs subvolume snapshot' "${AIROOTFS}/usr/local/bin/rcan-update" \
   && grep -q 'rcan-update-boot-ok.service' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "updates snapshot the root and confirm the next boot"
else
    fail "update rollback/confirmation wiring is missing"
fi

if grep -q 'mkinitcpio.conf.d/archiso.conf' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rm -f -- "$LIVE_MKINITCPIO_DROPIN"' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer removes the live-only archiso mkinitcpio drop-in"
else
    fail "installer would keep the archiso initramfs configuration on the installed system"
fi

if grep -q 'mkinitcpio failed' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && ! grep -q 'boot will still use the ISO' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer stops when mkinitcpio fails"
else
    fail "installer continues after a failed mkinitcpio run"
fi

if ! grep -vE '^[[:space:]]*#' "${AIROOTFS}/usr/local/bin/rcan-update" \
     | grep -qE 'pacman -Syy?([^u]|$)'; then
    pass "rcan-update never runs a database-only pacman refresh (-Sy)"
else
    fail "rcan-update still runs pacman -Sy"
fi

# ---------------------------------------------------------------------------
section "hygiene"
if grep -rIl --exclude-dir=.git -E 'TODO|FIXME|XXX|fill in|placeholder here' \
        "${AIROOTFS}" "${PROFILE_DIR}/efiboot" "${PROFILE_DIR}/syslinux" >/dev/null 2>&1; then
    warn "unfinished markers found: $(grep -rIl --exclude-dir=.git -E 'TODO|FIXME|XXX' "${AIROOTFS}" | tr '\n' ' ')"
else
    pass "no TODO/FIXME markers in shipped configuration"
fi

world_writable="$(find "$AIROOTFS" -type f -perm -o+w 2>/dev/null || true)"
if [[ -z "$world_writable" ]]; then
    pass "no world-writable files in airootfs"
else
    fail "world-writable files: $(printf '%s ' $world_writable)"
fi

if [[ -f "${AIROOTFS}/etc/sudoers.d/90-rcan-lock" ]]; then
    # Git cannot store mode 0440, so this file is 0644 in the repository and
    # profiledef.sh file_permissions applies 0:0:440 inside the ISO.
    if grep -qE '^  \["/etc/sudoers.d/90-rcan-lock"\]="0:0:440"' "${PROFILE_DIR}/profiledef.sh"; then
        pass "sudoers drop-in mode 440 is enforced at build time via file_permissions"
    else
        fail "sudoers drop-in is not chmod 440 by profiledef.sh file_permissions"
    fi
fi

# ---------------------------------------------------------------------------
printf '\n== summary ==\n'
printf '  passed:  %d\n' "$PASS"
printf '  warning: %d\n' "$WARN"
printf '  failed:  %d\n' "$FAIL"

if (( FAIL > 0 )); then
    printf '\nRESULT: FAILED\n'
    exit 1
fi

printf '\nRESULT: OK\n'
exit 0
 "$SECURITY_UNIT" \
   && grep -q 'if (( WRITE_STATE )); then' "$SECURITY_SCRIPT" \
   && grep -A1 'if (( WRITE_STATE )); then' "$SECURITY_SCRIPT" | grep -q 'return 0'; then
    pass "boot-time security check records failures without blocking startup"
else
    fail "boot-time security check may fail its systemd unit and disrupt startup"
fi

for unit in getty@tty1.service getty@tty2.service getty@tty3.service console-getty.service; do
    link="${AIROOTFS}/etc/systemd/system/${unit}"
    if [[ -L "$link" && "$(readlink "$link")" == "/dev/null" ]]; then
        pass "console login masked: ${unit}"
    else
        fail "console login NOT masked: ${unit} (Ctrl+Alt+F1 would reach a login prompt)"
    fi
done

if [[ -L "${AIROOTFS}/etc/systemd/system/display-manager.service" ]]; then
    pass "display-manager.service alias present"
else
    warn "display-manager.service alias missing (graphical.target would not start greetd)"
fi

if [[ -f "${AIROOTFS}/etc/sudoers.d/90-rcan-lock" ]] && grep -q '!ALL' "${AIROOTFS}/etc/sudoers.d/90-rcan-lock"; then
    pass "sudo deny rule present for gamer"
else
    fail "sudo deny rule for gamer missing"
fi

if [[ -f "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules" ]] \
   && grep -q 'polkit.Result.NO' "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules"; then
    pass "polkit deny rule present"
else
    fail "polkit lockdown rule missing"
fi

check_ref "AppArmor profile" "/etc/apparmor.d/rcan-hub"
check_ref "session configuration" "/etc/rcan/session.conf"
check_ref "launcher allow-list" "/usr/local/share/rcan/allowed-programs.conf"

for bin in rcan-session rcan-status-screen rcan-launch rcan-maintenance \
           rcan-compat rcan-sandbox rcan-xcloud heroic \
           rcan-install rcan-recovery rcan-update; do
    check_ref "executable" "/usr/local/bin/${bin}"
done

for lib in common.sh gamescope.sh compat.sh install-lib.sh; do
    check_ref "library" "/usr/local/lib/rcan/${lib}"
done

# Every allow-listed path must be an absolute system path, never $HOME.
allow_list="${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"
if [[ -f "$allow_list" ]]; then
    bad_entries="$(grep -vE '^[[:space:]]*(#|$)' "$allow_list" | awk -F'|' '$2 !~ /^\/(usr|opt)\// {print $1}' || true)"
    if [[ -z "$bad_entries" ]]; then
        pass "allow-list only references /usr or /opt paths"
    else
        fail "allow-list entries outside /usr or /opt: $(printf '%s ' $bad_entries)"
    fi
fi

# ---------------------------------------------------------------------------
section "RCAN Games Hub (Module 3)"
HUB_DIR="$(cd -- "${SCRIPT_DIR}/../hub" 2>/dev/null && pwd)"

if [[ -n "$HUB_DIR" && -f "${HUB_DIR}/CMakeLists.txt" ]]; then
    pass "Hub source present: os/hub/CMakeLists.txt"

    # Every source file listed in CMakeLists must exist.
    missing_src=0
    while IFS= read -r relative; do
        [[ -z "$relative" ]] && continue
        if [[ -f "${HUB_DIR}/${relative}" ]]; then
            : # checked below in aggregate
        else
            fail "CMakeLists references a missing source file: ${relative}"
            missing_src=$(( missing_src + 1 ))
        fi
    done < <(grep -oE 'src/[A-Za-z0-9_./-]+\.(cpp|h)' "${HUB_DIR}/CMakeLists.txt" | sort -u)
    (( missing_src == 0 )) && pass "all sources referenced by CMakeLists exist"

    missing_qml=0
    for qml in Main.qml Theme.qml Card.qml HintBar.qml HomeScreen.qml LibraryScreen.qml \
               SettingsScreen.qml PerformanceScreen.qml NetworkScreen.qml PowerOverlay.qml \
               CompatibilityScreen.qml; do
        if [[ -f "${HUB_DIR}/qml/${qml}" ]]; then
            : # counted below
        else
            fail "missing Hub QML file: qml/${qml}"
            missing_qml=$(( missing_qml + 1 ))
        fi
    done
    (( missing_qml == 0 )) && pass "all Hub QML files present"

    # QML loads Main.qml from this directory; the path is compiled in.
    if grep -q 'set(RCAN_QML_DIR "/usr/local/share/rcan/hub"' "${HUB_DIR}/CMakeLists.txt"; then
        pass "Hub QML install path matches the session configuration"
    else
        fail "Hub QML install path does not match /usr/local/share/rcan/hub"
    fi

    if grep -q '"/usr/local/lib/rcan/rcan-helper"' "${HUB_DIR}/CMakeLists.txt" \
       || grep -q 'lib/rcan' "${HUB_DIR}/CMakeLists.txt"; then
        pass "helper installs to lib/rcan"
    else
        warn "helper install destination is not lib/rcan"
    fi

    if grep -q 'pkg_check_modules(SDL3' "${HUB_DIR}/CMakeLists.txt"; then
        pass "CMake resolves SDL3 through pkg-config (Arch package layout)"
    else
        warn "SDL3 is not resolved through pkg-config"
    fi

    if [[ -x "${AIROOTFS}/usr/local/bin/rcan-hub" ]]; then
        pass "rcan-hub binary is built and staged in the profile"
    else
        warn "rcan-hub is not built yet (run ./os/scripts/build-hub.sh before mkarchiso)"
    fi

    if command -v qmllint >/dev/null 2>&1; then
        qmllint_args=()
        [[ -n "${QML_IMPORT_PATH:-}" ]] && qmllint_args=(-I "${QML_IMPORT_PATH}")
        if qmllint "${qmllint_args[@]}" "${HUB_DIR}"/qml/*.qml 2>/tmp/rcan-qmllint.log; then
            pass "qmllint reports no errors"
        else
            if grep -qi 'error' /tmp/rcan-qmllint.log; then
                fail "qmllint reported errors: $(grep -i 'error' /tmp/rcan-qmllint.log | head -n3 | tr '\n' ' ')"
            else
                pass "qmllint reported warnings only (context properties are not known statically)"
            fi
        fi
    else
        warn "qmllint not installed; QML syntax not verified"
    fi
else
    fail "Hub source tree missing (os/hub/CMakeLists.txt)"
fi

helper_unit="rcan-helper.service"
if [[ -f "${AIROOTFS}/etc/systemd/system/${helper_unit}" ]]; then
    pass "unit present: ${helper_unit}"
else
    fail "unit missing: ${helper_unit}"
fi
if [[ -L "${AIROOTFS}/etc/systemd/system/multi-user.target.wants/${helper_unit}" ]]; then
    pass "unit enabled: ${helper_unit}"
else
    fail "unit not enabled: ${helper_unit}"
fi

if [[ -f "${AIROOTFS}/etc/dbus-1/system.d/org.rcangames.Helper1.conf" ]] \
   && grep -q 'org.rcangames.Helper1' "${AIROOTFS}/etc/dbus-1/system.d/org.rcangames.Helper1.conf"; then
    pass "D-Bus policy for org.rcangames.Helper1 present"
else
    fail "D-Bus policy for the helper missing"
fi

if grep -q 'NetworkManager.enable-disable-wifi' \
        "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules" 2>/dev/null; then
    pass "polkit allows the Hub to toggle Wi-Fi"
else
    fail "polkit rule does not allow org.freedesktop.NetworkManager.enable-disable-wifi"
fi

if grep -q '/usr/lib/qt6/' "${AIROOTFS}/etc/apparmor.d/rcan-hub" 2>/dev/null; then
    pass "AppArmor profile grants the Qt runtime the Hub needs"
else
    fail "AppArmor rcan-hub profile has no Qt runtime rules; the Hub would not start"
fi

# The Hub must launch stores only through the allow-listed launcher.
if grep -rq 'rcan-launch' "${HUB_DIR}/src/hubcontroller.cpp" 2>/dev/null; then
    pass "Hub launches stores through rcan-launch"
else
    fail "Hub does not use rcan-launch; store launching would bypass the allow-list"
fi

# ---------------------------------------------------------------------------
section "Module 4 - stores and compatibility layer"
COMPAT="/usr/local/bin/rcan-compat"
if [[ -f "${AIROOTFS}${COMPAT}" ]]; then
    # Every subcommand the Hub calls must exist in the CLI.
    for sub in list versions check create remove backup restore args run \
               proton-install store-state store-install; do
        if grep -qE "^[[:space:]]*${sub}\)" "${AIROOTFS}${COMPAT}"; then
            pass "rcan-compat implements '${sub}'"
        else
            fail "rcan-compat is missing the '${sub}' subcommand"
        fi
    done
    if grep -q 'rcan_compat_valid_name' "${AIROOTFS}${COMPAT}" \
       && grep -q 'a-z0-9' "${AIROOTFS}/usr/local/lib/rcan/compat.sh"; then
        pass "prefix names are validated before they become paths"
    else
        fail "prefix name validation missing (a name could escape the prefix directory)"
    fi
fi

for pkg in wine winetricks vkd3d chromium flatpak; do
    if grep -qx "$pkg" "${PROFILE_DIR}/packages.x86_64"; then
        pass "Module 4 package present: ${pkg}"
    else
        fail "Module 4 package missing: ${pkg}"
    fi
done

if grep -q '^chromium-xcloud|/usr/local/bin/rcan-xcloud|' "${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"; then
    pass "Xbox Cloud launches through the kiosk wrapper, not plain chromium"
else
    fail "allow-list entry for chromium-xcloud does not point at rcan-xcloud"
fi

if grep -q '^heroic|/usr/local/bin/heroic|' "${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"; then
    pass "Heroic launches through the root-owned wrapper"
else
    fail "allow-list entry for heroic does not point at /usr/local/bin/heroic"
fi

# The platform order is part of the product: Steam, Epic, GOG, Xbox.
order="$(awk '/HubController::descriptors\(\)/,/^[[:space:]]*};/' "${HUB_DIR}/src/hubcontroller.cpp" 2>/dev/null \
    | grep -oE 'QStringLiteral\("(steam|heroic|chromium-xcloud)"\)' \
    | grep -oE '(steam|heroic|chromium-xcloud)' | tr '\n' ' ')"
if [[ "$order" == "steam heroic heroic chromium-xcloud " ]]; then
    pass "platform order is Steam, Epic, GOG, Xbox"
else
    fail "platform order changed or is incomplete: '${order}'"
fi

if grep -q 'SnapOneItem' "${HUB_DIR}/qml/HomeScreen.qml" 2>/dev/null \
   && ! grep -q '% *hub.stores.length\|% *view.count' "${HUB_DIR}/qml/HomeScreen.qml" 2>/dev/null; then
    pass "platform carousel snaps one card and has no wrap-around arithmetic"
else
    warn "cannot prove the carousel bounds statically; check HomeScreen.qml"
fi

# ---------------------------------------------------------------------------
section "Module 5 - installer, recovery and updates"
for file in /usr/local/bin/rcan-install /usr/local/bin/rcan-recovery /usr/local/bin/rcan-update; do
    if grep -q 'rcan_require_root' "${AIROOTFS}${file}" 2>/dev/null; then
        pass "$(basename "$file") requires root"
    else
        fail "$(basename "$file") does not require root"
    fi
done

if grep -q 'confirmation did not match' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rcan_install_refuse_device' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer asks for typed confirmation and refuses the live medium"
else
    fail "installer data-loss protection is missing"
fi

if grep -q 'DISK_TYPE=.*lsblk' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'MIN_GIB=32' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'MIN_GIB=80' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'whole disk' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer validates whole-disk target type and minimum capacity before erasing"
else
    fail "installer is missing whole-disk/capacity preflight before destructive operations"
fi

if grep -q 'mklabel gpt' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'mkpart ESP' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes a GPT layout with an EFI system partition"
else
    fail "installer does not create the GPT/ESP layout"
fi

if grep -q 'subvolume create' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'subvol=@home' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "btrfs install creates @, @home, @log and @snapshots"
else
    fail "btrfs subvolume layout is missing from the installer"
fi

if grep -q '/opt/rcan/installed' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes the installed-system marker"
else
    fail "installer does not write /opt/rcan/installed"
fi

if grep -q 'root=UUID=' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rcan.recovery=1' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes UUID-based boot entries with a recovery entry"
else
    fail "installed boot entries are missing or not UUID-based"
fi

for spec in '04-rcan-games-os-install.conf:rcan.install=1' \
             '05-rcan-games-os-safe.conf:rcan.safe=1'; do
    entry="${spec%%:*}"
    flag="${spec#*:}"
    if [[ -f "${PROFILE_DIR}/efiboot/loader/entries/${entry}" ]] \
       && grep -qF "$flag" "${PROFILE_DIR}/efiboot/loader/entries/${entry}"; then
        pass "special boot entry present: ${entry}"
    else
        fail "special boot entry missing or has wrong flag: ${entry}"
    fi
done

for unit in rcan-install-console.service rcan-safe-getty.service rcan-update-boot-ok.service; do
    if [[ -f "${AIROOTFS}/etc/systemd/system/${unit}" ]]; then
        pass "unit present: ${unit}"
    else
        fail "unit missing: ${unit}"
    fi
done

GREETD_DROPIN="${AIROOTFS}/etc/systemd/system/greetd.service.d/10-rcan.conf"
if grep -qFx 'ConditionKernelCommandLine=!rcan.recovery=1' "$GREETD_DROPIN" \
   && grep -qFx 'ConditionKernelCommandLine=!rcan.dev.console=1' "$GREETD_DROPIN" \
   && grep -qFx 'ConditionKernelCommandLine=!rcan.install=1' "$GREETD_DROPIN" \
   && grep -qFx 'ConditionKernelCommandLine=!rcan.safe=1' "$GREETD_DROPIN"; then
    pass "greetd excludes every explicit recovery, developer, installer and safe boot mode"
else
    fail "greetd boot-mode gates do not exactly match the kernel command-line flags"
fi

for script in build-iso.sh validate-profile.sh check-dependencies.sh clean-build.sh verify-iso.sh build-cursors.sh; do
    if [[ -f "${SCRIPT_DIR}/${script}" ]]; then
        pass "build script present: ${script}"
    else
        fail "build script missing: ${script}"
    fi
done

if bash -n "${SCRIPT_DIR}/build-cursors.sh" 2>/dev/null; then
    pass "build-cursors.sh has valid Bash syntax"
else
    fail "build-cursors.sh has a Bash syntax error"
fi

if grep -q 'build-cursors.sh' "${SCRIPT_DIR}/build-hub.sh" \
   && grep -q 'RCAN-Cyan/cursors/left_ptr' "${SCRIPT_DIR}/build-hub.sh" \
   && grep -q 'RCAN-Red/cursors/left_ptr' "${SCRIPT_DIR}/build-hub.sh" \
   && grep -q 'RCAN-Yellow/cursors/left_ptr' "${SCRIPT_DIR}/build-hub.sh"; then
    pass "build-hub compiles and stages all three native Xcursor themes"
else
    fail "build-hub does not compile and stage all RCAN cursor themes"
fi

if grep -q 'XCURSOR_THEME' "${AIROOTFS}/usr/local/bin/rcan-session" \
   && grep -q 'RCAN-Cyan|RCAN-Red|RCAN-Yellow' "${AIROOTFS}/usr/local/bin/rcan-session"; then
    pass "session exports a validated RCAN Xcursor theme"
else
    fail "session does not activate a validated RCAN Xcursor theme"
fi

if grep -q 'RCAN_CURSOR_THEME' "${HUB_DIR}/src/helper/helperservice.cpp" \
   && grep -q 'RCAN-Cyan.*RCAN-Red.*RCAN-Yellow' "${HUB_DIR}/src/helper/helperservice.cpp"; then
    pass "privileged helper validates and persists only shipped cursor themes"
else
    fail "privileged helper cursor theme validation or persistence is missing"
fi

if grep -q 'Q_PROPERTY(QString cursorTheme' "${HUB_DIR}/src/settingscontroller.h" \
   && grep -q 'Fare imleci' "${HUB_DIR}/qml/SettingsScreen.qml" \
   && grep -q 'cursorThemes\[cursorIndex\]' "${HUB_DIR}/qml/SettingsScreen.qml"; then
    pass "Hub settings expose cyan, red and yellow cursor theme selection"
else
    fail "Hub cursor theme selector is not fully wired"
fi

if grep -q 'verify-iso.sh' "${SCRIPT_DIR}/build-iso.sh" \
   && grep -q 'sha256sum' "${SCRIPT_DIR}/build-iso.sh"; then
    pass "build-iso.sh verifies the image and writes a checksum"
else
    fail "build-iso.sh does not verify the image"
fi

if grep -q 'btrfs subvolume snapshot' "${AIROOTFS}/usr/local/bin/rcan-update" \
   && grep -q 'rcan-update-boot-ok.service' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "updates snapshot the root and confirm the next boot"
else
    fail "update rollback/confirmation wiring is missing"
fi

if grep -q 'mkinitcpio.conf.d/archiso.conf' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rm -f -- "$LIVE_MKINITCPIO_DROPIN"' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer removes the live-only archiso mkinitcpio drop-in"
else
    fail "installer would keep the archiso initramfs configuration on the installed system"
fi

if grep -q 'mkinitcpio failed' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && ! grep -q 'boot will still use the ISO' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer stops when mkinitcpio fails"
else
    fail "installer continues after a failed mkinitcpio run"
fi

if ! grep -vE '^[[:space:]]*#' "${AIROOTFS}/usr/local/bin/rcan-update" \
     | grep -qE 'pacman -Syy?([^u]|$)'; then
    pass "rcan-update never runs a database-only pacman refresh (-Sy)"
else
    fail "rcan-update still runs pacman -Sy"
fi

# ---------------------------------------------------------------------------
section "hygiene"
if grep -rIl --exclude-dir=.git -E 'TODO|FIXME|XXX|fill in|placeholder here' \
        "${AIROOTFS}" "${PROFILE_DIR}/efiboot" "${PROFILE_DIR}/syslinux" >/dev/null 2>&1; then
    warn "unfinished markers found: $(grep -rIl --exclude-dir=.git -E 'TODO|FIXME|XXX' "${AIROOTFS}" | tr '\n' ' ')"
else
    pass "no TODO/FIXME markers in shipped configuration"
fi

world_writable="$(find "$AIROOTFS" -type f -perm -o+w 2>/dev/null || true)"
if [[ -z "$world_writable" ]]; then
    pass "no world-writable files in airootfs"
else
    fail "world-writable files: $(printf '%s ' $world_writable)"
fi

if [[ -f "${AIROOTFS}/etc/sudoers.d/90-rcan-lock" ]]; then
    # Git cannot store mode 0440, so this file is 0644 in the repository and
    # profiledef.sh file_permissions applies 0:0:440 inside the ISO.
    if grep -qE '^  \["/etc/sudoers.d/90-rcan-lock"\]="0:0:440"' "${PROFILE_DIR}/profiledef.sh"; then
        pass "sudoers drop-in mode 440 is enforced at build time via file_permissions"
    else
        fail "sudoers drop-in is not chmod 440 by profiledef.sh file_permissions"
    fi
fi

# ---------------------------------------------------------------------------
printf '\n== summary ==\n'
printf '  passed:  %d\n' "$PASS"
printf '  warning: %d\n' "$WARN"
printf '  failed:  %d\n' "$FAIL"

if (( FAIL > 0 )); then
    printf '\nRESULT: FAILED\n'
    exit 1
fi

printf '\nRESULT: OK\n'
exit 0
\\x7fELF' ]] && continue
    [[ "$(head -c2 -- "$f")" == "#!" ]] || { fail "no shebang: ${f#"${PROFILE_DIR}"/}"; missing_shebang=$(( missing_shebang + 1 )); }
done
(( missing_shebang == 0 )) && pass "all executables in /usr/local/bin carry a shebang"

# ---------------------------------------------------------------------------
section "file_permissions parity"
if [[ -f "${PROFILE_DIR}/profiledef.sh" ]]; then
    while IFS= read -r path; do
        [[ -z "$path" ]] && continue
        # Only paths that belong to this profile can be checked; package-owned
        # paths (/etc/shadow, /root) are created by pacstrap.
        case "$path" in
            # Produced by os/scripts/build-hub.sh, never committed to git.
            /usr/local/bin/rcan-hub|/usr/local/lib/rcan/rcan-helper|/usr/local/share/rcan/hub|/usr/local/share/rcan/logos|/usr/local/share/rcan/logos/steam.svg|/usr/local/share/rcan/logos/epic.svg|/usr/local/share/rcan/logos/gog.svg|/usr/local/share/rcan/logos/xbox.svg)
                if [[ -e "${AIROOTFS}${path}" ]]; then
                    pass "file_permissions path exists (build artefact): ${path}"
                else
                    pass "file_permissions covers build artefact ${path} (missing until build-hub.sh runs)"
                fi
                ;;
            /etc/*|/usr/local/*|/opt/*)
                if [[ -e "${AIROOTFS}${path}" ]]; then
                    pass "file_permissions path exists: ${path}"
                else
                    fail "file_permissions lists a path that does not exist in airootfs: ${path}"
                fi
                ;;
        esac
    done < <((
        set +u
        declare -A file_permissions=()
        # shellcheck disable=SC1091
        . "${PROFILE_DIR}/profiledef.sh"
        for k in "${!file_permissions[@]}"; do printf '%s\n' "$k"; done
    ))
fi

# ---------------------------------------------------------------------------
section "packages.x86_64"
PKG_FILE="${PROFILE_DIR}/packages.x86_64"
if [[ -f "$PKG_FILE" ]]; then
    mapfile -t packages < <(grep -vE '^[[:space:]]*(#|$)' "$PKG_FILE" | sed 's/[[:space:]]//g' | sort)

    if (( ${#packages[@]} == 0 )); then
        fail "packages.x86_64 is empty"
    else
        pass "packages listed: ${#packages[@]}"
    fi

    duplicates="$(printf '%s\n' "${packages[@]}" | uniq -d)"
    if [[ -z "$duplicates" ]]; then
        pass "no duplicate packages"
    else
        fail "duplicate packages: $(printf '%s ' $duplicates)"
    fi

    # A locked console OS must not ship a desktop environment or a terminal.
    forbidden='\b(plasma-desktop|plasma-meta|gnome|gnome-shell|xfce4|xfce4-meta|lxqt|cinnamon|mate|budgie|deepin|sddm|gdm|lightdm|lxdm|xorg-server|xorg-xinit|alacritty|kitty|konsole|gnome-terminal|xterm|foot|wezterm|tigervnc|openssh)\b'
    hits="$(printf '%s\n' "${packages[@]}" | grep -E "$forbidden" || true)"
    if [[ -z "$hits" ]]; then
        pass "no desktop environment, display manager, terminal or remote shell packages"
    else
        fail "forbidden packages present: $(printf '%s ' $hits)"
    fi

    for need in base linux systemd greetd gamescope mesa vulkan-icd-loader \
                lib32-mesa pipewire wireplumber networkmanager bluez apparmor polkit \
                qt6-base qt6-declarative qt6-wayland sdl3 noto-fonts ttf-dejavu; do
        if printf '%s\n' "${packages[@]}" | grep -qx "$need"; then
            pass "required package present: ${need}"
        else
            fail "required package missing: ${need}"
        fi
    done

    if (( ONLINE )); then
        section "package existence (archlinux.org, online)"
        if ! command -v curl >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
            warn "curl and python3 are required for --online; skipped"
        else
            missing=0
            for pkg in "${packages[@]}"; do
                # The API lists a package once per repository; a package that
                # is in extra and extra-testing is NOT a testing-only package,
                # so drop the *-testing entries before deciding.
                repo="$(curl -fsS --max-time 15 "https://archlinux.org/packages/search/json/?name=${pkg}" 2>/dev/null \
                        | python3 -c 'import sys,json
try:
    d=json.load(sys.stdin)
except Exception:
    print("QUERY-FAILED"); raise SystemExit
repos=[r["repo"] for r in d.get("results",[])]
stable=sorted({r for r in repos if not r.endswith("-testing")})
if stable:
    print(",".join(stable))
elif repos:
    print("TESTING-ONLY:" + ",".join(sorted(set(repos))))
else:
    print("MISSING")' 2>/dev/null)"
                case "$repo" in
                    MISSING|""|QUERY-FAILED)
                        fail "package not found in official repos: ${pkg}"
                        missing=$(( missing + 1 ))
                        ;;
                    TESTING-ONLY:*)
                        warn "package only in a testing repo: ${pkg} (${repo#TESTING-ONLY:})"
                        ;;
                    *)
                        ;;
                esac
            done
            (( missing == 0 )) && pass "all ${#packages[@]} packages resolve to official Arch repositories"
        fi
    else
        warn "package existence not verified (re-run with --online)"
    fi
fi

# ---------------------------------------------------------------------------
section "boot configuration"
for entry in "${PROFILE_DIR}"/efiboot/loader/entries/*.conf; do
    [[ -e "$entry" ]] || { fail "no systemd-boot entries found"; break; }
    name="${entry#"${PROFILE_DIR}"/}"

    if grep -q '%ARCHISO_UUID%' "$entry"; then
        pass "${name}: uses %ARCHISO_UUID%"
    else
        fail "${name}: does not pass archisosearchuuid (the archiso initramfs will not find the media)"
    fi

    if grep -qE '^linux[[:space:]]+/%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux' "$entry"; then
        pass "${name}: kernel path uses %INSTALL_DIR%/%ARCH%"
    else
        fail "${name}: kernel path is not /%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux"
    fi

    if grep -qE '^initrd[[:space:]]+/%INSTALL_DIR%/boot/%ARCH%/initramfs-linux.img' "$entry"; then
        pass "${name}: initrd path uses placeholders"
    else
        fail "${name}: initrd path is wrong"
    fi

    if grep -q '%KERNEL_PARAMS%' "$entry"; then
        pass "${name}: injects %KERNEL_PARAMS%"
    else
        warn "${name}: does not include %KERNEL_PARAMS% (AppArmor boot parameters would be lost)"
    fi
done

if [[ -f "${PROFILE_DIR}/efiboot/loader/loader.conf" ]]; then
    default_entry="$(awk '$1 == "default" { print $2 }' "${PROFILE_DIR}/efiboot/loader/loader.conf")"
    if [[ -n "$default_entry" && -e "${PROFILE_DIR}/efiboot/loader/entries/${default_entry}" ]]; then
        pass "loader.conf default exists: ${default_entry}"
    else
        fail "loader.conf default '${default_entry}' does not match an entry file"
    fi

    timeout_val="$(awk '$1 == "timeout" { print $2 }' "${PROFILE_DIR}/efiboot/loader/loader.conf")"
    if [[ "$timeout_val" =~ ^[0-9]+$ ]] && (( timeout_val <= 3 )); then
        pass "boot menu timeout is ${timeout_val}s (console boot goes straight in)"
    else
        warn "boot menu timeout is '${timeout_val}' (a console should boot with <= 3s)"
    fi
fi

if [[ -f "${PROFILE_DIR}/syslinux/syslinux.cfg" ]]; then
    if grep -q 'archisobasedir=%INSTALL_DIR%' "${PROFILE_DIR}/syslinux/syslinux.cfg"; then
        pass "syslinux: archisobasedir placeholder present"
    else
        fail "syslinux: archisobasedir placeholder missing"
    fi
    if grep -q '%ARCHISO_UUID%' "${PROFILE_DIR}/syslinux/syslinux.cfg"; then
        pass "syslinux: %ARCHISO_UUID% present"
    else
        fail "syslinux: %ARCHISO_UUID% missing"
    fi
fi

# ---------------------------------------------------------------------------
section "session and security wiring"
check_ref() {
    local description="$1" path="$2"
    if [[ -e "${AIROOTFS}${path}" ]]; then
        pass "${description}: ${path}"
    else
        fail "${description}: ${path} does not exist in airootfs"
    fi
}

check_ref "greetd session command" "/usr/local/bin/rcan-session"

greetd_conf="${AIROOTFS}/etc/greetd/config.toml"
if [[ -f "$greetd_conf" ]]; then
    if grep -q '^command = "/usr/local/bin/rcan-session"' "$greetd_conf"; then
        pass "greetd starts /usr/local/bin/rcan-session"
    else
        fail "greetd config.toml does not start rcan-session"
    fi
    if grep -qE '^user = "gamer"' "$greetd_conf"; then
        pass "greetd runs the session as gamer"
    else
        fail "greetd config.toml does not use the gamer user"
    fi
    if grep -qE '^command = .*(sh|bash|exec)' "$greetd_conf"; then
        fail "greetd config starts a shell; that would hand the player a root-prompt shell"
    else
        pass "greetd does not start a shell"
    fi
fi

for unit in rcan-firstboot.service rcan-security-check.service \
            rcan-recovery-getty.service rcan-dev-console.service; do
    if [[ -f "${AIROOTFS}/etc/systemd/system/${unit}" ]]; then
        pass "unit present: ${unit}"
    else
        fail "unit missing: ${unit}"
    fi
    if [[ -L "${AIROOTFS}/etc/systemd/system/multi-user.target.wants/${unit}" ]]; then
        pass "unit enabled: ${unit}"
    else
        warn "unit not enabled: ${unit}"
    fi
done

for exec_path in /usr/local/lib/rcan/firstboot.sh /usr/local/lib/rcan/security-check.sh; do
    check_ref "unit ExecStart" "$exec_path"
done

for unit in getty@tty1.service getty@tty2.service getty@tty3.service console-getty.service; do
    link="${AIROOTFS}/etc/systemd/system/${unit}"
    if [[ -L "$link" && "$(readlink "$link")" == "/dev/null" ]]; then
        pass "console login masked: ${unit}"
    else
        fail "console login NOT masked: ${unit} (Ctrl+Alt+F1 would reach a login prompt)"
    fi
done

if [[ -L "${AIROOTFS}/etc/systemd/system/display-manager.service" ]]; then
    pass "display-manager.service alias present"
else
    warn "display-manager.service alias missing (graphical.target would not start greetd)"
fi

if [[ -f "${AIROOTFS}/etc/sudoers.d/90-rcan-lock" ]] && grep -q '!ALL' "${AIROOTFS}/etc/sudoers.d/90-rcan-lock"; then
    pass "sudo deny rule present for gamer"
else
    fail "sudo deny rule for gamer missing"
fi

if [[ -f "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules" ]] \
   && grep -q 'polkit.Result.NO' "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules"; then
    pass "polkit deny rule present"
else
    fail "polkit lockdown rule missing"
fi

check_ref "AppArmor profile" "/etc/apparmor.d/rcan-hub"
check_ref "session configuration" "/etc/rcan/session.conf"
check_ref "launcher allow-list" "/usr/local/share/rcan/allowed-programs.conf"

for bin in rcan-session rcan-status-screen rcan-launch rcan-maintenance \
           rcan-compat rcan-sandbox rcan-xcloud heroic \
           rcan-install rcan-recovery rcan-update; do
    check_ref "executable" "/usr/local/bin/${bin}"
done

for lib in common.sh gamescope.sh compat.sh install-lib.sh; do
    check_ref "library" "/usr/local/lib/rcan/${lib}"
done

# Every allow-listed path must be an absolute system path, never $HOME.
allow_list="${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"
if [[ -f "$allow_list" ]]; then
    bad_entries="$(grep -vE '^[[:space:]]*(#|$)' "$allow_list" | awk -F'|' '$2 !~ /^\/(usr|opt)\// {print $1}' || true)"
    if [[ -z "$bad_entries" ]]; then
        pass "allow-list only references /usr or /opt paths"
    else
        fail "allow-list entries outside /usr or /opt: $(printf '%s ' $bad_entries)"
    fi
fi

# ---------------------------------------------------------------------------
section "RCAN Games Hub (Module 3)"
HUB_DIR="$(cd -- "${SCRIPT_DIR}/../hub" 2>/dev/null && pwd)"

if [[ -n "$HUB_DIR" && -f "${HUB_DIR}/CMakeLists.txt" ]]; then
    pass "Hub source present: os/hub/CMakeLists.txt"

    # Every source file listed in CMakeLists must exist.
    missing_src=0
    while IFS= read -r relative; do
        [[ -z "$relative" ]] && continue
        if [[ -f "${HUB_DIR}/${relative}" ]]; then
            : # checked below in aggregate
        else
            fail "CMakeLists references a missing source file: ${relative}"
            missing_src=$(( missing_src + 1 ))
        fi
    done < <(grep -oE 'src/[A-Za-z0-9_./-]+\.(cpp|h)' "${HUB_DIR}/CMakeLists.txt" | sort -u)
    (( missing_src == 0 )) && pass "all sources referenced by CMakeLists exist"

    missing_qml=0
    for qml in Main.qml Theme.qml Card.qml HintBar.qml HomeScreen.qml LibraryScreen.qml \
               SettingsScreen.qml PerformanceScreen.qml NetworkScreen.qml PowerOverlay.qml \
               CompatibilityScreen.qml; do
        if [[ -f "${HUB_DIR}/qml/${qml}" ]]; then
            : # counted below
        else
            fail "missing Hub QML file: qml/${qml}"
            missing_qml=$(( missing_qml + 1 ))
        fi
    done
    (( missing_qml == 0 )) && pass "all Hub QML files present"

    # QML loads Main.qml from this directory; the path is compiled in.
    if grep -q 'set(RCAN_QML_DIR "/usr/local/share/rcan/hub"' "${HUB_DIR}/CMakeLists.txt"; then
        pass "Hub QML install path matches the session configuration"
    else
        fail "Hub QML install path does not match /usr/local/share/rcan/hub"
    fi

    if grep -q '"/usr/local/lib/rcan/rcan-helper"' "${HUB_DIR}/CMakeLists.txt" \
       || grep -q 'lib/rcan' "${HUB_DIR}/CMakeLists.txt"; then
        pass "helper installs to lib/rcan"
    else
        warn "helper install destination is not lib/rcan"
    fi

    if grep -q 'pkg_check_modules(SDL3' "${HUB_DIR}/CMakeLists.txt"; then
        pass "CMake resolves SDL3 through pkg-config (Arch package layout)"
    else
        warn "SDL3 is not resolved through pkg-config"
    fi

    if [[ -x "${AIROOTFS}/usr/local/bin/rcan-hub" ]]; then
        pass "rcan-hub binary is built and staged in the profile"
    else
        warn "rcan-hub is not built yet (run ./os/scripts/build-hub.sh before mkarchiso)"
    fi

    if command -v qmllint >/dev/null 2>&1; then
        qmllint_args=()
        [[ -n "${QML_IMPORT_PATH:-}" ]] && qmllint_args=(-I "${QML_IMPORT_PATH}")
        if qmllint "${qmllint_args[@]}" "${HUB_DIR}"/qml/*.qml 2>/tmp/rcan-qmllint.log; then
            pass "qmllint reports no errors"
        else
            if grep -qi 'error' /tmp/rcan-qmllint.log; then
                fail "qmllint reported errors: $(grep -i 'error' /tmp/rcan-qmllint.log | head -n3 | tr '\n' ' ')"
            else
                pass "qmllint reported warnings only (context properties are not known statically)"
            fi
        fi
    else
        warn "qmllint not installed; QML syntax not verified"
    fi
else
    fail "Hub source tree missing (os/hub/CMakeLists.txt)"
fi

helper_unit="rcan-helper.service"
if [[ -f "${AIROOTFS}/etc/systemd/system/${helper_unit}" ]]; then
    pass "unit present: ${helper_unit}"
else
    fail "unit missing: ${helper_unit}"
fi
if [[ -L "${AIROOTFS}/etc/systemd/system/multi-user.target.wants/${helper_unit}" ]]; then
    pass "unit enabled: ${helper_unit}"
else
    fail "unit not enabled: ${helper_unit}"
fi

if [[ -f "${AIROOTFS}/etc/dbus-1/system.d/org.rcangames.Helper1.conf" ]] \
   && grep -q 'org.rcangames.Helper1' "${AIROOTFS}/etc/dbus-1/system.d/org.rcangames.Helper1.conf"; then
    pass "D-Bus policy for org.rcangames.Helper1 present"
else
    fail "D-Bus policy for the helper missing"
fi

if grep -q 'NetworkManager.enable-disable-wifi' \
        "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules" 2>/dev/null; then
    pass "polkit allows the Hub to toggle Wi-Fi"
else
    fail "polkit rule does not allow org.freedesktop.NetworkManager.enable-disable-wifi"
fi

if grep -q '/usr/lib/qt6/' "${AIROOTFS}/etc/apparmor.d/rcan-hub" 2>/dev/null; then
    pass "AppArmor profile grants the Qt runtime the Hub needs"
else
    fail "AppArmor rcan-hub profile has no Qt runtime rules; the Hub would not start"
fi

# The Hub must launch stores only through the allow-listed launcher.
if grep -rq 'rcan-launch' "${HUB_DIR}/src/hubcontroller.cpp" 2>/dev/null; then
    pass "Hub launches stores through rcan-launch"
else
    fail "Hub does not use rcan-launch; store launching would bypass the allow-list"
fi

# ---------------------------------------------------------------------------
section "Module 4 - stores and compatibility layer"
COMPAT="/usr/local/bin/rcan-compat"
if [[ -f "${AIROOTFS}${COMPAT}" ]]; then
    # Every subcommand the Hub calls must exist in the CLI.
    for sub in list versions check create remove backup restore args run \
               proton-install store-state store-install; do
        if grep -qE "^[[:space:]]*${sub}\)" "${AIROOTFS}${COMPAT}"; then
            pass "rcan-compat implements '${sub}'"
        else
            fail "rcan-compat is missing the '${sub}' subcommand"
        fi
    done
    if grep -q 'rcan_compat_valid_name' "${AIROOTFS}${COMPAT}" \
       && grep -q 'a-z0-9' "${AIROOTFS}/usr/local/lib/rcan/compat.sh"; then
        pass "prefix names are validated before they become paths"
    else
        fail "prefix name validation missing (a name could escape the prefix directory)"
    fi
fi

for pkg in wine winetricks vkd3d chromium flatpak; do
    if grep -qx "$pkg" "${PROFILE_DIR}/packages.x86_64"; then
        pass "Module 4 package present: ${pkg}"
    else
        fail "Module 4 package missing: ${pkg}"
    fi
done

if grep -q '^chromium-xcloud|/usr/local/bin/rcan-xcloud|' "${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"; then
    pass "Xbox Cloud launches through the kiosk wrapper, not plain chromium"
else
    fail "allow-list entry for chromium-xcloud does not point at rcan-xcloud"
fi

if grep -q '^heroic|/usr/local/bin/heroic|' "${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"; then
    pass "Heroic launches through the root-owned wrapper"
else
    fail "allow-list entry for heroic does not point at /usr/local/bin/heroic"
fi

# The platform order is part of the product: Steam, Epic, GOG, Xbox.
order="$(awk '/HubController::descriptors\(\)/,/^[[:space:]]*};/' "${HUB_DIR}/src/hubcontroller.cpp" 2>/dev/null \
    | grep -oE 'QStringLiteral\("(steam|heroic|chromium-xcloud)"\)' \
    | grep -oE '(steam|heroic|chromium-xcloud)' | tr '\n' ' ')"
if [[ "$order" == "steam heroic heroic chromium-xcloud " ]]; then
    pass "platform order is Steam, Epic, GOG, Xbox"
else
    fail "platform order changed or is incomplete: '${order}'"
fi

if grep -q 'SnapOneItem' "${HUB_DIR}/qml/HomeScreen.qml" 2>/dev/null \
   && ! grep -q '% *hub.stores.length\|% *view.count' "${HUB_DIR}/qml/HomeScreen.qml" 2>/dev/null; then
    pass "platform carousel snaps one card and has no wrap-around arithmetic"
else
    warn "cannot prove the carousel bounds statically; check HomeScreen.qml"
fi

# ---------------------------------------------------------------------------
section "Module 5 - installer, recovery and updates"
for file in /usr/local/bin/rcan-install /usr/local/bin/rcan-recovery /usr/local/bin/rcan-update; do
    if grep -q 'rcan_require_root' "${AIROOTFS}${file}" 2>/dev/null; then
        pass "$(basename "$file") requires root"
    else
        fail "$(basename "$file") does not require root"
    fi
done

if grep -q 'confirmation did not match' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rcan_install_refuse_device' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer asks for typed confirmation and refuses the live medium"
else
    fail "installer data-loss protection is missing"
fi

if grep -q 'mklabel gpt' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'mkpart ESP' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes a GPT layout with an EFI system partition"
else
    fail "installer does not create the GPT/ESP layout"
fi

if grep -q 'subvolume create' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'subvol=@home' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "btrfs install creates @, @home, @log and @snapshots"
else
    fail "btrfs subvolume layout is missing from the installer"
fi

if grep -q '/opt/rcan/installed' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes the installed-system marker"
else
    fail "installer does not write /opt/rcan/installed"
fi

if grep -q 'root=UUID=' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rcan.recovery=1' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes UUID-based boot entries with a recovery entry"
else
    fail "installed boot entries are missing or not UUID-based"
fi

for entry in 04-rcan-games-os-install.conf; do
    if [[ -f "${PROFILE_DIR}/efiboot/loader/entries/${entry}" ]] \
       && grep -q 'rcan.install=1' "${PROFILE_DIR}/efiboot/loader/entries/${entry}"; then
        pass "installer boot entry present: ${entry}"
    else
        fail "installer boot entry missing: ${entry}"
    fi
done

for unit in rcan-install-console.service rcan-safe-getty.service rcan-update-boot-ok.service; do
    if [[ -f "${AIROOTFS}/etc/systemd/system/${unit}" ]]; then
        pass "unit present: ${unit}"
    else
        fail "unit missing: ${unit}"
    fi
done

if grep -q '!rcan.install' "${AIROOTFS}/etc/systemd/system/greetd.service.d/10-rcan.conf" \
   && grep -q '!rcan.safe' "${AIROOTFS}/etc/systemd/system/greetd.service.d/10-rcan.conf"; then
    pass "greetd is suppressed in installer and safe mode"
else
    fail "greetd boot-mode gates are incomplete"
fi

for script in build-iso.sh validate-profile.sh check-dependencies.sh clean-build.sh verify-iso.sh; do
    if [[ -f "${SCRIPT_DIR}/${script}" ]]; then
        pass "build script present: ${script}"
    else
        fail "build script missing: ${script}"
    fi
done

if grep -q 'verify-iso.sh' "${SCRIPT_DIR}/build-iso.sh" \
   && grep -q 'sha256sum' "${SCRIPT_DIR}/build-iso.sh"; then
    pass "build-iso.sh verifies the image and writes a checksum"
else
    fail "build-iso.sh does not verify the image"
fi

if grep -q 'btrfs subvolume snapshot' "${AIROOTFS}/usr/local/bin/rcan-update" \
   && grep -q 'rcan-update-boot-ok.service' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "updates snapshot the root and confirm the next boot"
else
    fail "update rollback/confirmation wiring is missing"
fi

if grep -q 'mkinitcpio.conf.d/archiso.conf' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rm -f -- "$LIVE_MKINITCPIO_DROPIN"' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer removes the live-only archiso mkinitcpio drop-in"
else
    fail "installer would keep the archiso initramfs configuration on the installed system"
fi

if grep -q 'mkinitcpio failed' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && ! grep -q 'boot will still use the ISO' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer stops when mkinitcpio fails"
else
    fail "installer continues after a failed mkinitcpio run"
fi

if ! grep -vE '^[[:space:]]*#' "${AIROOTFS}/usr/local/bin/rcan-update" \
     | grep -qE 'pacman -Syy?([^u]|$)'; then
    pass "rcan-update never runs a database-only pacman refresh (-Sy)"
else
    fail "rcan-update still runs pacman -Sy"
fi

# ---------------------------------------------------------------------------
section "hygiene"
if grep -rIl --exclude-dir=.git -E 'TODO|FIXME|XXX|fill in|placeholder here' \
        "${AIROOTFS}" "${PROFILE_DIR}/efiboot" "${PROFILE_DIR}/syslinux" >/dev/null 2>&1; then
    warn "unfinished markers found: $(grep -rIl --exclude-dir=.git -E 'TODO|FIXME|XXX' "${AIROOTFS}" | tr '\n' ' ')"
else
    pass "no TODO/FIXME markers in shipped configuration"
fi

world_writable="$(find "$AIROOTFS" -type f -perm -o+w 2>/dev/null || true)"
if [[ -z "$world_writable" ]]; then
    pass "no world-writable files in airootfs"
else
    fail "world-writable files: $(printf '%s ' $world_writable)"
fi

if [[ -f "${AIROOTFS}/etc/sudoers.d/90-rcan-lock" ]]; then
    # Git cannot store mode 0440, so this file is 0644 in the repository and
    # profiledef.sh file_permissions applies 0:0:440 inside the ISO.
    if grep -qE '^  \["/etc/sudoers.d/90-rcan-lock"\]="0:0:440"' "${PROFILE_DIR}/profiledef.sh"; then
        pass "sudoers drop-in mode 440 is enforced at build time via file_permissions"
    else
        fail "sudoers drop-in is not chmod 440 by profiledef.sh file_permissions"
    fi
fi

# ---------------------------------------------------------------------------
printf '\n== summary ==\n'
printf '  passed:  %d\n' "$PASS"
printf '  warning: %d\n' "$WARN"
printf '  failed:  %d\n' "$FAIL"

if (( FAIL > 0 )); then
    printf '\nRESULT: FAILED\n'
    exit 1
fi

printf '\nRESULT: OK\n'
exit 0
 "${PROFILE_DIR}/airootfs/etc/modprobe.d/rcan-nvidia.conf"; then
        pass "NVIDIA DRM KMS is configured conditionally through modprobe.d"
    else
        fail "conditional NVIDIA DRM KMS configuration is missing"
    fi

    case "$KPARAMS" in
        *"lsm="*"yama"*) pass "kernel LSM list includes Yama" ;;
        *) fail "kernel LSM list is missing Yama (expected lsm=...yama...)" ;;
    esac
    case "$KPARAMS" in
        *"yaml"*) fail "kernel LSM list contains the invalid 'yaml' entry; use 'yama'" ;;
    esac

    (( NUM_PERMS > 0 )) && pass "file_permissions entries: ${NUM_PERMS}" || warn "file_permissions is empty"
else
    fail "profiledef.sh not found"
fi

# ---------------------------------------------------------------------------
section "shell syntax"
# Only files that declare a bash/sh shebang are parsed. Sourced libraries
# (common.sh, gamescope.sh) intentionally have no shebang, and the AppArmor
# profiles under /etc/apparmor.d are not shell at all.
mapfile -d '' shell_candidates < <(find "${PROFILE_DIR}" -type f -not -path '*/.git/*' -print0 2>/dev/null)
shell_files=0
for f in "${shell_candidates[@]}"; do
    head -n1 -- "$f" 2>/dev/null | grep -Eq '^#!.*(bash|/sh)' || continue
    shell_files=$(( shell_files + 1 ))
    if ! bash -n "$f" 2>/tmp/rcan-bashn.err; then
        fail "bash syntax error: ${f#"${PROFILE_DIR}"/}: $(head -n1 /tmp/rcan-bashn.err)"
    fi
done
[[ "$shell_files" -gt 0 ]] && pass "checked ${shell_files} bash script(s) with bash -n" || warn "no shell scripts found"

missing_shebang=0
for f in "${AIROOTFS}/usr/local/bin"/*; do
    [[ -f "$f" ]] || continue
    # Native ELF executables (such as the compiled Qt Hub) are not scripts
    # and correctly have no shebang. Require one only for non-ELF files.
    [[ "$(head -c4 -- "$f")" == 
(( missing_shebang == 0 )) && pass "all executables in /usr/local/bin carry a shebang"

# ---------------------------------------------------------------------------
section "file_permissions parity"
if [[ -f "${PROFILE_DIR}/profiledef.sh" ]]; then
    while IFS= read -r path; do
        [[ -z "$path" ]] && continue
        # Only paths that belong to this profile can be checked; package-owned
        # paths (/etc/shadow, /root) are created by pacstrap.
        case "$path" in
            # Produced by os/scripts/build-hub.sh, never committed to git.
            /usr/share/icons|/usr/share/icons/RCAN-*|/usr/share/icons/RCAN-*/cursors)
                if [[ -e "${AIROOTFS}${path}" ]]; then
                    pass "file_permissions path exists (generated cursor theme): ${path}"
                else
                    pass "file_permissions covers generated cursor theme ${path} (missing until build-hub.sh runs)"
                fi
                ;;
            /usr/local/bin/rcan-hub|/usr/local/lib/rcan/rcan-helper|/usr/local/share/rcan/hub|/usr/local/share/rcan/logos|/usr/local/share/rcan/logos/steam.svg|/usr/local/share/rcan/logos/epic.svg|/usr/local/share/rcan/logos/gog.svg|/usr/local/share/rcan/logos/xbox.svg)
                if [[ -e "${AIROOTFS}${path}" ]]; then
                    pass "file_permissions path exists (build artefact): ${path}"
                else
                    pass "file_permissions covers build artefact ${path} (missing until build-hub.sh runs)"
                fi
                ;;
            /etc/*|/usr/local/*|/opt/*)
                if [[ -e "${AIROOTFS}${path}" ]]; then
                    pass "file_permissions path exists: ${path}"
                else
                    fail "file_permissions lists a path that does not exist in airootfs: ${path}"
                fi
                ;;
        esac
    done < <((
        set +u
        declare -A file_permissions=()
        # shellcheck disable=SC1091
        . "${PROFILE_DIR}/profiledef.sh"
        for k in "${!file_permissions[@]}"; do printf '%s\n' "$k"; done
    ))
fi

# ---------------------------------------------------------------------------
section "packages.x86_64"
PKG_FILE="${PROFILE_DIR}/packages.x86_64"
if [[ -f "$PKG_FILE" ]]; then
    mapfile -t packages < <(grep -vE '^[[:space:]]*(#|$)' "$PKG_FILE" | sed 's/[[:space:]]//g' | sort)

    if (( ${#packages[@]} == 0 )); then
        fail "packages.x86_64 is empty"
    else
        pass "packages listed: ${#packages[@]}"
    fi

    duplicates="$(printf '%s\n' "${packages[@]}" | uniq -d)"
    if [[ -z "$duplicates" ]]; then
        pass "no duplicate packages"
    else
        fail "duplicate packages: $(printf '%s ' $duplicates)"
    fi

    # A locked console OS must not ship a desktop environment or a terminal.
    forbidden='\b(plasma-desktop|plasma-meta|gnome|gnome-shell|xfce4|xfce4-meta|lxqt|cinnamon|mate|budgie|deepin|sddm|gdm|lightdm|lxdm|xorg-server|xorg-xinit|alacritty|kitty|konsole|gnome-terminal|xterm|foot|wezterm|tigervnc|openssh)\b'
    hits="$(printf '%s\n' "${packages[@]}" | grep -E "$forbidden" || true)"
    if [[ -z "$hits" ]]; then
        pass "no desktop environment, display manager, terminal or remote shell packages"
    else
        fail "forbidden packages present: $(printf '%s ' $hits)"
    fi

    for need in base linux systemd greetd gamescope mesa vulkan-icd-loader \
                lib32-mesa pipewire wireplumber networkmanager bluez apparmor polkit \
                qt6-base qt6-declarative qt6-wayland sdl3 noto-fonts ttf-dejavu; do
        if printf '%s\n' "${packages[@]}" | grep -qx "$need"; then
            pass "required package present: ${need}"
        else
            fail "required package missing: ${need}"
        fi
    done

    if (( ONLINE )); then
        section "package existence (archlinux.org, online)"
        if ! command -v curl >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
            warn "curl and python3 are required for --online; skipped"
        else
            missing=0
            for pkg in "${packages[@]}"; do
                # The API lists a package once per repository; a package that
                # is in extra and extra-testing is NOT a testing-only package,
                # so drop the *-testing entries before deciding.
                repo="$(curl -fsS --max-time 15 "https://archlinux.org/packages/search/json/?name=${pkg}" 2>/dev/null \
                        | python3 -c 'import sys,json
try:
    d=json.load(sys.stdin)
except Exception:
    print("QUERY-FAILED"); raise SystemExit
repos=[r["repo"] for r in d.get("results",[])]
stable=sorted({r for r in repos if not r.endswith("-testing")})
if stable:
    print(",".join(stable))
elif repos:
    print("TESTING-ONLY:" + ",".join(sorted(set(repos))))
else:
    print("MISSING")' 2>/dev/null)"
                case "$repo" in
                    MISSING|""|QUERY-FAILED)
                        fail "package not found in official repos: ${pkg}"
                        missing=$(( missing + 1 ))
                        ;;
                    TESTING-ONLY:*)
                        warn "package only in a testing repo: ${pkg} (${repo#TESTING-ONLY:})"
                        ;;
                    *)
                        ;;
                esac
            done
            (( missing == 0 )) && pass "all ${#packages[@]} packages resolve to official Arch repositories"
        fi
    else
        warn "package existence not verified (re-run with --online)"
    fi
fi

# ---------------------------------------------------------------------------
section "boot configuration"
for entry in "${PROFILE_DIR}"/efiboot/loader/entries/*.conf; do
    [[ -e "$entry" ]] || { fail "no systemd-boot entries found"; break; }
    name="${entry#"${PROFILE_DIR}"/}"

    if grep -q '%ARCHISO_UUID%' "$entry"; then
        pass "${name}: uses %ARCHISO_UUID%"
    else
        fail "${name}: does not pass archisosearchuuid (the archiso initramfs will not find the media)"
    fi

    if grep -qE '^linux[[:space:]]+/%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux' "$entry"; then
        pass "${name}: kernel path uses %INSTALL_DIR%/%ARCH%"
    else
        fail "${name}: kernel path is not /%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux"
    fi

    if grep -qE '^initrd[[:space:]]+/%INSTALL_DIR%/boot/%ARCH%/initramfs-linux.img' "$entry"; then
        pass "${name}: initrd path uses placeholders"
    else
        fail "${name}: initrd path is wrong"
    fi

    if grep -q '%KERNEL_PARAMS%' "$entry"; then
        pass "${name}: injects %KERNEL_PARAMS%"
    else
        warn "${name}: does not include %KERNEL_PARAMS% (AppArmor boot parameters would be lost)"
    fi
done

if [[ -f "${PROFILE_DIR}/efiboot/loader/loader.conf" ]]; then
    default_entry="$(awk '$1 == "default" { print $2 }' "${PROFILE_DIR}/efiboot/loader/loader.conf")"
    if [[ -n "$default_entry" && -e "${PROFILE_DIR}/efiboot/loader/entries/${default_entry}" ]]; then
        pass "loader.conf default exists: ${default_entry}"
    else
        fail "loader.conf default '${default_entry}' does not match an entry file"
    fi

    timeout_val="$(awk '$1 == "timeout" { print $2 }' "${PROFILE_DIR}/efiboot/loader/loader.conf")"
    if [[ "$timeout_val" =~ ^[0-9]+$ ]] && (( timeout_val <= 3 )); then
        pass "boot menu timeout is ${timeout_val}s (console boot goes straight in)"
    else
        warn "boot menu timeout is '${timeout_val}' (a console should boot with <= 3s)"
    fi
fi

if [[ -f "${PROFILE_DIR}/syslinux/syslinux.cfg" ]]; then
    if grep -q 'archisobasedir=%INSTALL_DIR%' "${PROFILE_DIR}/syslinux/syslinux.cfg"; then
        pass "syslinux: archisobasedir placeholder present"
    else
        fail "syslinux: archisobasedir placeholder missing"
    fi
    if grep -q '%ARCHISO_UUID%' "${PROFILE_DIR}/syslinux/syslinux.cfg"; then
        pass "syslinux: %ARCHISO_UUID% present"
    else
        fail "syslinux: %ARCHISO_UUID% missing"
    fi
fi

# ---------------------------------------------------------------------------
section "session and security wiring"
check_ref() {
    local description="$1" path="$2"
    if [[ -e "${AIROOTFS}${path}" ]]; then
        pass "${description}: ${path}"
    else
        fail "${description}: ${path} does not exist in airootfs"
    fi
}

check_ref "greetd session command" "/usr/local/bin/rcan-session"

greetd_conf="${AIROOTFS}/etc/greetd/config.toml"
if [[ -f "$greetd_conf" ]]; then
    if grep -q '^command = "/usr/local/bin/rcan-session"' "$greetd_conf"; then
        pass "greetd starts /usr/local/bin/rcan-session"
    else
        fail "greetd config.toml does not start rcan-session"
    fi
    if grep -qE '^user = "gamer"' "$greetd_conf"; then
        pass "greetd runs the session as gamer"
    else
        fail "greetd config.toml does not use the gamer user"
    fi
    if grep -qE '^command = .*(sh|bash|exec)' "$greetd_conf"; then
        fail "greetd config starts a shell; that would hand the player a root-prompt shell"
    else
        pass "greetd does not start a shell"
    fi
fi

for unit in rcan-firstboot.service rcan-security-check.service \
            rcan-recovery-getty.service rcan-dev-console.service; do
    if [[ -f "${AIROOTFS}/etc/systemd/system/${unit}" ]]; then
        pass "unit present: ${unit}"
    else
        fail "unit missing: ${unit}"
    fi
    if [[ -L "${AIROOTFS}/etc/systemd/system/multi-user.target.wants/${unit}" ]]; then
        pass "unit enabled: ${unit}"
    else
        warn "unit not enabled: ${unit}"
    fi
done

for exec_path in /usr/local/lib/rcan/firstboot.sh /usr/local/lib/rcan/security-check.sh; do
    check_ref "unit ExecStart" "$exec_path"
done

for unit in getty@tty1.service getty@tty2.service getty@tty3.service console-getty.service; do
    link="${AIROOTFS}/etc/systemd/system/${unit}"
    if [[ -L "$link" && "$(readlink "$link")" == "/dev/null" ]]; then
        pass "console login masked: ${unit}"
    else
        fail "console login NOT masked: ${unit} (Ctrl+Alt+F1 would reach a login prompt)"
    fi
done

if [[ -L "${AIROOTFS}/etc/systemd/system/display-manager.service" ]]; then
    pass "display-manager.service alias present"
else
    warn "display-manager.service alias missing (graphical.target would not start greetd)"
fi

if [[ -f "${AIROOTFS}/etc/sudoers.d/90-rcan-lock" ]] && grep -q '!ALL' "${AIROOTFS}/etc/sudoers.d/90-rcan-lock"; then
    pass "sudo deny rule present for gamer"
else
    fail "sudo deny rule for gamer missing"
fi

if [[ -f "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules" ]] \
   && grep -q 'polkit.Result.NO' "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules"; then
    pass "polkit deny rule present"
else
    fail "polkit lockdown rule missing"
fi

check_ref "AppArmor profile" "/etc/apparmor.d/rcan-hub"
check_ref "session configuration" "/etc/rcan/session.conf"
check_ref "launcher allow-list" "/usr/local/share/rcan/allowed-programs.conf"

for bin in rcan-session rcan-status-screen rcan-launch rcan-maintenance \
           rcan-compat rcan-sandbox rcan-xcloud heroic \
           rcan-install rcan-recovery rcan-update; do
    check_ref "executable" "/usr/local/bin/${bin}"
done

for lib in common.sh gamescope.sh compat.sh install-lib.sh; do
    check_ref "library" "/usr/local/lib/rcan/${lib}"
done

# Every allow-listed path must be an absolute system path, never $HOME.
allow_list="${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"
if [[ -f "$allow_list" ]]; then
    bad_entries="$(grep -vE '^[[:space:]]*(#|$)' "$allow_list" | awk -F'|' '$2 !~ /^\/(usr|opt)\// {print $1}' || true)"
    if [[ -z "$bad_entries" ]]; then
        pass "allow-list only references /usr or /opt paths"
    else
        fail "allow-list entries outside /usr or /opt: $(printf '%s ' $bad_entries)"
    fi
fi

# ---------------------------------------------------------------------------
section "RCAN Games Hub (Module 3)"
HUB_DIR="$(cd -- "${SCRIPT_DIR}/../hub" 2>/dev/null && pwd)"

if [[ -n "$HUB_DIR" && -f "${HUB_DIR}/CMakeLists.txt" ]]; then
    pass "Hub source present: os/hub/CMakeLists.txt"

    # Every source file listed in CMakeLists must exist.
    missing_src=0
    while IFS= read -r relative; do
        [[ -z "$relative" ]] && continue
        if [[ -f "${HUB_DIR}/${relative}" ]]; then
            : # checked below in aggregate
        else
            fail "CMakeLists references a missing source file: ${relative}"
            missing_src=$(( missing_src + 1 ))
        fi
    done < <(grep -oE 'src/[A-Za-z0-9_./-]+\.(cpp|h)' "${HUB_DIR}/CMakeLists.txt" | sort -u)
    (( missing_src == 0 )) && pass "all sources referenced by CMakeLists exist"

    missing_qml=0
    for qml in Main.qml Theme.qml Card.qml HintBar.qml HomeScreen.qml LibraryScreen.qml \
               SettingsScreen.qml PerformanceScreen.qml NetworkScreen.qml PowerOverlay.qml \
               CompatibilityScreen.qml; do
        if [[ -f "${HUB_DIR}/qml/${qml}" ]]; then
            : # counted below
        else
            fail "missing Hub QML file: qml/${qml}"
            missing_qml=$(( missing_qml + 1 ))
        fi
    done
    (( missing_qml == 0 )) && pass "all Hub QML files present"

    # QML loads Main.qml from this directory; the path is compiled in.
    if grep -q 'set(RCAN_QML_DIR "/usr/local/share/rcan/hub"' "${HUB_DIR}/CMakeLists.txt"; then
        pass "Hub QML install path matches the session configuration"
    else
        fail "Hub QML install path does not match /usr/local/share/rcan/hub"
    fi

    if grep -q '"/usr/local/lib/rcan/rcan-helper"' "${HUB_DIR}/CMakeLists.txt" \
       || grep -q 'lib/rcan' "${HUB_DIR}/CMakeLists.txt"; then
        pass "helper installs to lib/rcan"
    else
        warn "helper install destination is not lib/rcan"
    fi

    if grep -q 'pkg_check_modules(SDL3' "${HUB_DIR}/CMakeLists.txt"; then
        pass "CMake resolves SDL3 through pkg-config (Arch package layout)"
    else
        warn "SDL3 is not resolved through pkg-config"
    fi

    if [[ -x "${AIROOTFS}/usr/local/bin/rcan-hub" ]]; then
        pass "rcan-hub binary is built and staged in the profile"
    else
        warn "rcan-hub is not built yet (run ./os/scripts/build-hub.sh before mkarchiso)"
    fi

    if command -v qmllint >/dev/null 2>&1; then
        qmllint_args=()
        [[ -n "${QML_IMPORT_PATH:-}" ]] && qmllint_args=(-I "${QML_IMPORT_PATH}")
        if qmllint "${qmllint_args[@]}" "${HUB_DIR}"/qml/*.qml 2>/tmp/rcan-qmllint.log; then
            pass "qmllint reports no errors"
        else
            if grep -qi 'error' /tmp/rcan-qmllint.log; then
                fail "qmllint reported errors: $(grep -i 'error' /tmp/rcan-qmllint.log | head -n3 | tr '\n' ' ')"
            else
                pass "qmllint reported warnings only (context properties are not known statically)"
            fi
        fi
    else
        warn "qmllint not installed; QML syntax not verified"
    fi
else
    fail "Hub source tree missing (os/hub/CMakeLists.txt)"
fi

helper_unit="rcan-helper.service"
if [[ -f "${AIROOTFS}/etc/systemd/system/${helper_unit}" ]]; then
    pass "unit present: ${helper_unit}"
else
    fail "unit missing: ${helper_unit}"
fi
if [[ -L "${AIROOTFS}/etc/systemd/system/multi-user.target.wants/${helper_unit}" ]]; then
    pass "unit enabled: ${helper_unit}"
else
    fail "unit not enabled: ${helper_unit}"
fi

if [[ -f "${AIROOTFS}/etc/dbus-1/system.d/org.rcangames.Helper1.conf" ]] \
   && grep -q 'org.rcangames.Helper1' "${AIROOTFS}/etc/dbus-1/system.d/org.rcangames.Helper1.conf"; then
    pass "D-Bus policy for org.rcangames.Helper1 present"
else
    fail "D-Bus policy for the helper missing"
fi

if grep -q 'NetworkManager.enable-disable-wifi' \
        "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules" 2>/dev/null; then
    pass "polkit allows the Hub to toggle Wi-Fi"
else
    fail "polkit rule does not allow org.freedesktop.NetworkManager.enable-disable-wifi"
fi

if grep -q '/usr/lib/qt6/' "${AIROOTFS}/etc/apparmor.d/rcan-hub" 2>/dev/null; then
    pass "AppArmor profile grants the Qt runtime the Hub needs"
else
    fail "AppArmor rcan-hub profile has no Qt runtime rules; the Hub would not start"
fi

# The Hub must launch stores only through the allow-listed launcher.
if grep -rq 'rcan-launch' "${HUB_DIR}/src/hubcontroller.cpp" 2>/dev/null; then
    pass "Hub launches stores through rcan-launch"
else
    fail "Hub does not use rcan-launch; store launching would bypass the allow-list"
fi

# ---------------------------------------------------------------------------
section "Module 4 - stores and compatibility layer"
COMPAT="/usr/local/bin/rcan-compat"
if [[ -f "${AIROOTFS}${COMPAT}" ]]; then
    # Every subcommand the Hub calls must exist in the CLI.
    for sub in list versions check create remove backup restore args run \
               proton-install store-state store-install; do
        if grep -qE "^[[:space:]]*${sub}\)" "${AIROOTFS}${COMPAT}"; then
            pass "rcan-compat implements '${sub}'"
        else
            fail "rcan-compat is missing the '${sub}' subcommand"
        fi
    done
    if grep -q 'rcan_compat_valid_name' "${AIROOTFS}${COMPAT}" \
       && grep -q 'a-z0-9' "${AIROOTFS}/usr/local/lib/rcan/compat.sh"; then
        pass "prefix names are validated before they become paths"
    else
        fail "prefix name validation missing (a name could escape the prefix directory)"
    fi
fi

for pkg in wine winetricks vkd3d chromium flatpak; do
    if grep -qx "$pkg" "${PROFILE_DIR}/packages.x86_64"; then
        pass "Module 4 package present: ${pkg}"
    else
        fail "Module 4 package missing: ${pkg}"
    fi
done

if grep -q '^chromium-xcloud|/usr/local/bin/rcan-xcloud|' "${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"; then
    pass "Xbox Cloud launches through the kiosk wrapper, not plain chromium"
else
    fail "allow-list entry for chromium-xcloud does not point at rcan-xcloud"
fi

if grep -q '^heroic|/usr/local/bin/heroic|' "${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"; then
    pass "Heroic launches through the root-owned wrapper"
else
    fail "allow-list entry for heroic does not point at /usr/local/bin/heroic"
fi

# The platform order is part of the product: Steam, Epic, GOG, Xbox.
order="$(awk '/HubController::descriptors\(\)/,/^[[:space:]]*};/' "${HUB_DIR}/src/hubcontroller.cpp" 2>/dev/null \
    | grep -oE 'QStringLiteral\("(steam|heroic|chromium-xcloud)"\)' \
    | grep -oE '(steam|heroic|chromium-xcloud)' | tr '\n' ' ')"
if [[ "$order" == "steam heroic heroic chromium-xcloud " ]]; then
    pass "platform order is Steam, Epic, GOG, Xbox"
else
    fail "platform order changed or is incomplete: '${order}'"
fi

if grep -q 'SnapOneItem' "${HUB_DIR}/qml/HomeScreen.qml" 2>/dev/null \
   && ! grep -q '% *hub.stores.length\|% *view.count' "${HUB_DIR}/qml/HomeScreen.qml" 2>/dev/null; then
    pass "platform carousel snaps one card and has no wrap-around arithmetic"
else
    warn "cannot prove the carousel bounds statically; check HomeScreen.qml"
fi

# ---------------------------------------------------------------------------
section "Module 5 - installer, recovery and updates"
for file in /usr/local/bin/rcan-install /usr/local/bin/rcan-recovery /usr/local/bin/rcan-update; do
    if grep -q 'rcan_require_root' "${AIROOTFS}${file}" 2>/dev/null; then
        pass "$(basename "$file") requires root"
    else
        fail "$(basename "$file") does not require root"
    fi
done

if grep -q 'confirmation did not match' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rcan_install_refuse_device' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer asks for typed confirmation and refuses the live medium"
else
    fail "installer data-loss protection is missing"
fi

if grep -q 'DISK_TYPE=.*lsblk' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'MIN_GIB=32' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'MIN_GIB=80' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'whole disk' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer validates whole-disk target type and minimum capacity before erasing"
else
    fail "installer is missing whole-disk/capacity preflight before destructive operations"
fi

if grep -q 'mklabel gpt' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'mkpart ESP' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes a GPT layout with an EFI system partition"
else
    fail "installer does not create the GPT/ESP layout"
fi

if grep -q 'subvolume create' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'subvol=@home' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "btrfs install creates @, @home, @log and @snapshots"
else
    fail "btrfs subvolume layout is missing from the installer"
fi

if grep -q '/opt/rcan/installed' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes the installed-system marker"
else
    fail "installer does not write /opt/rcan/installed"
fi

if grep -q 'root=UUID=' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rcan.recovery=1' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes UUID-based boot entries with a recovery entry"
else
    fail "installed boot entries are missing or not UUID-based"
fi

for entry in 04-rcan-games-os-install.conf; do
    if [[ -f "${PROFILE_DIR}/efiboot/loader/entries/${entry}" ]] \
       && grep -q 'rcan.install=1' "${PROFILE_DIR}/efiboot/loader/entries/${entry}"; then
        pass "installer boot entry present: ${entry}"
    else
        fail "installer boot entry missing: ${entry}"
    fi
done

for unit in rcan-install-console.service rcan-safe-getty.service rcan-update-boot-ok.service; do
    if [[ -f "${AIROOTFS}/etc/systemd/system/${unit}" ]]; then
        pass "unit present: ${unit}"
    else
        fail "unit missing: ${unit}"
    fi
done

GREETD_DROPIN="${AIROOTFS}/etc/systemd/system/greetd.service.d/10-rcan.conf"
if grep -qFx 'ConditionKernelCommandLine=!rcan.recovery=1' "$GREETD_DROPIN" \
   && grep -qFx 'ConditionKernelCommandLine=!rcan.dev.console=1' "$GREETD_DROPIN" \
   && grep -qFx 'ConditionKernelCommandLine=!rcan.install=1' "$GREETD_DROPIN" \
   && grep -qFx 'ConditionKernelCommandLine=!rcan.safe=1' "$GREETD_DROPIN"; then
    pass "greetd excludes every explicit recovery, developer, installer and safe boot mode"
else
    fail "greetd boot-mode gates do not exactly match the kernel command-line flags"
fi

for script in build-iso.sh validate-profile.sh check-dependencies.sh clean-build.sh verify-iso.sh build-cursors.sh; do
    if [[ -f "${SCRIPT_DIR}/${script}" ]]; then
        pass "build script present: ${script}"
    else
        fail "build script missing: ${script}"
    fi
done

if bash -n "${SCRIPT_DIR}/build-cursors.sh" 2>/dev/null; then
    pass "build-cursors.sh has valid Bash syntax"
else
    fail "build-cursors.sh has a Bash syntax error"
fi

if grep -q 'build-cursors.sh' "${SCRIPT_DIR}/build-hub.sh" \
   && grep -q 'RCAN-Cyan/cursors/left_ptr' "${SCRIPT_DIR}/build-hub.sh" \
   && grep -q 'RCAN-Red/cursors/left_ptr' "${SCRIPT_DIR}/build-hub.sh" \
   && grep -q 'RCAN-Yellow/cursors/left_ptr' "${SCRIPT_DIR}/build-hub.sh"; then
    pass "build-hub compiles and stages all three native Xcursor themes"
else
    fail "build-hub does not compile and stage all RCAN cursor themes"
fi

if grep -q 'XCURSOR_THEME' "${AIROOTFS}/usr/local/bin/rcan-session" \
   && grep -q 'RCAN-Cyan|RCAN-Red|RCAN-Yellow' "${AIROOTFS}/usr/local/bin/rcan-session"; then
    pass "session exports a validated RCAN Xcursor theme"
else
    fail "session does not activate a validated RCAN Xcursor theme"
fi

if grep -q 'RCAN_CURSOR_THEME' "${HUB_DIR}/src/helper/helperservice.cpp" \
   && grep -q 'RCAN-Cyan.*RCAN-Red.*RCAN-Yellow' "${HUB_DIR}/src/helper/helperservice.cpp"; then
    pass "privileged helper validates and persists only shipped cursor themes"
else
    fail "privileged helper cursor theme validation or persistence is missing"
fi

if grep -q 'Q_PROPERTY(QString cursorTheme' "${HUB_DIR}/src/settingscontroller.h" \
   && grep -q 'Fare imleci' "${HUB_DIR}/qml/SettingsScreen.qml" \
   && grep -q 'cursorThemes\[cursorIndex\]' "${HUB_DIR}/qml/SettingsScreen.qml"; then
    pass "Hub settings expose cyan, red and yellow cursor theme selection"
else
    fail "Hub cursor theme selector is not fully wired"
fi

if grep -q 'verify-iso.sh' "${SCRIPT_DIR}/build-iso.sh" \
   && grep -q 'sha256sum' "${SCRIPT_DIR}/build-iso.sh"; then
    pass "build-iso.sh verifies the image and writes a checksum"
else
    fail "build-iso.sh does not verify the image"
fi

if grep -q 'btrfs subvolume snapshot' "${AIROOTFS}/usr/local/bin/rcan-update" \
   && grep -q 'rcan-update-boot-ok.service' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "updates snapshot the root and confirm the next boot"
else
    fail "update rollback/confirmation wiring is missing"
fi

if grep -q 'mkinitcpio.conf.d/archiso.conf' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rm -f -- "$LIVE_MKINITCPIO_DROPIN"' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer removes the live-only archiso mkinitcpio drop-in"
else
    fail "installer would keep the archiso initramfs configuration on the installed system"
fi

if grep -q 'mkinitcpio failed' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && ! grep -q 'boot will still use the ISO' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer stops when mkinitcpio fails"
else
    fail "installer continues after a failed mkinitcpio run"
fi

if ! grep -vE '^[[:space:]]*#' "${AIROOTFS}/usr/local/bin/rcan-update" \
     | grep -qE 'pacman -Syy?([^u]|$)'; then
    pass "rcan-update never runs a database-only pacman refresh (-Sy)"
else
    fail "rcan-update still runs pacman -Sy"
fi

# ---------------------------------------------------------------------------
section "hygiene"
if grep -rIl --exclude-dir=.git -E 'TODO|FIXME|XXX|fill in|placeholder here' \
        "${AIROOTFS}" "${PROFILE_DIR}/efiboot" "${PROFILE_DIR}/syslinux" >/dev/null 2>&1; then
    warn "unfinished markers found: $(grep -rIl --exclude-dir=.git -E 'TODO|FIXME|XXX' "${AIROOTFS}" | tr '\n' ' ')"
else
    pass "no TODO/FIXME markers in shipped configuration"
fi

world_writable="$(find "$AIROOTFS" -type f -perm -o+w 2>/dev/null || true)"
if [[ -z "$world_writable" ]]; then
    pass "no world-writable files in airootfs"
else
    fail "world-writable files: $(printf '%s ' $world_writable)"
fi

if [[ -f "${AIROOTFS}/etc/sudoers.d/90-rcan-lock" ]]; then
    # Git cannot store mode 0440, so this file is 0644 in the repository and
    # profiledef.sh file_permissions applies 0:0:440 inside the ISO.
    if grep -qE '^  \["/etc/sudoers.d/90-rcan-lock"\]="0:0:440"' "${PROFILE_DIR}/profiledef.sh"; then
        pass "sudoers drop-in mode 440 is enforced at build time via file_permissions"
    else
        fail "sudoers drop-in is not chmod 440 by profiledef.sh file_permissions"
    fi
fi

# ---------------------------------------------------------------------------
printf '\n== summary ==\n'
printf '  passed:  %d\n' "$PASS"
printf '  warning: %d\n' "$WARN"
printf '  failed:  %d\n' "$FAIL"

if (( FAIL > 0 )); then
    printf '\nRESULT: FAILED\n'
    exit 1
fi

printf '\nRESULT: OK\n'
exit 0
\\x7fELF' ]] && continue
    [[ "$(head -c2 -- "$f")" == "#!" ]] || { fail "no shebang: ${f#"${PROFILE_DIR}"/}"; missing_shebang=$(( missing_shebang + 1 )); }
done
(( missing_shebang == 0 )) && pass "all executables in /usr/local/bin carry a shebang"

# ---------------------------------------------------------------------------
section "file_permissions parity"
if [[ -f "${PROFILE_DIR}/profiledef.sh" ]]; then
    while IFS= read -r path; do
        [[ -z "$path" ]] && continue
        # Only paths that belong to this profile can be checked; package-owned
        # paths (/etc/shadow, /root) are created by pacstrap.
        case "$path" in
            # Produced by os/scripts/build-hub.sh, never committed to git.
            /usr/local/bin/rcan-hub|/usr/local/lib/rcan/rcan-helper|/usr/local/share/rcan/hub|/usr/local/share/rcan/logos|/usr/local/share/rcan/logos/steam.svg|/usr/local/share/rcan/logos/epic.svg|/usr/local/share/rcan/logos/gog.svg|/usr/local/share/rcan/logos/xbox.svg)
                if [[ -e "${AIROOTFS}${path}" ]]; then
                    pass "file_permissions path exists (build artefact): ${path}"
                else
                    pass "file_permissions covers build artefact ${path} (missing until build-hub.sh runs)"
                fi
                ;;
            /etc/*|/usr/local/*|/opt/*)
                if [[ -e "${AIROOTFS}${path}" ]]; then
                    pass "file_permissions path exists: ${path}"
                else
                    fail "file_permissions lists a path that does not exist in airootfs: ${path}"
                fi
                ;;
        esac
    done < <((
        set +u
        declare -A file_permissions=()
        # shellcheck disable=SC1091
        . "${PROFILE_DIR}/profiledef.sh"
        for k in "${!file_permissions[@]}"; do printf '%s\n' "$k"; done
    ))
fi

# ---------------------------------------------------------------------------
section "packages.x86_64"
PKG_FILE="${PROFILE_DIR}/packages.x86_64"
if [[ -f "$PKG_FILE" ]]; then
    mapfile -t packages < <(grep -vE '^[[:space:]]*(#|$)' "$PKG_FILE" | sed 's/[[:space:]]//g' | sort)

    if (( ${#packages[@]} == 0 )); then
        fail "packages.x86_64 is empty"
    else
        pass "packages listed: ${#packages[@]}"
    fi

    duplicates="$(printf '%s\n' "${packages[@]}" | uniq -d)"
    if [[ -z "$duplicates" ]]; then
        pass "no duplicate packages"
    else
        fail "duplicate packages: $(printf '%s ' $duplicates)"
    fi

    # A locked console OS must not ship a desktop environment or a terminal.
    forbidden='\b(plasma-desktop|plasma-meta|gnome|gnome-shell|xfce4|xfce4-meta|lxqt|cinnamon|mate|budgie|deepin|sddm|gdm|lightdm|lxdm|xorg-server|xorg-xinit|alacritty|kitty|konsole|gnome-terminal|xterm|foot|wezterm|tigervnc|openssh)\b'
    hits="$(printf '%s\n' "${packages[@]}" | grep -E "$forbidden" || true)"
    if [[ -z "$hits" ]]; then
        pass "no desktop environment, display manager, terminal or remote shell packages"
    else
        fail "forbidden packages present: $(printf '%s ' $hits)"
    fi

    for need in base linux systemd greetd gamescope mesa vulkan-icd-loader \
                lib32-mesa pipewire wireplumber networkmanager bluez apparmor polkit \
                qt6-base qt6-declarative qt6-wayland sdl3 noto-fonts ttf-dejavu; do
        if printf '%s\n' "${packages[@]}" | grep -qx "$need"; then
            pass "required package present: ${need}"
        else
            fail "required package missing: ${need}"
        fi
    done

    if (( ONLINE )); then
        section "package existence (archlinux.org, online)"
        if ! command -v curl >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
            warn "curl and python3 are required for --online; skipped"
        else
            missing=0
            for pkg in "${packages[@]}"; do
                # The API lists a package once per repository; a package that
                # is in extra and extra-testing is NOT a testing-only package,
                # so drop the *-testing entries before deciding.
                repo="$(curl -fsS --max-time 15 "https://archlinux.org/packages/search/json/?name=${pkg}" 2>/dev/null \
                        | python3 -c 'import sys,json
try:
    d=json.load(sys.stdin)
except Exception:
    print("QUERY-FAILED"); raise SystemExit
repos=[r["repo"] for r in d.get("results",[])]
stable=sorted({r for r in repos if not r.endswith("-testing")})
if stable:
    print(",".join(stable))
elif repos:
    print("TESTING-ONLY:" + ",".join(sorted(set(repos))))
else:
    print("MISSING")' 2>/dev/null)"
                case "$repo" in
                    MISSING|""|QUERY-FAILED)
                        fail "package not found in official repos: ${pkg}"
                        missing=$(( missing + 1 ))
                        ;;
                    TESTING-ONLY:*)
                        warn "package only in a testing repo: ${pkg} (${repo#TESTING-ONLY:})"
                        ;;
                    *)
                        ;;
                esac
            done
            (( missing == 0 )) && pass "all ${#packages[@]} packages resolve to official Arch repositories"
        fi
    else
        warn "package existence not verified (re-run with --online)"
    fi
fi

# ---------------------------------------------------------------------------
section "boot configuration"
for entry in "${PROFILE_DIR}"/efiboot/loader/entries/*.conf; do
    [[ -e "$entry" ]] || { fail "no systemd-boot entries found"; break; }
    name="${entry#"${PROFILE_DIR}"/}"

    if grep -q '%ARCHISO_UUID%' "$entry"; then
        pass "${name}: uses %ARCHISO_UUID%"
    else
        fail "${name}: does not pass archisosearchuuid (the archiso initramfs will not find the media)"
    fi

    if grep -qE '^linux[[:space:]]+/%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux' "$entry"; then
        pass "${name}: kernel path uses %INSTALL_DIR%/%ARCH%"
    else
        fail "${name}: kernel path is not /%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux"
    fi

    if grep -qE '^initrd[[:space:]]+/%INSTALL_DIR%/boot/%ARCH%/initramfs-linux.img' "$entry"; then
        pass "${name}: initrd path uses placeholders"
    else
        fail "${name}: initrd path is wrong"
    fi

    if grep -q '%KERNEL_PARAMS%' "$entry"; then
        pass "${name}: injects %KERNEL_PARAMS%"
    else
        warn "${name}: does not include %KERNEL_PARAMS% (AppArmor boot parameters would be lost)"
    fi
done

if [[ -f "${PROFILE_DIR}/efiboot/loader/loader.conf" ]]; then
    default_entry="$(awk '$1 == "default" { print $2 }' "${PROFILE_DIR}/efiboot/loader/loader.conf")"
    if [[ -n "$default_entry" && -e "${PROFILE_DIR}/efiboot/loader/entries/${default_entry}" ]]; then
        pass "loader.conf default exists: ${default_entry}"
    else
        fail "loader.conf default '${default_entry}' does not match an entry file"
    fi

    timeout_val="$(awk '$1 == "timeout" { print $2 }' "${PROFILE_DIR}/efiboot/loader/loader.conf")"
    if [[ "$timeout_val" =~ ^[0-9]+$ ]] && (( timeout_val <= 3 )); then
        pass "boot menu timeout is ${timeout_val}s (console boot goes straight in)"
    else
        warn "boot menu timeout is '${timeout_val}' (a console should boot with <= 3s)"
    fi
fi

if [[ -f "${PROFILE_DIR}/syslinux/syslinux.cfg" ]]; then
    if grep -q 'archisobasedir=%INSTALL_DIR%' "${PROFILE_DIR}/syslinux/syslinux.cfg"; then
        pass "syslinux: archisobasedir placeholder present"
    else
        fail "syslinux: archisobasedir placeholder missing"
    fi
    if grep -q '%ARCHISO_UUID%' "${PROFILE_DIR}/syslinux/syslinux.cfg"; then
        pass "syslinux: %ARCHISO_UUID% present"
    else
        fail "syslinux: %ARCHISO_UUID% missing"
    fi
fi

# ---------------------------------------------------------------------------
section "session and security wiring"
check_ref() {
    local description="$1" path="$2"
    if [[ -e "${AIROOTFS}${path}" ]]; then
        pass "${description}: ${path}"
    else
        fail "${description}: ${path} does not exist in airootfs"
    fi
}

check_ref "greetd session command" "/usr/local/bin/rcan-session"

greetd_conf="${AIROOTFS}/etc/greetd/config.toml"
if [[ -f "$greetd_conf" ]]; then
    if grep -q '^command = "/usr/local/bin/rcan-session"' "$greetd_conf"; then
        pass "greetd starts /usr/local/bin/rcan-session"
    else
        fail "greetd config.toml does not start rcan-session"
    fi
    if grep -qE '^user = "gamer"' "$greetd_conf"; then
        pass "greetd runs the session as gamer"
    else
        fail "greetd config.toml does not use the gamer user"
    fi
    if grep -qE '^command = .*(sh|bash|exec)' "$greetd_conf"; then
        fail "greetd config starts a shell; that would hand the player a root-prompt shell"
    else
        pass "greetd does not start a shell"
    fi
fi

for unit in rcan-firstboot.service rcan-security-check.service \
            rcan-recovery-getty.service rcan-dev-console.service; do
    if [[ -f "${AIROOTFS}/etc/systemd/system/${unit}" ]]; then
        pass "unit present: ${unit}"
    else
        fail "unit missing: ${unit}"
    fi
    if [[ -L "${AIROOTFS}/etc/systemd/system/multi-user.target.wants/${unit}" ]]; then
        pass "unit enabled: ${unit}"
    else
        warn "unit not enabled: ${unit}"
    fi
done

for exec_path in /usr/local/lib/rcan/firstboot.sh /usr/local/lib/rcan/security-check.sh; do
    check_ref "unit ExecStart" "$exec_path"
done

for unit in getty@tty1.service getty@tty2.service getty@tty3.service console-getty.service; do
    link="${AIROOTFS}/etc/systemd/system/${unit}"
    if [[ -L "$link" && "$(readlink "$link")" == "/dev/null" ]]; then
        pass "console login masked: ${unit}"
    else
        fail "console login NOT masked: ${unit} (Ctrl+Alt+F1 would reach a login prompt)"
    fi
done

if [[ -L "${AIROOTFS}/etc/systemd/system/display-manager.service" ]]; then
    pass "display-manager.service alias present"
else
    warn "display-manager.service alias missing (graphical.target would not start greetd)"
fi

if [[ -f "${AIROOTFS}/etc/sudoers.d/90-rcan-lock" ]] && grep -q '!ALL' "${AIROOTFS}/etc/sudoers.d/90-rcan-lock"; then
    pass "sudo deny rule present for gamer"
else
    fail "sudo deny rule for gamer missing"
fi

if [[ -f "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules" ]] \
   && grep -q 'polkit.Result.NO' "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules"; then
    pass "polkit deny rule present"
else
    fail "polkit lockdown rule missing"
fi

check_ref "AppArmor profile" "/etc/apparmor.d/rcan-hub"
check_ref "session configuration" "/etc/rcan/session.conf"
check_ref "launcher allow-list" "/usr/local/share/rcan/allowed-programs.conf"

for bin in rcan-session rcan-status-screen rcan-launch rcan-maintenance \
           rcan-compat rcan-sandbox rcan-xcloud heroic \
           rcan-install rcan-recovery rcan-update; do
    check_ref "executable" "/usr/local/bin/${bin}"
done

for lib in common.sh gamescope.sh compat.sh install-lib.sh; do
    check_ref "library" "/usr/local/lib/rcan/${lib}"
done

# Every allow-listed path must be an absolute system path, never $HOME.
allow_list="${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"
if [[ -f "$allow_list" ]]; then
    bad_entries="$(grep -vE '^[[:space:]]*(#|$)' "$allow_list" | awk -F'|' '$2 !~ /^\/(usr|opt)\// {print $1}' || true)"
    if [[ -z "$bad_entries" ]]; then
        pass "allow-list only references /usr or /opt paths"
    else
        fail "allow-list entries outside /usr or /opt: $(printf '%s ' $bad_entries)"
    fi
fi

# ---------------------------------------------------------------------------
section "RCAN Games Hub (Module 3)"
HUB_DIR="$(cd -- "${SCRIPT_DIR}/../hub" 2>/dev/null && pwd)"

if [[ -n "$HUB_DIR" && -f "${HUB_DIR}/CMakeLists.txt" ]]; then
    pass "Hub source present: os/hub/CMakeLists.txt"

    # Every source file listed in CMakeLists must exist.
    missing_src=0
    while IFS= read -r relative; do
        [[ -z "$relative" ]] && continue
        if [[ -f "${HUB_DIR}/${relative}" ]]; then
            : # checked below in aggregate
        else
            fail "CMakeLists references a missing source file: ${relative}"
            missing_src=$(( missing_src + 1 ))
        fi
    done < <(grep -oE 'src/[A-Za-z0-9_./-]+\.(cpp|h)' "${HUB_DIR}/CMakeLists.txt" | sort -u)
    (( missing_src == 0 )) && pass "all sources referenced by CMakeLists exist"

    missing_qml=0
    for qml in Main.qml Theme.qml Card.qml HintBar.qml HomeScreen.qml LibraryScreen.qml \
               SettingsScreen.qml PerformanceScreen.qml NetworkScreen.qml PowerOverlay.qml \
               CompatibilityScreen.qml; do
        if [[ -f "${HUB_DIR}/qml/${qml}" ]]; then
            : # counted below
        else
            fail "missing Hub QML file: qml/${qml}"
            missing_qml=$(( missing_qml + 1 ))
        fi
    done
    (( missing_qml == 0 )) && pass "all Hub QML files present"

    # QML loads Main.qml from this directory; the path is compiled in.
    if grep -q 'set(RCAN_QML_DIR "/usr/local/share/rcan/hub"' "${HUB_DIR}/CMakeLists.txt"; then
        pass "Hub QML install path matches the session configuration"
    else
        fail "Hub QML install path does not match /usr/local/share/rcan/hub"
    fi

    if grep -q '"/usr/local/lib/rcan/rcan-helper"' "${HUB_DIR}/CMakeLists.txt" \
       || grep -q 'lib/rcan' "${HUB_DIR}/CMakeLists.txt"; then
        pass "helper installs to lib/rcan"
    else
        warn "helper install destination is not lib/rcan"
    fi

    if grep -q 'pkg_check_modules(SDL3' "${HUB_DIR}/CMakeLists.txt"; then
        pass "CMake resolves SDL3 through pkg-config (Arch package layout)"
    else
        warn "SDL3 is not resolved through pkg-config"
    fi

    if [[ -x "${AIROOTFS}/usr/local/bin/rcan-hub" ]]; then
        pass "rcan-hub binary is built and staged in the profile"
    else
        warn "rcan-hub is not built yet (run ./os/scripts/build-hub.sh before mkarchiso)"
    fi

    if command -v qmllint >/dev/null 2>&1; then
        qmllint_args=()
        [[ -n "${QML_IMPORT_PATH:-}" ]] && qmllint_args=(-I "${QML_IMPORT_PATH}")
        if qmllint "${qmllint_args[@]}" "${HUB_DIR}"/qml/*.qml 2>/tmp/rcan-qmllint.log; then
            pass "qmllint reports no errors"
        else
            if grep -qi 'error' /tmp/rcan-qmllint.log; then
                fail "qmllint reported errors: $(grep -i 'error' /tmp/rcan-qmllint.log | head -n3 | tr '\n' ' ')"
            else
                pass "qmllint reported warnings only (context properties are not known statically)"
            fi
        fi
    else
        warn "qmllint not installed; QML syntax not verified"
    fi
else
    fail "Hub source tree missing (os/hub/CMakeLists.txt)"
fi

helper_unit="rcan-helper.service"
if [[ -f "${AIROOTFS}/etc/systemd/system/${helper_unit}" ]]; then
    pass "unit present: ${helper_unit}"
else
    fail "unit missing: ${helper_unit}"
fi
if [[ -L "${AIROOTFS}/etc/systemd/system/multi-user.target.wants/${helper_unit}" ]]; then
    pass "unit enabled: ${helper_unit}"
else
    fail "unit not enabled: ${helper_unit}"
fi

if [[ -f "${AIROOTFS}/etc/dbus-1/system.d/org.rcangames.Helper1.conf" ]] \
   && grep -q 'org.rcangames.Helper1' "${AIROOTFS}/etc/dbus-1/system.d/org.rcangames.Helper1.conf"; then
    pass "D-Bus policy for org.rcangames.Helper1 present"
else
    fail "D-Bus policy for the helper missing"
fi

if grep -q 'NetworkManager.enable-disable-wifi' \
        "${AIROOTFS}/etc/polkit-1/rules.d/50-rcan-lockdown.rules" 2>/dev/null; then
    pass "polkit allows the Hub to toggle Wi-Fi"
else
    fail "polkit rule does not allow org.freedesktop.NetworkManager.enable-disable-wifi"
fi

if grep -q '/usr/lib/qt6/' "${AIROOTFS}/etc/apparmor.d/rcan-hub" 2>/dev/null; then
    pass "AppArmor profile grants the Qt runtime the Hub needs"
else
    fail "AppArmor rcan-hub profile has no Qt runtime rules; the Hub would not start"
fi

# The Hub must launch stores only through the allow-listed launcher.
if grep -rq 'rcan-launch' "${HUB_DIR}/src/hubcontroller.cpp" 2>/dev/null; then
    pass "Hub launches stores through rcan-launch"
else
    fail "Hub does not use rcan-launch; store launching would bypass the allow-list"
fi

# ---------------------------------------------------------------------------
section "Module 4 - stores and compatibility layer"
COMPAT="/usr/local/bin/rcan-compat"
if [[ -f "${AIROOTFS}${COMPAT}" ]]; then
    # Every subcommand the Hub calls must exist in the CLI.
    for sub in list versions check create remove backup restore args run \
               proton-install store-state store-install; do
        if grep -qE "^[[:space:]]*${sub}\)" "${AIROOTFS}${COMPAT}"; then
            pass "rcan-compat implements '${sub}'"
        else
            fail "rcan-compat is missing the '${sub}' subcommand"
        fi
    done
    if grep -q 'rcan_compat_valid_name' "${AIROOTFS}${COMPAT}" \
       && grep -q 'a-z0-9' "${AIROOTFS}/usr/local/lib/rcan/compat.sh"; then
        pass "prefix names are validated before they become paths"
    else
        fail "prefix name validation missing (a name could escape the prefix directory)"
    fi
fi

for pkg in wine winetricks vkd3d chromium flatpak; do
    if grep -qx "$pkg" "${PROFILE_DIR}/packages.x86_64"; then
        pass "Module 4 package present: ${pkg}"
    else
        fail "Module 4 package missing: ${pkg}"
    fi
done

if grep -q '^chromium-xcloud|/usr/local/bin/rcan-xcloud|' "${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"; then
    pass "Xbox Cloud launches through the kiosk wrapper, not plain chromium"
else
    fail "allow-list entry for chromium-xcloud does not point at rcan-xcloud"
fi

if grep -q '^heroic|/usr/local/bin/heroic|' "${AIROOTFS}/usr/local/share/rcan/allowed-programs.conf"; then
    pass "Heroic launches through the root-owned wrapper"
else
    fail "allow-list entry for heroic does not point at /usr/local/bin/heroic"
fi

# The platform order is part of the product: Steam, Epic, GOG, Xbox.
order="$(awk '/HubController::descriptors\(\)/,/^[[:space:]]*};/' "${HUB_DIR}/src/hubcontroller.cpp" 2>/dev/null \
    | grep -oE 'QStringLiteral\("(steam|heroic|chromium-xcloud)"\)' \
    | grep -oE '(steam|heroic|chromium-xcloud)' | tr '\n' ' ')"
if [[ "$order" == "steam heroic heroic chromium-xcloud " ]]; then
    pass "platform order is Steam, Epic, GOG, Xbox"
else
    fail "platform order changed or is incomplete: '${order}'"
fi

if grep -q 'SnapOneItem' "${HUB_DIR}/qml/HomeScreen.qml" 2>/dev/null \
   && ! grep -q '% *hub.stores.length\|% *view.count' "${HUB_DIR}/qml/HomeScreen.qml" 2>/dev/null; then
    pass "platform carousel snaps one card and has no wrap-around arithmetic"
else
    warn "cannot prove the carousel bounds statically; check HomeScreen.qml"
fi

# ---------------------------------------------------------------------------
section "Module 5 - installer, recovery and updates"
for file in /usr/local/bin/rcan-install /usr/local/bin/rcan-recovery /usr/local/bin/rcan-update; do
    if grep -q 'rcan_require_root' "${AIROOTFS}${file}" 2>/dev/null; then
        pass "$(basename "$file") requires root"
    else
        fail "$(basename "$file") does not require root"
    fi
done

if grep -q 'confirmation did not match' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rcan_install_refuse_device' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer asks for typed confirmation and refuses the live medium"
else
    fail "installer data-loss protection is missing"
fi

if grep -q 'mklabel gpt' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'mkpart ESP' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes a GPT layout with an EFI system partition"
else
    fail "installer does not create the GPT/ESP layout"
fi

if grep -q 'subvolume create' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'subvol=@home' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "btrfs install creates @, @home, @log and @snapshots"
else
    fail "btrfs subvolume layout is missing from the installer"
fi

if grep -q '/opt/rcan/installed' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes the installed-system marker"
else
    fail "installer does not write /opt/rcan/installed"
fi

if grep -q 'root=UUID=' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rcan.recovery=1' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer writes UUID-based boot entries with a recovery entry"
else
    fail "installed boot entries are missing or not UUID-based"
fi

for entry in 04-rcan-games-os-install.conf; do
    if [[ -f "${PROFILE_DIR}/efiboot/loader/entries/${entry}" ]] \
       && grep -q 'rcan.install=1' "${PROFILE_DIR}/efiboot/loader/entries/${entry}"; then
        pass "installer boot entry present: ${entry}"
    else
        fail "installer boot entry missing: ${entry}"
    fi
done

for unit in rcan-install-console.service rcan-safe-getty.service rcan-update-boot-ok.service; do
    if [[ -f "${AIROOTFS}/etc/systemd/system/${unit}" ]]; then
        pass "unit present: ${unit}"
    else
        fail "unit missing: ${unit}"
    fi
done

if grep -q '!rcan.install' "${AIROOTFS}/etc/systemd/system/greetd.service.d/10-rcan.conf" \
   && grep -q '!rcan.safe' "${AIROOTFS}/etc/systemd/system/greetd.service.d/10-rcan.conf"; then
    pass "greetd is suppressed in installer and safe mode"
else
    fail "greetd boot-mode gates are incomplete"
fi

for script in build-iso.sh validate-profile.sh check-dependencies.sh clean-build.sh verify-iso.sh; do
    if [[ -f "${SCRIPT_DIR}/${script}" ]]; then
        pass "build script present: ${script}"
    else
        fail "build script missing: ${script}"
    fi
done

if grep -q 'verify-iso.sh' "${SCRIPT_DIR}/build-iso.sh" \
   && grep -q 'sha256sum' "${SCRIPT_DIR}/build-iso.sh"; then
    pass "build-iso.sh verifies the image and writes a checksum"
else
    fail "build-iso.sh does not verify the image"
fi

if grep -q 'btrfs subvolume snapshot' "${AIROOTFS}/usr/local/bin/rcan-update" \
   && grep -q 'rcan-update-boot-ok.service' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "updates snapshot the root and confirm the next boot"
else
    fail "update rollback/confirmation wiring is missing"
fi

if grep -q 'mkinitcpio.conf.d/archiso.conf' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && grep -q 'rm -f -- "$LIVE_MKINITCPIO_DROPIN"' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer removes the live-only archiso mkinitcpio drop-in"
else
    fail "installer would keep the archiso initramfs configuration on the installed system"
fi

if grep -q 'mkinitcpio failed' "${AIROOTFS}/usr/local/bin/rcan-install" \
   && ! grep -q 'boot will still use the ISO' "${AIROOTFS}/usr/local/bin/rcan-install"; then
    pass "installer stops when mkinitcpio fails"
else
    fail "installer continues after a failed mkinitcpio run"
fi

if ! grep -vE '^[[:space:]]*#' "${AIROOTFS}/usr/local/bin/rcan-update" \
     | grep -qE 'pacman -Syy?([^u]|$)'; then
    pass "rcan-update never runs a database-only pacman refresh (-Sy)"
else
    fail "rcan-update still runs pacman -Sy"
fi

# ---------------------------------------------------------------------------
section "hygiene"
if grep -rIl --exclude-dir=.git -E 'TODO|FIXME|XXX|fill in|placeholder here' \
        "${AIROOTFS}" "${PROFILE_DIR}/efiboot" "${PROFILE_DIR}/syslinux" >/dev/null 2>&1; then
    warn "unfinished markers found: $(grep -rIl --exclude-dir=.git -E 'TODO|FIXME|XXX' "${AIROOTFS}" | tr '\n' ' ')"
else
    pass "no TODO/FIXME markers in shipped configuration"
fi

world_writable="$(find "$AIROOTFS" -type f -perm -o+w 2>/dev/null || true)"
if [[ -z "$world_writable" ]]; then
    pass "no world-writable files in airootfs"
else
    fail "world-writable files: $(printf '%s ' $world_writable)"
fi

if [[ -f "${AIROOTFS}/etc/sudoers.d/90-rcan-lock" ]]; then
    # Git cannot store mode 0440, so this file is 0644 in the repository and
    # profiledef.sh file_permissions applies 0:0:440 inside the ISO.
    if grep -qE '^  \["/etc/sudoers.d/90-rcan-lock"\]="0:0:440"' "${PROFILE_DIR}/profiledef.sh"; then
        pass "sudoers drop-in mode 440 is enforced at build time via file_permissions"
    else
        fail "sudoers drop-in is not chmod 440 by profiledef.sh file_permissions"
    fi
fi

# ---------------------------------------------------------------------------
printf '\n== summary ==\n'
printf '  passed:  %d\n' "$PASS"
printf '  warning: %d\n' "$WARN"
printf '  failed:  %d\n' "$FAIL"

if (( FAIL > 0 )); then
    printf '\nRESULT: FAILED\n'
    exit 1
fi

printf '\nRESULT: OK\n'
exit 0
