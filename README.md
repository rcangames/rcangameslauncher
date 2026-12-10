# RCAN Games OS

**RCAN Games OS**, RCAN Games tarafından geliştirilen, bilgisayar oyunlarını tek bir konsol benzeri arayüzden başlatmayı ve yönetmeyi amaçlayan Linux tabanlı bir oyun işletim sistemi projesidir.

Projenin odağı; geleneksel masaüstü deneyimini öne çıkarmak yerine, bilgisayar açıldığında doğrudan oyun merkezine ulaşılabilen, gamepad ile kullanılabilen, sade ve kontrollü bir arayüz sunmaktır.

> **RCAN Games OS — Bilgisayarını oyun sistemine dönüştür.**

---

## RCAN Games OS nedir?

RCAN Games OS, Arch Linux tabanlı ve x86_64 bilgisayarlar için tasarlanan özel amaçlı bir işletim sistemi projesidir. Sistem arayüzünün merkezinde **RCAN Games Hub** bulunur. Hub; oyun platformlarına, oyun kütüphanesine, sistem ayarlarına ve uyumluluk araçlarına tek bir tam ekran arayüz üzerinden erişim sağlamayı hedefler.

Klasik masaüstü ortamı yerine konsol benzeri bir kullanım akışı benimsenir:

```text
Bilgisayarın açılması
        ↓
Linux ve sistem servisleri
        ↓
Otomatik kullanıcı oturumu
        ↓
Gamescope oturumu
        ↓
RCAN Games Hub
        ↓
Oyun ve sistem araçları
```

RCAN Games OS, Linux dağıtımının üzerine eklenmiş sıradan bir tema veya yalnızca bir oyun başlatıcısı değildir. Önyükleme akışı, oturum yönetimi, güvenlik politikaları, oyun arayüzü ve sistem araçları birlikte tasarlanan bir işletim sistemi bütünüdür.

## Tasarım yaklaşımı

- **Konsol odaklı deneyim:** Bilgisayar açıldığında doğrudan oyun arayüzüne ulaşmayı hedefler.
- **Gamepad öncelikli kullanım:** Arayüz, kol ile gezinme ve seçim yapılabilecek şekilde tasarlanır.
- **Tek merkez:** Oyun platformları, kütüphane, uyumluluk ve sistem kontrolleri RCAN Games Hub altında toplanır.
- **Sade arayüz:** Gereksiz masaüstü öğeleri yerine oyun deneyimine odaklanır.
- **Kontrollü yetkilendirme:** Günlük kullanıcı oturumu ile yönetici yetkileri birbirinden ayrılır; ayrıcalıklı işlemler sınırlandırılmış sistem servisleri üzerinden yürütülür.
- **Linux oyun ekosistemi:** Wine/Proton tabanlı uyumluluk araçları ve desteklenen oyun platformlarıyla çalışabilecek bir yapı hedeflenir.
- **Modüler mimari:** Sistem bileşenleri ayrı kaynak ve yapılandırma alanlarında geliştirilir.

## RCAN Games Hub

**RCAN Games Hub**, işletim sisteminin ana kullanıcı arayüzüdür. Qt 6 ve QML tabanlı, tam ekran ve gamepad odaklı bir arayüz olarak geliştirilir.

Hub'ın tasarlanan ana alanları:

| Alan | Amaç |
|---|---|
| **Platformlar** | Steam, Epic Games, GOG ve Xbox Cloud Gaming gibi oyun hizmetlerine erişim noktaları |
| **Oyun kütüphanesi** | Desteklenen kaynaklardan oyunları tek yerde görüntüleme |
| **Uyumluluk** | Wine/Proton ortamları ve uyumluluk araçlarını yönetme |
| **Performans** | Sistem kaynakları ve donanım bilgilerini görüntüleme |
| **Ağ** | Ağ bağlantısı ve Wi-Fi işlemlerine erişim |
| **Ayarlar** | Görüntü, oturum ve sistem tercihlerini yönetme |
| **Güç** | Kapatma, yeniden başlatma ve desteklenen güç işlemlerini gerçekleştirme |

Platformların ve oyunların kullanılabilirliği; ilgili hizmetin Linux desteğine, hesap gereksinimlerine, bölgeye, donanıma ve kurulu bileşenlere bağlıdır. Bir platformun arayüzde yer alması, o platformdaki her oyunun çalışacağı anlamına gelmez.

## Sistem mimarisi

RCAN Games OS, Arch Linux ve Archiso altyapısını temel alır. Sistem bileşenleri genel olarak şu sorumluluklara ayrılır:

- **Temel sistem:** Linux çekirdeği, sistem servisleri ve önyükleme yapılandırması.
- **Oturum katmanı:** Otomatik oturum açma ve Gamescope üzerinden Hub arayüzünü başlatma.
- **RCAN Games Hub:** Kullanıcı arayüzü ve oyun yönetim ekranları.
- **Sistem yardımcısı:** Gerektiğinde yönetici yetkisi isteyen işlemleri dar kapsamlı ve doğrulamalı servisler üzerinden yürütme.
- **Uyumluluk katmanı:** Wine/Proton ve ilgili araçlarla oyun çalıştırma ortamlarını yönetmeye yönelik bileşenler.
- **Kurulum ve kurtarma araçları:** Desteklenen kurulum, sistem bakımı ve kurtarma iş akışları.

Ayrıntılı teknik açıklama için [Sistem Mimarisi](docs/architecture.md) belgesine bakın.

## Hedef platform

- **Mimari:** x86_64 (64-bit PC)
- **Temel dağıtım:** Arch Linux
- **Sistem imajı altyapısı:** Archiso
- **Grafik oturumu:** Gamescope
- **Kullanıcı arayüzü:** Qt 6 / QML
- **Girdi yaklaşımı:** Gamepad öncelikli; klavye ve fare desteği donanım ve uygulama akışına bağlıdır.

Gerçek oyun performansı ve donanım uyumluluğu; işlemci, ekran kartı, sürücüler, bellek, depolama ve kullanılan oyuna göre değişir. RCAN Games OS belirli bir FPS, her oyunda uyumluluk veya tüm donanımlarda sorunsuz çalışma garantisi vermez.

## RCAN Games hakkında

**RCAN Games**, bu projenin geliştirici markası ve proje sahibidir. RCAN Games OS; RCAN Games markası altında tasarlanan işletim sistemi ve yazılım çalışmalarından biridir.

Projenin amacı, PC oyun deneyimini konsol benzeri bir kullanım akışına taşıyan kendi yazılım ekosistemini geliştirmektir. RCAN Games OS'nin adı, arayüzü, özgün tasarım öğeleri, proje kimliği ve RCAN Games'e ait özgün içerikleri bu marka ve proje kapsamında değerlendirilir.

## Marka, telif ve fikrî mülkiyet

© 2026 **RCAN Games**. Aksi açıkça belirtilmedikçe tüm hakları saklıdır.

- **RCAN Games**, **RCAN Games OS**, **RCAN Games Hub** adları, proje kimliği, özgün logolar, grafikler, arayüz tasarımları, metinler ve RCAN Games tarafından oluşturulan diğer özgün materyaller RCAN Games'e aittir.
- Bu adların veya görsel kimliğin kullanılması; RCAN Games'in yazılı izni olmadan sponsorluk, ortaklık, resmî temsil veya onay izlenimi oluşturmak için kullanılamaz.
- GitHub deposunun herkese açık olması, kaynak kodu, marka öğeleri veya diğer materyaller üzerinde otomatik olarak yeniden kullanım, dağıtım, değiştirme ya da ticari kullanım izni verildiği anlamına gelmez.
- Üçüncü taraf yazılımlar, kütüphaneler, hizmetler, adlar ve logolar kendi hak sahiplerine aittir. Steam ve Valve, Epic Games, GOG, Xbox ve Microsoft adları ile ilgili işaretler ilgili hak sahiplerinin ticari markalarıdır. Bu adların kullanımı yalnızca uyumluluk veya hizmet tanımlaması amacı taşır; ilgili şirketlerle bir ortaklık veya onay ilişkisi olduğu anlamına gelmez.
- Üçüncü taraf bileşenlerin lisansları kendi dağıtım ve kullanım koşullarına tabidir. Bu proje, söz konusu bileşenlerin haklarını RCAN Games'e devretmez.

### Kaynak kodu lisansı

Bu depoda şu anda RCAN Games tarafından verilmiş bir açık kaynak lisans dosyası bulunmamaktadır. Bu nedenle proje için **MIT, GPL, Apache-2.0 veya başka bir açık kaynak lisansı verildiği varsayılmamalıdır**.

Açıkça farklı bir lisans bildirimi eklenmediği sürece, RCAN Games'e ait özgün kaynak kodu ve materyaller için tüm haklar saklıdır. Depoyu görüntüleyebilmek veya GitHub üzerinden çatallayabilmek, bu içerikleri yayımlama, yeniden dağıtma, değiştirme ya da ticari bir üründe kullanma izni vermez. İzin veya lisans talepleri için RCAN Games ile iletişime geçilmelidir.

Bu açıklama üçüncü taraf bileşenlerin kendi lisanslarını değiştirmez ve onlar üzerinde RCAN Games'e ait olmayan haklar oluşturmaz.

## Üçüncü taraf teknolojiler

RCAN Games OS, açık kaynaklı ve üçüncü taraf teknolojilerden yararlanır. Bunlar arasında Linux, Arch Linux/Archiso, systemd, Gamescope, Qt, SDL, Wine ve Proton ekosistemi ile kullanılan diğer araçlar bulunabilir.

Bu projelerin adları ve ticari markaları kendi sahiplerine aittir. Her bileşen, kendi lisansı ve kullanım koşulları kapsamında değerlendirilmelidir. Dağıtım paketleri ve bileşenlerin lisans bilgileri, ilgili upstream projelerden ve paket metadata kayıtlarından kontrol edilmelidir.

## Dokümantasyon

Teknik ve geliştirici odaklı bilgiler README'nin amacı dışında ayrı belgelerde tutulur:

- [Sistem mimarisi](docs/architecture.md)
- [Test ve doğrulama notları](docs/testing.md)
- [Kaynak kodu ve proje yapısı](os/)
- [RCAN Games Hub kaynakları](os/hub/)

README, ürünün kimliğini ve RCAN Games'e ait hakları tanıtmak için hazırlanmıştır. Ayrıntılı geliştirme notları, test sonuçları ve aşama kayıtları teknik dokümantasyon içinde tutulur.

---

**RCAN Games OS**  
*RCAN Games tarafından geliştirilir.*

© 2026 RCAN Games. All rights reserved.
