# Modül 5 — ISO, kurulum, kalıcılık, kurtarma ve güncelleme

Bu modül canlı ISO'yu gerçek bir diske kurulabilir hale getirir ve kurulu
sistemi güncellenebilir/kurtarılabilir yapar.

## 1. ISO derleme

```bash
sudo pacman -S --needed archiso cdrtools libisoburn
./os/scripts/check-dependencies.sh          # önce bu: eksikleri söyler
sudo ./os/scripts/build-iso.sh              # Hub'ı derler, ISO'yu üretir, doğrular
```

`build-iso.sh` sırası:

1. `check-dependencies.sh --require-root` — Arch host, araçlar, disk alanı,
   profil bütünlüğü, `pacman.conf` imza ayarı.
2. `build-hub.sh` — `rcan-hub`, `rcan-helper` ve `rcan-installer` derlenip profile kopyalanır.
3. `mkarchiso -v` — çıktı `out/rcan-games-os-<tarih>-x86_64.iso`.
4. ISO içeriği kontrolü (kernel, `airootfs.sfs`, etiket).
5. `sha256sum` → `.iso.sha256`.
6. `verify-iso.sh` — checksum, etiket, UEFI/BIOS yolu.
7. Çalışma dizini silinir (`--keep` ile korunur).

Yardımcı betikler:

| Betik | Görev |
|---|---|
| `check-dependencies.sh` | Host hazır mı? (root gerekmez) |
| `clean-build.sh` | Yalnız bu projenin ürettiği yolları siler (`--out`, `--dry-run`) |
| `verify-iso.sh` | Üretilmiş ISO'yu önyüklemeden doğrular |
| `validate-profile.sh` | Profil + Hub + Modül 4/5 statik kontrolleri |

`make check`, `make build`, `make verify-iso ISO=...`, `make clean` kısayolları
vardır.

### Önyükleme

`profiledef.sh` iki mod üretir: `uefi.systemd-boot` (birincil) ve
`bios.syslinux`. Canlı ISO'da dört systemd-boot girdisi vardır:

| Girdi | Amaç |
|---|---|
| RCAN Games OS | Normal canlı oturum |
| Recovery console | root girişi (`rcan.recovery=1`) |
| Developer console | parolasız root kabuğu (`rcan.dev.console=1`, **yalnız canlı**) |
| Install to disk | `rcan.install=1` → tam ekran grafik kurulum sihirbazı; grafik başlatılamazsa metin konsolu |

GRUB eklenmedi: mevcut systemd-boot yolu Archiso'nun desteklediği ve test
edilebilir yoldur. GRUB yapılandırması bu ortamda denenmeden ISO'ya konursa
makine açılmaz hale gelebilirdi.

## 2. Grafik kurulum arayüzü

Canlı ISO'daki **Install to disk** girdisi `rcan-installer` uygulamasını
Gamescope içinde açar. Sihirbaz diskleri `lsblk` ile listeler; Btrfs/Ext4,
oyun bölümü, swap ve makine adı seçeneklerini sunar. Standart kurulumda 1 GiB EFI alanından sonra kök sisteme en az 32 GiB kalması için toplam disk en az 33 GiB olmalıdır; 8 GiB swap bölümü bu eşiği 41 GiB yapar. Ayrı oyun bölümü seçilirse 64 GiB kök + en az 32 GiB oyun alanı + EFI için toplam en az 98 GiB gerekir; 8 GiB swap bölümü seçimi bu eşiği 106 GiB yapar. Son onay ekranında hedef
disk ve tüm verilerin silineceği açıkça gösterilir.

Arayüz ayrı bir bölümleme motoru değildir: root yetkisiyle mevcut
`rcan-install` betiğini çağırır. Böylece GUI ve CLI aynı disk güvenlik
kontrollerini, UEFI kurulum yolunu ve hata yönetimini kullanır. Gamescope veya
grafik arayüz açılamazsa `rcan-installer-session` root bakım kabuğuna geri döner; buradan `rcan-install list` ile diskler görüntülenebilir ve `rcan-install --disk /dev/DEVICE` ile CLI kurulumu başlatılabilir.

Grafik kurulum süreci TTY üzerinden parola istemez; bu nedenle kurulum
sonrasında root hesabı kilitli kalır. Recovery konsoluna parola ile erişmek
gerekiyorsa ilk açılıştan sonra Güvenli Mod'da `passwd root` çalıştırılmalıdır.
GUI ve gerçek donanım testi tamamlanmadan bu yol üretim için doğrulanmış sayılmaz.

## 3. CLI kurulum motoru (`rcan-install`)

```bash
rcan-install list
rcan-install --disk /dev/nvme0n1
rcan-install --disk /dev/sda --filesystem ext4 --yes
rcan-install --disk /dev/sda --games --swap partition
```

| Seçenek | Anlamı |
|---|---|
| `--filesystem btrfs\|ext4` | Kök dosya sistemi (varsayılan btrfs) |
| `--games` | Oyun verisi için ayrı bölüm (`/home/gamer/Games`) |
| `--swap zram\|partition\|none` | zram (varsayılan), 8 GiB swap bölümü veya yok |
| `--hostname NAME` | Makine adı |
| `--yes` | Onay sorusunu atlar (otomasyon) |

### Bölümleme (GPT)

| # | Bölüm | Boyut | Dosya sistemi |
|---|---|---|---|
| 1 | ESP | 1 GiB | FAT32, `esp` bayrağı |
| 2 | swap (isteğe bağlı) | 8 GiB | swap |
| 3 | root | 64 GiB (`--games`) veya kalan | btrfs / ext4 |
| 4 | games (isteğe bağlı) | kalan (en az 32 GiB hedeflenir) | btrfs / ext4 |

btrfs alt birimleri: `@`, `@home`, `@log`, `@snapshots`; `compress=zstd:1`.
ext4 seçilirse tek kök bölümü kullanılır.

### Kurulum akışı

1. Canlı ortam kontrolü (`/run/archiso`, `airootfs.sfs`).
2. Araç kontrolü (parted, mkfs.*, unsquashfs, rsync, blkid).
3. **Onay:** hedef disk yazdırılır; operatör cihaz yolunu aynen yazar.
   `--yes` verilmedikçe başka hiçbir şey yapılmaz.
4. Canlı medyanın bulunduğu disk ve bağlı bölümler reddedilir.
5. GPT yazılır, bölümler oluşturulur, dosya sistemleri hazırlanır.
6. `airootfs.sfs` geçici dizine açılır, rsync ile hedefe kopyalanır.
7. `/etc/fstab` UUID'lerle yazılır; zram yapılandırması eklenir.
8. Canlıya özel `mkinitcpio.conf.d/archiso.conf` silinir (archiso hook'ları
   kurulu diskte ISO'yu arar), sonra `mkinitcpio -P` chroot içinde çalışır.
   `mkinitcpio` hata verirse veya `initramfs-linux.img` oluşmazsa kurulum
   durur; kayıt `/var/log/rcan/install-initramfs.log` dosyasındadır.
9. systemd-boot kurulur; üç girdi yazılır: normal, **Recovery console**,
   **Safe mode**. Developer console girdisi **yazılmaz**.
10. Servisler etkinleştirilir; root parolası istenir (TTY varsa).
11. `/opt/rcan/installed` işaret dosyası yazılır.

### Kalıcılık

| Veri | Kurulu sistemde |
|---|---|
| Kullanıcı hesabı | `/home/gamer` (`@home` alt birimi) |
| Steam kütüphanesi | `/home/gamer/.steam` veya `Games` bölümü |
| Epic/GOG (Heroic) | `/home/gamer/.var/app/com.heroicgameslauncher.hgl` + `Games` |
| Wine/Proton prefix | `/home/gamer/.local/share/rcan/prefixes` |
| Hub ayarları | `/etc/rcan/session.conf` (root) + `~/.local/state/rcan` |
| Güncellemeler | `@` alt birimi (snapshot ile geri alınabilir) |

Canlı ISO ile kurulu sistem farkı: canlı kök squashfs + tmpfs overlay'dir ve
her açılışta sıfırlanır; kurulu sistemde kök btrfs/ext4'tür, `/opt/rcan/installed`
işareti vardır ve `rcan_is_live`/`rcan_is_installed` bunu ayırır.

## 4. Kurtarma (`rcan-recovery`)

| Komut | Görev |
|---|---|
| `status` | Oturum, kök, güvenlik, güncelleme durumu |
| `logs [N]` | Bu açılışın journal'ı |
| `hub-logs` | Yalnız greetd/helper/Hub kayıtları |
| `retry-session` | greetd'i yeniden başlatır (Hub geri gelir) |
| `safe-mode` | Grafik oturumu durdurur, konsolu bırakır |
| `snapshots` | btrfs snapshot listesi |
| `snapshot NAME` | Şimdi snapshot alır |
| `rollback` | En yeni snapshot'ı `@` olarak geri yükler |
| `check` | Güvenlik + güncelleme kontrolleri |

Rollback mekaniği (btrfs): top-level (`subvolid=5`) geçici olarak bağlanır,
mevcut `@` → `@broken-<zaman>` olarak yeniden adlandırılır, snapshot `@`
olarak kopyalanır. Eski kök silinmez. Komut `ROLLBACK` yazılarak onaylanır.

Kurtarma erişimi yalnız root iledir: recovery girdisi root parolası ister,
`gamer` sudo çalıştıramaz.

## 5. Güncelleme (`rcan-update`)

| Komut | Görev |
|---|---|
| `status` | Sürüm, paket sayısı, keyring, son sonuç, snapshot sayısı |
| `check` | `checkupdates` ile güncellenebilir paketleri listeler (`pacman -Sy` **çalıştırmaz**) |
| `apply` | Snapshot alır, `pacman -Syu --noconfirm` çalıştırır |
| `components` | `flatpak update` + `rcan-compat check` |
| `verify` | `pacman -Dk`, `SigLevel`, keyring, `pacman -Qkk` |

- `check` sistem paket veritabanını yenilemez: `pacman -Sy` sonrası tek paket
  kurmak kısmi yükseltme olur ve paketleri bozar. `checkupdates` (pacman-contrib)
  depoyu ayrı geçici veritabanına okur; paket yoksa yerel veritabanı kullanılır
  ve uyarı yazılır.
- Paket imzaları `pacman.conf` içinde `SigLevel = Required` ile zorunludur.
- btrfs kurulumda `apply` önce `/snapshots/pre-update-<zaman>` snapshot'ı alır.
- Başarısız güncellemede paketler yerinde kalır, sonuç
  `/var/lib/rcan/updates/last-result` dosyasına yazılır ve recovery konsolu
  rollback önerir.
- Başarılı güncellemeden sonra `/var/lib/rcan/updates/pending` yazılır;
  `rcan-update-boot-ok.service` bir sonraki başarılı açılışta bunu
  `last-result=success` yapar. Açılış hiç gelmezse işaret kalır — bu, son
  güncellemenin doğrulanmadığını gösterir.

## 6. Bu ortamda yapılamayanlar

- ISO derlemesi: Arch + root + loop mount gerekir (bu VM Ubuntu, root yok).
- UEFI açılış, diske kurulum, yeniden başlatma: gerçek/sanal makine gerekir.
- Rollback ve boot-onay testi: btrfs kurulu sistem gerekir.
- Güncelleme testi: imzalı Arch depolarına ağ erişimi gerekir.

`docs/testing.md` her testin gerçek durumunu yazar.
