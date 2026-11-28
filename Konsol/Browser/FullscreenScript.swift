import WebKit

/// Sayfadaki videoyu araç ekranını tamamen kaplayacak şekilde büyütür.
/// iOS'un yerel tam ekranı telefonda açıldığı için CSS ile yapılıyor;
/// YouTube'un tek sayfa gezinmesinde yeni videoyu da saniyede bir yakalar.
enum FullscreenScript {
    static let userScript = WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)

    /// YouTube'un kendi tam ekranı ("f", oynatıcı düğmesi) iOS'ta sistemin video oynatıcısına
    /// gidiyor ve o oynatıcı CarPlay ekranında açılamıyor. Tam ekran API'sini sayfa içinde
    /// karşılıyoruz: YouTube kendi tam ekran moduna geçtiğini sanır (tam ekran arayüzü, kontroller),
    /// oynatıcı ise araç ekranını kaplar. Durum uygulamaya "konsolFS" mesajıyla bildirilir.
    static let fullscreenPolyfill = WKUserScript(source: polyfillSource, injectionTime: .atDocumentStart, forMainFrameOnly: true)

    private static let polyfillSource = #"""
    (function () {
      if (window.__konsolPFS) return;
      window.__konsolPFS = true;
      const state = { el: null };
      const css = `
        html.konsol-pfs-on, html.konsol-pfs-on body { overflow: hidden !important; background: #000 !important; }
        .konsol-pfs { position: fixed !important; left: 0 !important; top: 0 !important; margin: 0 !important;
          max-width: none !important; max-height: none !important; transform: none !important;
          z-index: 2147483647 !important; background: #000 !important; }
        html.konsol-pfs-on body * { visibility: hidden !important; }
        html.konsol-pfs-on .konsol-pfs, html.konsol-pfs-on .konsol-pfs * { visibility: visible !important; }
        .konsol-pfs video { position: fixed !important; left: 0 !important; top: 0 !important;
          object-fit: contain !important; transform: none !important; background: #000 !important; }
        .konsol-pfs-anc { transform: none !important; filter: none !important; contain: none !important;
          will-change: auto !important; perspective: none !important; backdrop-filter: none !important; }`;
      function addStyle() {
        if (document.getElementById('konsol-pfs-style')) return;
        const s = document.createElement('style'); s.id = 'konsol-pfs-style'; s.textContent = css;
        (document.head || document.documentElement).appendChild(s);
      }
      function size() {
        if (!state.el) return;
        const w = window.innerWidth + 'px', h = window.innerHeight + 'px';
        state.el.style.setProperty('width', w, 'important');
        state.el.style.setProperty('height', h, 'important');
        const v = state.el.tagName === 'VIDEO' ? state.el : state.el.querySelector('video');
        if (v) {
          if (v.dataset.konsolPfsStyle === undefined) v.dataset.konsolPfsStyle = v.getAttribute('style') || '';
          v.style.setProperty('width', w, 'important');
          v.style.setProperty('height', h, 'important');
          for (let p = v.parentElement; p && p !== state.el; p = p.parentElement) p.classList.add('konsol-pfs-anc');
        }
      }
      function fire(el) {
        for (const t of ['fullscreenchange', 'webkitfullscreenchange']) {
          el.dispatchEvent(new Event(t, { bubbles: true }));
          document.dispatchEvent(new Event(t));
        }
      }
      function post(on) {
        try { window.webkit.messageHandlers.konsolFS.postMessage(on); } catch (e) {}
      }
      function enter(el) {
        if (!el || state.el === el) return Promise.resolve();
        if (state.el) exit();
        // Görsel kısmı uygulama yapar (sayfayı gizleyip videoyu yerel olarak büyütür);
        // burada yalnızca YouTube'a "tam ekrandasın" denir.
        state.el = el;
        fire(el); post(true);
        return Promise.resolve();
      }
      function exit() {
        const el = state.el;
        if (!el) return Promise.resolve();
        state.el = null;
        fire(el); post(false);
        window.dispatchEvent(new Event('resize'));
        return Promise.resolve();
      }
      const playerOf = (v) => v.closest('#movie_player, .html5-video-player, #player-container-id, #player') || v;
      Element.prototype.requestFullscreen = function () { return enter(this); };
      Element.prototype.webkitRequestFullscreen = function () { return enter(this); };
      Element.prototype.webkitRequestFullScreen = function () { return enter(this); };
      HTMLVideoElement.prototype.webkitEnterFullscreen = function () { enter(playerOf(this)); };
      HTMLVideoElement.prototype.webkitEnterFullScreen = function () { enter(playerOf(this)); };
      HTMLVideoElement.prototype.webkitExitFullscreen = function () { exit(); };
      document.exitFullscreen = exit;
      document.webkitExitFullscreen = exit;
      document.webkitCancelFullScreen = exit;
      const def = (o, k, g) => { try { Object.defineProperty(o, k, { get: g, configurable: true }); } catch (e) {} };
      def(document, 'fullscreenElement', () => state.el);
      def(document, 'webkitFullscreenElement', () => state.el);
      def(document, 'webkitCurrentFullScreenElement', () => state.el);
      def(document, 'fullscreenEnabled', () => true);
      def(document, 'webkitFullscreenEnabled', () => true);
      def(document, 'webkitIsFullScreen', () => !!state.el);
      def(HTMLVideoElement.prototype, 'webkitSupportsFullscreen', () => true);
      def(HTMLVideoElement.prototype, 'webkitDisplayingFullscreen', () => !!state.el);

      // Uygulamadan çağrılır: YouTube'un kendi tam ekranını tetikle.
      window.konsolYTFullscreen = async function (on) {
        if (!on) { if (state.el) { exit(); return 'exited'; } return 'none'; }
        if (state.el) return 'already';
        const btn = document.querySelector('.ytp-fullscreen-button, button.fullscreen-icon, .fullscreen-icon, button[aria-label*="ull screen"], button[aria-label*="am ekran"]');
        if (btn) { btn.click(); await new Promise(r => setTimeout(r, 300)); if (state.el) return 'button'; }
        const player = document.querySelector('#movie_player, .html5-video-player, #player-container-id');
        for (const target of [player, document]) {
          if (!target) continue;
          for (const type of ['keydown', 'keyup']) {
            target.dispatchEvent(new KeyboardEvent(type, { key: 'f', code: 'KeyF', keyCode: 70, which: 70, bubbles: true }));
          }
        }
        await new Promise(r => setTimeout(r, 300));
        if (state.el) return 'fkey';
        const v = document.querySelector('video');
        if (v) { enter(playerOf(v)); return 'direct'; }
        return 'none';
      };
    })();
    """#

    /// Sayfanın yerleşim genişliğini araç ekranındaki görünümün genişliğine kilitler.
    /// Aksi halde sayfa ~980 px'e yerleşip küçültülüyor ve kenarlardan taşıyordu.
    static let viewportScript = WKUserScript(source: viewportSource, injectionTime: .atDocumentEnd, forMainFrameOnly: true)

    private static let viewportSource = #"""
    (function () {
      window.konsolViewport = function (w) {
        window.__konsolVW = w;
        let m = document.querySelector('meta[name="viewport"]');
        if (!m) { m = document.createElement('meta'); m.name = 'viewport'; (document.head || document.documentElement).appendChild(m); }
        const c = 'width=' + Math.round(w) + ', initial-scale=1, maximum-scale=1, user-scalable=no';
        if (m.content !== c) m.content = c;
      };
      // YouTube'un "Uygulamayı aç" düğmesi ve tanıtım şeritleri araç ekranında yer kaplamasın.
      if (location.host.endsWith('youtube.com')) {
        const hideAppPromos = () => {
          document.querySelectorAll('button, a, ytm-button-renderer').forEach(el => {
            const t = (el.innerText || '').trim().toLowerCase();
            if (t === 'open app' || t === 'uygulamayı aç' || t === 'uygulamada aç') {
              (el.closest('ytm-button-renderer') || el).style.display = 'none';
            }
          });
          document.querySelectorAll('ytm-mealbar-promo-renderer, ytm-statement-banner-renderer, ytm-promoted-sparkles-web-renderer')
            .forEach(el => el.style.display = 'none');
        };
        hideAppPromos();
        setInterval(hideAppPromos, 2000);
      }
      // Site kendi meta etiketini geri yazarsa yeniden uygula.
      new MutationObserver(() => { if (window.__konsolVW) window.konsolViewport(window.__konsolVW); })
        .observe(document.head || document.documentElement, { subtree: true, childList: true, attributes: true, attributeFilter: ['content'] });
    })();
    """#

    private static let source = #"""
    (function () {
      if (window.konsolFS) return;
      // YouTube izleme sayfasında videoyu sessiz başlatıyor; araçta sesli olmalı.
      // Ana sayfadaki önizlemelere dokunmuyoruz (yalnızca /watch ve /shorts).
      const onWatch = () => /^\/(watch|shorts)/.test(location.pathname);
      document.addEventListener('play', (e) => {
        const v = e.target;
        if (v && v.tagName === 'VIDEO' && onWatch() && v.muted) { v.muted = false; v.volume = 1; }
      }, true);
      setInterval(() => {
        if (!onWatch()) return;
        const v = document.querySelector('video');
        if (v && !v.paused && v.muted) { v.muted = false; v.volume = 1; }
        // YouTube'un "sesi aç" kaplaması ses açıkken de kalabiliyor; onu da kapat.
        const u = document.querySelector('.ytp-unmute, button[aria-label*="nmute"], button[aria-label*="Sesi aç"], ytm-unmute-button, .unmute-button');
        if (u && v && !v.muted && !v.dataset.konsolUnmuted) { v.dataset.konsolUnmuted = '1'; u.click(); }
      }, 1500);
      const css = `
        html.konsol-fs.konsol-has-v, html.konsol-fs.konsol-has-v body { overflow: hidden !important; background: #000 !important; }
        html.konsol-fs.konsol-has-v body * { visibility: hidden !important; }
        html.konsol-fs .konsol-anc {
          transform: none !important; filter: none !important; backdrop-filter: none !important;
          perspective: none !important; contain: none !important; will-change: auto !important;
          container-type: normal !important;
        }
        html.konsol-fs video.konsol-v {
          visibility: visible !important; position: fixed !important; inset: 0 !important;
          width: 100vw !important; height: 100vh !important; max-width: none !important; max-height: none !important;
          margin: 0 !important; object-fit: contain !important; transform: none !important;
          z-index: 2147483647 !important; background: #000 !important; opacity: 1 !important;
        }`;
      function addStyle() {
        if (document.getElementById('konsol-style')) return;
        const s = document.createElement('style');
        s.id = 'konsol-style';
        s.textContent = css;
        (document.head || document.documentElement).appendChild(s);
      }
      // Ana oynatıcıyı seç: oynayan video, yoksa en büyük video (önizleme videolarını atla).
      function pick() {
        const vids = Array.from(document.querySelectorAll('video'));
        const playing = vids.find(v => !v.paused && v.currentTime > 0);
        if (playing) return playing;
        let best = null, area = 0;
        for (const v of vids) {
          const r = v.getBoundingClientRect();
          const a = r.width * r.height;
          if (a > area) { area = a; best = v; }
        }
        return best || vids[0] || null;
      }
      function tag() {
        addStyle();
        const v = pick();
        const h = document.documentElement;
        document.querySelectorAll('.konsol-anc').forEach(e => e.classList.remove('konsol-anc'));
        document.querySelectorAll('video.konsol-v').forEach(e => { if (e !== v) e.classList.remove('konsol-v'); });
        // Videosuz sayfada (sonuç listesi gibi) hiçbir şeyi gizleme.
        h.classList.toggle('konsol-has-v', !!v);
        if (!v) return false;
        v.classList.add('konsol-v');
        // vh birimleri WKWebView yeniden boyutlanınca güncellenmeyebiliyor; piksel ver.
        if (v.dataset.konsolStyle === undefined) v.dataset.konsolStyle = v.getAttribute('style') || '';
        v.style.setProperty('width', window.innerWidth + 'px', 'important');
        v.style.setProperty('height', window.innerHeight + 'px', 'important');
        v.style.setProperty('left', '0px', 'important');
        v.style.setProperty('top', '0px', 'important');
        for (let p = v.parentElement; p && p !== h; p = p.parentElement) p.classList.add('konsol-anc');
        return true;
      }
      let timer = null;
      window.addEventListener('resize', () => {
        if (document.documentElement.classList.contains('konsol-fs')) tag();
      });
      // Tam ekran: sayfadaki her şeyi (YouTube başlığı, oynatıcı düğmeleri, yazılar) gizle,
      // yalnızca video kalsın. Konum değiştirmiyoruz; büyütmeyi uygulama yerel olarak yapıyor.
      const hideCss = `
        html.konsol-hide, html.konsol-hide body { background: #000 !important; }
        html.konsol-hide body * { visibility: hidden !important; }
        html.konsol-hide video.konsol-v { visibility: visible !important; }
        /* Videonun kendisi ekranı kaplar: gerçek çözünürlükte çizilir, oran korunur (kırpma yok). */
        html.konsol-hide body * { transform: none !important; contain: none !important;
          will-change: auto !important; filter: none !important; }
        /* Videonun üst öğeleri onu kırpmasın ya da kendine hapsetmesin (ekran sabit konum için şart). */
        html.konsol-hide .konsol-anc {
          overflow: visible !important; contain: none !important; content-visibility: visible !important;
          container-type: normal !important; transform: none !important; filter: none !important;
          perspective: none !important; backdrop-filter: none !important; -webkit-backdrop-filter: none !important;
          clip-path: none !important; mask: none !important; -webkit-mask: none !important;
          will-change: auto !important; isolation: auto !important; }
        html.konsol-hide video.konsol-v {
          position: fixed !important; left: var(--konsol-x, 0px) !important; top: var(--konsol-y, 0px) !important;
          width: var(--konsol-w, 100vw) !important; height: var(--konsol-h, 100vh) !important;
          right: auto !important; bottom: auto !important; inset: auto !important;
          left: var(--konsol-x, 0px) !important; top: var(--konsol-y, 0px) !important;
          max-width: none !important; max-height: none !important; margin: 0 !important;
          object-fit: contain !important; background: #000 !important; z-index: 2147483647 !important; }`;
      window.konsolHide = function (on, box) {
        let st = document.getElementById('konsol-hide-style');
        if (!st) {
          st = document.createElement('style');
          st.id = 'konsol-hide-style';
          st.textContent = hideCss;
          (document.head || document.documentElement).appendChild(st);
        }
        const h = document.documentElement;
        if (!on) {
          h.classList.remove('konsol-hide');
          ['--konsol-x', '--konsol-y', '--konsol-w', '--konsol-h'].forEach(k => h.style.removeProperty(k));
          document.querySelectorAll('video.konsol-v').forEach(v => v.classList.remove('konsol-v'));
          document.querySelectorAll('.konsol-anc').forEach(e => e.classList.remove('konsol-anc'));
          return false;
        }
        const v = pick();
        // Görünen alanın gerçek konumu ve boyutu (uygulama her seferinde araç ekranına göre verir).
        const b = box || { x: 0, y: 0, w: window.innerWidth, h: window.innerHeight, pw: window.innerWidth };
        // pt → CSS px (sayfa ölçeği 1 değilse de doğru yer).
        const k = b.pw > 0 ? window.innerWidth / b.pw : 1;
        h.style.setProperty('--konsol-x', (b.x * k) + 'px');
        h.style.setProperty('--konsol-y', (b.y * k) + 'px');
        h.style.setProperty('--konsol-w', (b.w * k) + 'px');
        h.style.setProperty('--konsol-h', (b.h * k) + 'px');
        document.querySelectorAll('video.konsol-v').forEach(e => { if (e !== v) e.classList.remove('konsol-v'); });
        document.querySelectorAll('.konsol-anc').forEach(e => e.classList.remove('konsol-anc'));
        if (v) {
          v.classList.add('konsol-v');
          for (let a = v.parentElement; a && a !== document.documentElement; a = a.parentElement) a.classList.add('konsol-anc');
        }
        h.classList.add('konsol-hide');
        return !!v;
      };
      // Yerel yakınlaştırma için: ana videonun sayfadaki konumu.
      window.konsolVideoRect = function () {
        const v = pick();
        if (!v) return null;
        let r = v.getBoundingClientRect();
        if (r.width < 20 || r.height < 20) return null;
        // Video görünen alanın dışındaysa (sayfa kaydırılmış) önce görünür yap:
        // WebKit ekran dışındaki içeriği çizmez, yakınlaştırma boş alanı büyütür.
        if (r.top < 0 || r.bottom > window.innerHeight + 1) {
          window.scrollBy(0, r.top);
          r = v.getBoundingClientRect();
        }
        return { x: r.left, y: r.top, w: r.width, h: r.height, iw: window.innerWidth,
                 vw: v.videoWidth || 0, vh: v.videoHeight || 0 };
      };
      window.konsolFS = function (on) {
        const h = document.documentElement;
        if (on) {
          h.classList.add('konsol-fs');
          if (!timer) timer = setInterval(tag, 1000);
          window.scrollTo(0, 0);
          return tag();
        }
        h.classList.remove('konsol-fs', 'konsol-has-v');
        document.querySelectorAll('video').forEach(v => {
          if (v.dataset.konsolStyle !== undefined) {
            v.setAttribute('style', v.dataset.konsolStyle);
            delete v.dataset.konsolStyle;
          }
          v.classList.remove('konsol-v');
        });
        window.dispatchEvent(new Event('resize'));
        if (timer) { clearInterval(timer); timer = null; }
        return false;
      };
    })();
    """#
}
