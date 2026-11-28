import UIKit
import WebKit
import MediaPlayer
import Combine

/// Araç ekranındaki tarayıcı. Telefon kumandası tüm komutları buradan verir.
/// CarPlay çubukları görünüp kaybolurken güvenli alan değişiyor; WKWebView buna göre
/// görünür alanı yeniden hesaplayıp tam ekran videoyu zıplatıyordu. Yerleşimi kapsayıcı belirler.
final class CarWebView: WKWebView {
    override var safeAreaInsets: UIEdgeInsets { .zero }
}

struct WebVideo: Identifiable {
    let id: String
    let title: String
    let url: URL
    var thumbnail: URL? { URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg") }
}

final class BrowserController: NSObject, ObservableObject {
    @Published private(set) var title = ""
    /// Açık videonun YouTube kimliği (telefondaki kapak resmi için).
    @Published private(set) var videoID: String?
    @Published private(set) var videoFullscreen = false
    /// Tam ekran açık ama sayfada video bulunamadıysa false.
    @Published private(set) var fullscreenHasVideo = true
    /// Sayfadaki video sessizde mi / oynuyor mu (telefonda gösterge için).
    @Published private(set) var isMuted = false
    @Published private(set) var isPlaying = false
    private var stateTimer: Timer?

    let webView: WKWebView
    private var loadedOnce = false
    private var titleObservation: NSKeyValueObservation?
    private var urlObservation: NSKeyValueObservation?
    private var offsetObservation: NSKeyValueObservation?

    override init() {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.allowsPictureInPictureMediaPlayback = false
        // YouTube'un kendi tam ekran düğmesi çalışsın (öğe tam ekranı, iOS 16.4+).
        if #available(iOS 16.4, *) { cfg.preferences.isElementFullscreenEnabled = true }
        // Not: YouTube'un kendi tam ekranını sayfa içinde karşılama denemesi (fullscreenPolyfill)
        // simülatörde siyah ekran verdi; araçta kanıtlanmış yöntem (gizle + yerel büyütme) kullanılıyor.
        cfg.userContentController.addUserScript(FullscreenScript.userScript)
        cfg.userContentController.addUserScript(FullscreenScript.viewportScript)
        webView = CarWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 480), configuration: cfg)
        super.init()
        webView.configuration.userContentController.add(WeakScriptHandler(self), name: "konsolFS")
        stateTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.pollState() }
        setupRemoteCommands()
        webView.navigationDelegate = self
        // CarPlay güvenli alan boşlukları sayfayı kaydırıp kesiyordu.
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.contentInset = .zero
        webView.scrollView.showsHorizontalScrollIndicator = false
        webView.scrollView.bouncesZoom = false
        // Sayfa yatayda kaymasın (sol kenar kesiliyordu).
        offsetObservation = webView.scrollView.observe(\.contentOffset) { [weak self] sv, _ in
            let x = -(self?.leftInset ?? 0)
            if sv.contentOffset.x != x { sv.contentOffset.x = x }
        }
        webView.isOpaque = false
        webView.backgroundColor = .black
        urlObservation = webView.observe(\.url) { [weak self] wv, _ in
            let id = wv.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?
                .queryItems?.first { $0.name == "v" }?.value
            DispatchQueue.main.async { if self?.videoID != id { self?.videoID = id } }
            guard let u = wv.url, u.host?.hasSuffix("youtube.com") == true else { return }
            UserDefaults.standard.set(u.absoluteString, forKey: "lastURL")
        }
        titleObservation = webView.observe(\.title) { [weak self] wv, _ in
            DispatchQueue.main.async { self?.title = wv.title ?? "" }
        }
    }

    // MARK: Gezinme

    /// Veri harcamamak için sayfa ancak tarayıcı ilk kez açılınca yüklenir.
    func loadHomeIfNeeded() {
        parkOnPhoneIfNeeded()
        guard !loadedOnce else { return }
        // Kaldığın yerden devam: son açık YouTube sayfası.
        // Yalnızca bir video sayfasıysa kaldığın yerden devam et; arama/boş sayfalar yerine ana sayfa.
        if let s = UserDefaults.standard.string(forKey: "lastURL"), let u = URL(string: s),
           u.path.hasPrefix("/watch") { load(u) } else { home() }
    }

    func home() { load(AppConfig.homeURL) }
    func back() { if webView.canGoBack { webView.goBack() } }
    func forward() { if webView.canGoForward { webView.goForward() } }
    func reload() { webView.reload() }

    /// Adres gibi görünüyorsa açar, değilse YouTube'da arar.
    func open(_ input: String) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if !text.contains(" "), text.contains("."),
           let url = URL(string: text.hasPrefix("http") ? text : "https://\(text)") {
            load(url)
        } else if var c = URLComponents(string: AppConfig.searchURL) {
            c.queryItems = [URLQueryItem(name: "search_query", value: text)]
            if let url = c.url { load(url) }
        }
    }

    func open(url: URL) { load(url) }

    /// Görünüm boyutu değişince sayfayı genişliğe sığdır.
    private var reloadedFor: CGSize = .zero
    private var zoomTimer: Timer?

    /// CarPlay kenar çubuğu pencerenin üstünde duruyor ve WebKit o şeridi çizmiyor.
    /// Sayfayı bu kadar sağa itiyoruz ki sol kenarı (logo, menü) görünür kalsın.
    private(set) var leftInset: CGFloat = 0

    private func updateLeftInset() {
        guard let window = webView.window else { return }
        let minX = webView.convert(webView.bounds, to: nil).minX
        let inset = max(0, window.safeAreaInsets.left - minX)
        guard inset != leftInset else { return }
        leftInset = inset
        let sv = webView.scrollView
        sv.contentInset = UIEdgeInsets(top: 0, left: inset, bottom: 0, right: 0)
        sv.contentOffset.x = -inset
    }

    /// Sayfanın gerçekten görünen genişliği (pt).
    private var pageWidth: CGFloat { max(1, webView.bounds.width - leftInset) }

    func fitToWidth() {
        let sv = webView.scrollView
        if sv.zoomScale != sv.minimumZoomScale { sv.setZoomScale(sv.minimumZoomScale, animated: false) }
        if sv.contentOffset.x != 0 { sv.contentOffset.x = 0 }
        if webView.transform.isIdentity { updateLeftInset() }
        let w = pageWidth
        if w > 50 {
            webView.callAsyncJavaScript("if (window.konsolViewport) window.konsolViewport(w);",
                                        arguments: ["w": Double(w)], in: nil, in: .page) { [weak self] _ in
                // WebKit yeni meta genişliğini ancak bir sonraki yerleşimde uygular; küçük bir dürtme.
                guard let wv = self?.webView else { return }
                let b = wv.bounds
                wv.bounds = b.insetBy(dx: 0.5, dy: 0)
                DispatchQueue.main.async { wv.bounds = b }
            }
        }
        // vw/vh birimleri ilk yerleşimdeki boyutta takılı kalıyordu (sayfa sol kenardan taşıyordu).
        webView.setMinimumViewportInset(.zero, maximumViewportInset: .zero)
        let sizeNow = webView.bounds.size
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self, self.webView.bounds.size == sizeNow else { return }
            self.webView.callAsyncJavaScript(
                "return document.querySelector('ytm-pivot-bar-renderer, header') ? Math.round(document.querySelector('ytm-pivot-bar-renderer, header').getBoundingClientRect().width) : innerWidth",
                arguments: [:], in: nil, in: .page) { r in
                guard let w = (try? r.get()) as? Double else { return }
                // Hâlâ taşıyorsa ve video oynamıyorsa sayfayı yeni boyutla yeniden yükle.
                if w > self.pageWidth + 4 && !self.videoFullscreen && self.reloadedFor != sizeNow {
                    self.reloadedFor = sizeNow
                    self.webView.reload()
                }
            }
        }
    }

    /// Sayfadaki YouTube videolarını (başlık + adres) toplar; araçta yerel liste için.
    func listVideos(_ done: @escaping ([WebVideo]) -> Void) {
        let js = """
        const seen = new Set(), long = [], shorts = [];
        // Türkçe büyük harf (ı → I) ile karşılaştır: "Uygulamayı Aç" gibi düğme yazıları elensin.
        const isJunk = t => !t || t.length < 2 || /^[\\d:.,+\\s]+$/.test(t) ||
          /^(SHORTS|LIVE|CANLI|OPEN APP|OPEN IN APP|UYGULAMAYI AÇ|UYGULAMADA AÇ|UYGULAMAYI AÇIN)$/.test(t.toLocaleUpperCase('tr-TR'));
        // Görünmez (tam ekranda gizlenmiş) öğelerde innerText boş döner; düz metni kullan.
        const text = el => (el ? (el.innerText || el.textContent || '') : '').replace(/\\s+/g, ' ').trim();
        for (const a of document.querySelectorAll('a[href*="/watch?v="], a[href*="/shorts/"]')) {
          const href = new URL(a.getAttribute('href'), location.href).href;
          const isShort = href.includes('/shorts/');
          const m = href.match(/[?&]v=([\\w-]{11})/) || href.match(/\\/shorts\\/([\\w-]{11})/);
          if (!m || seen.has(m[1])) continue;
          const box = a.closest('ytm-video-with-context-renderer, ytm-compact-video-renderer, ytm-rich-item-renderer, ytm-video-card-renderer, ytm-shorts-lockup-view-model, ytm-reel-item-renderer, ytm-playlist-panel-video-renderer, ytm-compact-radio-renderer, ytm-playlist-video-renderer, ytm-video-with-context-renderer') || a.parentElement;
          const head = box && box.querySelector('h3, h4, .media-item-headline, .compact-media-item-headline, [role="heading"], .title');
          let title = text(head);
          if (isJunk(title)) title = (a.getAttribute('aria-label') || a.title || '').trim();
          if (isJunk(title)) title = (a.innerText || a.textContent || '').split('\\n').map(x => x.trim()).find(x => !isJunk(x)) || '';
          if (isJunk(title)) continue;
          seen.add(m[1]);
          (isShort ? shorts : long).push({id: m[1], title: title.slice(0, 120), url: href});
        }
        // Araç ekranı yatay: önce normal videolar, Shorts en sonda.
        const all = long.concat(shorts);
        const out = all.slice(Math.max(0, all.length - 30));
        return out;
        """
        webView.callAsyncJavaScript(js, arguments: [:], in: nil, in: .page) { result in
            var videos: [WebVideo] = []
            if case .success(let value) = result, let rows = value as? [[String: Any]] {
                videos = rows.compactMap { r in
                    guard let id = r["id"] as? String, let t = r["title"] as? String,
                          let s = r["url"] as? String, let u = URL(string: s) else { return nil }
                    return WebVideo(id: id, title: t, url: u)
                }
            }
            DispatchQueue.main.async { done(videos) }
        }
    }

    private func load(_ url: URL) {
        loadedOnce = true
        webView.load(URLRequest(url: url))
    }

    // MARK: Medya

    /// YouTube'da sıradaki videoya geç.
    func next() {
        run("""
        const b = document.querySelector('.ytp-next-button, button[aria-label*="Next"], button[aria-label*="Sonraki"]');
        if (b) { b.click(); return; }
        const a = document.querySelector('a[href*="/watch?v="]:not([href*="' + location.search + '"])');
        if (a) location.href = a.href;
        """)
    }

    /// Araç bağlı değilken web görünümü hiçbir pencerede olmaz ve WebKit sayfayı çalıştırmaz
    /// (telefondaki liste boş kalır). Bu durumda telefon penceresinin arkasına görünmez olarak koyulur;
    /// araç bağlanınca araç ekranına taşınır.
    func parkOnPhoneIfNeeded() {
        // Araç görünümüne eklenmişse (pencereye henüz bağlanmamış olsa bile) dokunma.
        guard webView.superview == nil,
              let win = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.session.role == .windowApplication })?
                .windows.first(where: { $0.isKeyWindow }) ?? UIApplication.shared.connectedScenes
                .compactMap({ ($0 as? UIWindowScene)?.windows.first }).first
        else { return }
        webView.removeFromSuperview()
        webView.transform = .identity
        webView.frame = CGRect(x: 0, y: 0, width: 640, height: 360)
        webView.alpha = 0.01
        webView.isUserInteractionEnabled = false
        win.insertSubview(webView, at: 0)
        win.sendSubviewToBack(webView)
    }

    func pause() { run("const v = document.querySelector('video'); if (v) v.pause();") }

    func playPause() {
        if TVPlayer.shared.active { TVPlayer.shared.deactivate() }
        run("""
        const v = document.querySelector('video');
        if (!v) return;
        if (v.paused) { v.muted = false; v.play(); } else { v.pause(); }
        """)
    }

    private func pollState() {
        // TV açıkken sayfa durumu sorgulanmaz (gereksiz JS ve pil).
        if TVPlayer.shared.active { return }
        webView.callAsyncJavaScript(
            "const v = document.querySelector('video'); const fs = (document.fullscreenElement || document.webkitFullscreenElement) ? 1 : 0; return v ? [v.muted || v.volume === 0 ? 1 : 0, v.paused ? 0 : 1, v.currentTime || 0, isFinite(v.duration) ? v.duration : 0, fs] : [0, 0, 0, 0, fs];",
            arguments: [:], in: nil, in: .page) { [weak self] r in
            guard let self, case .success(let any) = r, let a = any as? [Double], a.count == 5 else { return }
            // Kullanıcı YouTube'un kendi düğmesiyle tam ekrandan çıktıysa durumu eşitle.
            if self.nativeFullscreen && a[4] == 0 && self.videoFullscreen {
                self.nativeFullscreen = false
                self.setFullscreen(false)
            }
            let muted = a[0] > 0, playing = a[1] > 0
            if self.isMuted != muted { self.isMuted = muted }
            if self.isPlaying != playing { self.isPlaying = playing }
            self.updateNowPlaying(elapsed: a[2], duration: a[3])
            // Video sayfasındaysa widget ve Live Activity'yi güncelle.
            if a[3] > 0 && !TVPlayer.shared.active { LiveActivityManager.shared.showVideo(title: self.title, isPlaying: playing) }
        }
    }

    // MARK: Direksiyon tuşları ve CarPlay "Şimdi Çalıyor"

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        // TV açıksa direksiyon tuşları TV'yi yönetir.
        let tv = TVPlayer.shared
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            if tv.active { tv.playPause() } else { self?.playPause() }
            return .success
        }
        c.playCommand.addTarget { [weak self] _ in
            if tv.active { if !tv.isPlaying { tv.playPause() }; return .success }
            self?.run("const v = document.querySelector('video'); if (v) { v.muted = false; v.play(); }"); return .success
        }
        c.pauseCommand.addTarget { [weak self] _ in
            if tv.active { tv.pause(); return .success }
            self?.run("const v = document.querySelector('video'); if (v) v.pause();"); return .success
        }
        c.skipForwardCommand.preferredIntervals = [10]
        c.skipBackwardCommand.preferredIntervals = [10]
        c.skipForwardCommand.addTarget { [weak self] _ in self?.seek(by: 10); return .success }
        c.skipBackwardCommand.addTarget { [weak self] _ in self?.seek(by: -10); return .success }
        // Direksiyondaki "sonraki" tuşu: YouTube'daki sıradaki videoya geç.
        c.nextTrackCommand.addTarget { [weak self] _ in
            if tv.active { tv.step(1) } else { self?.next() }
            return .success
        }
        c.previousTrackCommand.addTarget { [weak self] _ in
            if tv.active { tv.step(-1) } else { self?.back() }
            return .success
        }
    }

    private func updateNowPlaying(elapsed: Double, duration: Double) {
        guard !title.isEmpty, !TVPlayer.shared.active else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title.replacingOccurrences(of: " - YouTube", with: ""),
            MPMediaItemPropertyArtist: "Cabio",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// YouTube sonsuz kaydırma: sayfanın sonuna in ki yeni videolar yüklensin.
    /// Listede daha önce görülenleri tekrar göstermemek için sayaç artar.
    private(set) var listOffset = 0
    func loadMore() {
        listOffset += 1
        run("window.scrollTo(0, document.documentElement.scrollHeight);")
    }

    func unmute() {
        run("document.querySelectorAll('video').forEach(v => { v.muted = false; v.volume = 1; });")
    }

    func seek(by seconds: Double) {
        run("const v = document.querySelector('video'); if (v) v.currentTime = Math.max(0, v.currentTime + s);",
            args: ["s": seconds])
    }

    // MARK: İşaretçi

    /// `point`, web görünümünün kendi koordinatlarında (pt).
    func click(at screenPoint: CGPoint) {
        let p0 = pagePoint(screenPoint)
        let point = CGPoint(x: p0.x - leftInset, y: p0.y)
        run("""
        const r = window.innerWidth / vw;
        const cx = x * r, cy = y * r;
        const el = document.elementFromPoint(cx, cy);
        if (!el) return;
        const o = {bubbles: true, cancelable: true, clientX: cx, clientY: cy, view: window};
        try { el.dispatchEvent(new PointerEvent('pointerdown', o)); } catch (e) {}
        el.dispatchEvent(new MouseEvent('mousedown', o));
        try { el.dispatchEvent(new PointerEvent('pointerup', o)); } catch (e) {}
        el.dispatchEvent(new MouseEvent('mouseup', o));
        if (el.focus) el.focus();
        el.click();
        """, args: ["x": Double(point.x), "y": Double(point.y), "vw": Double(pageWidth)])
    }

    /// İmlecin altındaki kaydırılabilir alanı kaydırır (yoksa sayfanın kendisini).
    /// Sitelerin çoğu iç kaydırma kutusu kullandığı için yerel scrollView yetmiyor.
    func scroll(by dy: CGFloat, at screenPoint: CGPoint) {
        let point = CGPoint(x: screenPoint.x - leftInset, y: screenPoint.y)
        run("""
        const r = window.innerWidth / vw;
        let el = document.elementFromPoint(x * r, y * r);
        while (el && el !== document.body && el !== document.documentElement) {
          const s = getComputedStyle(el);
          if ((s.overflowY === 'auto' || s.overflowY === 'scroll') && el.scrollHeight > el.clientHeight) break;
          el = el.parentElement;
        }
        const target = (el && el !== document.body && el !== document.documentElement)
          ? el : (document.scrollingElement || document.documentElement);
        target.scrollBy(0, dy * r);
        """, args: ["x": Double(point.x), "y": Double(point.y), "dy": Double(dy),
                    "vw": Double(pageWidth)])
    }

    // MARK: Tam ekran video

    /// Araçtaki/telefondaki tam ekran düğmesi: YouTube'un kendi tam ekranını tetikler.
    /// (Tam ekran isteği sayfa içinde karşılanıp araç ekranına uyarlanıyor; bkz. FullscreenScript.)
    /// YouTube hiç yanıt vermezse yerel yakınlaştırmaya düşer.
    func toggleFullscreen() {
        nativeFullscreen = false
        setFullscreen(!videoFullscreen)
    }

    /// Sayfadaki tam ekran durumu değişti (YouTube'un kendi düğmesiyle de olabilir).
    fileprivate func pageFullscreenChanged(_ on: Bool) {
        nativeFullscreen = on
        // YouTube tam ekran moduna geçti/çıktı: görüntüyü araç ekranına uyarla.
        setFullscreen(on)
    }

    /// YouTube'un kendi tam ekranı mı kullanılıyor (yoksa yerel yakınlaştırma mı).
    private(set) var nativeFullscreen = false

    /// Tam ekran: sayfanın CSS'ine dokunmadan, web görünümünü yerel olarak videoya yakınlaştırır.
    /// Video konumu saniyede bir yeniden ölçülür (sayfa kayarsa ya da video değişirse takip eder).
    func setFullscreen(_ on: Bool, useZoom: Bool = true) {
        videoFullscreen = on
        zoomTimer?.invalidate()
        zoomTimer = nil
        if on && !useZoom {
            fullscreenHasVideo = true
            webView.transform = .identity
            return
        }
        if on {
            updateVideoZoom(animated: true)
            zoomTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                self?.updateVideoZoom(animated: true)
            }
        } else {
            fullscreenHasVideo = true
            run("if (window.konsolHide) window.konsolHide(false);")
            UIView.animate(withDuration: 0.3) { self.webView.transform = .identity }
        }
    }

    /// Tam ekran: videonun kutusu araç ekranının gerçekten görünen alanına (dock, çubuklar,
    /// köşe boşlukları hariç) sayfa içinde yerleştirilir; video bu kutuda orijinal oranıyla ortalanır.
    /// Yakınlaştırma (transform) kullanılmaz: kırpma ve bulanıklık yok, her çözünürlükte aynı.
    private func updateVideoZoom(animated: Bool) {
        if !webView.transform.isIdentity { webView.transform = .identity }
        // Araç ekranı değiştiyse (başka araç/çözünürlük) görünümü kabına yeniden oturt.
        if let sv = webView.superview, webView.bounds.size != sv.bounds.size, sv.bounds.width > 0 {
            webView.bounds = CGRect(origin: .zero, size: sv.bounds.size)
            webView.center = CGPoint(x: sv.bounds.midX, y: sv.bounds.midY)
            updateLeftInset()
            fitToWidth()
        }
        let box = visibleBoxInPage()
        let js = "if (!window.konsolHide) return false; return window.konsolHide(true, box);"
        webView.callAsyncJavaScript(js, arguments: ["box": box], in: nil, in: .page) { [weak self] result in
            guard let self, self.videoFullscreen else { return }
            var found = false
            if case .success(let v) = result, let ok = v as? Bool { found = ok }
            if self.fullscreenHasVideo != found { self.fullscreenHasVideo = found }
        }
    }

    /// Kalıcı kenar boşlukları (dock, köşeler). CarPlay çubukları göründükçe güvenli alan geçici
    /// büyür; video bununla zıplamasın diye o ekran boyutunda görülen en küçük boşluklar kullanılır.
    private var insetsFor: CGSize = .zero
    private var stable: UIEdgeInsets?
    /// CarPlay üst çubuğu ve sağ düğmeler görünür mü (CarSession bildirir).
    var carBarsVisible = true
    private func stableInsets(_ win: UIWindow) -> UIEdgeInsets {
        let i = win.safeAreaInsets
        if win.bounds.size != insetsFor { insetsFor = win.bounds.size; stable = nil }
        if !carBarsVisible {
            // Çubuklar gizliyken görülen boşluklar kalıcıdır (dock, köşeler).
            stable = i
        } else if stable == nil {
            // Çubuklar açıkken ilk tahmin: üst/alt çubuk boşluğunu sayma, sağdaki dar düğme
            // sütununu (~40 pt) sayma; daha geniş sağ boşluk sağdaki dock'tur.
            stable = UIEdgeInsets(top: 0, left: i.left, bottom: 0, right: i.right > 44 ? i.right : 0)
        }
        return stable ?? i
    }

    /// Görünen alan, sayfa (CSS px) koordinatlarında. Sayfa `leftInset` kadar sağa itildiği için
    /// x bu kadar geri alınır; viewport genişliği pageWidth olduğundan 1 pt = 1 CSS px.
    private func visibleBoxInPage() -> [String: Double] {
        let bounds = webView.bounds
        var visible = bounds
        if let win = webView.window {
            let safe = win.bounds.inset(by: stableInsets(win))
            visible = webView.convert(safe, from: win).intersection(bounds)
            if visible.isNull || visible.width < 50 || visible.height < 50 { visible = bounds }
        }
        // Dock şeridi WebKit'in çizmediği alan: kutu en az leftInset'ten başlar.
        let minX = max(visible.minX, leftInset)
        let r = CGRect(x: minX, y: visible.minY, width: visible.maxX - minX, height: visible.height)
        return ["x": Double(r.minX - leftInset), "y": Double(r.minY), "w": Double(r.width), "h": Double(r.height),
                "pw": Double(pageWidth)]
    }

    /// Ekrandaki bir noktayı (yakınlaştırma uygulanmışsa geri çevirip) sayfa noktasına dönüştürür.
    private func pagePoint(_ p: CGPoint) -> CGPoint {
        let t = webView.transform
        guard !t.isIdentity else { return p }
        let c = CGPoint(x: webView.bounds.midX, y: webView.bounds.midY)
        let v = CGPoint(x: p.x - c.x, y: p.y - c.y).applying(t.inverted())
        return CGPoint(x: v.x + c.x, y: v.y + c.y)
    }

    // MARK: Klavye

    func type(_ text: String) {
        guard !text.isEmpty else { return }
        run("""
        const el = document.activeElement;
        if (!el) return;
        if (el.isContentEditable) { document.execCommand('insertText', false, t); return; }
        if (!('value' in el)) return;
        const proto = (el instanceof HTMLTextAreaElement) ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
        Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, el.value + t);
        el.dispatchEvent(new Event('input', {bubbles: true}));
        """, args: ["t": text])
    }

    func backspace() {
        run("""
        const el = document.activeElement;
        if (!el || !('value' in el)) return;
        const proto = (el instanceof HTMLTextAreaElement) ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
        Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, el.value.slice(0, -1));
        el.dispatchEvent(new Event('input', {bubbles: true}));
        """)
    }

    func enter() {
        run("""
        const el = document.activeElement;
        if (!el) return;
        for (const t of ['keydown', 'keypress', 'keyup']) {
          el.dispatchEvent(new KeyboardEvent(t, {key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true}));
        }
        if (el.form) { el.form.requestSubmit ? el.form.requestSubmit() : el.form.submit(); }
        """)
    }

    private func run(_ body: String, args: [String: Any] = [:]) {
        webView.callAsyncJavaScript(body, arguments: args, in: nil, in: .page, completionHandler: nil)
    }
}

extension BrowserController {
    /// Bellek yenilemesi: sayfayı boşaltıp aynı adresi (videoda kaldığı saniyeyle) yeniden açar.
    /// Sayfa içeriği ayrı süreçte büyüdüğü için boş sayfaya geçmek o belleği bırakır.
    func recycle() {
        let wasFullscreen = videoFullscreen
        webView.callAsyncJavaScript("const v = document.querySelector('video'); return v ? Math.floor(v.currentTime || 0) : 0;",
                                    arguments: [:], in: nil, in: .page) { [weak self] r in
            guard let self else { return }
            var target = self.webView.url
            if case .success(let any) = r, let t = any as? Int, t > 5, let u = target,
               var c = URLComponents(url: u, resolvingAgainstBaseURL: false), u.path.hasPrefix("/watch") {
                c.queryItems = (c.queryItems ?? []).filter { $0.name != "t" } + [URLQueryItem(name: "t", value: "\(t)s")]
                target = c.url
            }
            self.setFullscreen(false)
            self.webView.loadHTMLString("<html><body style='background:#000'></body></html>", baseURL: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                if let target { self.webView.load(URLRequest(url: target)) } else { self.home() }
                if wasFullscreen {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.setFullscreen(true) }
                }
            }
        }
    }
}

extension BrowserController: WKNavigationDelegate {
    /// Sayfa süreci bellek yüzünden kapanırsa kendiliğinden yeniden yükle.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    /// Yeni sayfa yüklenince tam ekran açıksa yeniden uygula.
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        dismissConsent()
        fitToWidth()
        if videoFullscreen { setFullscreen(true) }
    }
}

extension BrowserController {
    /// Yeni kurulumda YouTube/Google çerez onayı sayfası listeyi boş bırakıyordu.
    /// Gizlilik dostu seçenek ("Tümünü reddet") seçilir; YouTube normal açılır.
    func dismissConsent() {
        let js = """
        (function(){
          const tryIt = () => {
            const btns = [...document.querySelectorAll('button, [role=button], input[type=submit]')];
            const rx = /(t\u00fcm\u00fcn\u00fc reddet|reject all|alle ablehnen|tout refuser)/i;
            const b = btns.find(x => rx.test((x.innerText || x.value || x.getAttribute('aria-label') || '').trim()));
            if (b) { b.click(); return true; }
            return false;
          };
          if (!tryIt()) { let n = 0; const t = setInterval(() => { if (tryIt() || ++n > 10) clearInterval(t); }, 500); }
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }
}

extension BrowserController: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "konsolFS" else { return }
        let on = (message.body as? Bool) ?? ((message.body as? NSNumber)?.boolValue ?? false)
        DispatchQueue.main.async { self.pageFullscreenChanged(on) }
    }
}

/// WKUserContentController betik işleyicisini güçlü tutar; döngüyü kırmak için zayıf aracı.
final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        target?.userContentController(c, didReceive: m)
    }
}
