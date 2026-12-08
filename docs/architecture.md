# RCAN Games OS — Mimari

Bu belge, Modül 1 ve Modül 2'de alınan mimari kararları ve bunların nedenlerini
kaydeder. Kod bu kararlara göre yazılmıştır; karar değişirse bu dosya da
güncellenmelidir.

---

## 1. Katmanlar

```
┌──────────────────────────────────────────────────────────────────┐
│ RCAN Games Hub (Modül 3)                                         │
│   Qt/QML (Wayland client) — tek kullanıcı arayüzü                │
├──────────────────────────────────────────────────────────────────┤
│ Mağaza istemcileri ve oyunlar (Modül 4)                          │
│   Steam, Heroic (Epic/GOG), Chromium (xCloud)                    │
│   Wine / Proton-GE / DXVK / VKD3D-Proton / FAudio                │
├──────────────────────────────────────────────────────────────────┤
│ gamescope (mikro kompozitör, DRM/KMS)                            │
├──────────────────────────────────────────────────────────────────┤
│ greetd  +  rcan-session (oturum yöneticisi ve gözetmen)          │
│   oturum: gamer (UID 1000), şifresiz otomatik giriş              │
├──────────────────────────────────────────────────────────────────┤
│ systemd (PID 1) — servisler, logind, sandbox, sysctl, AppArmor    │
├──────────────────────────────────────────────────────────────────┤
│ Linux kernel (x86_64) — amdgpu / i915 / xe / nvidia, ALSA, USB HID│
└──────────────────────────────────────────────────────────────────┘
```

### Süreç zinciri (açılışta)

```
systemd (1)
└── greetd
    └── rcan-session            (kullanıcı: gamer, VT 1, logind oturumu)
        ├── pipewire / wireplumber  (systemd --user, pam_systemd açar)
        └── gamescope --backend drm -- <hub>
            └── rcan-hub        (Modül 3)
```

`rcan-session` bir gözetmendir: Hub çökerse geri çekilmeli olarak yeniden
başlatır; hızlı ardışık çökmelerde döngüyü keser ve tanı ekranına düşer.
greetd'in kendisi de `Restart=always` ile systemd tarafından korunur.

---

## 2. Neden bu bileşenler?

| Karar | Gerekçe |
|---|---|
| **Masaüstü ortamı yok** | İstenen ürün bir konsol. KDE/GNOME 800 MB–1.5 GB RAM ve onlarca servis getirir; hedef boşta 1.5–2.5 GB. DE yerine tek bir tam ekran istemci var. |
| **greetd** | Oturum yöneticisi olarak küçük, PAM tabanlı ve `default_session` ile şifresiz oturum açmaya izin verir. GDM/SDDM gibi bir greeter'ı zorunlu kılmaz. |
| **greeter yok** | Oyuncu kullanıcı adı/şifre ekranı görmemeli. `default_session` doğrudan `rcan-session`'ı `gamer` olarak başlatır. Bu, istenen "otomatik giriş"tir. |
| **gamescope** | Tam ekran, düşük gecikmeli, çözünürlük/VRR/HDR kontrollü tek kompozitör. SteamOS ile aynı yaklaşım; oyunlar Xwayland üzerinden izole bir masaüstünde çalışır. |
| **Kabuk değil, süpervizör betiği** | Oturum komutu bir shell değil, root'a ait 0755 bir betiktir; oyuncu onu değiştiremez. İçinde `sh -c` ile dışarıdan komut çalıştırma yolu yoktur. |
| **Bash oturum betiği (Python değil)** | Oturum katmanı sistem başlangıç yolunda çalışır: Python yorumlayıcısı ve site-packages bağımlılığı istemez, hata ayıklaması journal'da okunabilir. Hub'ın kendisi (Modül 3) performans için Qt/QML olacak; Python orada da kullanılmayacak. |
| **sysusers + firstboot** | Kullanıcı hesabı bildirimsel (`systemd-sysusers`), grup üyeliği ve ev dizini ise idempotent bir firstboot betiğinde. Böylece hem canlı ortamda hem kurulu sistemde aynı kod çalışır; `customize_airootfs.sh` (archiso'da deprecated) kullanılmaz. |
| **Squashfs + overlay (canlı)** | Kök salt okunur; yazmalar tmpfs upper'a gider. `cow_spacesize=8G` ile sınırlıdır, yeniden başlatmada temizlenir. |
| **Ayrı veri bölümleri** | `/home/gamer` ve `/var/lib/rcan` ayrı bölümlerde; sistem güncellemesi oyuncu verisine dokunmaz. `nofail` sayesinde bölüm yoksa makine yine açılır. |

---

## 3. Read-only root ve overlay

### Canlı ortam (bu depodaki ISO)

`mkinitcpio` içindeki `archiso` hook'u:

1. ISO'yu `archisosearchuuid` ile bulur,
2. `airootfs.sfs` squashfs imajını **salt okunur** bağlar,
3. üzerine tmpfs tabanlı bir overlay kurar (`cow_spacesize=8G`).

Sonuç: `/` yazılamaz, tüm geçici yazmalar RAM'de, yeniden başlatmada kaybolur.
`findmnt -no FSTYPE /` çıktısı `overlay` olur.

### Kurulu sistem (Modül 5)

Kurulu sistemde kök bölüm salt okunur bir alt birim (btrfs snapshot veya ext4
`ro`) olacak; `systemd.volatile=overlay` ile tmpfs upper kullanılacak. Kalıcı
veri `/home/gamer` ve `/var/lib/rcan` bölümlerinde duracak. Bu, Modül 5'in
kurulum betiğinin ve bootloader girdilerinin işidir; **henüz yazılmadı**.

### Neden önemli

- Oyuncu `/usr` veya `/etc` içine kalıcı yazamaz → kalıcı yerleşme (persistence)
  ve sistem bozulması engellenir.
- Güncelleme = yeni kök imajı + atomik geçiş; rollback = önceki imaj.
- Kök her açılışta bilinen durumdan başlar.

---

## 4. Güvenlik katmanları

gamescope **güvenlik sınırı değildir**: Wayland istemcilerini kompozit eder,
yetki kontrolü yapmaz. Güvenlik şu katmanlarda sağlanır:

1. **Hesap ve yetki**: `gamer` yönetici grubunda değil; `sudo` açıkça reddedilir
   (`!ALL`); polkit varsayılanı `NO`.
2. **Konsol**: getty'ler maskeli, `NAutoVTs=0`; Ctrl+Alt+F1 boş VT'ye gider,
   login prompt'una değil. SysRq kapalı.
3. **Dosya sistemi**: kök salt okunur; kritik dosyalar root'a ait ve grup/diğer
   yazmasına kapalı (`profiledef.sh` `file_permissions` ile sabitlenir).
4. **Uygulama**: AppArmor `rcan-hub` profili (gizli dosyalara ve `/root`'a
   erişim yok, `/usr` yazılamaz); `rcan-launch` allow-list'i yalnızca root'a ait,
   `/usr` altındaki dosyaları çalıştırır.
5. **Çekirdek**: `kptr_restrict=2`, `dmesg_restrict=1`, `yama.ptrace_scope=2`,
   `unprivileged_bpf_disabled=1`, symlink/fifo korumaları.
6. **Güncelleme**: (Modül 5) imzalı paketler, doğrulama, rollback.

### İndirilen oyunların çalıştırılabilirleri

Dosya uzantısına dayalı bir yasak **yoktur** ve olmayacaktır: Steam/Epic/GOG
oyunları kullanıcı ev dizinine `.exe`, `.AppImage`, ELF ikili dosyaları indirir.
Bunları engellemek mağazaları bozar. Bunun yerine izin politikası:

- çalıştırma **kaynağa** göre: yalnızca allow-list'teki mağaza istemcisi
  `rcan-launch` üzerinden başlar,
- mağaza istemcisinin indirdiği oyunlar kendi sandbox profili içinde çalışır
  (Modül 4 bubblewrap + AppArmor profilleri),
- oyuncunun kendi keyfi ikilisini doğrudan çalıştıracak bir yolu yoktur (terminal
  yok, dosya yöneticisi yok, `rcan-launch` allow-list dışını reddeder).

---

## 5. Bellek hedefi (1.5–2.5 GB boşta)

Referans donanım 32 GB. Hedef, kurulu servis sayısını düşük tutarak sağlanır:

| Bileşen | Yaklaşık RSS |
|---|---|
| systemd + journald (volatile, 64 MB cap) | 40–70 MB |
| greetd + rcan-session | < 10 MB |
| gamescope (1080p) | 150–300 MB |
| RCAN Games Hub (Qt/QML, Modül 3 hedefi) | 200–350 MB |
| PipeWire + WirePlumber | 30–50 MB |
| NetworkManager + resolved + timesyncd | 40–60 MB |
| bluetoothd (kontrolcü varsa) | 10–20 MB |
| AppArmor, polkit, udev | 20–30 MB |
| Kernel + page cache dışı | 300–500 MB |

Toplam beklenti ~1.0–1.4 GB; **ölçüm yapılmadı**. Doğrulama yöntemi
`docs/testing.md` test 17'de: `MemAvailable`, süreç RSS toplamı ve page cache
ayrı ayrı raporlanır; `MemFree` tek başına kullanılmaz.

Gereksiz hiçbir şey kurulmuyor: masaüstü ortamı, terminal emülatörü, editör,
derleyici, sshd, dosya paylaşımı, yazıcı servisi, avahi, ModemManager yok.

---

## 6. RCAN Games Hub ve ayrıcalıklı yardımcı (Modül 3)

Hub, gamescope içinde çalışan tek istemcidir ve **hiçbir ayrıcalık taşımaz**.
Üç ayrıcalıklı iş ayrı bir süreçtedir:

```
rcan-hub (gamer, Qt Quick)
  ├─ rcan-launch <id>          → mağaza/oyun (allow-list kapısı)
  ├─ D-Bus logind              → kapat / yeniden başlat / askıya al
  ├─ D-Bus NetworkManager      → durum, tarama, radyo aç-kapa (salt okuma ağırlıklı)
  └─ D-Bus rcan-helper (root)  → session.conf yazma, ağa katılma, oturum yenileme
```

Neden tek yardımcı: alternatif, Hub'ı root yapmak veya oyuncuya geniş polkit
yetkileri vermek olurdu. İkisi de kilitli konsol hedefiyle çelişir. Yardımcı
`ProtectSystem=strict`, boş `CapabilityBoundingSet` ve `@system-service` sistem
çağrısı filtresiyle çalışır; girdi olarak yalnızca önceden tanımlı değer
kümelerini ve doğrulanmış SSID/şifre dizgelerini kabul eder.

Girdi yolu: SDL3 gamepad olayları Qt tuş olayına çevrilir (`GamepadRouter`).
Bu, arayüzde tek bir gezinme modeli bırakır: oklar + Enter/Escape. Klavye ve
kontrolcü aynı kodu kullanır, iki ayrı odak sistemi yoktur.

Arayüz ölçekleme: `Theme.u = pencere yüksekliği / 1080`. DPI algılamaya
güvenilmez; 4K televizyon ve 1080p monitör aynı oranı görür.

## 7. Modül sınırları

| Modül | Bu depodaki karşılığı |
|---|---|
| 1 | `os/profile/` (profil, paketler, önyükleme) + `build-iso.sh` |
| 2 | `airootfs/etc/{greetd,pam.d,polkit-1,sudoers.d,sysctl.d,apparmor.d,systemd}` + `usr/local/bin/rcan-session` |
| 3 | `os/hub/` (Hub + helper kaynağı), `build-hub.sh`, `rcan-helper.service`, D-Bus politikası |
| 4 | mağaza başlatıcıları, Proton/DXVK katmanı, sandbox profilleri, kapsam resmi |
| 5 | kurulum, RCAN Update, rollback |

Modül 2, Modül 4'ün ihtiyaç duyacağı iki kancayı bilerek bırakır:
`rcan-launch` (tek çalıştırma API'si) ve `session.conf` (görüntü ayarları).
Modül 3 aynı API'yi kullanır: yeni mağaza eklemek `allowed-programs.conf`
satırı ve Hub'daki tek bir tanım kaydıdır.
