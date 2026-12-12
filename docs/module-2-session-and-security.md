# MODÜL 2 — Kilitli açılış, oturum ve güvenlik

**Durum:** uygulama ve entegrasyon çalışmaları sürüyor. Donanımda açılış,
grafik oturumu, kontrolcü ve kurtarma akışı henüz doğrulanmadı.

---

## 1. Tehdit modeli

Korunulan varlıklar ve varsayılan saldırgan: **oyuncu hesabı `gamer`'dır**.
Tehditler:

| Tehdit | Karşı önlem |
|---|---|
| Oyuncunun root olması | `gamer` wheel/sudo/root gruplarında değil; `sudoers.d/90-rcan-lock` `!ALL`; polkit varsayılan `NO`; `su` için root şifresi gerekir ve root kilitli |
| Oyuncunun paket kurması | pacman root ister; polkit `org.pacman`/`org.freedesktop.packagekit` eylemleri `NO`; terminal yok |
| Konsol kaçışı (Ctrl+Alt+F2) | `getty@tty1..6` ve `console-getty` maskeli, `NAutoVTs=0`, `ReserveVT=0`, `ReserveVT` boş |
| Kalıcı yerleşme | Kök salt okunur (squashfs + overlay); `/usr` yazılamaz |
| Keyfi ikili çalıştırma | Terminal/dosya yöneticisi yok; `rcan-launch` allow-list dışını reddeder; Hub AppArmor altında |
| Kritik dosya değişimi | `file_permissions` ile root:root sabit modlar; AppArmor `deny` kuralları |
| Kernel bilgisi sızdırma | `kptr_restrict=2`, `dmesg_restrict=1`, SysRq kapalı |
| Debug ile yetki yükseltme | `yama.ptrace_scope=2` (yalnız alt süreçler) |

**Kapsam dışı (kabul edilen):** fiziksel erişimi olan saldırgan (disk sökme,
Secure Boot kapatma). Bu, Modül 5'te disk şifreleme ve imzalı önyükleme ile
ele alınacak.

---

## 2. Açılış zinciri

```
systemd (PID 1)
  ├─ rcan-firstboot.service      hesap/grup/ev dizini/root kilidi (idempotent)
  ├─ apparmor.service            profilleri yükler
  ├─ rcan-security-check.service değişmezleri denetler, /run/rcan/security.state
  ├─ NetworkManager / bluetooth / timesyncd / systemd-resolved
  └─ greetd.service              (multi-user.target.wants/greetd.service)
        └─ rcan-session (user=gamer, VT 1)
              └─ gamescope --backend drm -- <hub>
```

`greetd.service.d/10-rcan.conf` şunları ekler:

```ini
ConditionKernelCommandLine=!rcan.recovery=1
ConditionKernelCommandLine=!rcan.dev.console=1
ConditionKernelCommandLine=!rcan.install=1
ConditionKernelCommandLine=!rcan.safe=1
Conflicts=rcan-recovery-getty.service rcan-dev-console.service rcan-install-console.service rcan-safe-getty.service
After=rcan-firstboot.service rcan-security-check.service
StartLimitIntervalSec=120
StartLimitBurst=10
```

Bu modlar birbirini dışlar: normal oyun oturumu, kurtarma konsolu, geliştirici
konsolu, kurulum konsolu ve Safe Mode bakım konsolu. UEFI kurulumunda Safe Mode
`rcan.safe=1` ile seçilir; canlı medyada boş root parolası ilk açılışta kilitlendiği
için bu açık seçim tty1'de yerel root bakım konsolunu otomatik açar. Bu, normal
açılışta etkin değildir ve fiziksel erişimi olan kişiye karşı güvenlik sınırı
olarak değerlendirilmemelidir.

---

## 3. Kullanıcı modeli

| Hesap | Amaç | Özellik |
|---|---|---|
| `gamer` | Tek oyuncu hesabı | UID 1000, `/bin/bash` (oturum betiği için), şifresi kilitli, gruplar: `video render input audio` |
| `root` | Bakım | Varsayılan kilitli (`!`); normal kurtarma girişinde parola gerekir. Açıkça seçilen Safe Mode ve geliştirici/kurulum canlı medya modları yerel root konsolu açar. |

`gamer` **şifre girmez**: greetd `default_session` doğrudan onun adına oturum
açar. `/etc/pam.d/greetd` bu yüzden `pam_permit` kullanır — ancak bu yalnızca
sabit `gamer` hesabı için geçerlidir ve **greeter yoktur**. Bir greeter eklenirse
bu dosya gerçek bir kimlik doğrulama yığınıyla değiştirilmelidir;
`rcan-security-check.sh` içindeki `no_greeter` kontrolü bunu denetler.

`pam_systemd.so` oturumu logind'e kaydeder: DRM/audio/kontrolcü cihaz ACL'leri
ve `user@1000.service` (PipeWire için) bundan gelir.

---

## 4. Oturum gözetmeni (`rcan-session`)

- Root olarak çalışmayı **reddeder** (`EUID == 0` ise ölür).
- `XDG_RUNTIME_DIR`, `XDG_SESSION_TYPE=wayland`, `HOME`, `PATH` ayarlar; dışarıdan
  gelen `DISPLAY`'i temizler (aksi hâlde gamescope nested moda düşer).
- PipeWire/WirePlumber'ı `systemctl --user` ile başlatır; user manager yoksa
  süreçleri doğrudan başlatır (ses her koşulda çalışsın).
- gamescope argümanlarını **kurulu ikilinin `--help` çıktısından** üretir
  (`rcan_gs_supports`), olmayan seçenek eklemez.
- Hub'ı çalıştırır; çıkış kodunu ve süresini ölçer.

### Çökme döngüsü koruması

```
quick failure  = çıkış süresi < RCAN_QUICK_EXIT_SECONDS (15 s)
failures >= RCAN_MAX_FAILURES (5)  ->  tanı ekranı (--crash-loop), sayaç sıfırlanır
backoff        = 2,4,8,16,30 s (RCAN_BACKOFF_MAX ile sınırlı)
```

Sayaç `/run/rcan/session/last-exit` dosyasına yazılır (teşhis için okunur).
Temiz çıkış (`rc=0`) oturumu bitirir; greetd'i systemd yeniden başlatır.

### Hub yokken

`/usr/local/bin/rcan-hub` yoksa `rcan-status-screen --missing-hub` çalışır. Bu
**tanı ekranıdır, Hub değildir**: sürüm, kök dosya sistemi durumu, RAM, GPU,
gamescope sürümü, kontrolcü sayısı, ses/ağ durumu, son journal hataları ve
[R]etry / [L]og / [P]ower off / [B]reboot tuşları. Modül 3 bu ekranın yerine
grafik Hub'ı koyar. Sahte buton üretilmedi: bu ekranda gördüğünüz her satır
`/proc`, `/sys`, `findmnt`, `journalctl` veya `lspci` çıktısıdır.

---

## 5. Gamescope yapılandırması

`/etc/rcan/session.conf` (root:root 0644) + `/usr/local/lib/rcan/gamescope.sh`.

| Ayar | Davranış |
|---|---|
| `RCAN_GAMESCOPE_BACKEND=auto` | VT'de `drm`, `WAYLAND_DISPLAY` varsa `wayland`; `--backend` desteklenmiyorsa uyarı ve varsayılan |
| `RCAN_DISPLAY_WIDTH/HEIGHT=0` | gamescope ekranın tercih ettiği modu seçer (TV için doğru davranış) |
| `RCAN_REFRESH_RATE=0` | Embedded modda yenileme hızı ekran modundan gelir; `-r` kullanılmaz çünkü embedded modda `-r` **FPS sınırı** anlamına gelir |
| `RCAN_ADAPTIVE_SYNC=auto` | `--adaptive-sync` varsa eklenir (VRR donanımda etkinleşir) |
| `RCAN_HDR=auto` | Kapalı; `on` yapılırsa ve `--hdr-enabled` varsa eklenir |
| `RCAN_SCALER=fsr` | `--filter fsr` (varsa); `integer/stretch` için `--scaler` |

Her seçenek `gamescope --help` içinde aranır; bulunmayan seçenek **eklenmez**,
journal'a uyarı yazılır. 1080p/1440p/4K ve 60–240 Hz hedefleri bu yüzden sürüm
bağımsız çalışır.

---

## 6. Read-only root / overlay

Canlı ortamda `archiso` hook'u squashfs'i salt okunur bağlar ve üzerine tmpfs
overlay kurar (`cow_spacesize=8G`). `/` üzerinde yazma denemesi `EROFS` alır.

Kalıcı veri ayrı bölümlerde (`/etc/fstab`):

```
LABEL=RCAN_HOME   /home/gamer    ext4  nofail,...,x-systemd.device-timeout=5s
LABEL=RCAN_STATE  /var/lib/rcan  ext4  nofail,...,x-systemd.device-timeout=5s
```

Bölüm yoksa makine yine açılır; `rcan-firstboot` "EPHEMERAL HOME" uyarısı yazar
ve durum ekranı bunu gösterir.

**Kurulu sistem için** atomik güncelleme + rollback tasarımı Modül 5'e aittir:
kök imajı salt okunur, güncelleme yeni imaj + bootloader geçişi, geri dönüş
önceki imaj. Bu depoda o kod yok.

---

## 7. AppArmor

Kernel parametreleri: `apparmor=1 security=apparmor lsm=landlock,lockdown,yama,integrity,apparmor,bpf`
(Arch çekirdeği AppArmor'ı `CONFIG_LSM` içinde taşımaz; bu parametreler zorunlu).

Profil: `/etc/apparmor.d/rcan-hub`

- **İzin verilen**: kendi ikilisi, `/usr` kaynakları (okuma), `/dev/dri`, `/dev/input`,
  `$HOME` (yazma), `/run/rcan`, `/tmp`, ağ.
- **Yasak**: `/etc/shadow`, `/etc/sudoers*`, `/etc/ssh`, `/root`, `/boot` yazma,
  `/usr` yazma, `/var/lib/rcan/updates`, `ptrace`, `mount`, `/sys/kernel/security`.
- Hub yalnızca `rcan-launch`'ı `ux` (unconfined) olarak çalıştırabilir; mağaza
  istemcileri Modül 4'te kendi profilleriyle çalışacak.

`rcan-security-check.sh`, AppArmor'ın gerçekten etkin olduğunu
(`/sys/module/apparmor/parameters/enabled == Y`) ve `rcan-hub` profilinin
yüklendiğini (`/sys/kernel/security/apparmor/profiles`) denetler.

---

## 8. polkit ve sudo

`/etc/polkit-1/rules.d/50-rcan-lockdown.rules`:

- `gamer` için: yalnızca `login1` güç eylemleri (`power-off`, `reboot`, `suspend`)
  `YES`; diğer her şey `NO`.
- `wheel` için: `AUTH_ADMIN_KEEP` (bakım hesapları normal akışta kalır).

`/etc/sudoers.d/90-rcan-lock`: `gamer ALL=(ALL) !ALL`.
`Defaults:gamer !authenticate` **bilerek yoktur**: ileride eklenecek bir izin
kuralı şifresiz root'a dönüşmesin.

---

## 9. systemd birimleri

| Birim | Görev |
|---|---|
| `rcan-firstboot.service` | `systemd-sysusers` sonrası grup/ev dizini/root kilidi; her açılışta idempotent |
| `rcan-security-check.service` | Değişmezleri denetler, `/run/rcan/security.state` yazar; **başarısız olsa da boot'u durdurmaz** |
| `greetd.service.d/10-rcan.conf` | Mod kapıları, başlatma sırası, rate limit |
| `rcan-recovery-getty.service` | `rcan.recovery=1` iken tty1'de root login (root parolası gerekir) |
| `rcan-safe-getty.service` | `rcan.safe=1` iken tty1'de yerel root bakım konsolu (açık Safe Mode seçimi) |
| `rcan-dev-console.service` | `rcan.dev.console=1` iken tty1'de şifresiz root shell (yalnız canlı medya) |
| `rcan-install-console.service` | `rcan.install=1` iken canlı medyada kurulum konsolu |
| Maskeler | `getty@tty1..6`, `console-getty` → `/dev/null` |
| User birimleri | `pipewire.socket`, `pipewire-pulse.socket`, `wireplumber.service` |

---

## 10. Test komutları ve beklenen sonuçlar

ISO açıldıktan sonra (geliştirici konsolu: `rcan.dev.console=1` girdisi):

```bash
# 2.1 otomatik giriş / masaüstü yok
systemctl status greetd --no-pager          # active (running)
ps -o user,comm -p "$(pgrep -x rcan-session)"   # user=gamer
systemctl is-active gdm sddm lightdm 2>/dev/null || echo "no display manager greeter"

# 2.2 oturum zinciri
pgrep -a gamescope                          # gamer kullanıcısı
loginctl list-sessions                      # gamer, seat0, tty1

# 2.3 root yok
sudo -l -U gamer                            # "User gamer is not allowed to run sudo"
id -nG gamer                                # wheel/sudo/root içermez
su - gamer -c 'sudo -n true'                # başarısız

# 2.4 konsol maskeli
systemctl status getty@tty2                 # masked
cat /proc/sys/kernel/sysrq                  # 0

# 2.5 kök dosya sistemi
findmnt -no FSTYPE,OPTIONS /                # overlay ... veya ro
touch /usr/local/test 2>&1                  # Read-only file system

# 2.6 AppArmor
cat /sys/module/apparmor/parameters/enabled # Y
grep rcan-hub /sys/kernel/security/apparmor/profiles

# 2.7 değişmezler
rcan-maintenance security                   # tüm kontroller PASS

# 2.8 Hub çökme kurtarma (Modül 3 sonrası)
pkill -x rcan-hub; sleep 5; pgrep -x rcan-hub   # yeni pid
# hızlı ardışık 5 çökme -> tanı ekranı, sonsuz döngü yok

# 2.9 launcher politikası
rcan-launch --list
rcan-launch --check steam                   # ok: /usr/bin/steam
rcan-launch --check evil                    # hata: allow-list dışı
```

Beklenen çıktılar `docs/testing.md` test matrisinde ayrıntılıdır.

---

## 11. Bilinen sınırlamalar

1. **Donanımda test edilmedi.** Bu belgedeki tüm komutlar yazıldı; hiçbiri
   gerçek makinede çalıştırılmadı.
2. **Hub yok** — oturum tanı ekranına düşer (Modül 3).
3. **`pam_permit`** yalnızca greeter olmadığı için güvenlidir; greeter eklenirse
   değiştirilmelidir (kontrol otomatik).
4. **Kurulu sistemde read-only kök** henüz uygulanmadı (Modül 5); canlı ortamda
   overlay çalışır.
5. **AppArmor profili** yalnızca `rcan-hub` içindir; mağaza/oyun profilleri
   Modül 4'te.
6. **`rcan-launch`** mağaza istemcisini sandbox'a almaz; bubblewrap profilleri
   Modül 4'te gelecek.
7. **VRR/HDR** yalnızca destekleyen gamescope sürümünde ve donanımda etkinleşir;
   doğrulanmadı.

---

## 12. Sonraki modüle geçiş

Modül 3 (`rcan-hub`) şu sözleşmeleri devralır:

- `/usr/local/bin/rcan-hub` — gamescope içinde çalışan tek istemci.
- `/etc/rcan/session.conf` — görüntü ayarları (root'a ait; Hub yazmaz, ayrıcalıklı
  yardımcı üzerinden değiştirir).
- `rcan-launch <id>` — mağaza/oyun başlatmanın tek yolu.
- `/run/rcan/security.state` — güvenlik durumunu göstermek için.
- D-Bus: `org.freedesktop.login1` (güç), `org.freedesktop.NetworkManager` (ağ).
