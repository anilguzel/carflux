import UIKit
import CarPlay

/// Araç ekranının dokunmatiğiyle kullanım:
/// - Sürükleme: tarayıcıda sayfayı, haritada haritayı kaydırır
/// - Harita butonları: tam ekran / küçült, video listesi, oynat-durdur
/// - "Videolar" listesi: sayfadaki videolar araçta yerel, dokunulabilir liste olarak
/// - "Ara": araç klavyesiyle YouTube araması
extension CarSession {

    // MARK: Harita butonları (ekranın sağındaki yuvarlak butonlar)

    func updateMapButtons() {
        guard let map = mapTemplate else { return }
        if mode == .browser && videoAllowed {
            let fs = browser.videoFullscreen
            map.mapButtons = [
                mapButton(fs ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") { [weak self] in
                    self?.browser.toggleFullscreen()
                },
                mapButton("list.bullet.rectangle") { [weak self] in self?.showVideoList() },
                mapButton("playpause.fill") { [weak self] in self?.browser.playPause() },
            ]
        } else if mode == .browser {
            // Görüntü kapalı (sürüş): yalnızca ses kontrolü
            map.mapButtons = [mapButton("playpause.fill") { [weak self] in self?.browser.playPause() }]
        } else {
            map.mapButtons = [mapButton("location.fill") { [weak self] in self?.carVC?.recenter() }]
        }
    }

    private func mapButton(_ symbol: String, _ action: @escaping () -> Void) -> CPMapButton {
        let b = CPMapButton { _ in action() }
        let cfg = UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
        b.image = UIImage(systemName: symbol, withConfiguration: cfg)
        return b
    }

    // MARK: Video listesi

    func showVideoList(retries: Int = 2) {
        guard let ic = interfaceController else { return }
        browser.listVideos { [weak self] videos in
            guard let self else { return }
            if videos.isEmpty {
                if retries > 0 {
                    // YouTube sonuçları sayfa yüklendikten sonra çiziliyor; biraz bekle.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.showVideoList(retries: retries - 1) }
                } else {
                    let ok = CPAlertAction(title: "Tamam", style: .cancel) { _ in ic.dismissTemplate(animated: true, completion: nil) }
                    ic.presentTemplate(CPAlertTemplate(titleVariants: ["Bu sayfada video bulunamadı"], actions: [ok]),
                                       animated: true, completion: nil)
                }
                return
            }
            let limit = min(videos.count, CPListTemplate.maximumItemCount)
            let items: [CPListItem] = videos.prefix(limit).map { v in
                let item = CPListItem(text: v.title, detailText: nil, image: UIImage(systemName: "play.rectangle"))
                item.handler = { [weak self] _, completion in
                    self?.play(v)
                    ic.popTemplate(animated: true, completion: nil)
                    completion()
                }
                self.loadThumbnail(v, into: item)
                return item
            }
            let list = CPListTemplate(title: "Videolar", sections: [CPListSection(items: items)])
            ic.pushTemplate(list, animated: true, completion: nil)
        }
    }

    /// Listeden seçilen videoyu aç ve doğrudan tam ekran yap.
    private func play(_ v: WebVideo) {
        browser.open(url: v.url)
        mode = .browser
        browser.setFullscreen(true)
    }

    private func loadThumbnail(_ v: WebVideo, into item: CPListItem) {
        guard let url = v.thumbnail else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data, let img = UIImage(data: data) else { return }
            DispatchQueue.main.async { item.setImage(img) }
        }.resume()
    }

    // MARK: Araçta arama

    func presentCarSearch() {
        guard let ic = interfaceController else { return }
        let search = CPSearchTemplate()
        search.delegate = self
        ic.pushTemplate(search, animated: true, completion: nil)
    }
}

extension CarSession: CPSearchTemplateDelegate {
    func searchTemplate(_ searchTemplate: CPSearchTemplate, updatedSearchText searchText: String,
                        completionHandler: @escaping ([CPListItem]) -> Void) {
        carSearchText = searchText
        completionHandler([])
    }

    func searchTemplate(_ searchTemplate: CPSearchTemplate, selectedResult item: CPListItem,
                        completionHandler: @escaping () -> Void) {
        completionHandler()
    }

    func searchTemplateSearchButtonPressed(_ searchTemplate: CPSearchTemplate) {
        let text = carSearchText
        interfaceController?.popTemplate(animated: true, completion: nil)
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        browser.setFullscreen(false)
        browser.open(text)
        mode = .browser
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.showVideoList() }
    }
}

// MARK: Sürükleme (CPMapTemplateDelegate)

extension CarSession {
    func mapTemplateDidBeginPanGesture(_ mapTemplate: CPMapTemplate) {
        lastPan = .zero
    }

    func mapTemplate(_ mapTemplate: CPMapTemplate, didUpdatePanGestureWithTranslation translation: CGPoint,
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
