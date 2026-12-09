# Test matrisi — Modül 1, 2 ve 3

Bu dosya, istenen 17 testin her birinin **hangi modülde** karşılandığını,
komutunu, beklenen sonucunu ve **bu depo ortamında çalıştırılıp
çalıştırılmadığını** kaydeder. Başarısız veya çalıştırılmamış bir test burada
"geçti" olarak yazılmaz.

## Bu ortamda gerçekten çalıştırılanlar

| Kontrol | Komut | Sonuç |
|---|---|---|
| Profil doğrulama | `./os/scripts/validate-profile.sh` | **OK** — 152 pass, 0 fail |
| Paket adları | `./os/scripts/validate-profile.sh --online` | **OK** — 82/82 paket resmi Arch deposunda |
| Shell lint | `shellcheck -x --severity=warning ...` | **temiz** |
| Sözdizimi (shell) | `bash -n` (tüm betikler) | **temiz** |
| C++ derlemesi | `cmake --build` (Qt 6.4.2, SDL3 3.4.22) | **0 hata** — 4 derleme hatası bulundu ve düzeltildi |
| Hub'ı açma | `QT_QPA_PLATFORM=offscreen ./rcan-hub` | Main.qml yüklendi, QML uyarısı yok (1 QML hatası bulundu ve düzeltildi) |
| QML sözdizimi + tipler | `qmllint os/hub/qml/*.qml` (Qt 6.12) | **0 hata** (yalnız bağlam özellikleri için uyarı) |
| Betik davranışı | taklit kökte `rcan-status-screen --report`, `rcan-launch --list/--check`, `security-check.sh` | rapor/ret davranışları doğru |

Modül 2'de bu testler gerçek bir hata buldu: tanı ekranı `gamescope.sh`'i source
etmiyordu. Düzeltildi.

## Çalıştırılmayanlar ve nedeni

- **Arch üzerinde `build-hub.sh`**: Arch host gerekir. Aynı kaynak Ubuntu
  24.04 + Qt 6.4.2 ile derlendi; Arch'ın Qt sürümü farklı olduğu için o derleme
  hâlâ yapılmadı.
- **Gerçek ekran, kontrolcü, güç, ağ**: donanım ve sistem yolu gerekir.
- **ISO derlemesi** (`mkarchiso`): Arch Linux + root + loop mount gerekir.
- **UEFI/BIOS açılış, oturum, ses, Bluetooth, kontrolcü, güç, ağ, GPU, RAM
  ölçümü**: fiziksel donanım gerekir.
- **Steam/Proton/Epic/GOG/xCloud**: Modül 4 kodu ve gerçek hesaplar gerekir.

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
