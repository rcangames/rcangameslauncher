# Test matrisi — Modül 1–5

Bu dosya, istenen 17 testin her birinin **hangi modülde** karşılandığını,
komutunu, beklenen sonucunu ve **bu depo ortamında çalıştırılıp
çalıştırılmadığını** kaydeder. Başarısız veya çalıştırılmamış bir test burada
"geçti" olarak yazılmaz.

## Bu ortamda gerçekten çalıştırılanlar

| Kontrol | Komut | Sonuç |
|---|---|---|
| Profil doğrulama | `./os/scripts/validate-profile.sh` | **OK** — 224 pass, 3 warning, 0 fail |
| Shell sözdizimi | `bash -n` (tüm betikler) | **temiz** |
| C++ derlemesi | `cmake --build` (Qt 6.4.2, SDL3 3.2.10) | **0 hata, 0 uyarı** (0.3.0: `compatcontroller` dahil) |
| Hub'ı açma + ekran görüntüsü | `tools/hub-screenshots/run.sh` (offscreen + `grabWindow`, 1920×1080) | **OK** — 9 ekran + güç ve performans katmanı = 11 PNG; QML uyarısı/hatası yok (Qt 6.12.1, SDL3 3.4.22) |
| `rcan-compat` prefix akışı | taklit kök (`PATH` içinde sahte `wine`/`wineboot`) | oluştur, listele, args, yedekle, geri yükle, sil çalıştı; `../escape` adı reddedildi; `--yes` olmadan silme/geri yükleme reddedildi |
| Proton-GE doğrulama kapısı | `rcan-compat proton-install 'bad tag'` | reddedildi (geçersiz etiket) |
| Mağaza kurulum kapısı | `rcan-compat store-install steam` | reddedildi (Steam ISO'dan gelir) |
| `rcan-install` koruma mantığı | kod okuması + doğrulayıcı | yazılı onay, canlı medya reddi, UUID'li girdiler, archiso mkinitcpio drop-in'inin silinmesi ve mkinitcpio hatasında durma statik olarak doğrulandı; **çalıştırılmadı** |
| `rcan-update check` | taklit `pacman`/`checkupdates`/`flatpak` ile | `checkupdates` çağrıldı, `pacman` hiç çağrılmadı; "2 update(s) available" yazıldı; çıkış kodu 0 |

> Not: `--online` paket kontrolü ve `shellcheck`/`qmllint` bu oturumda
> çalıştırılmadı (ağ/tool yok). Önceki oturumdaki `--online` sonucu 82/82 idi;
> paket listesi 0.3.0'da büyüdü, bu yüzden o sayı yeniden üretilmelidir.

Modül 2'de bu testler gerçek bir hata buldu: tanı ekranı `gamescope.sh`'i source
etmiyordu. Düzeltildi.

## Hub arayüz görüntüleri

`tools/hub-screenshots/` gerçek `Main.qml`'i gerçek denetleyicilerle yükler ve
her ekranı 1920×1080 PNG olarak yazar (`screenshots/hub/`). Görüntüler mockup
değildir; offscreen platform + yazılım çizimi kullanılır, GPU ve ekran gerekmez.

```bash
tools/hub-screenshots/run.sh            # out/hub-screenshots + out/logs
```

CI: `.github/workflows/hub-ui-test.yml` görüntüleri ve logları
`hub-ui-screenshots` / `hub-ui-logs` artifact'ları olarak yükler. Bu iş akışı
ISO derlemez.

## Çalıştırılmayanlar ve nedeni

- **Arch üzerinde `build-hub.sh`**: Arch host gerekir. Aynı kaynak Ubuntu
  24.04 + Qt 6.4.2 ile derlendi; Arch'ın Qt sürümü farklı olduğu için o derleme
  hâlâ yapılmadı.
- **Gerçek ekran, kontrolcü, güç, ağ**: donanım ve sistem yolu gerekir.
- **ISO derlemesi** (`mkarchiso`): Arch Linux + root + loop mount gerekir.
- **UEFI/BIOS açılış, oturum, ses, Bluetooth, kontrolcü, güç, ağ, GPU, RAM
  ölçümü**: fiziksel donanım gerekir.
- **Steam/Proton/Epic/GOG/xCloud çalıştırma**: Modül 4 kodu hazır; gerçek
  hesaplar, ağ ve GPU gerekir.
- **ISO derleme/doğrulama (`build-iso.sh`, `verify-iso.sh`)**: Arch + root +
  loop mount gerekir. Betiklerin yalnız sözdizimi doğrulandı.
- **Diske kurulum (`rcan-install`)**: hedef disk ve UEFI firmware gerekir.
  Bu ortamda çalıştırmak veri kaybı üretir; çalıştırılmadı.
- **Rollback / boot onayı (`rcan-recovery`, `rcan-update`)**: kurulu btrfs
  sistem ve yeniden başlatma gerekir.

---

## Matris

| # | Test | Modül | Komut | Beklenen | Durum |
|---|---|---|---|---|---|
| 1 | ISO başarıyla derleniyor mu? | 1 | `sudo ./os/scripts/build-iso.sh` | ISO + `.sha256`; "kernel present inside ISO: yes", "airootfs.sfs present inside ISO: yes" | **çalıştırılmadı** |
| 2 | UEFI üzerinden açılıyor mu? | 1 | `./os/scripts/run-qemu.sh out/*.iso --headless` | `Reached target Multi-User System`; `Started Greeter daemon` | **çalıştırılmadı** |
| 3 | Otomatik giriş çalışıyor mu? | 2 | `systemctl status greetd`; `loginctl list-sessions` | greetd active; session `gamer` on `tty1`, seat0 | **çalıştırılmadı** |
| 4 | Masaüstü ortamı açılmadan Hub geliyor mu? | 2+3 | `pgrep -a rcan-hub`; `systemctl is-active gdm sddm lightdm` | Hub `gamer` olarak gamescope içinde; display manager greeter yok | **yapılandırma doğrulandı**, çalışma zamanı test edilmedi |
| 5 | Hub çökünce yeniden açılıyor mu? | 2+3 | `pkill -x rcan-hub; sleep 6; pgrep -x rcan-hub` | yeni PID; 5 hızlı çökmede tanı ekranı | **çalıştırılmadı** |
| 6 | Oyuncu root yetkisine sahip mi? | 2 | `sudo -l -U gamer`; `id -nG gamer` | "not allowed"; wheel/sudo/root yok | **yapılandırma doğrulandı** |
| 7 | Yetkisiz paket kurulabiliyor mu? | 2 | `sudo -n pacman -S --noconfirm nano` (gamer) | reddedilir | **yapılandırma doğrulandı** |
| 8 | Yetkisiz ikili dosya çalıştırılabiliyor mu? | 2 | `rcan-launch --check evil`; `rcan-launch /tmp/x` | hata: allow-list dışı / yol dışı | **betik düzeyinde test edildi** |
| 9 | Steam açılıyor mu? | 1+4 | Hub → Steam kutucuğu | Steam açılır, kapanınca Hub döner | **çalıştırılmadı** |
| 10 | Proton oyunu çalışıyor mu? | 4 | Steam > Proton ile oyun | oyun açılır | **çalıştırılmadı** (Modül 4) |
| 11 | Epic ve GOG entegrasyonu çalışıyor mu? | 4 | Hub → Epic/GOG | Heroic açılır, kütüphane görünür | **çalıştırılmadı** (Heroic AUR'da, Modül 4) |
| 12 | Xbox Cloud Gaming açılıyor mu? | 4 | Hub → Xbox Cloud | tam ekran xCloud | **çalıştırılmadı** (Modül 4) |
| 13 | Kontrolcüler algılanıyor mu? | 1+2+3 | `rcan-maintenance controllers`; Hub'da D-pad | `/dev/input/js*` oluşur; D-pad gezinir, A seçer | **çalıştırılmadı** |
| 14 | Ses ve Bluetooth çalışıyor mu? | 1 | `rcan-maintenance status`; `bluetoothctl show`; `wpctl status` | PipeWire + WirePlumber çalışır | **çalıştırılmadı** |
| 15 | AMD, Intel ve NVIDIA grafik testleri geçiyor mu? | 1 | `rcan-maintenance gpu`; Hub performans ekranı | her satıcıda Vulkan cihazı; GPU sürücüsü doğru | **çalıştırılmadı** (üç donanım gerekir) |
| 16 | Güncelleme ve rollback çalışıyor mu? | 5 | — | imzalı güncelleme, rollback | **yok** (Modül 5) |
| 17 | Boşta RAM tüketimi hedefe ulaşıyor mu? | 1+2+3 | aşağıdaki ölçüm | 1.5–2.5 GB | **çalıştırılmadı** |

---

## İstenen 23 testin durumu (0.3.0)

| # | Test | Durum | Not |
|---|---|---|---|
| 1 | Hub açılışı | **headless doğrulandı** | offscreen + yazılım render, 9 ekran + 2 katman |
| 2 | Gamepad algılama | çalıştırılmadı | SDL3 kodu derlendi; cihaz yok |
| 3 | Platform seçimi | **headless doğrulandı** | 4 kart, kırmızı çerçeve |
| 4 | Yatay kaydırma sınırları | **kod düzeyinde** | `SnapOneItem`, döngü aritmetiği yok; canlı tuş testi yapılmadı |
| 5 | Steam başlatma | çalıştırılmadı | Steam ve ağ gerekir |
| 6 | Epic başlatma | çalıştırılmadı | Heroic + Flatpak + hesap gerekir |
| 7 | GOG başlatma | çalıştırılmadı | aynı |
| 8 | Xbox Cloud açılışı | çalıştırılmadı | Chromium + ağ + abonelik gerekir |
| 9 | Wine prefix oluşturma | **taklit kökte çalıştı** | gerçek Wine ile çalıştırılmadı |
| 10 | Proton sürüm seçimi | kısmi | etiket doğrulama ve kurulum kapısı çalıştı; indirme yapılmadı |
| 11 | DXVK kontrolü | **komut çalıştı** | "not installed" döndü (Proton yok) |
| 12 | VKD3D-Proton kontrolü | **komut çalıştı** | "not installed" döndü |
| 13 | Gamescope oyun oturumu | çalıştırılmadı | GPU + gerçek oturum gerekir |
| 14 | Kapanınca Hub'a dönüş | çalıştırılmadı | gerçek istemci gerekir |
| 15 | ISO profil doğrulaması | **OK** | 221 kontrol |
| 16 | ISO derlemesi | çalıştırılmadı | Arch + root gerekir |
| 17 | ISO bütünlük kontrolü | çalıştırılmadı | üretilmiş ISO yok |
| 18 | UEFI açılışı | çalıştırılmadı | firmware gerekir |
| 19 | Gerçek diske kurulum | çalıştırılmadı | disk gerekir; yıkıcı |
| 20 | Yeniden başlatma | çalıştırılmadı | kurulum gerekir |
| 21 | Kalıcı kullanıcı verileri | çalıştırılmadı | kurulum gerekir |
| 22 | Oyun kütüphanesi kalıcılığı | çalıştırılmadı | kurulum + oyun gerekir |
| 23 | Kurtarma sistemi | çalıştırılmadı | btrfs kurulum gerekir |

## Modül 3 için ek testler

| # | Test | Komut | Beklenen |
|---|---|---|---|
| 3.1 | Yardımcı ayakta | `systemctl status rcan-helper` | active (running), `org.rcangames.Helper1` sahibi |
| 3.2 | Yardımcı yetkisiz çağrıyı reddeder | `sudo -u nobody busctl --system call org.rcangames.Helper1 /org/rcangames/Helper org.rcangames.Helper1 Version` | `AccessDenied` |
| 3.3 | Geçersiz ayar reddedilir | `busctl ... SetSessionConfig` (9999×9999) | `InvalidArgs`, dosya değişmez |
| 3.4 | Geçerli ayar yazılır | Hub → Ayarlar → 1920×1080 → Kaydet | `/etc/rcan/session.conf` güncellenir, 0644 root |
| 3.5 | Oturum yenileme | Hub → Ayarlar → Oturumu yeniden başlat | greetd yeniden başlar, Hub geri gelir |
| 3.6 | Güç menüsü | Start → Kapat | sistem kapanır (logind + polkit) |
| 3.7 | Wi-Fi | Hub → Ağ → ağ seç → şifre | "Connected to …" bildirimi, `nmcli` bağlı |
| 3.8 | Mağaza dönüşü | Steam aç → kapat | Hub geri gelir, `~/.local/state/rcan/recent.json` güncellenir |
| 3.9 | Kutucuk durumu | `rcan-launch --list` | Hub'da "Kurulu değil" yazanlar aynı listede görünür |
| 3.10 | Kontrolcü eşlemesi | `evtest /dev/input/eventX` + Hub | A/B/ok/Start beklendiği gibi davranır |

---

## Test 17 — bellek ölçüm yöntemi

`MemFree` tek başına yanıltıcıdır (page cache'i saymaz). Doğru ölçüm:

```bash
# 1) Kullanılabilir bellek
awk '/MemTotal|MemAvailable|MemFree|Cached|Buffers/ {print}' /proc/meminfo

# 2) Gerçek süreç RSS toplamı (MB)
ps -eo rss,comm --no-headers | awk '{sum+=$1} END {printf "total RSS: %.0f MB\n", sum/1024}'

# 3) En büyük 10 süreç
ps -eo rss,comm --sort=-rss --no-headers | head -10

# 4) Oturum kapalıyken taban çizgisi
sudo systemctl stop greetd
sleep 5; awk '/MemAvailable/ {printf "MemAvailable: %.0f MB\n", $2/1024}' /proc/meminfo
```

Kabul ölçütü: `MemTotal - MemAvailable` veya RSS toplamı 1.5–2.5 GB. Hub
(Modül 3) bu ölçüme dahildir; Hub olmadan ölçüm hedefi doğrulamaz.

---

## Seri konsol ipuçları

```bash
# QEMU seri konsolda (--headless), root olarak:
journalctl -b -u greetd --no-pager
journalctl -b -u rcan-firstboot --no-pager
journalctl -b -u rcan-helper --no-pager
journalctl -b -u rcan-security-check --no-pager
systemctl status 'getty@tty2'            # masked olmalı
findmnt -no FSTYPE,OPTIONS /             # overlay
cat /sys/module/apparmor/parameters/enabled
rcan-maintenance security                # tüm PASS
```

`Ctrl+Alt+F1` **boş VT**'ye gitmelidir; login prompt'u görünmesi test 3'ün
başarısız olduğu anlamına gelir.
