import Foundation
import ActivityKit
import WidgetKit
import Combine

/// Live Activity ve widget verisini güncel tutar.
/// Navigasyon sürerken navigasyon, değilse oynayan video gösterilir.
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    private var activity: Activity<KonsolActivityAttributes>?
    private var lastState: KonsolActivityAttributes.ContentState?
    private var lastWidget: String = ""
    private var bag = Set<AnyCancellable>()

    /// Navigasyon değişikliklerini dinler (uygulama açılışında bir kez çağrılır).
    func start() {
        let nav = NavigationManager.shared
        nav.$currentInstruction.combineLatest(nav.$remainingText, nav.$isNavigating)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] instruction, remaining, navigating in
                guard let self else { return }
                if navigating {
                    self.showNavigation(instruction: instruction.isEmpty ? "Navigasyon" : instruction, remaining: remaining)
                } else if self.lastState?.kind == "nav" {
                    self.navigationEnded()
                }
            }
            .store(in: &bag)
    }

    func showVideo(title: String, isPlaying: Bool) {
        guard !NavigationManager.shared.isNavigating else { return }
        let clean = title.replacingOccurrences(of: " - YouTube", with: "")
        guard !clean.isEmpty else { return }
        update(.init(kind: "video", title: clean, subtitle: isPlaying ? "YouTube • oynuyor" : "YouTube • durdu",
                     isPlaying: isPlaying))
        saveWidget(title: clean, isPlaying: isPlaying, nav: "")
    }

    func showNavigation(instruction: String, remaining: String) {
        update(.init(kind: "nav", title: instruction, subtitle: remaining, isPlaying: false))
        let d = KonsolShared.defaults
        saveWidget(title: d.string(forKey: KonsolShared.Key.lastTitle) ?? "", isPlaying: d.bool(forKey: KonsolShared.Key.isPlaying),
                   nav: "\(instruction) • \(remaining)")
    }

    func navigationEnded() {
        let d = KonsolShared.defaults
        saveWidget(title: d.string(forKey: KonsolShared.Key.lastTitle) ?? "", isPlaying: false, nav: "")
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

    /// Widget verisi; yalnızca değişince yeniden çizdir (pil dostu).
    private func saveWidget(title: String, isPlaying: Bool, nav: String) {
        let key = "\(title)|\(isPlaying)|\(nav)"
        guard key != lastWidget else { return }
        lastWidget = key
        let d = KonsolShared.defaults
        d.set(title, forKey: KonsolShared.Key.lastTitle)
        d.set(isPlaying, forKey: KonsolShared.Key.isPlaying)
        d.set(nav, forKey: KonsolShared.Key.navText)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
