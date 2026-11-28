# Konsol

CarPlay için navigasyon + YouTube/tarayıcı uygulaması (kişisel kullanım, dahili TestFlight).

## Ne yapıyor

**İlk açılış:** konum izni → **Google ile bağlan** (YouTube oturumu; abonelikler, geçmiş, listeler araçta) → varsayılan navigasyon uygulaması (Konsol, Google Maps, Apple Haritalar, Waze, Yandex ya da her seferinde sor). Sonradan telefondaki ⚙︎ Ayarlar'dan değiştirilebilir.

**Araç ekranı (dokunmatik):**
- Üst çubuk: **YouTube/Harita** geçişi, **Ara** (YouTube) / **Nereye?** (hedef), **Kaydır** (oklarla harita ya da sayfa kaydırma)
- YouTube'a geçince yerel liste açılır: **Abonelikler, Geçmiş, Ana sayfa** ve sayfadaki videolar (küçük resimli). Dokununca video **tam ekran** başlar.
- Tam ekranda çubuklar birkaç saniyede kendiliğinden gizlenir; ekrana dokununca geri gelir. Video yerel yakınlaştırmayla ekrana sığdırılır.
- Sağdaki butonlar: tam ekran/küçült, YouTube listesi, oynat/durdur; haritada yakınlaştır/uzaklaştır/konum.
- Kaldığın yerden devam: son açık YouTube sayfası hatırlanır.

- **Araç ekranı:** Apple Maps tabanlı harita, arama, 3 rotaya kadar seçenek, Türkçe sesli adım adım yönlendirme ve rotadan çıkınca yeniden hesaplama.
- **YouTube ve tarayıcı:** Araç ekranında tam ekran çalışır, yalnızca park halinde açılır.
  - Araç en az 10 sn durmuş olmalı ve "Park halindeyim" onayı verilmeli (araç ekranındaki ya da telefondaki buton).
  - Hız ~5 km/s'yi geçtiği an görüntü kapanır, harita gelir, **ses kesintisiz devam eder**. Tekrar durunca yeniden onay gerekir.
  - Emin olunamayan her durumda (GPS yok veya zayıf, izin yok, veri eski) araç hareket halinde sayılır.
- **Harita uygulaması seçimi:** Telefonda bir yer seçince sorar: Konsol (araç ekranı), Apple Haritalar, Google Maps, Waze, Yandex (yalnızca kurulu olanlar listelenir). CarPlay bağlıysa seçilen uygulama araç ekranında açılmaya çalışılır, olmazsa telefonda açılır.
- **Araç ekranında dokunmatik:** sürükleyerek sayfayı ya da haritayı kaydır; sağdaki butonlar: tam ekran/küçült, **Videolar** (sayfadaki videolar küçük resimli yerel liste olarak, dokununca tam ekran oynar), oynat/durdur; üstte **Ara** (araç klavyesiyle YouTube araması → sonuç listesi).
- **Telefon = kumanda:** Trackpad (sürükle: imleç, dokun: tıkla, sağ şerit ya da 2 parmak: kaydır), **tam ekran video** tuşu (araç ekranında da "Tam ekran" butonu), arama/adres çubuğu, geri/ileri, ±10 sn, oynat/durdur, araç ekranına yazı yazma.

## 1. Apple tarafı (bir kerelik)

1. Apple Developer Program üyeliği (yıllık 99 $).
2. **Identifiers** → yeni App ID, örn. `com.anil.konsol`.
3. **CarPlay yetkisi başvurusu:** developer.apple.com/contact/carplay → kategori: **Navigation**. Örnek metin:

   > Konsol is a turn-by-turn navigation app for CarPlay built on MapKit. It provides destination search, up to three route options, voice-guided turn-by-turn directions in Turkish, automatic rerouting, and trip ETA updates on the CarPlay map template. The app will be distributed to internal testers via TestFlight.

   Not: Apple navigasyon yetkisini navigasyon uygulamalarına veriyor. Başvuruda tarayıcı ya da video kısmından söz etmek reddedilme riskini artırır. Onay birkaç gün ile birkaç hafta sürebilir, hiç gelmeyebilir de.
4. Onay gelince: **Certificates** → *Apple Distribution* sertifikası (.p12 olarak dışa aktar).
5. **Profiles** → *App Store* profili, App ID'yi seç → **Additional Entitlements / CarPlay Maps** seçeneğini işaretle → indir.
6. **App Store Connect** → *My Apps* → yeni uygulama (aynı bundle id).
7. **App Store Connect → Users and Access → Integrations → Keys** → *App Manager* rolüyle API anahtarı oluştur (.p8 dosyası, Key ID, Issuer ID).

## 2. GitHub tarafı

Bu klasörü özel (private) bir repoya push'la. **Settings → Secrets and variables → Actions** altına şunları ekle:

| Secret | Değer |
|---|---|
| `TEAM_ID` | 10 karakterlik Team ID |
| `BUNDLE_ID` | `com.anil.konsol` |
| `BUILD_CERTIFICATE_BASE64` | `base64 -i dist.p12 \| pbcopy` |
| `P12_PASSWORD` | .p12 şifresi |
| `PROVISION_PROFILE_BASE64` | `base64 -i Konsol.mobileprovision \| pbcopy` |
| `ASC_KEY_ID` | API Key ID |
| `ASC_ISSUER_ID` | Issuer ID |
| `ASC_KEY_P8_BASE64` | `base64 -i AuthKey_XXXX.p8 \| pbcopy` |

`main` dalına her push'ta (ya da Actions → TestFlight → *Run workflow*) derleme otomatik olarak TestFlight'a yüklenir. App Store Connect'te kendini dahili test kullanıcısı olarak ekle. Dahili testte App Review yok.

## 3. Onay gelmeden Mac'te deneme (CarPlay Simulator)

**Simülatörde test kolaylığı:** Park onayı ve 10 sn bekleme yok, görüntü hep açık. Sürüş davranışını görmek için telefondaki **"Sürüş modunu dene (simülatör)"** anahtarını aç. Bu ayar yalnızca simülatör derlemesinde var; gerçek iPhone'da park kuralı aynen geçerli.

**Kısa yol:** `./run.sh` → güncelle, üret, derle, simülatöre kur, konum izni ver, çalıştır. Sonra simülatörde **I/O → External Displays → CarPlay**.

Elle:

```bash
brew install xcodegen
xcodegen generate && open Konsol.xcodeproj
```
Testler: Xcode'da **⌘U** (park algılama ve park onayı mantığı).
iPhone simülatöründe çalıştır → **I/O → External Displays → CarPlay**. Simülatör yetki onayı istemez.
Konumu hareket ettirmek için: **Features → Location → Freeway Drive** (görüntünün kapandığını, sesin sürdüğünü buradan test edebilirsin).

## Bilinen sınırlar / test edilecekler

- Kapalı otoparkta GPS zayıf olduğu için görüntü açılmayabilir. Bu bilinçli bir tercih.
- YouTube mobil sitesi sayfa değişikliklerinde bazı tıklamaları yakalamayabilir. Böyle olursa imleçle tekrar dene.
- Direksiyondaki oynat/durdur tuşları WebKit'in Now Playing desteğine bağlı. Araçta denemek gerekiyor.
- Kod bu ortamda derlenmedi (Linux). İlk derlemede küçük düzeltmeler çıkabilir, hata çıktısını gönderirsen düzeltirim.

## Kod yapısı

| Klasör | İçerik |
|---|---|
| `Core/` | `AppConfig` (tüm eşikler), `ParkDetector` + `ParkGate` (saf, test edilen park mantığı) |
| `Services/` | `LocationService` (CoreLocation), `NavigationManager` (arama, rota, sesli yönlendirme) |
| `Browser/` | `BrowserController` (WKWebView + JS komutları) |
| `Car/` | CarPlay sahnesi, `CarSession` (durum + butonlar), `+Navigation` (manevralar), `CarViewController` |
| `Phone/` | Kumanda, trackpad, navigasyon ekranları |
| `KonsolTests/` | Park mantığı birim testleri |

## Widget ve Live Activity
- `KonsolWidgets` uzantısı: ana ekran/CarPlay widget'ı (son video, oynat/durdur, videolar, harita) ve Live Activity (oynayan video ya da navigasyon).
- Düğmeler `konsol://youtube|map|playpause|list` bağlantılarını açar.
- App Group: `group.com.anil.konsol` (uygulama ve uzantıda açık olmalı).
- TestFlight için `<BUNDLE_ID>.widgets` kimliğine ikinci bir provisioning profile gerekir.
