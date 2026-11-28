import WebKit

/// Sayfadaki videoyu araç ekranını tamamen kaplayacak şekilde büyütür.
/// iOS'un yerel tam ekranı telefonda açıldığı için CSS ile yapılıyor;
/// YouTube'un tek sayfa gezinmesinde yeni videoyu da saniyede bir yakalar.
enum FullscreenScript {
    static let userScript = WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)

    private static let source = #"""
    (function () {
      if (window.konsolFS) return;
      const css = `
        html.konsol-fs, html.konsol-fs body { overflow: hidden !important; background: #000 !important; }
        html.konsol-fs body * { visibility: hidden !important; }
        html.konsol-fs .konsol-anc { transform: none !important; filter: none !important; contain: none !important; will-change: auto !important; }
        html.konsol-fs video.konsol-v {
          visibility: visible !important; position: fixed !important; left: 0 !important; top: 0 !important;
          width: 100vw !important; height: 100vh !important; max-width: none !important; max-height: none !important;
          margin: 0 !important; object-fit: contain !important; transform: none !important;
          z-index: 2147483647 !important; background: #000 !important;
        }`;
      function addStyle() {
        if (document.getElementById('konsol-style')) return;
        const s = document.createElement('style');
        s.id = 'konsol-style';
        s.textContent = css;
        (document.head || document.documentElement).appendChild(s);
      }
      function tag() {
        addStyle();
        const v = document.querySelector('video');
        document.querySelectorAll('.konsol-anc').forEach(e => e.classList.remove('konsol-anc'));
        document.querySelectorAll('video.konsol-v').forEach(e => { if (e !== v) e.classList.remove('konsol-v'); });
        if (!v) return;
        v.classList.add('konsol-v');
        for (let p = v.parentElement; p && p !== document.documentElement; p = p.parentElement) {
          p.classList.add('konsol-anc');
        }
      }
      let timer = null;
      window.konsolFS = function (on) {
        const h = document.documentElement;
        if (on) {
          h.classList.add('konsol-fs');
          tag();
          if (!timer) timer = setInterval(tag, 1000);
        } else {
          h.classList.remove('konsol-fs');
          if (timer) { clearInterval(timer); timer = null; }
        }
      };
    })();
    """#
}
