# Test matrisi — Modül 1 ve Modül 2

Bu dosya, istenen 17 testin her birinin **hangi modülde** karşılandığını,
komutunu, beklenen sonucunu ve **bu depo ortamında çalıştırılıp
çalıştırılmadığını** kaydeder. Başarısız veya çalıştırılmamış bir test burada
"geçti" olarak yazılmaz.

## Bu ortamda gerçekten çalıştırılanlar

| Kontrol | Komut | Sonuç |
|---|---|---|
| Profil doğrulama (offline) | `./os/scripts/validate-profile.sh` | **OK** — 130 pass, 0 fail |
| Paket adları (online) | `./os/scripts/validate-profile.sh --online` | **OK** — 76/76 paket resmi Arch deposunda |
| Shell lint | `shellcheck -x --severity=warning ...` | **temiz** (0 uyarı) |
| Sözdizimi | `bash -n` (tüm betikler) | **temiz** |
| `rcan-status-screen --report` | taklit kökte çalıştırıldı | rapor üretiyor (sürüm, rootfs, RAM, GPU, ses, ağ) |
| `rcan-launch --list / --check` | taklit kökte çalıştırıldı | allow-list dışı ve kurulu olmayan hedefleri reddediyor |
| `security-check.sh` | taklit kökte çalıştırıldı | çökmüyor; hedef dışı ortamda beklenen FAIL'leri raporluyor |

Smoke testleri sırasında bulunan ve düzeltilen gerçek hata:
`rcan-status-screen`, `rcan_gs_version` fonksiyonunu kullanıyordu ama
`gamescope.sh` dosyasını source etmiyordu (düzeltildi).

## Çalıştırılmayanlar ve nedeni

- **ISO derlemesi** (`mkarchiso`): Arch Linux + root + loop mount gerekir.
- **UEFI/BIOS açılış, oturum, ses, Bluetooth, kontrolcü, GPU, RAM ölçümü**:
  fiziksel donanım veya GPU geçişli VM gerekir.
- **Steam/Proton/Epic/GOG/xCloud**: Modül 3–4 kodu ve gerçek hesaplar gerekir.

---

## Matris

| # | Test | Modül | Komut | Beklenen | Durum |
|---|---|---|---|---|---|
| 1 | ISO başarıyla derleniyor mu? | 1 | `sudo ./os/scripts/build-iso.sh` | ISO + `.sha256`; "kernel present inside ISO: yes", "airootfs.sfs present inside ISO: yes" | **çalıştırılmadı** (Arch host yok) |
| 2 | UEFI üzerinden açılıyor mu? | 1 | `./os/scripts/run-qemu.sh out/*.iso --headless` | systemd `Reached target Multi-User System`; `Started Greeter daemon` | **çalıştırılmadı** |
| 3 | Otomatik giriş çalışıyor mu? | 2 | `systemctl status greetd`; `loginctl list-sessions` | greetd active; session `gamer` on `tty1`, seat0 | **çalıştırılmadı** |
| 4 | Masaüstü ortamı açılmadan Hub geliyor mu? | 2 (+3) | `pgrep -a gamescope`; `systemctl is-active gdm sddm lightdm` | gamescope `gamer` olarak çalışır; hiçbir display manager greeter'ı yok | **kısmi**: yapılandırma doğrulandı (validator), çalışma zamanı test edilmedi |
| 5 | Hub çökünce yeniden açılıyor mu? | 2 (+3) | `pkill -x rcan-hub; sleep 5; pgrep -x rcan-hub` | yeni PID; 5 hızlı çökmede sonsuz döngü yok, tanı ekranı | **çalıştırılmadı** (Hub Modül 3) |
| 6 | Oyuncu root yetkisine sahip mi? | 2 | `sudo -l -U gamer`; `id -nG gamer` | "not allowed"; wheel/sudo/root yok | **yapılandırma doğrulandı**, canlı test yok |
| 7 | Yetkisiz paket kurulabiliyor mu? | 2 | `sudo -n pacman -S --noconfirm nano` (gamer) | reddedilir | **yapılandırma doğrulandı**, canlı test yok |
| 8 | Yetkisiz ikili dosya çalıştırılabiliyor mu? | 2 | `rcan-launch --check evil`; `rcan-launch /tmp/x` | hata: allow-list dışı / yol dışı | **betik düzeyinde test edildi** (taklit kök); ISO üzerinde değil |
| 9 | Steam açılıyor mu? | 1+4 | `rcan-launch steam` | Steam açılır | **çalıştırılmadı** (paket listelendi, istemci ilk çalıştırmada indirme ister) |
| 10 | Proton oyunu çalışıyor mu? | 4 | Steam > Proton ile oyun | oyun açılır | **çalıştırılmadı** (Modül 4) |
| 11 | Epic ve GOG entegrasyonu çalışıyor mu? | 4 | `rcan-launch heroic` | Heroic açılır, kütüphane görünür | **çalıştırılmadı** (Heroic AUR'da, Modül 4) |
| 12 | Xbox Cloud Gaming açılıyor mu? | 4 | `rcan-launch chromium-xcloud` | tam ekran xCloud | **çalıştırılmadı** (Modül 4) |
| 13 | Kontrolcüler algılanıyor mu? | 1+2 | `rcan-maintenance controllers`; `cat /proc/bus/input/devices` | XInput/DualSense/DualShock listelenir, `/dev/input/js*` oluşur | **çalıştırılmadı** (udev kuralları yazıldı) |
| 14 | Ses ve Bluetooth çalışıyor mu? | 1 | `rcan-maintenance status`; `bluetoothctl show`; `wpctl status` | PipeWire + WirePlumber çalışır; adaptör görünür | **çalıştırılmadı** |
| 15 | AMD, Intel ve NVIDIA grafik testleri geçiyor mu? | 1 | `rcan-maintenance gpu`; `vulkaninfo --summary` | her satıcıda Vulkan cihazı listelenir | **çalıştırılmadı** (üç donanım gerekir) |
| 16 | Güncelleme ve rollback çalışıyor mu? | 5 | — | imzalı güncelleme, rollback | **yok** (Modül 5) |
| 17 | Boşta RAM tüketimi hedefe ulaşıyor mu? | 1+2+3 | aşağıdaki ölçüm betiği | 1.5–2.5 GB | **çalıştırılmadı** |

---

## Test 17 — bellek ölçüm yöntemi

`MemFree` tek başına yanıltıcıdır (page cache'i saymaz). Doğru ölçüm:

```bash
# 1) Kullanılabilir bellek (page cache hariç tutulmuş hâli)
awk '/MemTotal|MemAvailable|MemFree|Cached|Buffers/ {print}' /proc/meminfo

# 2) Gerçek süreç RSS toplamı (MB)
ps -eo rss,comm --no-headers | awk '{sum+=$1} END {printf "total RSS: %.0f MB\n", sum/1024}'

# 3) En büyük 10 süreç
ps -eo rss,comm --sort=-rss --no-headers | head -10

# 4) Oturum kapalıyken (greetd durdurulmuş) taban çizgisi
sudo systemctl stop greetd
sleep 5; awk '/MemAvailable/ {printf "MemAvailable: %.0f MB\n", $2/1024}' /proc/meminfo
```

Kabul ölçütü: `MemTotal - MemAvailable` (page cache baskın değilse) veya RSS
toplamı 1.5–2.5 GB aralığında. Hub (Modül 3) bu ölçüme dahildir; Hub olmadan
ölçüm hedefi doğrulamaz.

---

## Test 2/3/4 için seri konsol ipuçları

```bash
# QEMU seri konsolda (--headless), root olarak:
journalctl -b -u greetd --no-pager
journalctl -b -u rcan-firstboot --no-pager
journalctl -b -u rcan-security-check --no-pager
systemctl status 'getty@tty2'            # masked olmalı
findmnt -no FSTYPE,OPTIONS /             # overlay
cat /sys/module/apparmor/parameters/enabled
rcan-maintenance security                # tüm PASS
```

Konsolda `rcan-session` çalışırken `Ctrl+Alt+F1` **boş VT**'ye gitmelidir;
login prompt'u görünmesi test 3'ün başarısız olduğu anlamına gelir.
