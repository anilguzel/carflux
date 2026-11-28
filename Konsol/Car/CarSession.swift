import UIKit
import CarPlay
import Combine

enum CarMode: CaseIterable {
    case browser, map, tv
    var title: String {
        switch self { case .browser: return "YouTube"; case .map: return "Harita"; case .tv: return "TV" }
    }
    var icon: String {
        switch self { case .browser: return "play.rectangle.fill"; case .map: return "map.fill"; case .tv: return "tv.fill" }
    }
}

/// Araç ekranının durumu: mod, park izni, CarPlay şablonu ve butonları.
final class CarSession: NSObject, ObservableObject {
    static let shared = CarSession()

    @Published var mode: CarMode = .map {
        didSet {
            if mode == .browser { browser.loadHomeIfNeeded(); if TVPlayer.shared.active { TVPlayer.shared.deactivate() } }
            if mode == .tv { browser.pause() }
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
    enum CarSearchKind { case video, place, channel }
    var carSearchKind: CarSearchKind = .video

    // Navigasyon (CarSession+Navigation.swift)
    var currentTrip: CPTrip?
    var navSession: CPNavigationSession?
    var currentManeuver: CPManeuver?

    private var bag = Set<AnyCancellable>()
    private var modeButtons: [CarMode: CPBarButton] = [:]
    private var contextButton: CPBarButton?
    private var recycleButton: CPBarButton?
    private var lastContextKey = "-"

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

        TVPlayer.shared.$channel
            .map { $0?.id }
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
        vc.host(tv: TVPlayer.shared.player)
        carConnected = true
        refresh()
    }

    func detach() {
        browser.webView.removeFromSuperview()
        modeButtons = [:]
        contextButton = nil
        recycleButton = nil
        lastContextKey = "-"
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
        let showTV = mode == .tv && videoAllowed
        carVC?.apply(showBrowser: showBrowser, showTV: showTV, hint: bannerHint)
        // TV her zaman tam ekran: çubuklar kendiliğinden gizlenir.
        applyImmersive((showBrowser && browser.videoFullscreen) || (showTV && TVPlayer.shared.channel != nil))
        rebuildButtons()
    }

    private var bannerHint: String? {
        if mode == .tv && videoAllowed && TVPlayer.shared.channel == nil {
            return IPTVService.shared.isConfigured ? "Kanal seçmek için sağdaki liste düğmesine bas"
                                                   : "TV için telefonda TV sekmesinden hesabını ekle"
        }
        guard mode != .map, !videoAllowed else { return nil }
        let name = mode == .tv ? (TVPlayer.shared.channel?.name ?? "") : browser.title
        let title = name.isEmpty ? "" : "\n\(name)"
        if !LocationService.shared.hasFix {
            return "Konum alınamıyor, görüntü kapalı (ses devam ediyor)" + title
        }
        if canConfirmPark {
            return "Araç durdu. Görüntü için üstteki \"Park halindeyim\" butonuna bas" + title
        }
        return "🔊 Sürüşte yalnızca ses" + title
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
        // Üst çubuk — üç sabit simge, yerleri hiç değişmez:
        // Sol: Harita, YouTube   Sağ (en sağda): TV.
        // TV'nin yanında yalnızca gerektiğinde: Bitir (navigasyonda) ya da Park halindeyim.
        // Açık bölümün simgesi dolu, diğerleri boş. Harita kaydırma parmakla; "Ara" sağ alttaki ilk düğme.
        // Bölüm düğmeleri bir kez yaratılır, sonra yalnızca görünüşü güncellenir.
        // Her seferinde yeniden yaratmak CarPlay'in odağını ilk düğmeye (Harita) atıyordu.
        for m in CarMode.allCases {
            let b = modeButtons[m] ?? {
                let nb = CPBarButton(image: modeImage(m, selected: false)) { [weak self] _ in
                    guard let self, self.mode != m else { return }
                    self.switchMode(to: m)
                }
                modeButtons[m] = nb
                return nb
            }()
            // Açık bölüm: açık mavi zemin + kalın simge. Diğerleri: zeminsiz, ince.
            b.image = modeImage(m, selected: mode == m)
            b.buttonStyle = mode == m ? .rounded : .none
        }
        let leading = [modeButtons[.map]!, modeButtons[.browser]!]
        // Aynı düğmelerle yeniden atanır: görünüş tazelenir, odak yerinde kalır.
        map.leadingNavigationBarButtons = leading
        updateMapButtons()

        var trailing = [modeButtons[.tv]!]
        let contextKey: String
        if NavigationManager.shared.isNavigating {
            contextKey = "bitir"
        } else if mode != .map && canConfirmPark {
            contextKey = "park"
        } else {
            contextKey = ""
        }
        if contextKey != lastContextKey || contextButton == nil {
            lastContextKey = contextKey
            switch contextKey {
            case "bitir": contextButton = CPBarButton(title: "Bitir") { _ in NavigationManager.shared.stop() }
            case "park": contextButton = CPBarButton(title: "Park halindeyim") { [weak self] _ in self?.confirmPark() }
            default: contextButton = nil
            }
        }
        if let c = contextButton {
            trailing.append(c)
        } else {
            // Acil durum: bellek yenile (donma/kasma olursa).
            if recycleButton == nil {
                recycleButton = CPBarButton(image: UIImage(systemName: "arrow.clockwise.circle",
                                                           withConfiguration: UIImage.SymbolConfiguration(pointSize: 20)) ?? UIImage()) { _ in
                    MemoryGuard.shared.recycle()
                }
            }
            trailing.append(recycleButton!)
        }
        map.trailingNavigationBarButtons = trailing
    }

    private func modeImage(_ m: CarMode, selected: Bool) -> UIImage {
        let name: String
        switch m {
        case .browser: name = selected ? "play.circle.fill" : "play.circle"
        case .map: name = selected ? "location.circle.fill" : "location.circle"
        case .tv: name = selected ? "tv.circle.fill" : "tv.circle"
        }
        let cfg = UIImage.SymbolConfiguration(pointSize: 20, weight: .regular)
        return UIImage(systemName: name, withConfiguration: cfg) ?? UIImage()
    }

    /// Bölüm seçimi (araç ekranı).
    func showModePicker() {
        guard let ic = interfaceController else { return }
        let items: [CPListItem] = CarMode.allCases.map { m in
            let li = CPListItem(text: m.title, detailText: m == mode ? "Şu an açık" : nil, image: UIImage(systemName: m.icon))
            li.handler = { [weak self] _, done in
                ic.popTemplate(animated: true, completion: { _, _ in })
                done()
                self?.switchMode(to: m)
            }
            return li
        }
        ic.pushTemplate(CPListTemplate(title: "Bölüm", sections: [CPListSection(items: items)]), animated: true, completion: { _, _ in })
    }

    func switchMode(to m: CarMode) {
        mode = m
        // YouTube'da liste otomatik açılmaz; sayfa olduğu gibi gelir (liste sağdaki düğmede).
        // TV'de hiç kanal açılmamışsa boş ekran yerine kanal listesi gelir.
        // Üst çubuk yeniden kurulurken şablon eklemek sessizce düşebiliyor; kısa bekle.
        if m == .tv && videoAllowed && TVPlayer.shared.channel == nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                #if DEBUG
                print("TVLIST mode=\(String(describing: self?.mode)) ch=\(TVPlayer.shared.channel?.name ?? "nil") tpl=\(self?.interfaceController?.templates.count ?? -1) n=\(IPTVService.shared.channels.count) cfg=\(IPTVService.shared.isConfigured)")
                #endif
                guard let self, self.mode == .tv, TVPlayer.shared.channel == nil,
                      (self.interfaceController?.templates.count ?? 0) <= 1 else { return }
                self.showChannelList()
            }
        }
    }

    func interfaceControllerPopToRoot() {
        guard let ic = interfaceController, ic.templates.count > 1 else { return }
        ic.popToRootTemplate(animated: false, completion: { _, _ in })
    }
}
