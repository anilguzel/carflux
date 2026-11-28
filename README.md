# Cabio

> Kod içindeki hedef ve klasör adları (`Konsol/`, `KonsolWidgets`) teknik adlar olarak kaldı; uygulamanın görünen adı, paket kimliği ve App Group **Cabio**.

CarPlay için navigasyon + YouTube/tarayıcı uygulaması (kişisel kullanım, dahili TestFlight).

## Ne yapıyor

**Araç ekranı (CarPlay)**
- Üst çubuk: solda **Harita** ve **YouTube**, sağda **TV** simgesi (açık olan dolu ve vurgulu). Yanında gerektiğinde **Bitir** (navigasyon) ya da **Park halindeyim**, yoksa **↻ acil yenile**.
- Sağ alttaki ilk düğme her bölümde **Ara** (yer / YouTube / kanal).
- **Harita:** Apple Maps tabanlı arama, 3 rotaya kadar seçenek, adım adım yönlendirme (ses varsayılan kapalı, Ayarlar'dan açılır), rotadan çıkınca yeniden hesaplama.
- **YouTube:** liste (Abonelikler, Geçmiş, Ana sayfa, sayfadaki videolar), tam ekran, oynat/durdur. Tam ekranda video, aracın görünen alanına (dock ve kenar boşlukları hariç) orijinal oranında ortalanır; kırpma ve büyütme yok, her çözünürlükte aynı.
- **TV (IPTV):** Xtream (sunucu + kullanıcı + şifre) ya da M3U. Son izlenenler, kategoriler, kanal arama, sonraki kanal.
- Görüntü yalnızca park halindeyken; sürüşte harita gelir, ses sürer.

**Telefon**
- **YouTube** sekmesi: arama, Ana sayfa / Abonelikler / Geçmiş, kapak resimli liste; dokununca araçta oynar. İmleç ve klavye ayrı ekranda.
- **Navigasyon** sekmesi: ilk açılışta kurulu harita uygulamalarından varsayılanı seçtirir.
- **TV** sekmesi: hesap ekleme, kanal listesi.
- **Widget'lar:** Şimdi oynuyor (etkileşimli), Hızlı geçiş, Yol. **Live Activity:** video, TV ya da navigasyon. iOS 26'da CarPlay ekranında da görünür.

**Dayanıklılık:** sistem bellek uyarısında ya da 700 MB üstünde otomatik yenileme; YouTube sayfa süreci çökerse kendiliğinden yeniden yükleme; araçta ↻ ile elle yenileme.

## 1. Apple tarafı (bir kerelik)

1. Apple Developer Program üyeliği (yıllık 99 $).
2. **Identifiers → App Groups:** `group.com.anil.cabio`
3. **Identifiers → App IDs:**
   - `com.anil.cabio` → **App Groups** açık (yukarıdaki grup seçili)
   - `com.anil.cabio.widgets` → **App Groups** açık (aynı grup)
4. **CarPlay yetkisi başvurusu:** developer.apple.com/contact/carplay → kategori **Navigation**. Örnek metin:

   > Cabio is a turn-by-turn navigation app for CarPlay built on MapKit. It provides destination search, up to three route options, voice-guided turn-by-turn directions in Turkish, automatic rerouting, and trip ETA updates on the CarPlay map template. The app will be distributed to internal testers via TestFlight.

   Apple navigasyon yetkisini navigasyon uygulamalarına veriyor; başvuruda video/TV kısmından söz etmek reddedilme riskini artırır. Onay günler-haftalar sürebilir.
5. Onay gelince **Certificates** → *Apple Distribution* (.p12 olarak dışa aktar).
6. **Profiles** → iki *App Store* profili:
   - `com.anil.cabio` → **Additional Entitlements: CarPlay Maps** işaretli
   - `com.anil.cabio.widgets`
7. **App Store Connect → My Apps** → yeni uygulama (`com.anil.cabio`).
8. **App Store Connect → Users and Access → Integrations → Keys** → *App Manager* rolüyle API anahtarı (.p8, Key ID, Issuer ID).

## 2. GitHub tarafı

Repo **Settings → Secrets and variables → Actions**:

| Secret | Değer |
|---|---|
| `TEAM_ID` | 10 karakterlik Team ID |
| `BUNDLE_ID` | `com.anil.cabio` |
| `BUILD_CERTIFICATE_BASE64` | `base64 -i dist.p12 \| pbcopy` |
| `P12_PASSWORD` | .p12 şifresi |
| `PROVISION_PROFILE_BASE64` | `base64 -i Konsol.mobileprovision \| pbcopy` |
| `WIDGET_PROFILE_BASE64` | `base64 -i KonsolWidgets.mobileprovision \| pbcopy` |
| `ASC_KEY_ID` | API Key ID |
| `ASC_ISSUER_ID` | Issuer ID |
| `ASC_KEY_P8_BASE64` | `base64 -i AuthKey_XXXX.p8 \| pbcopy` |

**Yayınlama:** Actions → TestFlight → *Run workflow* ya da
```bash
git tag v0.4.0 && git push origin v0.4.0
```
Derleme numarası otomatik artar. App Store Connect'te kendini dahili test kullanıcısı olarak ekle; dahili testte App Review yok.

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
- IPTV sunucuları çoğu zaman düz http kullandığı için uygulamada ATS gevşek (`NSAllowsArbitraryLoads`). Dahili TestFlight'ta sorun değil.
- CarPlay ekranında widget için iPhone'da iOS 26 gerekir.

## Kod yapısı

| Klasör | İçerik |
|---|---|
| `Core/` | `AppConfig` (tüm eşikler), `ParkDetector` + `ParkGate` (saf, test edilen park mantığı) |
| `Services/` | `LocationService` (CoreLocation), `NavigationManager` (arama, rota, sesli yönlendirme) |
| `Browser/` | `BrowserController` (WKWebView + JS komutları), `FullscreenScript` |
| `IPTV/` | `IPTVService` (Xtream/M3U, Keychain), `TVPlayer` (AVPlayer) |
| `Widgets/`, `Shared/` | Widget'lar, Live Activity, ortak veri ve widget düğmeleri |
| `Car/` | CarPlay sahnesi, `CarSession` (durum + butonlar), `+Navigation` (manevralar), `CarViewController` |
| `Phone/` | Kumanda, trackpad, navigasyon ekranları |
| `KonsolTests/` | Park mantığı birim testleri |
