import UIKit
import CarPlay
import Combine

enum CarMode { case map, browser }

/// Araç ekranının durumu: mod, park izni, CarPlay şablonu ve butonları.
final class CarSession: NSObject, ObservableObject {
    static let shared = CarSession()

    @Published var mode: CarMode = .map {
        didSet {
            if mode == .browser { browser.loadHomeIfNeeded() }
            if mode == .map && !NavigationManager.shared.isNavigating { carVC?.recenter() }
            refresh()
        }
    }
    @Published private(set) var carConnected = false

    let browser = BrowserController()

    private(set) var gate = ParkGate()
    #if targetEnvironment(simulator)
    /// Yalnızca simülatör derlemesinde var: test için park onayı ve bekleme yok.
    /// Sürüş modunu denemek için telefondaki "Sürüş modunu dene" anahtarı.
    /// Gerçek iPhone derlemesine hiç girmez.
    @Published var simulatorDriving = false { didSet { refresh() } }
    var videoAllowed: Bool { !simulatorDriving }
    var canConfirmPark: Bool { false }
    var isStationary: Bool { !simulatorDriving }
    #else
    var videoAllowed: Bool { gate.videoAllowed }
    var canConfirmPark: Bool { gate.canConfirm }
    var isStationary: Bool { gate.stationary }
    #endif

    private(set) weak var carVC: CarViewController?
    private(set) weak var mapTemplate: CPMapTemplate?
    private(set) weak var carScene: CPTemplateApplicationScene?
    private(set) weak var interfaceController: CPInterfaceController?

    // Dokunmatik (CarSession+Touch.swift)
    var lastPan: CGPoint = .zero
    var carSearchText = ""
    enum CarSearchKind { case video, place }
    var carSearchKind: CarSearchKind = .video

    // Navigasyon (CarSession+Navigation.swift)
    var currentTrip: CPTrip?
    var navSession: CPNavigationSession?
    var currentManeuver: CPManeuver?

    private var bag = Set<AnyCancellable>()

    override init() {
        super.init()
        LocationService.shared.$isStationary
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] still in
                self?.gate.update(stationary: still)
                self?.refresh()
            }
            .store(in: &bag)

        LocationService.shared.$location
            .map { $0 != nil }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)

        browser.$videoFullscreen
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)

        browser.$title
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)

        NavigationManager.shared.$isNavigating
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)
    }

    // MARK: Bağlantı

    func attach(scene: CPTemplateApplicationScene, interfaceController ic: CPInterfaceController,
                carVC vc: CarViewController, mapTemplate map: CPMapTemplate) {
        carScene = scene
        interfaceController = ic
        carVC = vc
        mapTemplate = map
        map.mapDelegate = self
        map.automaticallyHidesNavigationBar = false


        vc.loadViewIfNeeded()
        vc.host(webView: browser.webView)
        carConnected = true
        refresh()
    }

    func detach() {
        browser.webView.removeFromSuperview()
        carScene = nil
        carVC = nil
        mapTemplate = nil
        navSession = nil
        currentManeuver = nil
        currentTrip = nil
        carConnected = false
    }

    // MARK: Diğer uygulamalar

    /// URL'yi araç ekranı üzerinden açmayı dener (örn. Google Maps'in CarPlay arayüzü).
    func openOnCar(_ url: URL, completion: @escaping (Bool) -> Void) {
        guard let scene = carScene else { completion(false); return }
        scene.open(url, options: nil) { ok in
            DispatchQueue.main.async { completion(ok) }
        }
    }

    // MARK: Park

    func confirmPark() {
        guard gate.confirm() else { return }
        refresh()
    }

    // MARK: Trackpad (yalnızca görüntü açıkken; kör tıklama yok)

    private var pointerActive: Bool { mode == .browser && videoAllowed && carVC != nil }

    func moveCursor(dx: CGFloat, dy: CGFloat) {
        guard pointerActive else { return }
        carVC?.moveCursor(dx: dx, dy: dy)
    }

    func click() {
        guard pointerActive, let p = carVC?.cursorPoint else { return }
        browser.click(at: p)
    }

    func scroll(dy: CGFloat) {
        guard pointerActive, let p = carVC?.cursorPoint else { return }
        browser.scroll(by: dy, at: p)
    }

    // MARK: Görünüm

    func refresh() {
        objectWillChange.send()
        let showBrowser = mode == .browser && videoAllowed
        carVC?.apply(showBrowser: showBrowser, hint: bannerHint)
        applyImmersive(showBrowser && browser.videoFullscreen)
        rebuildButtons()
    }

    private var bannerHint: String? {
        guard mode == .browser, !videoAllowed else { return nil }
        let title = browser.title.isEmpty ? "" : "\n\(browser.title)"
        if !LocationService.shared.hasFix {
            return "Konum alınamıyor, görüntü kapalı (ses devam ediyor)" + title
        }
        if canConfirmPark {
            return "Araç durdu. Görüntü için üstteki \"Park halindeyim\" butonuna bas" + title
        }
        return "Görüntü park halindeyken açılır, ses devam ediyor" + title
    }

    /// Tam ekran video: çubuklar birkaç saniye sonra kendiliğinden gizlenir,
    /// ekrana dokununca geri gelir; video tüm alanı kullanır.
    private func applyImmersive(_ on: Bool) {
        carVC?.setFullBleed(on)
        guard let map = mapTemplate else { return }
        map.automaticallyHidesNavigationBar = on
        map.hidesButtonsWithNavigationBar = on
    }

    func rebuildButtons() {
        guard let map = mapTemplate else { return }
        let toggle = CPBarButton(title: mode == .map ? "YouTube" : "Harita") { [weak self] _ in
            guard let self else { return }
            self.mode = (self.mode == .map) ? .browser : .map
            // Araçtan YouTube'a geçince doğrudan dokunulabilir listeyi aç: sayfada gezinmeye gerek kalmasın.
            if self.mode == .browser && self.videoAllowed && !self.browser.videoFullscreen {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                    guard let self, self.mode == .browser else { return }
                    self.showVideoList()
                }
            }
        }
        let panning = map.isPanningInterfaceVisible
        let panButton = CPBarButton(title: panning ? "Bitti" : "Kaydır") { [weak map] _ in
            guard let map else { return }
            if map.isPanningInterfaceVisible { map.dismissPanningInterface(animated: true) }
            else { map.showPanningInterface(animated: true) }
        }
        var leading = [toggle]
        if mode == .browser && videoAllowed {
            leading.append(CPBarButton(title: "Ara") { [weak self] _ in self?.presentCarSearch(kind: .video) })
        } else if mode == .map {
            leading.append(panButton)
        }
        map.leadingNavigationBarButtons = leading
        updateMapButtons()

        var trailing: [CPBarButton] = []
        if NavigationManager.shared.isNavigating {
            trailing.append(CPBarButton(title: "Bitir") { _ in NavigationManager.shared.stop() })
        }
        if mode == .browser && videoAllowed {
            trailing.append(panButton)
        } else if mode == .map && trailing.count < 2 {
            trailing.append(CPBarButton(title: "Nereye?") { [weak self] _ in self?.presentCarSearch(kind: .place) })
        }
        if mode == .browser && canConfirmPark {
            trailing.append(CPBarButton(title: "Park halindeyim") { [weak self] _ in self?.confirmPark() })
        }
        map.trailingNavigationBarButtons = trailing
    }
}
