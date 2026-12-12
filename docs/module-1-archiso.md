# MODÜL 1 — Archiso temel sistem

**Durum:** tamamlandı. ISO bu depodaki profilden `mkarchiso` ile üretilir.

---

## 1. Mimari kararlar

| Karar | Değer | Neden |
|---|---|---|
| Taban | Arch Linux `releng` yapısı, resmi depolarla | Rolling, güncel sürücü/çekirdek, `archiso` ile tam kontrol |
| Mimari | x86_64 | Hedef platform |
| ISO etiketi | `RCAN_GAMES_OS` (sabit) | Önyükleme girdileri `archisosearchuuid` ile arar; etiket sabit olunca `archisolabel` yedeği de tutarlı kalır |
| ISO içi dizin | `rcan` | `%INSTALL_DIR%` değişkeni; `arch` ile çakışmaz |
| Kök imaj | squashfs + xz (BCJ x86) | Küçük imaj, hızlı okuma, sıkıştırma CPU'ya yayılır |
| Önyükleme | `bios.syslinux` + `uefi.systemd-boot` | UEFI birincil; eski donanım da aynı medyadan açılır |
| Paket kaynağı | Yalnızca resmi `core/extra/multilib` | AUR paketi ISO'ya girmez (Modül 4 imzalı yerel depo kuracak) |
| Multilib | Açık | Steam, Wine, 32-bit Vulkan/OpenGL burada |
| Servis yöneticisi | systemd | Ürünün tamamı systemd birimleriyle yönetilir |

**Dosya izinleri** `profiledef.sh` içindeki `file_permissions` ile derleme
sırasında sabitlenir. Git 0440 gibi modları saklayamadığı için bu, güvenlik
açısından zorunludur: `/etc/sudoers.d/90-rcan-lock` imajda `root:root 0440`
olur.

---

## 2. Tam dosya ağacı (Modül 1)

```
os/profile/
├── profiledef.sh                       ISO kimliği, buildmodes, kernel params, izinler
├── packages.x86_64                     76 paket, gruplandırılmış
├── pacman.conf                         core/extra/multilib, SigLevel=Required
├── efiboot/
│   ├── loader/loader.conf              default + timeout 1s + editor no
│   └── loader/entries/
│       ├── 01-rcan-games-os.conf       normal önyükleme
│       ├── 02-rcan-games-os-recovery.conf   kurtarma konsolu (root şifresi)
│       └── 03-rcan-games-os-devconsole.conf geliştirici konsolu (yalnız canlı)
├── syslinux/syslinux.cfg               legacy BIOS, aynı üç girdi
└── airootfs/
    ├── etc/
    │   ├── mkinitcpio.conf.d/archiso.conf   archiso hook'ları, zstd
    │   ├── os-release                       RCAN kimliği (ID=rcan, ID_LIKE=arch)
    │   ├── hostname                         rcan-games-os
    │   ├── locale.gen / locale.conf         en_US.UTF-8, tr_TR.UTF-8
    │   ├── vconsole.conf                    KEYMAP=us, Terminus16
    │   ├── fstab                            RCAN_HOME / RCAN_STATE, nofail
    │   ├── NetworkManager/NetworkManager.conf   dns=systemd-resolved
    │   ├── modules-load.d/rcan-input.conf   xpad, hid_playstation, uhid...
    │   ├── udev/rules.d/60-rcan-gamepad.rules   uaccess kuralları
    │   ├── sysusers.d/rcan.conf             gamer hesabı (UID 1000)
    │   └── tmpfiles.d/rcan.conf             /home/gamer, /var/lib/rcan, /run/rcan
    └── usr/local/share/rcan/version         sürüm damgası
os/scripts/
├── build-iso.sh                        mkarchiso + derleme sonrası kontrol + sha256
├── validate-profile.sh                 statik doğrulayıcı
└── run-qemu.sh                         UEFI QEMU koşucusu
```

Modül 2 bu ağaca `etc/{greetd,pam.d,polkit-1,sudoers.d,sysctl.d,security,apparmor.d,systemd}`
ve `usr/local/{bin,lib/rcan}` ekler; Modül 1 dosyalarından **hiçbiri**
değiştirilmez (yalnızca `profiledef.sh`'in `file_permissions` listesi Modül 2'de
büyür — güncel hâli depoda tek dosyadır).

---

## 3. Paket seti (özet)

76 paket, yedi grup:

1. **Temel**: `base linux linux-firmware* amd-ucode intel-ucode mkinitcpio systemd
   systemd-sysvcompat systemd-resolvconf dbus util-linux` + dosya sistemi araçları.
   `linux-firmware-*` alt paketleri ayrı ayrı kurulur (AMD/NVIDIA/Intel/Atheros/
   Broadcom/Realtek firmware) — hepsi `core` deposunda doğrulandı.
2. **Grafik**: `mesa vulkan-radeon vulkan-intel nvidia-open nvidia-utils` ve
   `lib32-*` karşılıkları; `vulkan-icd-loader`, `vulkan-tools`, `mesa-utils`.
3. **Ses**: `pipewire pipewire-pulse pipewire-alsa wireplumber alsa-utils
   alsa-firmware alsa-ucm-conf sof-firmware lib32-alsa-plugins lib32-libpulse`.
4. **Ağ/Bluetooth**: `networkmanager wpa_supplicant wireless-regdb bluez bluez-utils`.
5. **Oturum**: `greetd gamescope xorg-xwayland`.
6. **Güvenlik**: `apparmor bubblewrap polkit sudo shadow`.
7. **Oyun temeli**: `steam gamemode lib32-gamemode mangohud lib32-mangohud wine`.

**Bilinçli olarak yok:** masaüstü ortamı, display manager greeter'ı, terminal
emülatörü, editör, derleyici, `openssh`, uzak masaüstü, yazıcı/avahi/modemanager.

`validate-profile.sh`, yasaklı paket listesini (plasma/gnome/xfce/sddm/gdm/
alacritty/konsole/openssh...) ve zorunlu paketlerin varlığını denetler.

---

## 4. Kurulum ve derleme komutları

```bash
# Arch Linux üzerinde
sudo pacman -S --needed archiso cdrtools
git clone <repo> && cd <repo>

# Statik doğrulama (root gerekmez, her yerde)
./os/scripts/validate-profile.sh --online

# Derleme (root)
sudo ./os/scripts/build-iso.sh
#   --work DIR     çalışma dizini (varsayılan /var/tmp/rcan-archiso-work)
#   --out DIR      çıktı dizini (varsayılan ./out)
#   --keep         çalışma dizinini koru (hata ayıklama)
#   --clean-only   çalışma dizinini sil ve çık
```

`build-iso.sh` şunları denetler: root, Arch ortamı, `mkarchiso`, profil
bütünlüğü, `pacman.conf` içinde `[multilib]`, ve en az 25 GiB boş alan. Derleme
sonunda ISO içinde `rcan/boot/x86_64/vmlinuz-linux` ve `rcan/x86_64/airootfs.sfs`
dosyalarının varlığını `isoinfo` ile doğrular, `.sha256` üretir.

---

## 5. Test komutları ve beklenen sonuçlar

| # | Komut | Beklenen |
|---|---|---|
| 1.1 | `./os/scripts/validate-profile.sh` | `RESULT: OK`, 0 failed |
| 1.2 | `./os/scripts/validate-profile.sh --online` | 76/76 paket resmi depoda |
| 1.3 | `shellcheck -x os/scripts/*.sh os/profile/profiledef.sh ...` | uyarı yok |
| 1.4 | `sudo ./os/scripts/build-iso.sh` | ISO + `.sha256`, "kernel present inside ISO: yes", "airootfs.sfs present inside ISO: yes" |
| 1.5 | `isoinfo -d -i out/*.iso \| grep 'Volume id'` | `RCAN_GAMES_OS` |
| 1.6 | `./os/scripts/run-qemu.sh out/*.iso --headless` | systemd `Reached target Multi-User System`, `Started Greeter daemon` |
| 1.7 | Aynı VM'de `journalctl -b \| grep -i firmware` | firmware hatası yok |

---

## 6. Bilinen sınırlamalar

1. **ISO bu depo ortamında derlenmedi.** `mkarchiso` Arch Linux + root + loop
   mount ister; bu ortamda çalıştırılamaz. Derleme komutu ve kontrolleri
   hazırdır; derleme çıktısı henüz üretilmemiştir.
2. **Donanım testi yok.** AMD/Intel/NVIDIA, Wi-Fi, Bluetooth, ses ve kontrolcü
   testleri fiziksel cihaz gerektirir.
3. **NVIDIA + gamescope** için DRM KMS, NVIDIA modülü mevcutsa `modprobe.d`
   üzerinden etkinleştirilir. NVIDIA parametreleri tüm donanımların kernel komut
   satırına zorla eklenmez; eski AMD/Intel sistemlerinin açılışı vendor bayrağına
   bağlı değildir. Gerçek NVIDIA kartında doğrulama hâlâ gereklidir.
4. **BIOS/syslinux yolu** ikincil hedeftir ve test edilmedi.
5. **Secure Boot imzalama yok.** UEFI girdileri imzasız; Secure Boot açık
   makinelerde elle kapatılmalı veya Modül 5'te kendi anahtarınızla imzalanmalı.
6. **İmaj boyutu** Steam + NVIDIA + Mesa ile büyüktür (beklenen 4–6 GB);
   ölçülmedi.

---

## 7. Sonraki modüle geçiş

Modül 1'in çıktısı: açılabilir bir ISO ve üzerine Modül 2'nin bineceği bir
`airootfs`. Modül 2 şunları ekler ve Modül 1 dosyalarını değiştirmez:

- `etc/greetd/`, `etc/pam.d/greetd`, `etc/sysusers.d`, `etc/tmpfiles.d` (yeni)
- `etc/systemd/system/*` birimleri ve `.wants` bağlantıları (yeni)
- `etc/security`, `etc/sysctl.d`, `etc/polkit-1`, `etc/sudoers.d`, `etc/apparmor.d` (yeni)
- `usr/local/bin/rcan-*`, `usr/local/lib/rcan/*` (yeni)
- `profiledef.sh` içindeki `file_permissions` listesinin genişletilmesi (aynı
  dosya, güncel içerik depoda)

Devam: [`module-2-session-and-security.md`](module-2-session-and-security.md)
