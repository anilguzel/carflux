import UIKit
import CarPlay
import MapKit

/// NavigationManager'ın araç ekranına yansıması (rota önizleme, manevralar, tahminler).
extension CarSession {
    func showTripPreview(destination: MKMapItem, routes: [MKRoute]) {
        guard let map = mapTemplate, let first = routes.first else { return }
        mode = .map
        let choices: [CPRouteChoice] = routes.enumerated().map { i, r in
            let info = NavigationManager.describe(r)
            let c = CPRouteChoice(summaryVariants: [r.name.isEmpty ? "Rota \(i + 1)" : r.name],
                                  additionalInformationVariants: [info],
                                  selectionSummaryVariants: [info])
            c.userInfo = i
            return c
        }
        let trip = CPTrip(origin: MKMapItem.forCurrentLocation(), destination: destination, routeChoices: choices)
        currentTrip = trip
        let text = CPTripPreviewTextConfiguration(startButtonTitle: "Başlat",
                                                  additionalRoutesButtonTitle: "Diğer rotalar",
                                                  overviewButtonTitle: "Genel bakış")
        map.showTripPreviews([trip], textConfiguration: text)
        carVC?.showRoute(first)
    }

    /// Yeni yolculuk: önizlemeyi kapatır, CarPlay navigasyon oturumunu başlatır.
    func beginNavigation(route: MKRoute) {
        mode = .map
        carVC?.showRoute(route)
        carVC?.follow()
        // Telefondan başlatıldıysa araçta önizleme hiç açılmamış olabilir: yolculuğu burada kur.
        if currentTrip == nil, let dest = NavigationManager.shared.destination {
            currentTrip = CPTrip(origin: MKMapItem.forCurrentLocation(), destination: dest,
                                 routeChoices: [CPRouteChoice(summaryVariants: [route.name],
                                                              additionalInformationVariants: [NavigationManager.describe(route)],
                                                              selectionSummaryVariants: [])])
        }
        guard navSession == nil, let map = mapTemplate, let trip = currentTrip else { return }
        map.hideTripPreviews()
        navSession = map.startNavigationSession(for: trip)
        rebuildButtons()
    }

    /// Yeniden rota: mevcut oturum korunur, sadece çizgi değişir.
    func reroute(to route: MKRoute) {
        carVC?.showRoute(route)
        carVC?.follow()
    }

    func setManeuver(_ text: String, distance: CLLocationDistance) {
        guard let session = navSession else { return }
        let m = CPManeuver()
        m.instructionVariants = [text]
        m.symbolImage = UIImage(systemName: Self.symbol(for: text))
        m.initialTravelEstimates = Self.estimates(distance, 0)
        session.upcomingManeuvers = [m]
        currentManeuver = m
    }

    func updateManeuver(distance: CLLocationDistance) {
        guard let session = navSession, let m = currentManeuver else { return }
        session.updateEstimates(Self.estimates(distance, 0), for: m)
    }

    func updateTrip(meters: CLLocationDistance, seconds: TimeInterval) {
        guard let map = mapTemplate, let trip = currentTrip else { return }
        map.updateEstimates(Self.estimates(meters, seconds), for: trip)
    }

    func endNavigation() {
        navSession?.finishTrip()
        navSession = nil
        currentManeuver = nil
        currentTrip = nil
        mapTemplate?.hideTripPreviews()
        carVC?.clearRoute()
        rebuildButtons()
    }

    private static func estimates(_ meters: CLLocationDistance, _ seconds: TimeInterval) -> CPTravelEstimates {
        // 1 km üstünde kilometre göster (19.553 metre yerine 19,6 km).
        let m = max(0, meters)
        let d = m >= 1000 ? Measurement(value: (m / 100).rounded() / 10, unit: UnitLength.kilometers)
                          : Measurement(value: (m / 10).rounded() * 10, unit: UnitLength.meters)
        return CPTravelEstimates(distanceRemaining: d, timeRemaining: max(0, seconds))
    }

    static func symbol(for text: String) -> String {
        let t = text.lowercased(with: Locale(identifier: "tr_TR"))
        if t.contains("kavşak") || t.contains("döner") || t.contains("roundabout") { return "arrow.triangle.turn.up.right.circle" }
        if t.contains("u dönüş") || t.contains("u-turn") || t.contains("make a u") { return "arrow.uturn.down" }
        if t.contains("sağ") || t.contains("right") { return "arrow.turn.up.right" }
        if t.contains("sol") || t.contains("left") { return "arrow.turn.up.left" }
        if t.contains("hedef") || t.contains("varış") || t.contains("destination") || t.contains("arrive") { return "mappin.circle" }
        return "arrow.up"
    }
}

extension CarSession: CPMapTemplateDelegate {
    func mapTemplate(_ mapTemplate: CPMapTemplate, selectedPreviewFor trip: CPTrip, using routeChoice: CPRouteChoice) {
        guard let i = routeChoice.userInfo as? Int, NavigationManager.shared.routes.indices.contains(i) else { return }
        carVC?.showRoute(NavigationManager.shared.routes[i])
    }

    func mapTemplate(_ mapTemplate: CPMapTemplate, startedTrip trip: CPTrip, using routeChoice: CPRouteChoice) {
        NavigationManager.shared.start(routeIndex: (routeChoice.userInfo as? Int) ?? 0)
    }

    func mapTemplateDidCancelNavigation(_ mapTemplate: CPMapTemplate) {
        // Sistem oturumu zaten kapattı; tekrar finishTrip çağırma.
        navSession = nil
        currentManeuver = nil
        NavigationManager.shared.stop()
    }
}

// MARK: - Dokunmatik (eski CarSession+Touch.swift)

/// Araç ekranının dokunmatiğiyle kullanım:
/// - Sürükleme: tarayıcıda sayfayı, haritada haritayı kaydırır
/// - Harita butonları: tam ekran / küçült, video listesi, oynat-durdur
/// - "Videolar" listesi: sayfadaki videolar araçta yerel, dokunulabilir liste olarak
/// - "Ara": araç klavyesiyle YouTube araması
extension CarSession {

    // MARK: Harita butonları (ekranın sağındaki yuvarlak butonlar)

    /// Sağdaki yuvarlak butonlar — sabit düzen:
    /// Harita ekranlarında (harita modu ve sürüşte ses modu): 1 yakınlaştır, 2 uzaklaştır, 3 konumum, 4 oynat/durdur.
    /// Video ekranında: 1 tam ekran, 2 YouTube listesi, 3 (boş), 4 oynat/durdur.
    /// Oynat/durdur her zaman en altta; harita kontrolleri her zaman aynı sırada.
    /// Sağ alt düğmeler — sabit düzen: 1. her bölümde "Ara", sonra bölüme özel üç düğme.
    func updateMapButtons() {
        guard let map = mapTemplate else { return }
        let searchKind: CarSearchKind = (mode == .tv) ? .channel : (mode == .browser && videoAllowed) ? .video : .place
        let search = mapButton("magnifyingglass") { [weak self] in self?.presentCarSearch(kind: searchKind) }
        switch mode {
        case .tv:
            let tv = TVPlayer.shared
            map.mapButtons = [
                search,
                mapButton("list.bullet.rectangle") { [weak self] in self?.showChannelList() },
                mapButton("chevron.down") { tv.step(1) },
                mapButton("playpause.fill") { tv.playPause() },
            ]
        case .browser where videoAllowed:
            let fs = browser.videoFullscreen
            map.mapButtons = [
                search,
                mapButton(fs ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") { [weak self] in
                    self?.browser.toggleFullscreen()
                },
                mapButton("list.bullet.rectangle") { [weak self] in self?.showVideoList() },
                mapButton("playpause.fill") { [weak self] in self?.browser.playPause() },
            ]
        default:
            map.mapButtons = [
                search,
                mapButton("plus.magnifyingglass") { [weak self] in self?.carVC?.zoomMap(in: true) },
                mapButton("minus.magnifyingglass") { [weak self] in self?.carVC?.zoomMap(in: false) },
                mapButton("location.fill") { [weak self] in self?.carVC?.recenter() },
            ]
        }
    }

    private func mapButton(_ symbol: String, _ action: @escaping () -> Void) -> CPMapButton {
        let b = CPMapButton { _ in action() }
        let cfg = UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
        b.image = UIImage(systemName: symbol, withConfiguration: cfg)
        return b
    }

    // MARK: Video listesi

    /// YouTube menüsü: üstte gözat kısayolları, altında sayfadaki videolar (küçük resimli).
    /// Tek dokunuşla her şey; web sayfasında gezinmeye gerek kalmaz.
    func showVideoList(retries: Int = 2, emptyHint: String? = nil, videosFirst: Bool = false, title: String = "YouTube") {
        guard let ic = interfaceController else { return }
        browser.listVideos { [weak self] videos in
            guard let self else { return }
            if videos.isEmpty && retries > 0 {
                // YouTube sonuçları sayfa yüklendikten sonra çiziliyor; biraz bekle.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    self.showVideoList(retries: retries - 1, emptyHint: emptyHint, videosFirst: videosFirst, title: title)
                }
                return
            }

            // Kısa tutuldu: araç ekranında ilk bakışta videolar da görünsün. Arama üst çubukta.
            let browse: [(String, String, String)] = [
                ("Abonelikler", "play.square.stack", "https://m.youtube.com/feed/subscriptions"),
                ("Geçmiş", "clock.arrow.circlepath", "https://m.youtube.com/feed/history"),
                ("Ana sayfa", "house", "https://m.youtube.com/"),
            ]
            let browseItems: [CPListItem] = browse.map { title, icon, url in
                let li = CPListItem(text: title, detailText: nil, image: UIImage(systemName: icon))
                li.handler = { [weak self] _, done in
                    ic.popTemplate(animated: true, completion: { _, _ in })
                    done()
                    guard let self else { return }
                    if url.isEmpty { self.presentCarSearch(kind: .video); return }
                    self.openFeed(url, title: title)
                }
                return li
            }

            var sections = [CPListSection(items: browseItems, header: "Gözat", sectionIndexTitle: nil)]
            let room = max(0, CPListTemplate.maximumItemCount - browseItems.count)
            let videoItems: [CPListItem] = videos.prefix(room).map { v in
                let item = CPListItem(text: v.title, detailText: nil, image: UIImage(systemName: "play.rectangle"))
                item.handler = { [weak self] _, completion in
                    self?.play(v)
                    ic.popTemplate(animated: true, completion: { _, _ in })
                    completion()
                }
                self.loadThumbnail(v, into: item)
                return item
            }
            if !videoItems.isEmpty {
                var rows = videoItems
                if rows.count < CPListTemplate.maximumItemCount - browseItems.count {
                    // Sayfanın aşağısını yükle ve listeyi yenile.
                    let more = CPListItem(text: "Daha fazla video", detailText: nil, image: UIImage(systemName: "arrow.down.circle"))
                    more.handler = { [weak self] _, done in
                        ic.popTemplate(animated: false, completion: { _, _ in })
                        done()
                        guard let self else { return }
                        self.browser.loadMore()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                            self.showVideoList(retries: 1, videosFirst: true, title: title)
                        }
                    }
                    rows.append(more)
                }
                let sec = CPListSection(items: rows, header: videosFirst ? nil : "Bu sayfadaki videolar", sectionIndexTitle: nil)
                if videosFirst { sections.insert(sec, at: 0) } else { sections.append(sec) }
            }
            if videoItems.isEmpty, let hint = emptyHint {
                let info = CPListItem(text: "Google hesabı bağlı değil", detailText: hint,
                                      image: UIImage(systemName: "person.crop.circle.badge.exclamationmark"))
                sections.insert(CPListSection(items: [info], header: "Giriş gerekli", sectionIndexTitle: nil), at: 0)
            }
            let list = CPListTemplate(title: title, sections: sections)
            ic.pushTemplate(list, animated: true, completion: { _, _ in })
        }
    }

    /// Bir YouTube akışını aç ve videolarını listele.
    private func openFeed(_ url: String, title: String) {
        guard let u = URL(string: url) else { return }
        browser.setFullscreen(false)
        browser.open(url: u)
        mode = .browser
        let needsAccount = url.contains("/feed/") && !GoogleAccount.shared.isConnected
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            self?.showVideoList(retries: 3,
                                emptyHint: needsAccount ? "Telefonda Ayarlar → Google ile bağlan" : nil,
                                videosFirst: true, title: title)
        }
    }

    /// Listeden seçilen videoyu aç ve doğrudan tam ekran yap.
    func play(_ v: WebVideo) {
        browser.open(url: v.url)
        mode = .browser
        // Sayfa ve oynatıcı yüklenince tam ekrana geç.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, !self.browser.videoFullscreen else { return }
            self.browser.toggleFullscreen()
        }
    }

    private func loadThumbnail(_ v: WebVideo, into item: CPListItem) {
        guard let url = v.thumbnail else { return }
        ThumbCache.load(url, maxPixel: 200) { item.setImage($0) }
    }

    // MARK: Araçta arama

    func presentCarSearch(kind: CarSearchKind) {
        guard let ic = interfaceController else { return }
        carSearchKind = kind
        carSearchText = ""
        let search = CPSearchTemplate()
        search.delegate = self
        ic.pushTemplate(search, animated: true, completion: { _, _ in })
    }

    /// Araçta seçilen hedef: tercihe göre başlat, "her seferinde sor" ise araçta sor.
    func carGo(to item: MKMapItem) {
        if NavigationManager.shared.go(to: item) { return }
        guard let ic = interfaceController else { return }
        var options: [(String, () -> Void)] = [("Konsol (bu ekranda)", { NavigationManager.shared.preview(item) })]
        for app in ExternalNavApp.installed {
            options.append((app.title, { NavigationManager.shared.handOff(item, to: app) }))
        }
        let items: [CPListItem] = options.map { title, action in
            let li = CPListItem(text: title, detailText: nil)
            li.handler = { _, done in
                ic.popTemplate(animated: true, completion: { _, _ in })
                action()
                done()
            }
            return li
        }
        let list = CPListTemplate(title: item.name ?? "Hedef", sections: [CPListSection(items: items)])
        ic.pushTemplate(list, animated: true, completion: { _, _ in })
    }
}

extension CarSession: CPSearchTemplateDelegate {
    func searchTemplate(_ searchTemplate: CPSearchTemplate, updatedSearchText searchText: String,
                        completionHandler: @escaping ([CPListItem]) -> Void) {
        carSearchText = searchText
        if carSearchKind == .channel {
            completionHandler(channelSearchResults(searchText))
            return
        }
        guard carSearchKind == .place else { completionHandler([]); return }
        NavigationManager.shared.searchPlaces(searchText) { items in
            let rows: [CPListItem] = items.map { m in
                let li = CPListItem(text: m.name ?? "-", detailText: m.placemark.title)
                li.userInfo = m
                return li
            }
            DispatchQueue.main.async { completionHandler(rows) }
        }
    }

    func searchTemplate(_ searchTemplate: CPSearchTemplate, selectedResult item: CPListItem,
                        completionHandler: @escaping () -> Void) {
        completionHandler()
        if let c = item.userInfo as? TVChannel {
            playChannel(c, list: IPTVService.shared.search(carSearchText))
            return
        }
        guard let m = item.userInfo as? MKMapItem else { return }
        interfaceController?.popTemplate(animated: true, completion: { _, _ in })
        carGo(to: m)
    }

    func searchTemplateSearchButtonPressed(_ searchTemplate: CPSearchTemplate) {
        let text = carSearchText
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if carSearchKind == .channel {
            let found = IPTVService.shared.search(text)
            if let first = found.first { playChannel(first, list: found) }
            return
        }
        if carSearchKind == .place {
            // Klavyedeki "Ara": ilk sonuca git.
            NavigationManager.shared.searchPlaces(text) { [weak self] items in
                DispatchQueue.main.async {
                    guard let self, let first = items.first else { return }
                    self.interfaceController?.popTemplate(animated: true, completion: { _, _ in })
                    self.carGo(to: first)
                }
            }
            return
        }
        interfaceController?.popTemplate(animated: true, completion: { _, _ in })
        browser.setFullscreen(false)
        browser.open(text)
        mode = .browser
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.showVideoList(retries: 3, videosFirst: true, title: text)
        }
    }
}

// MARK: Sürükleme (CPMapTemplateDelegate)

extension CarSession {
    // Kaydırma modu: CarPlay'in kendi ok butonları. Tarayıcıda sayfayı, haritada haritayı kaydırır.
    @objc func mapTemplate(_ mapTemplate: CPMapTemplate, panWith direction: CPMapTemplate.PanDirection) {
        if mode == .browser && videoAllowed {
            let p = carVC?.cursorPoint ?? carVC?.browserCenter ?? .zero
            if direction.contains(.up) { browser.scroll(by: -260, at: p) }
            if direction.contains(.down) { browser.scroll(by: 260, at: p) }
            return
        }
        guard mode == .map else { return }
        var d = CGPoint.zero
        if direction.contains(.up) { d.y += 120 }
        if direction.contains(.down) { d.y -= 120 }
        if direction.contains(.left) { d.x += 120 }
        if direction.contains(.right) { d.x -= 120 }
        carVC?.panMap(by: d)
    }

    @objc func mapTemplateDidShowNavigationBar(_ mapTemplate: CPMapTemplate) { browser.carBarsVisible = true }
    @objc func mapTemplateDidDismissNavigationBar(_ mapTemplate: CPMapTemplate) { browser.carBarsVisible = false }

    @objc func mapTemplateDidShowPanningInterface(_ mapTemplate: CPMapTemplate) { rebuildButtons() }
    @objc func mapTemplateDidDismissPanningInterface(_ mapTemplate: CPMapTemplate) { rebuildButtons() }

    @objc func mapTemplateDidBeginPanGesture(_ mapTemplate: CPMapTemplate) {
        lastPan = .zero
    }

    @objc func mapTemplate(_ mapTemplate: CPMapTemplate, didUpdatePanGestureWithTranslation translation: CGPoint,
                     velocity: CGPoint) {
        let d = CGPoint(x: translation.x - lastPan.x, y: translation.y - lastPan.y)
        lastPan = translation
        if mode == .browser && videoAllowed {
            let p = carVC?.cursorPoint ?? carVC?.browserCenter ?? .zero
            browser.scroll(by: -d.y * 1.5, at: p)
        } else if mode == .map {
            carVC?.panMap(by: d)
        }
    }
}
