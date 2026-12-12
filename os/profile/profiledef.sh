#!/usr/bin/env bash
# shellcheck disable=SC2034
#
# RCAN Games OS - archiso profile definition
# Module 1 (base system) + Module 2 (locked session)
#
# This file is consumed by mkarchiso. Every variable name below is part of the
# archiso profile contract (see archiso(7)); do not rename them.
#
# ISO label rules enforced by mkarchiso:
#   - only A-Z, 0-9 and '_'
#   - maximum 32 characters
#   - must not start with a digit
# The label is referenced verbatim by the kernel command line of the boot
# entries (archisolabel=RCAN_GAMES_OS), so it must stay constant.

iso_name="rcan-games-os"
iso_label="RCAN_GAMES_OS"
iso_publisher="RCAN Games"
iso_application="RCAN Games OS (live)"
iso_version="$(date -u +%Y.%m.%d)"

# Directory inside the ISO that holds /boot and the squashfs image.
install_dir="rcan"

# Only a bootable ISO image is produced. netboot buildmode is intentionally
# not used: this is a consumer console OS, not a netboot fleet.
buildmodes=('iso')

# UEFI is the primary target. BIOS/syslinux is kept so that older x86_64
# hardware can still boot the same media.
bootmodes=('bios.syslinux' 'uefi.systemd-boot')

pacman_conf="pacman.conf"

airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'xz' '-Xbcj' 'x86' '-b' '1M' '-Xdict-size' '1M')

bootstrap_tarball_compression=('zstd' '-c' '-T0' '--auto-threads=logical' '--long' '-19')

# Kernel command line shared by every boot entry (%KERNEL_PARAMS% in the
# bootloader configuration is replaced with this value).
#
# apparmor=1 security=apparmor  -> enable AppArmor as the active LSM.
# lsm=...                       -> archiso/Arch kernels build AppArmor but do
#                                  not include it in CONFIG_LSM by default; the
#                                  full list is required or AppArmor stays off.
# NVIDIA DRM KMS is configured through modprobe.d only when the NVIDIA module
# exists; do not put vendor-specific parameters on every machine's command line.
# nowatchdog                    -> no hardlockup detector threads, lower idle.
kernel_params_x86_64="quiet loglevel=3 systemd.show_status=auto nowatchdog apparmor=1 security=apparmor lsm=landlock,lockdown,yama,integrity,apparmor,bpf"

# File ownership/mode overrides applied to the airootfs tree after it has been
# copied into the ISO root. Only paths that exist in this profile are listed:
# mkarchiso fails the build when a listed path is missing, and an unlisted path
# silently keeps whatever mode it had in git (git does not store setuid bits or
# ownership meaningfully).
file_permissions=(
  ["/etc/greetd"]="0:0:755"
  ["/etc/greetd/config.toml"]="0:0:644"
  ["/etc/pam.d/greetd"]="0:0:644"
  ["/etc/rcan"]="0:0:755"
  ["/etc/rcan/session.conf"]="0:0:644"
  ["/etc/sudoers.d"]="0:0:750"
  ["/etc/sudoers.d/90-rcan-lock"]="0:0:440"
  ["/etc/polkit-1/rules.d/50-rcan-lockdown.rules"]="0:0:644"
  ["/etc/security/limits.d/rcan-gaming.conf"]="0:0:644"
  ["/etc/sysctl.d/90-rcan.conf"]="0:0:644"
  ["/etc/systemd/journald.conf.d/rcan.conf"]="0:0:644"
  ["/etc/systemd/logind.conf.d/rcan.conf"]="0:0:644"
  ["/etc/systemd/system/rcan-firstboot.service"]="0:0:644"
  ["/etc/systemd/system/rcan-security-check.service"]="0:0:644"
  ["/etc/systemd/system/rcan-recovery-getty.service"]="0:0:644"
  ["/etc/systemd/system/rcan-dev-console.service"]="0:0:644"
  ["/etc/systemd/system/rcan-safe-getty.service"]="0:0:644"
  ["/etc/systemd/system/greetd.service.d/10-rcan.conf"]="0:0:644"
  ["/etc/sysusers.d/rcan.conf"]="0:0:644"
  ["/etc/tmpfiles.d/rcan.conf"]="0:0:644"
  ["/etc/udev/rules.d/60-rcan-gamepad.rules"]="0:0:644"
  ["/etc/modules-load.d/rcan-input.conf"]="0:0:644"
  ["/etc/NetworkManager/NetworkManager.conf"]="0:0:644"
  ["/etc/locale.gen"]="0:0:644"
  ["/etc/locale.conf"]="0:0:644"
  ["/etc/vconsole.conf"]="0:0:644"
  ["/etc/hostname"]="0:0:644"
  ["/etc/modprobe.d/rcan-nvidia.conf"]="0:0:644"
  ["/etc/os-release"]="0:0:644"
  ["/etc/fstab"]="0:0:644"
  ["/usr/local/bin/rcan-session"]="0:0:755"
  # Build artefacts from os/scripts/build-hub.sh (not tracked in git).
  ["/usr/local/bin/rcan-hub"]="0:0:755"
  ["/usr/local/bin/rcan-installer"]="0:0:755"
  ["/usr/local/bin/rcan-installer-session"]="0:0:755"
  ["/usr/local/lib/rcan/rcan-helper"]="0:0:755"
  ["/usr/local/share/rcan/hub"]="0:0:755"
  ["/usr/local/share/rcan/logos"]="0:0:755"
  ["/usr/local/share/rcan/logos/steam.svg"]="0:0:644"
  ["/usr/local/share/rcan/logos/epic.svg"]="0:0:644"
  ["/usr/local/share/rcan/logos/gog.svg"]="0:0:644"
  ["/usr/local/share/rcan/logos/xbox.svg"]="0:0:644"
  ["/usr/local/bin/rcan-status-screen"]="0:0:755"
  ["/usr/local/bin/rcan-launch"]="0:0:755"
  ["/usr/local/bin/rcan-maintenance"]="0:0:755"
  ["/usr/local/lib/rcan"]="0:0:755"
  ["/usr/local/lib/rcan/common.sh"]="0:0:644"
  ["/usr/local/lib/rcan/gamescope.sh"]="0:0:644"
  ["/usr/local/lib/rcan/firstboot.sh"]="0:0:755"
  ["/usr/local/lib/rcan/security-check.sh"]="0:0:755"
  ["/usr/share/icons"]="0:0:755"
  ["/usr/share/icons/RCAN-Cyan"]="0:0:755"
  ["/usr/share/icons/RCAN-Cyan/cursors"]="0:0:755"
  ["/usr/share/icons/RCAN-Red"]="0:0:755"
  ["/usr/share/icons/RCAN-Red/cursors"]="0:0:755"
  ["/usr/share/icons/RCAN-Yellow"]="0:0:755"
  ["/usr/share/icons/RCAN-Yellow/cursors"]="0:0:755"
  ["/usr/local/share/rcan"]="0:0:755"
  ["/usr/local/share/rcan/allowed-programs.conf"]="0:0:644"
  ["/usr/local/share/rcan/compat-components.conf"]="0:0:644"
  ["/usr/local/share/rcan/version"]="0:0:644"
  # Module 4: stores, compatibility layer, sandbox
  ["/usr/local/bin/rcan-compat"]="0:0:755"
  ["/usr/local/bin/rcan-sandbox"]="0:0:755"
  ["/usr/local/bin/rcan-xcloud"]="0:0:755"
  ["/usr/local/bin/heroic"]="0:0:755"
  ["/usr/local/lib/rcan/compat.sh"]="0:0:644"
  # Module 5: installer, recovery, updates
  ["/usr/local/bin/rcan-install"]="0:0:755"
  ["/usr/local/bin/rcan-recovery"]="0:0:755"
  ["/usr/local/bin/rcan-update"]="0:0:755"
  ["/usr/local/lib/rcan/install-lib.sh"]="0:0:644"
  ["/etc/systemd/system/rcan-update-boot-ok.service"]="0:0:644"
  ["/etc/systemd/system/rcan-install-console.service"]="0:0:644"
  ["/etc/systemd/system/rcan-safe-getty.service"]="0:0:644"
)
