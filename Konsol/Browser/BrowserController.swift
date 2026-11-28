import UIKit
import WebKit
import Combine

/// Araç ekranındaki tarayıcı. Telefon kumandası tüm komutları buradan verir.
final class BrowserController: NSObject, ObservableObject {
    @Published private(set) var title = ""
    @Published private(set) var videoFullscreen = false

    let webView: WKWebView
    private var loadedOnce = false
    private var titleObservation: NSKeyValueObservation?

    override init() {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.allowsPictureInPictureMediaPlayback = false
        cfg.userContentController.addUserScript(FullscreenScript.userScript)
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 480), configuration: cfg)
        super.init()
        webView.navigationDelegate = self
        titleObservation = webView.observe(\.title) { [weak self] wv, _ in
            DispatchQueue.main.async { self?.title = wv.title ?? "" }
        }
    }

    // MARK: Gezinme

    /// Veri harcamamak için sayfa ancak tarayıcı ilk kez açılınca yüklenir.
    func loadHomeIfNeeded() {
        guard !loadedOnce else { return }
        home()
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

    private func load(_ url: URL) {
        loadedOnce = true
        webView.load(URLRequest(url: url))
    }

    // MARK: Medya

    func playPause() {
        run("""
        const v = document.querySelector('video');
        if (!v) return;
        if (v.paused) { v.play(); } else { v.pause(); }
        """)
    }

    func seek(by seconds: Double) {
        run("const v = document.querySelector('video'); if (v) v.currentTime = Math.max(0, v.currentTime + s);",
            args: ["s": seconds])
    }

    // MARK: İşaretçi

    /// `point`, web görünümünün kendi koordinatlarında (pt).
    func click(at point: CGPoint) {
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
        """, args: ["x": Double(point.x), "y": Double(point.y), "vw": Double(max(1, webView.bounds.width))])
    }

    /// İmlecin altındaki kaydırılabilir alanı kaydırır (yoksa sayfanın kendisini).
    /// Sitelerin çoğu iç kaydırma kutusu kullandığı için yerel scrollView yetmiyor.
    func scroll(by dy: CGFloat, at point: CGPoint) {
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
                    "vw": Double(max(1, webView.bounds.width))])
    }

    // MARK: Tam ekran video

    func toggleFullscreen() { setFullscreen(!videoFullscreen) }

    func setFullscreen(_ on: Bool) {
        videoFullscreen = on
        run("if (window.konsolFS) window.konsolFS(on);", args: ["on": on])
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

extension BrowserController: WKNavigationDelegate {
    /// Yeni sayfa yüklenince tam ekran açıksa yeniden uygula.
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if videoFullscreen { setFullscreen(true) }
    }
}
