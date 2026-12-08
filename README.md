# RCAN Games OS

Konsol odaklı, masaüstü ortamı içermeyen, kilitli bir Linux oyun işletim sistemi.
Arch Linux tabanlı, `archiso` ile üretilen, UEFI önyüklemeli x86_64 bir sistem.

Bu depo, RCAN Games OS'un kaynak ağacıdır. ISO tek bir profilden üretilir ve
sistem, açılışta doğrudan **RCAN Games Hub**'a gider: masaüstü yok, terminal yok,
dosya yöneticisi yok, paket kurulumu yok, root erişimi yok.

```
Linux Kernel -> systemd -> greetd -> gamer (otomatik oturum) -> gamescope -> RCAN Games Hub
```

---

## Durum

| Modül | Kapsam | Durum |
|---|---|---|
| **MODÜL 1** | Archiso temel sistem, paket seti, UEFI/BIOS önyükleme, profil | **Tamamlandı** |
| **MODÜL 2** | Kilitli açılış, otomatik giriş, gamescope oturumu, AppArmor, polkit, read-only root | **Tamamlandı** |
| MODÜL 3 | RCAN Games Hub (Qt/QML arayüz, gamepad) | Sırada |
| MODÜL 4 | Steam/Epic/GOG/xCloud başlatıcıları, Proton-GE, DXVK, sandbox | Sırada |
| MODÜL 5 | Kurulum, disk bölümleme, RCAN Update, rollback, kurtarma | Sırada |

Bugün bu ağaçtan üretilen ISO, gerçek bir oturum açar: greetd -> `rcan-session`
-> gamescope -> Hub. Hub henüz yazılmadığı için (Modül 3) oturum, eksik olduğunu
söyleyen gerçek bir tanı ekranına düşer; sahte buton yoktur, çalışmayan arayüz
yoktur. Bu bilinçli bir ara adımdır ve `docs/module-2-session-and-security.md`
içinde açıkça anlatılmıştır.

> **Doğrulama durumu:** Bu depodaki statik doğrulamalar (profil doğrulayıcı,
> `bash -n`, `shellcheck`, Arch deposunda paket doğrulama) çalıştırılmıştır.
> **ISO bu makinede derlenmemiştir** (Arch Linux + root + `mkarchiso` gerekir) ve
> hiçbir bileşen fiziksel donanımda test edilmemiştir. `docs/testing.md`
> hangi testin çalıştırıldığını, hangisinin çalıştırılmadığını tek tek listeler.

---

## Hızlı başlangıç

### 1. Statik doğrulama (herhangi bir Linux, root gerekmez)

```bash
./os/scripts/validate-profile.sh --online
```

Beklenen: `RESULT: OK`.

### 2. ISO derleme (Arch Linux, root)

```bash
sudo pacman -S --needed archiso cdrtools
sudo ./os/scripts/build-iso.sh
```

Çıktı: `out/rcan-games-os-<tarih>-x86_64.iso` ve `.sha256`.

### 3. Sanal makinede açma

```bash
./os/scripts/run-qemu.sh out/rcan-games-os-*.iso            # grafik
./os/scripts/run-qemu.sh out/rcan-games-os-*.iso --headless # seri konsol
```

### 4. USB'ye yazma (test cihazı)

```bash
sudo dd if=out/rcan-games-os-*.iso of=/dev/sdX bs=4M status=progress oflag=sync
```

`dd` hedef diski **siler**. `of=` değerinin doğru disk olduğundan emin olun.

---

## Depo yapısı

```
os/profile/                    archiso profili (mkarchiso bunu okur)
├── profiledef.sh              ISO kimliği, bootmodes, dosya izinleri
├── packages.x86_64            76 resmi Arch paketi (core/extra/multilib)
├── pacman.conf                multilib açık, imza zorunlu
├── efiboot/                   systemd-boot girdileri (UEFI)
├── syslinux/                  legacy BIOS girdileri
└── airootfs/                  ISO kök dosya sistemi
    ├── etc/                   greetd, PAM, AppArmor, polkit, sudoers, sysctl, systemd
    └── usr/local/             rcan-session, rcan-launch, rcan-status-screen, kütüphaneler
os/scripts/
├── build-iso.sh               mkarchiso sarmalayıcı + derleme sonrası kontrol
├── validate-profile.sh        statik doğrulayıcı (CI kapısı)
└── run-qemu.sh                UEFI QEMU test koşucusu
docs/                          mimari, modül raporları, test matrisi
```

---

## Güvenlik özeti (Modül 2)

| Katman | Uygulama |
|---|---|
| Hesap | Tek oyuncu hesabı `gamer` (UID 1000), `wheel`/`sudo`/`root` gruplarında değil, şifresi kilitli; giriş greetd otomatik oturumu ile |
| Yetki | `sudoers.d/90-rcan-lock`: `gamer ALL=(ALL) !ALL`; polkit: oyuncu için varsayılan `NO`, sadece güç eylemleri `YES` |
| Konsol | `getty@tty1..6` ve `console-getty` maskeli, `NAutoVTs=0`, `ReserveVT=0`; SysRq kapalı |
| Kök dosya sistemi | Canlı ortamda squashfs (ro) + overlayfs (tmpfs upper); kurulu sistemde veri ayrı bölümde |
| Uygulama | AppArmor `rcan-hub` profili; `rcan-launch` allow-list (yol + sahiplik + izin doğrulaması) |
| Çekirdek | `apparmor=1 security=apparmor lsm=...`, `kptr_restrict=2`, `dmesg_restrict=1`, `yama.ptrace_scope=2` |
| Günlük | journald `Storage=volatile` (read-only kökte yazma yok) |

Ayrıntı: [`docs/module-2-session-and-security.md`](docs/module-2-session-and-security.md)

---

## Bilinen sınırlamalar

1. **RCAN Games Hub yok.** Modül 3'te gelecek. ISO, Hub yerine tanı ekranı açar.
2. **Fiziksel donanımda test edilmedi.** AMD/Intel/NVIDIA, ses, Bluetooth ve
   kontrolcü testleri test tezgâhı gerektirir.
3. **ISO bu ortamda derlenmedi.** Derleme Arch Linux + root ister.
4. **Heroic Games Launcher AUR'da.** Resmi depoda yok; Modül 4 imzalı yerel
   depoya alacak. `allowed-programs.conf` bu yüzden şimdilik "not installed"
   gösterir.
5. **Xbox Cloud Gaming** yalnızca tarayıcı sarmalayıcısıyla çalışır (Modül 4);
   UWP uygulaması Linux'ta çalıştırılmaz.
6. **Kurulum yok.** Bu ISO canlı ortamdır; diske kalıcı kurulum Modül 5.
