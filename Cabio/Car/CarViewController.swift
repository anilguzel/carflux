import UIKit
import MapKit
import AVFoundation

/// Araç ekranına çizilen görünüm: harita + tarayıcı + imleç.
/// Tarayıcı yalnızca görüntü izni varken görünür. Aksi halde harita tarayıcının
/// üstünü tamamen kapatır; sayfa arkada çalışmaya (ses) devam eder.
final class CarViewController: UIViewController, MKMapViewDelegate {
    private let browserContainer = UIView()
    private var tvView: TVPlayerView?
    private let mapView = MKMapView()
    private let cursorView = UIView()
    private let banner = PaddedLabel()

    /// İmleç, tarayıcı görünümünün koordinatlarında.
    private(set) var cursorPoint: CGPoint?
    private var cursorFade: Timer?
    private var safeConstraints: [NSLayoutConstraint] = []
    private var fullConstraints: [NSLayoutConstraint] = []
    private var fullBleed = false
    private var lastBrowserSize: CGSize = .zero

    /// Tam ekran videoda tarayıcı, çubukların altına da uzanarak tüm ekranı kullanır.
    func setFullBleed(_ on: Bool) {
        guard on != fullBleed, !safeConstraints.isEmpty else { return }
        fullBleed = on
        NSLayoutConstraint.deactivate(on ? safeConstraints : fullConstraints)
        NSLayoutConstraint.activate(on ? fullConstraints : safeConstraints)
        UIView.animate(withDuration: 0.25) { self.view.layoutIfNeeded() }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        browserContainer.backgroundColor = .black
        browserContainer.clipsToBounds = true

        mapView.delegate = self
        mapView.showsUserLocation = true
        mapView.userTrackingMode = .follow

        banner.font = .systemFont(ofSize: 15, weight: .semibold)
        banner.textColor = .white
        banner.backgroundColor = UIColor.black.withAlphaComponent(0.75)
        banner.layer.cornerRadius = 10
        banner.clipsToBounds = true
        banner.numberOfLines = 2
        banner.isHidden = true

        cursorView.frame = CGRect(x: 0, y: 0, width: 18, height: 18)
        cursorView.layer.cornerRadius = 9
        cursorView.backgroundColor = UIColor.white.withAlphaComponent(0.85)
        cursorView.layer.borderColor = UIColor.black.cgColor
        cursorView.layer.borderWidth = 2
        cursorView.isUserInteractionEnabled = false
        cursorView.isHidden = true
        cursorView.alpha = 0

        // Sıra önemli: harita tarayıcının üstünde, bant en üstte.
        [browserContainer, mapView, banner].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview($0)
        }
        browserContainer.addSubview(cursorView)

        let safe = view.safeAreaLayoutGuide
        safeConstraints = [
            // Görünüm tüm genişliği kullanır; kenar çubuğu altındaki şerit için sayfa
            // BrowserController.leftInset kadar sağa itilir.
            browserContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            browserContainer.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            browserContainer.topAnchor.constraint(equalTo: safe.topAnchor),
            browserContainer.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
        ]
        fullConstraints = [
            browserContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            browserContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            browserContainer.topAnchor.constraint(equalTo: view.topAnchor),
            browserContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ]
        NSLayoutConstraint.activate(safeConstraints)
        NSLayoutConstraint.activate([

            mapView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            mapView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            mapView.topAnchor.constraint(equalTo: view.topAnchor),
            mapView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            banner.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 12),
            banner.trailingAnchor.constraint(lessThanOrEqualTo: safe.trailingAnchor, constant: -12),
            banner.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -12),
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutWebView()
        let size = browserContainer.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        // İlk yerleşimde ortala; boyut değişirse ekranda tut.
        let p = cursorPoint ?? CGPoint(x: size.width / 2, y: size.height / 2)
        setCursor(p)
        if size != lastBrowserSize {
            lastBrowserSize = size
            DispatchQueue.main.async { CarSession.shared.browser.fitToWidth() }
        }
    }

    private weak var hostedWebView: UIView?

    func host(webView: UIView) {
        webView.removeFromSuperview()
        webView.alpha = 1
        webView.isUserInteractionEnabled = true
        // Tam ekranda dönüşüm (yakınlaştırma) uygulandığı için frame değil bounds/center ile yerleştirilir.
        webView.autoresizingMask = []
        browserContainer.insertSubview(webView, at: 0)
        hostedWebView = webView
        layoutWebView()
    }

    private func layoutWebView() {
        guard let wv = hostedWebView else { return }
        let b = browserContainer.bounds
        if wv.bounds.size != b.size { wv.bounds = CGRect(origin: .zero, size: b.size) }
        wv.center = CGPoint(x: b.midX, y: b.midY)
    }

    /// `hint` doluysa harita üstünde neden görüntü olmadığını anlatan bant gösterilir.
    func host(tv player: AVPlayer) {
        guard tvView == nil else { return }
        let v = TVPlayerView(player: player)
        v.isHidden = true
        v.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(v, belowSubview: mapView)
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            v.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            v.topAnchor.constraint(equalTo: view.topAnchor),
            v.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        tvView = v
    }

    func apply(showBrowser: Bool, showTV: Bool = false, hint: String?) {
        mapView.isHidden = showBrowser || showTV
        browserContainer.isHidden = showTV
        tvView?.isHidden = !showTV
        cursorView.isHidden = !showBrowser
        banner.text = hint
        banner.isHidden = (hint == nil)
    }

    // MARK: İmleç

    func moveCursor(dx: CGFloat, dy: CGFloat) {
        guard let p = cursorPoint else { return }
        setCursor(CGPoint(x: p.x + dx, y: p.y + dy), reveal: true)
    }

    private func setCursor(_ p: CGPoint, reveal: Bool = false) {
        let size = browserContainer.bounds.size
        let clamped = CGPoint(x: min(max(0, p.x), max(0, size.width - 1)),
                              y: min(max(0, p.y), max(0, size.height - 1)))
        cursorPoint = clamped
        cursorView.center = clamped
        browserContainer.bringSubviewToFront(cursorView)
        // İmleç yalnızca trackpad kullanılırken görünür, 3 sn sonra kaybolur.
        guard reveal else { return }
        cursorView.alpha = 1
        cursorFade?.invalidate()
        cursorFade = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
            UIView.animate(withDuration: 0.4) { self?.cursorView.alpha = 0 }
        }
    }

    // MARK: Harita

    /// Araç ekranında sürükleme (CPMapTemplate pan) → haritayı kaydır.
    func panMap(by d: CGPoint) {
        mapView.userTrackingMode = .none
        let p = CGPoint(x: mapView.bounds.midX - d.x, y: mapView.bounds.midY - d.y)
        mapView.setCenter(mapView.convert(p, toCoordinateFrom: mapView), animated: false)
    }

    /// Kamera yüksekliğini değiştirerek yakınlaştırır; konum takibi açıkken de çalışır
    /// (bölge ayarlamak takip modunda hemen geri alınıyordu).
    func zoomMap(in zoomIn: Bool) {
        // Konum takibi açıkken harita yakınlığı hemen geri alınıyordu. Takip
        // yalnız merkezi tutsun diye kapatıp merkezi elle koruyoruz; "konumum" düğmesi takibi geri açar.
        let center = mapView.userTrackingMode != .none ? (mapView.userLocation.location?.coordinate ?? mapView.centerCoordinate)
                                                      : mapView.centerCoordinate
        mapView.setUserTrackingMode(.none, animated: false)
        let k = zoomIn ? 0.5 : 2.0
        let span = mapView.region.span
        let lat = min(max(span.latitudeDelta * k, 0.0015), 60)
        let lon = min(max(span.longitudeDelta * k, 0.0015), 60)
        mapView.setRegion(MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: lat, longitudeDelta: lon)),
                          animated: true)
    }

    var browserCenter: CGPoint { CGPoint(x: browserContainer.bounds.midX, y: browserContainer.bounds.midY) }

    func recenter() { mapView.setUserTrackingMode(.follow, animated: true) }
    func follow() { mapView.setUserTrackingMode(.followWithHeading, animated: true) }

    func showRoute(_ route: MKRoute) {
        mapView.removeOverlays(mapView.overlays)
        mapView.addOverlay(route.polyline)
        mapView.setVisibleMapRect(route.polyline.boundingMapRect,
                                  edgePadding: UIEdgeInsets(top: 60, left: 60, bottom: 60, right: 60),
                                  animated: true)
    }

    func clearRoute() {
        mapView.removeOverlays(mapView.overlays)
        recenter()
    }

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
        let r = MKPolylineRenderer(polyline: line)
        r.strokeColor = .systemBlue
        r.lineWidth = 7
        return r
    }
}

final class PaddedLabel: UILabel {
    var insets = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: insets)) }
    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + insets.left + insets.right, height: s.height + insets.top + insets.bottom)
    }
}
