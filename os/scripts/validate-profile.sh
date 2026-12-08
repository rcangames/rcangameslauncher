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

    for needle in 'apparmor=1' 'security=apparmor' 'lsm=' 'nvidia_drm.modeset=1'; do
        case "$KPARAMS" in
            *"$needle"*) pass "kernel param: ${needle}" ;;
            *) warn "kernel param missing: ${needle}" ;;
        esac
    done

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
                lib32-mesa pipewire wireplumber networkmanager bluez apparmor polkit; do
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
        warn "${name}: does not include %KERNEL_PARAMS% (AppArmor and NVIDIA modeset would be lost)"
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

for bin in rcan-session rcan-status-screen rcan-launch rcan-maintenance; do
    check_ref "executable" "/usr/local/bin/${bin}"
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
