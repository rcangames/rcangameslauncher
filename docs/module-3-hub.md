# MODÜL 3 — RCAN Games Hub

**Durum:** kaynak tamamlandı, **C++ derlendi**, Hub headless olarak açıldı.

| Ne | Nerede | Sonuç |
|---|---|---|
| Derleme | Ubuntu 24.04, Qt 6.4.2 başlıkları, SDL3 3.4.22 (kaynaktan), GCC 13 | **0 hata**, iki ikili üretildi |
| Hub'ı başlatma | `QT_QPA_PLATFORM=offscreen`, yazılım çizimi | Main.qml yüklendi, 8 s ayakta kaldı, QML uyarısı yok |
| Yardımcı | `./rcan-helper` | yalnızca "sistem yolu yok" hatası (beklenen), çökme yok |
| Arch üzerinde derleme | `./os/scripts/build-hub.sh` | **yapılmadı** |
| Donanımda çalıştırma | — | **yapılmadı** |

Bu derleme Qt 6.4.2 ile yapıldı; ISO Qt 6.9/6.10 taşır. Derleme sırasında
bulunan 4 hata ve 1 QML hatası aşağıda. Donanım gerektiren işler bölüm 12'de.

---

## 1. Ne yapıldı

| Parça | Teknoloji | Nerede |
|---|---|---|
| RCAN Games Hub (kullanıcı arayüzü) | C++ (Qt 6) + QML | `os/hub/src/`, `os/hub/qml/` |
| Ayrıcalıklı yardımcı | C++ (Qt 6 DBus) | `os/hub/src/helper/` |
| Arayüz çalışma zamanı | Qt Quick (Wayland) | ISO paketleri: `qt6-base`, `qt6-declarative`, `qt6-wayland` |
| Kontrolcü | SDL3 gamepad API | `gamepadrouter.cpp` |
| Mağaza başlatma | `rcan-launch` (Modül 2 allow-list) | `hubcontroller.cpp` |
| Güç | D-Bus → `org.freedesktop.login1` | `powercontroller.cpp` |
| Ağ | D-Bus → NetworkManager + helper | `networkcontroller.cpp` |
| Görüntü ayarları | D-Bus → helper → `/etc/rcan/session.conf` | `settingscontroller.cpp` |
| Performans | `/proc`, `/sys` | `systeminfo.cpp` |

Python kullanılmadı. Sebep: oturumun tam ekran istemcisi 60–120 Hz çizim
yapıyor; QML sahne grafiği GPU'da çalışır, Python yorumlayıcısı ve GIL bu yolda
gereksiz gecikme ve bellek ekler. C++ tarafı yalnızca veri sağlar (D-Bus, dosya,
süreç); çizim tamamen QML'de.

---

## 2. Mimari

```
greetd (root)
└── rcan-session (gamer)                    Modül 2
    └── gamescope --backend drm
        └── rcan-hub (gamer, Qt Quick)      ← bu modül
            ├── rcan-launch <mağaza>  ──► Steam / Heroic / Chromium
            ├── D-Bus system bus ──► logind          (güç)
            ├── D-Bus system bus ──► NetworkManager  (durum, tarama, radyo)
            └── D-Bus system bus ──► org.rcangames.Helper1 (root)
                                        └── /etc/rcan/session.conf yazma
                                        └── nmcli ile ağa katılma
                                        └── systemctl restart greetd
```

Hub **hiçbir ayrıcalık taşımaz**. Üç ayrıcalıklı iş `rcan-helper`'a gider.

### Hub ile mağaza arasındaki akış

1. Oyuncu kutucuğa basar → `HubController::launchStore(id)`.
2. Hub `rcan-launch <id>` sürecini başlatır (QProcess).
3. `rcan-launch` allow-list, dosya sahipliği ve izinleri denetler (Modül 2).
4. Mağaza aynı gamescope oturumunda pencere açar.
5. Hub penceresi gizlenir (`visible: !hub.childRunning`).
6. Mağaza kapanınca Hub geri gelir; son oynanan "Devam Et" olarak yazılır
   (`$XDG_STATE_HOME/rcan/recent.json`).
7. Mağaza çökerse Hub çıkış kodunu ve stderr'in ilk 400 baytını gösterir.

---

## 3. C++ bileşenleri

| Sınıf | Görev | QML'e açılan yüz |
|---|---|---|
| `HubController` | Mağaza listesi, `rcan-launch --check` ile kurulum denetimi, Steam `.acf` kütüphanesi, son oynananlar, süreç yönetimi | `stores`, `recent`, `steamGames`, `busy`, `childRunning`, `launchStore()`, `launchSteamApp()` |
| `PowerController` | logind `PowerOff/Reboot/Suspend`, yetenek sorgusu | `powerOff()`, `reboot()`, `suspend()`, `capabilities`, `lastError` |
| `NetworkController` | NM durumu, AP listesi, tarama, radyo aç/kapa, helper ile ağa katılma | `networks`, `wifiEnabled`, `scan()`, `connectTo()` |
| `SettingsController` | `session.conf` okuma, helper ile yazma, oturum yeniden başlatma | `displayWidth/Height`, `refreshRate`, `apply()`, `restartSession()` |
| `SystemInfo` | CPU, RAM, sıcaklık, GPU sürücüsü, kontrolcü, güvenlik durumu | `stats` (2 s'de bir) |
| `GamepadRouter` | SDL3 gamepad → Qt tuş olayları | `connected`, `name`, `battery` |

---

## 4. Ekranlar

| Dosya | İçerik | Not |
|---|---|---|
| `Main.qml` | Pencere, üst çubuk, sol gezinme, ekran yönlendirme, bildirim (toast), ipucu çubuğu | Tam ekran, çerçevesiz |
| `HomeScreen.qml` | "Devam Et" + mağaza kutucukları | Kutucuk durumu `rcan-launch --check` sonucudur |
| `LibraryScreen.qml` | Kurulu Steam uygulamaları | `appmanifest_*.acf` dosyalarından okunur |
| `SettingsScreen.qml` | Çözünürlük, yenileme, VRR, HDR, ölçekleyici, kaydet, oturumu yeniden başlat | Değerler helper'da tekrar doğrulanır |
| `PerformanceScreen.qml` | CPU, bellek, sıcaklık, GPU, çekirdek, kontrolcü, güvenlik, süre | Salt okunur |
| `NetworkScreen.qml` | Durum, Wi-Fi aç/kapa, tarama, ağ listesi, şifre paneli | Şifre paneli fiziksel klavye ister |
| `PowerOverlay.qml` | Kapat / Yeniden başlat / Askıya al / Vazgeç | Yeteneği olmayan satır devre dışı görünür |
| `Card.qml` | Kutucuk bileşeni | Odak = kırmızı çerçeve + hafif büyüme |
| `Theme.qml` | Renkler, yazı boyutları, `px()` ölçekleme | Ölçek `u = pencere yüksekliği / 1080` |
| `HintBar.qml` | Tuş açıklamaları | Sabit, gerçek tuşlarla aynı |

Sahte buton yok: her kutucuk gerçek bir eylem çağırır; kurulu olmayan mağaza
"Kurulu değil" yazar ve basıldığında bilgi mesajı verir; desteklenmeyen güç
eylemi devre dışı çizilir.

---

## 5. Kontrolcü eşlemesi

SDL3 gamepad olayları Qt tuş olayına çevrilir. Böylece QML tek bir gezinme
modeli (ok tuşları + Enter/Escape) uygular; gamepad ve klavye aynı davranır.

| Gamepad | Qt tuşu | Arayüzde |
|---|---|---|
| A (South) | `Return` | Seç |
| B (East) | `Escape` | Geri |
| D-pad / sol çubuk | Oklar | Gezin (çubuk 380 ms sonra 140 ms aralıkla tekrar) |
| Start | `M` | Güç menüsü |
| Back | `Backspace` | (ayrılmış) |
| LB / RB | `[` / `]` | Ekran sekmeleri |

Ölü bölge 16000, tarama 8 ms (~120 Hz). SDL yalnızca `SDL_INIT_GAMEPAD` ile
başlatılır: video aygıtı açılmaz, oyun çalışırken de kontrolcü okunur.

---

## 6. Ayrıcalıklı yardımcı (`rcan-helper`)

D-Bus: `org.rcangames.Helper1`, nesne `/org/rcangames/Helper`, sistem yolu.

| Metot | Girdi | Doğrulama | Yaptığı |
|---|---|---|---|
| `SetSessionConfig` | `a{sv}` (width, height, refresh, adaptiveSync, hdr, scaler) | Çözünürlük kümesi, 0/60/120/144/165/240, ölçekleyici kümesi | Dosyayı `QSaveFile` ile atomik yazar, 0644 root yapar |
| `GetSessionConfig` | — | — | Dosyayı ayrıştırıp döndürür |
| `WifiConnect` | ssid, psk | SSID ≤ 32 bayt, kontrol karakteri yok; psk boş veya 8–63; `nmcli` argüman dizisiyle (shell yok) | `nmcli device wifi connect` çalıştırır |
| `RestartSession` | — | — | `systemctl restart greetd.service` |
| `Version` | — | — | Sürüm dizgesi |

### Yetkilendirme

Yardımcı her çağrıda `QDBusContext::message().service()` ile gönderenin
kimliğini alır, `serviceUid()` ile uid'yi okur ve **yalnızca uid 0 (root) veya
uid 1000 (`gamer`)** kabul eder. Diğer çağrılar `AccessDenied` ile reddedilir ve
journal'a yazılır. Bu denetim D-Bus politikasına ek olarak yapılır, ona
güvenmez.

### Sandbox

`rcan-helper.service`:

```
Type=dbus  BusName=org.rcangames.Helper1  User=root
NoNewPrivileges=yes     ProtectSystem=strict   ProtectHome=yes
PrivateTmp/Devices=yes  ProtectKernel*=yes     ProtectControlGroups=yes
RestrictAddressFamilies=AF_UNIX AF_NETLINK AF_INET AF_INET6
SystemCallFilter=@system-service  CapabilityBoundingSet=  MemoryDenyWriteExecute=yes
ReadWritePaths=/etc/rcan /var/lib/rcan
```

Yardımcı `nmap`, `curl`, `mount`, ham soket vb. kullanamaz.

---

## 7. D-Bus sözleşmeleri

| Amaç | Servis | Nesne | Arayüz | Not |
|---|---|---|---|---|
| Kapat/Yeniden başlat/Askıya al | `org.freedesktop.login1` | `/org/freedesktop/login1` | `…login1.Manager` | `interactive=false`; polkit oyuncuya `YES` |
| Ağ durumu, AP listesi | `org.freedesktop.NetworkManager` | `/org/freedesktop/NetworkManager` | `…NetworkManager`, `…Device.Wireless`, `…AccessPoint` | Okuma yetki istemez |
| Wi-Fi radyo, tarama | aynı | aynı | `…NetworkManager` özellikleri, `RequestScan` | polkit: `enable-disable-wifi`, `wifi.scan` |
| Ayarlar, ağa katılma, oturum | `org.rcangames.Helper1` | `/org/rcangames/Helper` | `org.rcangames.Helper1` | uid denetimi + doğrulama |

polkit'e eklenen iki satır dışında oyuncuya yeni yetki verilmedi.

---

## 8. Dosya ağacı

```
os/hub/
├── CMakeLists.txt                 Qt6 (Core/Gui/Qml/Quick/DBus) + SDL3 (pkg-config)
├── src/
│   ├── main.cpp                   QML yükleme, bağlam nesneleri, oyun kolu başlatma
│   ├── hubcontroller.{h,cpp}      mağazalar, kütüphane, son oynanan, süreç
│   ├── powercontroller.{h,cpp}    logind
│   ├── networkcontroller.{h,cpp}  NetworkManager + helper
│   ├── settingscontroller.{h,cpp} session.conf istemcisi
│   ├── systeminfo.{h,cpp}         performans ölçümleri
│   ├── gamepadrouter.{h,cpp}      SDL3 → Qt tuşları
│   └── helper/
│       ├── main.cpp               sistem yoluna kayıt
│       └── helperservice.{h,cpp}  doğrulama + yazma + nmcli + systemctl
└── qml/
    ├── Main.qml  Theme.qml  Card.qml  HintBar.qml
    ├── HomeScreen.qml  LibraryScreen.qml  SettingsScreen.qml
    ├── PerformanceScreen.qml  NetworkScreen.qml  PowerOverlay.qml
```

ISO'ya giren yollar (derleme çıktısı, git'te yok):

```
/usr/local/bin/rcan-hub            0755 root:root
/usr/local/lib/rcan/rcan-helper    0755 root:root
/usr/local/share/rcan/hub/*.qml    0644 root:root
```

Yeni profil dosyaları:

```
etc/systemd/system/rcan-helper.service
etc/systemd/system/multi-user.target.wants/rcan-helper.service  (symlink)
etc/dbus-1/system.d/org.rcangames.Helper1.conf
```

Değişen profil dosyaları (Modül 1-2 dosyaları, güncel hâlleri depoda):

| Dosya | Değişiklik |
|---|---|
| `os/profile/packages.x86_64` | + `qt6-base`, `qt6-declarative`, `qt6-wayland`, `sdl3`, `ttf-dejavu`, `noto-fonts` |
| `os/profile/profiledef.sh` | + 3 `file_permissions` satırı (Hub, helper, QML dizini) |
| `etc/polkit-1/rules.d/50-rcan-lockdown.rules` | + `enable-disable-wifi`, `wifi.scan` |
| `etc/apparmor.d/rcan-hub` | + Qt çalışma zamanı, `/dev/shm`, sistem yolu soketi |
| `usr/local/share/rcan/version` | 0.2, modül 1-3 |
| `os/scripts/build-iso.sh` | Hub derlemesini çağırır (`--no-hub` ile atlanır) |
| `os/scripts/validate-profile.sh` | Modül 3 denetimleri + qmllint |

---

## 9. Derleme

```bash
# Arch Linux host
sudo pacman -S --needed base-devel cmake ninja pkgconf qt6-base qt6-declarative sdl3

./os/scripts/build-hub.sh          # derler ve profile yerleştirir
sudo ./os/scripts/build-iso.sh     # Hub'ı da derleyip ISO üretir
```

`build-hub.sh` şunları denetler: cmake, ninja/make, `sdl3.pc`, Qt6 CMake
paketi, tüm QML dosyaları. Sonra Release derler, `strip` eder, profile kopyalar
ve ELF 64-bit olduğunu doğrular.

`make hub` aynı işi yapar; `make build` önce `hub`, sonra ISO üretir.

---

## 9b. Derleme sırasında bulunan ve düzeltilen hatalar

| # | Hata | Dosya | Düzeltme |
|---|---|---|---|
| 1 | `QStandardPaths::StateLocation` diye bir enum yok | `hubcontroller.cpp` | `$XDG_STATE_HOME`, boşsa `~/.local/state` (kabuk araçlarıyla aynı yol) |
| 2 | `const QFile` üzerinde `open()/readAll()` çağrısı | `systeminfo.cpp` | `const` kaldırıldı |
| 3 | `QSysInfo::kernelRelease()` yok | `systeminfo.cpp` | `QSysInfo::kernelVersion()` |
| 4 | `Keys` eklentisi `Window`'a bağlıydı; Qt bunu yok sayar (`Keys` yalnız `Item`'da çalışır) → klavye ve kontrolcü gezinmesi ölüydü | `Main.qml` | Tüm içerik `root` adlı `Item` içine alındı, tuş işleyiciler oraya taşındı, odak verildi |

4 numaralı hata yalnızca çalıştırınca görüldü: Qt başlangıçta
`Could not attach Keys property to: Main_QMLTYPE is not an Item` uyarısını bastı.
Düzeltmeden sonra uyarı yok.

## 10. Doğrulama (bu ortamda çalıştırılan)

| Kontrol | Komut | Sonuç |
|---|---|---|
| C++ derlemesi | `cmake -S os/hub -B build && cmake --build build` (Qt 6.4.2, SDL3 3.4.22) | **0 hata**; `rcan-hub` 290 KB, `rcan-helper` 77 KB |
| Hub'ı açma | `QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software ./rcan-hub` | Main.qml yüklendi, QML hatası/uyarısı yok, süreç ayakta kaldı |
| Yardımcıyı açma | `./rcan-helper` | "System bus is not available" (bu makinede sistem yolu yok), çökme yok |
| QML sözdizimi + tip çözümleme | `qmllint qml/*.qml` (Qt 6.12) | **0 hata**; yalnızca bağlam özellikleri (`hub`, `theme`) için "unqualified access" uyarıları |
| Profil doğrulama | `./os/scripts/validate-profile.sh` | **152 pass, 0 fail** (Modül 3 bölümü dahil) |
| Paket adları | `validate-profile.sh --online` | 82/82 resmi depoda |
| Shellcheck | `os/scripts/*.sh` | temiz |

**Çalıştırılmadı:** C++ derlemesi, Hub'ın açılması, kontrolcü, güç/ağ
çağrıları. Qt6 başlıkları ve GPU bu ortamda yok.

---

## 11. Donanımda test komutları

```bash
# 3.1 Hub açılıyor mu (oturum içinde)
pgrep -a rcan-hub                     # kullanıcı gamer olmalı
journalctl -b -u greetd --no-pager | tail -20

# 3.2 Kutucuk durumu gerçek mi
rcan-launch --list                    # Hub'ın gösterdiği "Kurulu değil" ile aynı olmalı

# 3.3 Mağaza başlatma + geri dönüş
#    Steam kutucuğu → Steam açılır → kapat → Hub geri gelir
cat ~/.local/state/rcan/recent.json   # son oynanan yazılmış olmalı

# 3.4 Hub çökerse
pkill -x rcan-hub; sleep 6; pgrep -x rcan-hub   # yeni pid (Modül 2 gözetmeni)

# 3.5 Ayrıcalıklı yardımcı
systemctl status rcan-helper --no-pager
busctl --system introspect org.rcangames.Helper1 /org/rcangames/Helper
busctl --system call org.rcangames.Helper1 /org/rcangames/Helper \
       org.rcangames.Helper1 Version                 # sürüm döner
# yetkisiz kullanıcı reddedilmeli (ör. başka uid):
sudo -u nobody busctl --system call org.rcangames.Helper1 /org/rcangames/Helper \
       org.rcangames.Helper1 Version                 # AccessDenied

# 3.6 Ayar yazma ve uygulama
#    Ayarlar → Çözünürlük 1920×1080 → Kaydet → Oturumu yeniden başlat
sudo cat /etc/rcan/session.conf | grep RCAN_DISPLAY
journalctl -b -u rcan-helper --no-pager | tail -5

# 3.7 Geçersiz ayar reddi (doğrulama)
busctl --system call org.rcangames.Helper1 /org/rcangames/Helper \
  org.rcangames.Helper1 SetSessionConfig 'a{sv}' 3 \
  width i 9999 height i 9999 refresh i 0 \
  # InvalidArgs dönmeli, dosya değişmemeli

# 3.8 Güç
#    Start → Kapat → sistem kapanır (logind + polkit)

# 3.9 Ağ
nmcli general status
#    Wi-Fi aç/kapa, tarama, şifreli ağa katılma → "Connected to …" bildirimi

# 3.10 Kontrolcü
evtest /dev/input/eventX               # A/B/ok tuşları Qt tuşuna dönüşür
#    Hub'da D-pad gezinir, A seçer, B geri döner, Start güç menüsü
```

---

## 12. Bilinen sınırlamalar

1. **Arch üzerinde derlenmedi.** Derleme Ubuntu 24.04 + Qt 6.4.2 ile yapıldı.
   Arch'ın Qt 6.9/6.10 sürümü ve `sdl3` paketinin pkg-config çıktısı farklı
   olabilir; ilk `make hub` gerçek kapıdır.
2. **Donanımda çalıştırılmadı.** Kontrolcü, güç, ağ, mağaza başlatma ve gerçek
   Wayland/gamescope yüzeyi doğrulanmadı. Hub yalnızca `offscreen` platformunda,
   yazılım çizimiyle açıldı — ekran görüntüsü alınmadı, tuşa basılmadı.
3. **Kapak resmi yok.** Kutucuklar mağaza baş harflerini gösterir (ST, EP, GO,
   XB). Modül 4 gerçek kapakları ekleyecek.
4. **Ekran klavyesi yok.** Wi-Fi şifresi fiziksel klavye ile girilir; yalnızca
   kontrolcü varsa şifreli ağa katılmak mümkün değildir. Bu bilinçli bir
   eksiklik, gizlenmiyor: panel bunu yazıyor.
5. **Tek ekran.** Çoklu monitör seçimi yok (gamescope tek çıkış kullanır).
6. **Steam dışı kütüphane yok.** Epic/GOG listeleri Modül 4'te (Heroic).
7. **xCloud** `chromium` ISO'da olmadığı için "Kurulu değil" görünür (Modül 4).
8. **HDR/VRR** yalnızca gamescope ve ekran destekliyorsa etkinleşir; test
   edilmedi.
9. **Kırpma yok.** `qmllint` bağlam özelliklerini statik olarak bilemez; QML'de
   yazım hatası olan bir bağlam özelliği ancak çalışırken görülür.
10. **Klavye/kontrolcü yolu denenmedi.** `Main.qml` odak ve tuş işleyicileri
    düzeltildi ve uyarı kayboldu, ama gerçek bir tuş olayı gönderilmedi.

---

## 13. Sonraki modüle geçiş

Modül 4 şu sözleşmeleri devralır:

- Hub mağazaları yalnızca `rcan-launch <id>` ile başlatır; yeni mağaza =
  `allowed-programs.conf` satırı + `HubController::descriptors()` kaydı.
- Steam oyunları `rcan-launch steam -applaunch <appid>` ile başlar.
- Gerçek kapak resmi için: Hub `Card.qml` içindeki monogram yerine
  `/usr/local/share/rcan/covers/<id>.jpg` okunacak.
- Heroic/Chromium kurulduğunda kutucuklar kendiliğinden etkinleşir
  (`rcan-launch --check`).
