# Modül 4 — Mağazalar ve uyumluluk katmanı

Bu modül dört oyun kaynağını (Steam, Epic Games, GOG, Xbox Cloud Gaming) ve
bunların altındaki Wine/Proton katmanını tek bir kontrol noktasından yönetir.
Amaç "her şeyi kilitlemek" değil: mağazaların kendi indirdiği oyunlar
çalışmaya devam eder, ama oyuncu hesabı sistem dosyalarına ve rastgele ikili
dosyalara erişemez.

## Akış

```
Hub (gamer) -> rcan-launch <id> -> izin listesi -> mağaza istemcisi
                                                    |
                                    Steam / Heroic (Flatpak) / rcan-xcloud
                                                    |
                                              gamescope oturumu (Module 2)
```

Oyunlar ve mağazalar **oturumun gamescope'u içinde** açılır. İkinci bir
gamescope başlatılmaz: iç içe kompozitör, yırtılma ve odak sorunları üretir.
Steam Big Picture `steam -bigpicture` ile aynı oturumda açılır.

## Platform sırası

Sıra sabittir ve `HubController::descriptors()` içinde tanımlıdır:

| # | Platform | id (allow-list) | Çalıştırılan |
|---|---|---|---|
| 1 | Steam | `steam` | `/usr/bin/steam` |
| 2 | Epic Games | `heroic` | `/usr/local/bin/heroic` (Flatpak sarmalayıcı) |
| 3 | GOG | `heroic` | `/usr/local/bin/heroic` |
| 4 | Xbox Cloud | `chromium-xcloud` | `/usr/local/bin/rcan-xcloud` |

Carousel (Platformlar ekranı) yatay kaydırır, `SnapOneItem` ile tek kart
hizalar, ilk kartta sola, son kartta sağa hareketi reddeder. Döngü yoktur.
Seçili kart 3 px kırmızı RCAN çerçevesi ve tam ölçek ile gösterilir; diğerleri
%94 ölçek ve %55 saydamlıkta kalır. Geçiş 180 ms `OutCubic` eğrisidir.

Platform adları gerçektir. Logo dosyası ISO'ya **konmadı** (marka dosyaları
lisans gerektirir); `Image` bileşeni `/usr/local/share/rcan/logos/<dosya>`
varsa onu yükler, yoksa iki harfli monogram gösterilir. Yeni bir logo
eklemek için dosyayı o dizine koymak yeterlidir.

## Steam

- `steam` resmi Arch paketidir (`extra`), 32-bit kütüphanelerle gelir.
- Kütüphane Hub'a `appmanifest_*.acf` dosyalarından okunur (`HubController::
  loadSteamLibrary`). Steam açıkken 60 saniyede bir yenilenir.
- Oyun başlatma: `rcan-launch steam -applaunch <appid>`; allow-list kapısı
  devrede kalır.
- Proton: Steam'in kendi Proton çalışma zamanı kullanılır. Ek Proton-GE
  sürümleri `rcan-compat proton-install <tag>` ile oyuncunun kendi dizinine
  kurulur ve Steam'e "compatibility tool" olarak eklenebilir.

## Epic Games ve GOG (Heroic)

Epic'in Linux istemcisi yoktur. Heroic Games Launcher resmi Arch deposunda da
yoktur (AUR). Bu yüzden:

- ISO'ya `flatpak` + `xdg-desktop-portal` konur.
- `/usr/local/bin/heroic` (root, 0755) allow-list hedefidir; Flatpak uygulamasını
  başlatır ve kurulu değilse Türkçe bir yönlendirme basar.
- Kurulum: Hub > Uyumluluk > **Heroic kur**, ya da
  `rcan-compat store-install heroic`. Flathub deposu GPG anahtarıyla eklenir,
  uygulama oyuncunun kendi home'una kurulur (root gerekmez).
- Heroic kendi Wine/Proton yönetimini yapar; Epic ve GOG kütüphaneleri,
  indirme ve güncelleme Heroic içinde çalışır.

Flatpak kendi bubblewrap sandbox'ını kullanır. Bu yüzden `rcan-sandbox` Heroic
üzerine **katmanlanmaz** (iç içe kullanıcı ad alanları Proton yolunu bozar).

## Xbox Cloud Gaming

Microsoft'un Xbox uygulaması Windows/UWP içindir; Linux'ta yerel çalıştırma
yolu yoktur. Desteklenen yol tarayıcı istemcisidir:

- `rcan-xcloud`: Chromium'u kiosk modunda `https://www.xbox.com/play` ile açar.
- Ayrı profil dizini (`$XDG_DATA_HOME/rcan/xcloud-profile`): çerezler ve oturum
  Hub'dan ayrıdır, kalıcıdır.
- `rcan-sandbox --profile xcloud`: /usr, /etc, /opt salt okunur; home'un
  tamamı görünmez; yalnız kendi profil dizini yazılabilir.
- Gamepad, tarayıcının Gamepad API'si ile çalışır; ek klavye gerekmez. İlk
  girişte Microsoft hesabı için klavye gerekebilir.
- **Bildirim:** Game Pass Ultimate aboneliği ve desteklenen bir bölge gerekir.
  Desteklenmeyen bölgede Microsoft "not available" sayfası gösterir; bu
  yazılımla değiştirilemez. Bu not Hub kartında da yazar.

## Wine / Proton altyapısı

Prefix'ler oyuncunun kendi verisindedir:

```
$XDG_DATA_HOME/rcan/
├── prefixes/<ad>/prefix/        WINEPREFIX
├── prefixes/<ad>/prefix.conf    engine, version, created, args
├── prefixes/<ad>/backup.tar.zst son yedek
├── proton-ge/<tag>/             kullanıcı Proton-GE
└── games/<ad>.conf              oyun başına parametreler
```

| İşlem | Komut |
|---|---|
| Listele | `rcan-compat list` / `rcan-compat list --json` |
| Sürümler | `rcan-compat versions` |
| Durum kontrolü | `rcan-compat check` |
| Oluştur | `rcan-compat create <ad> wine system` veya `... proton <tag>` |
| Sil | `rcan-compat remove <ad> --yes` |
| Yedekle / geri yükle | `rcan-compat backup <ad>` / `rcan-compat restore <ad> --yes` |
| Parametreler | `rcan-compat args <ad> -windowed -novid` |
| Çalıştır | `rcan-compat run <ad> oyun.exe` |
| Proton-GE kur | `rcan-compat proton-install <tag>` |

Kurallar:

- Prefix adı `^[a-z0-9][a-z0-9_-]{0,31}$`. `..` geçersizdir; ad yol kaçışı
  üretemez.
- `remove` ve `restore` `--yes` olmadan çalışmaz.
- Her prefix ayrıdır; bir oyunun bozduğu prefix diğerlerini etkilemez.
- Wine 32-bit ve 64-bit çalışır (`wine`, `lib32-*` Vulkan/GL paketleri).

### Proton-GE ve doğrulama

`rcan-compat proton-install <tag>`:

1. `/usr/local/share/rcan/compat-components.conf` içinde sabitlenmiş sha512
   arar.
2. Yoksa sürümün kendi `<tag>.tar.gz.sha512sum` dosyasını indirir ve indirileni
   buna göre doğrular.
3. Hiçbiri yoksa `--allow-unpinned` olmadan kurulumu reddeder.

Bu build'de **hiçbir tag sabitlenmedi**: gerçek donanımda doğrulanmamış bir
checksum yazmak, kurulumu kıracak bir tahmin olurdu.

### DXVK / VKD3D-Proton

Proton-GE, DXVK ve VKD3D-Proton'u kendi içinde taşır. `rcan-compat versions`
gerçek dosyaları arar (`files/lib64/wine/dxvk/d3d11.dll`,
`files/lib64/wine/vkd3d-proton/d3d12.dll`) ve bulduğunu yazar; olmayanı
"not installed" olarak bildirir. Tahmini sürüm numarası üretilmez.

## Güvenli çalıştırma

Katmanlar ayrıdır, birbirine karıştırılmaz:

| Katman | Ne yapar | Nerede |
|---|---|---|
| İzin listesi | Yalnız listelenen root-sahipli ikililer başlar | `/usr/local/share/rcan/allowed-programs.conf`, `rcan-launch` |
| Sandbox | Dosya görünürlüğünü daraltır (xcloud, isteğe bağlı mağaza/oyun) | `rcan-sandbox` (bubblewrap) |
| Prefix | Windows oyunu kendi dizininde çalışır | `rcan-compat` |
| Flatpak | Heroic kendi sandbox'ında çalışır | Flathub manifest |

Önemli: dosya adına/uzantısına bakan bir yasak **yoktur**. Böyle bir kural
Steam, Heroic ve Proton'un indirdiği her oyunu kırardı. `rcan-launch` yalnız
başlatılan istemciyi doğrular; oyun dosyalarını istemci başlatır.

## Hub ekranları

| Ekran | İçerik |
|---|---|
| Platformlar | 4 kartlık yatay carousel, sabit sıra, döngüsüz |
| Uyumluluk | Bileşen durumu (Wine, Proton-GE, DXVK, VKD3D, Steam, Heroic), prefix listesi, prefix oluşturma, yedek/geri yükleme/silme/parametre, Heroic ve Proton-GE kurulumu |

`CompatController` (C++) yalnız `rcan-compat`'ı çağırır ve JSON çıktısını
okur; kendi başına hiçbir sistem bilgisi uydurmaz.
