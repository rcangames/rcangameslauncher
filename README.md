# RCAN Games OS

Konsol odaklı, masaüstü ortamı içermeyen, kilitli bir Linux oyun işletim sistemi.
Arch Linux tabanlı, `archiso` ile üretilen, UEFI önyüklemeli x86_64 bir sistem.

Sistem açılışta doğrudan **RCAN Games Hub**'a gider: masaüstü yok, terminal yok,
dosya yöneticisi yok, paket kurulumu yok, root erişimi yok.

```
Linux Kernel -> systemd -> greetd -> gamer (otomatik oturum) -> gamescope -> RCAN Games Hub
```

---

## Durum

| Modül | Kapsam | Durum |
|---|---|---|
| **MODÜL 1** | Archiso temel sistem, paket seti, UEFI/BIOS önyükleme | **Tamamlandı** |
| **MODÜL 2** | Kilitli açılış, otomatik giriş, gamescope oturumu, AppArmor, polkit, read-only root | **Tamamlandı** |
| **MODÜL 3** | RCAN Games Hub (Qt 6 / QML, gamepad), ayrıcalıklı yardımcı, güç/ağ D-Bus | **Tamamlandı** |
| **MODÜL 4** | Platform carousel, Steam/Heroic/xCloud, Wine/Proton prefix yönetimi, sandbox | **Tamamlandı** |
| **MODÜL 5** | ISO derleme betikleri, diske kurulum, kalıcılık, kurtarma, güncelleme | **Tamamlandı** |

> Sürüm 0.3.0. Modül 4 ve 5'in kodu tamamdır; **ISO üretimi, diske kurulum ve
donanım testi bu ortamda yapılmadı** (Arch + root + gerçek makine gerekir).
> Ayrıntılı dosya listesi: `docs/module-4-stores-and-compatibility.md`,
> `docs/module-5-install-and-recovery.md`.

> **Doğrulama durumu (0.3.0):** Hub'ın C++ kodu **derlendi** (Ubuntu 24.04,
> Qt 6.4.2 başlıkları, SDL3 3.2.10 kaynaktan) ve Hub **headless olarak açıldı**
> (offscreen platform, yazılım çizimi) — QML hatası yok, altı ekran görüntüsü
> alındı. Profil doğrulayıcı: 221 kontrol, 0 hata. `rcan-compat` prefix akışı
> (oluştur/listele/yedekle/geri yükle/sil, ad doğrulama, `--yes` kapıları)
> taklit kökte **çalıştırıldı**. Tüm betikler `bash -n` ile temiz.
> **Arch üzerinde derleme, ISO üretimi, diske kurulum ve donanım testi
> yapılmadı.** `docs/testing.md` her testin durumunu tek tek yazar.

---

## Hızlı başlangıç

### 1. Statik doğrulama (herhangi bir Linux, root gerekmez)

```bash
./os/scripts/validate-profile.sh --online
```

Beklenen: `RESULT: OK`.

### 2. Hub'ı derle (Arch Linux)

```bash
sudo pacman -S --needed base-devel cmake ninja pkgconf qt6-base qt6-declarative sdl3
./os/scripts/build-hub.sh
```

### 3. ISO derle (Arch Linux, root)

```bash
sudo pacman -S --needed archiso cdrtools
sudo ./os/scripts/build-iso.sh      # Hub'ı da derler
```

Çıktı: `out/rcan-games-os-<tarih>-x86_64.iso` ve `.sha256`.

### 4. Sanal makinede açma

```bash
./os/scripts/run-qemu.sh out/rcan-games-os-*.iso            # grafik
./os/scripts/run-qemu.sh out/rcan-games-os-*.iso --headless # seri konsol
```

### 5. USB'ye yazma (test cihazı)

```bash
sudo dd if=out/rcan-games-os-*.iso of=/dev/sdX bs=4M status=progress oflag=sync
```

`dd` hedef diski **siler**. `of=` değerinin doğru disk olduğundan emin olun.

---

## Depo yapısı

```
os/profile/                    archiso profili (mkarchiso bunu okur)
├── profiledef.sh              ISO kimliği, bootmodes, dosya izinleri
├── packages.x86_64            resmi Arch paketleri (core/extra/multilib)
├── pacman.conf                multilib açık, imza zorunlu
├── efiboot/                   systemd-boot girdileri (normal, recovery, dev, install)
├── syslinux/                  legacy BIOS girdileri
└── airootfs/                  ISO kök dosya sistemi
    ├── etc/                   greetd, PAM, AppArmor, polkit, sudoers, D-Bus, systemd
    └── usr/local/             rcan-session, rcan-launch, rcan-compat, rcan-install,
                               rcan-recovery, rcan-update, rcan-sandbox, rcan-xcloud
os/hub/                        RCAN Games Hub kaynağı (Modül 3 + 4)
├── src/                       C++: mağaza, platform, uyumluluk, güç, ağ, ayar, gamepad
│   └── helper/                ayrıcalıklı D-Bus yardımcısı
└── qml/                       11 QML dosyası (ekranlar, tema, bileşenler)
os/scripts/
├── build-hub.sh               Hub + helper derlemesi, profile kurulum
├── build-iso.sh               mkarchiso sarmalayıcı + derleme sonrası doğrulama
├── check-dependencies.sh      derleme makinesi hazır mı?
├── clean-build.sh             yalnız proje çıktısını siler
├── verify-iso.sh              ISO checksum/etiket/içerik kontrolü
├── validate-profile.sh        statik doğrulayıcı (CI kapısı)
└── run-qemu.sh                UEFI QEMU test koşucusu
docs/                          mimari, modül raporları, test matrisi
```

---

## RCAN Games Hub

Tek kullanıcı arayüzü. Tam ekran, siyah + kırmızı, gamepad öncelikli.

| Ekran | Ne yapar |
|---|---|
| Platformlar | 4 kartlık yatay carousel: Steam, Epic Games, GOG, Xbox Cloud (sabit sıra, döngüsüz) |
| Oyunlarım | Kurulu Steam oyunları (`.acf` dosyalarından okunur) |
| Ayarlar | Çözünürlük, yenileme, VRR, HDR, ölçekleyici → helper yazar |
| Performans | CPU, RAM, sıcaklık, GPU, kontrolcü, güvenlik (canlı) |
| Ağ | Wi-Fi durumu, tarama, ağa katılma |
| Uyumluluk | Wine/Proton/DXVK/VKD3D durumu, prefix oluşturma, yedek, geri yükleme, Heroic/Proton-GE kurulumu |
| Güç | Kapat, yeniden başlat, askıya al |

Hub hiçbir ayrıcalık taşımaz. Üç ayrıcalıklı iş `rcan-helper`'a gider:
`/etc/rcan/session.conf` yazma, Wi-Fi şifresini NetworkManager'a iletme,
oturumu yeniden başlatma. Yardımcı çağıranın uid'sini denetler (root veya
`gamer`), her argümanı doğrular, shell kullanmaz ve systemd sandbox'ı içinde
çalışır.

Ayrıntı: [`docs/module-3-hub.md`](docs/module-3-hub.md)

---

## Güvenlik özeti

| Katman | Uygulama |
|---|---|
| Hesap | Tek oyuncu hesabı `gamer` (UID 1000), `wheel`/`sudo`/`root` gruplarında değil, şifresi kilitli |
| Yetki | `sudoers`: `gamer ALL=(ALL) !ALL`; polkit: varsayılan `NO`, yalnız güç + iki Wi-Fi eylemi |
| Ayrıcalıklı işler | Tek dar yardımcı: uid denetimi, argüman doğrulama, `ProtectSystem=strict`, boş `CapabilityBoundingSet` |
| Konsol | `getty@tty1..6` maskeli, `NAutoVTs=0`, `ReserveVT=0`, SysRq kapalı |
| Kök dosya sistemi | Canlı: squashfs (ro) + overlayfs (tmpfs upper); kurulu sistemde veri ayrı bölümde |
| Uygulama | AppArmor `rcan-hub` profili; `rcan-launch` allow-list (yol + sahiplik + izin) |
| Çekirdek | `apparmor=1 security=apparmor`, `kptr_restrict=2`, `dmesg_restrict=1`, `yama.ptrace_scope=2` |

Ayrıntı: [`docs/module-2-session-and-security.md`](docs/module-2-session-and-security.md)

---

## Bilinen sınırlamalar

1. **Hiçbir şey fiziksel donanımda test edilmedi.** AMD/Intel/NVIDIA, ses,
   Bluetooth, kontrolcü, güç ve ağ testleri test tezgâhı gerektirir.
2. **Arch üzerinde derleme, ISO üretimi ve diske kurulum yapılmadı.** Kod
   Ubuntu + Qt 6.4.2 ile derlendi; Arch'ın Qt sürümüyle `make hub`, ardından
   `sudo make build` ilk gerçek kapıdır.
3. **Heroic resmi depoda yok.** Flathub'dan oyuncunun home'una kurulur
   (`rcan-compat store-install heroic` veya Hub > Uyumluluk). Kurulmadan Epic
   ve GOG kartları "Kurulu değil" der.
4. **Marka logoları ISO'da yok.** Marka dosyaları lisans gerektirir; kart
   monogram gösterir. `/usr/local/share/rcan/logos/` içine konan dosyayı
   Hub otomatik yükler.
5. **Xbox Cloud Gaming** Game Pass Ultimate ve desteklenen bölge ister.
   Tarayıcı istemcisidir; Microsoft'un UWP uygulaması Linux'ta çalışmaz.
6. **Proton-GE indirmesi** ilk kullanımda ağ ister ve sha512 ile doğrulanır;
   bu build'de sabitlenmiş sürüm yoktur.
7. **Ekran klavyesi yok.** Wi-Fi şifresi, prefix adı ve Proton etiketi
   fiziksel klavye ile girilir.
8. **Kurulum yalnız UEFI.** BIOS kurulum yolu (BIOS boot partition + syslinux
   MBR) yoktur; canlı medya BIOS'ta açılır.
9. **Rollback yalnız btrfs.** ext4 kurulumda snapshot/rollback yoktur.
