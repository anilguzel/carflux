import Foundation
import ActivityKit
import WidgetKit
import Combine
import UIKit
import ImageIO

/// Live Activity ve widget verisini güncel tutar.
/// Navigasyon sürerken navigasyon, değilse oynayan video ya da TV gösterilir.
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    private var activity: Activity<KonsolActivityAttributes>?
    private var lastState: KonsolActivityAttributes.ContentState?
    private var widget = WidgetState.load()
    private var artworkFor: String?
    private var bag = Set<AnyCancellable>()

    /// Navigasyon ve TV değişikliklerini dinler (uygulama açılışında bir kez çağrılır).
    func start() {
        let nav = NavigationManager.shared
        nav.$currentInstruction.combineLatest(nav.$remainingText, nav.$isNavigating)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] instruction, remaining, navigating in
                guard let self else { return }
                if navigating {
                    self.showNavigation(instruction: instruction.isEmpty ? "Navigasyon" : instruction, remaining: remaining)
                } else if !self.widget.navInstruction.isEmpty || self.lastState?.kind == "nav" {
                    self.navigationEnded()
                }
            }
            .store(in: &bag)

        let tv = TVPlayer.shared
        tv.$channel.combineLatest(tv.$isPlaying, tv.$active)
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .sink { [weak self] channel, playing, active in
                guard let self, let c = channel, active else { return }
                self.showTV(c, isPlaying: playing)
            }
            .store(in: &bag)
    }

    func showVideo(title: String, isPlaying: Bool) {
        let clean = title.replacingOccurrences(of: " - YouTube", with: "")
        guard !clean.isEmpty else { return }
        var w = widget
        w.source = .video
        w.title = clean
        w.subtitle = "YouTube"
        w.isPlaying = isPlaying
        if let id = CarSession.shared.browser.videoID {
            saveArtwork(key: "yt-\(id)", url: URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg"), into: &w)
        }
        commit(w)
        guard !NavigationManager.shared.isNavigating else { return }
        update(.init(kind: "video", title: clean, subtitle: isPlaying ? "YouTube • oynuyor" : "YouTube • durdu",
                     isPlaying: isPlaying))
    }

    func showTV(_ c: TVChannel, isPlaying: Bool) {
        var w = widget
        w.source = .tv
        w.title = c.name
        w.subtitle = "Canlı TV"
        w.isPlaying = isPlaying
        saveArtwork(key: "tv-\(c.id)", url: c.logo, into: &w)
        commit(w)
        guard !NavigationManager.shared.isNavigating else { return }
        update(.init(kind: "tv", title: c.name, subtitle: isPlaying ? "Canlı TV • oynuyor" : "Canlı TV • durdu",
                     isPlaying: isPlaying))
    }

    func showNavigation(instruction: String, remaining: String) {
        update(.init(kind: "nav", title: instruction, subtitle: remaining, isPlaying: false))
        var w = widget
        w.navInstruction = instruction
        w.navRemaining = remaining
        commit(w)
    }

    func navigationEnded() {
        var w = widget
        w.navInstruction = ""
        w.navRemaining = ""
        commit(w)
        end()
    }

    func end() {
        guard let a = activity else { return }
        activity = nil
        lastState = nil
        Task { await a.end(nil, dismissalPolicy: .immediate) }
    }

    private func update(_ state: KonsolActivityAttributes.ContentState) {
        guard state != lastState else { return }
        lastState = state
        let content = ActivityContent(state: state, staleDate: nil)
        if let a = activity {
            Task { await a.update(content) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            activity = try? Activity.request(attributes: KonsolActivityAttributes(), content: content, pushType: nil)
        }
    }

    /// Yalnızca değişince yaz ve widget'ları yeniden çizdir (pil dostu).
    private func commit(_ w: WidgetState) {
        guard w != widget else { return }
        widget = w
        w.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Kapak/logo widget için küçültülüp App Group klasörüne yazılır (widget internetten resim çekemez).
    private func saveArtwork(key: String, url: URL?, into w: inout WidgetState) {
        let file = "artwork.jpg"
        if artworkFor == key { w.artwork = file; return }
        artworkFor = key
        w.artwork = nil
        guard let url, let dir = KonsolShared.container else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data, let self,
                  let src = CGImageSourceCreateWithData(data as CFData, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceThumbnailMaxPixelSize: 480,
                  ] as CFDictionary),
                  let jpg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.8) else { return }
            try? jpg.write(to: dir.appendingPathComponent(file), options: .atomic)
            DispatchQueue.main.async {
                guard self.artworkFor == key else { return }
                var w = self.widget
                w.artwork = file
                self.widget = WidgetState() // commit'in değişikliği görmesi için
                self.commit(w)
            }
        }.resume()
    }
}
