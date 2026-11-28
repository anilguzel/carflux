import SwiftUI
import AVFoundation

@main
struct KonsolApp: App {
    init() {
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .default, options: [])
        try? audio.setActive(true)
        LocationService.shared.start(askPermission: UserDefaults.standard.bool(forKey: "onboarded"))
        _ = CarSession.shared
        _ = NavigationManager.shared
        LiveActivityManager.shared.start()
        MemoryGuard.shared.start()
        KonsolShared.handler = { DeepLink.perform($0) }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onOpenURL { DeepLink.handle($0) }
        }
    }
}

/// Widget / Live Activity düğmeleri: cabio://youtube, map, tv, playpause, next, list
enum DeepLink {
    static func handle(_ url: URL) {
        guard url.scheme == "cabio", let action = KonsolShared.Action(rawValue: url.host ?? "") else { return }
        perform(action)
    }

    /// Widget, Live Activity ve derin bağlantıların ortak işleyicisi.
    static func perform(_ action: KonsolShared.Action) {
        let car = CarSession.shared
        let tv = TVPlayer.shared
        switch action {
        case .youtube: car.switchMode(to: .browser)
        case .map: car.switchMode(to: .map)
        case .tv:
            car.switchMode(to: .tv)
            if tv.channel != nil && !tv.isPlaying { tv.playPause() }
        case .playpause:
            if tv.active || (car.mode == .tv && tv.channel != nil) { tv.playPause() } else { car.browser.playPause() }
        case .next:
            if tv.active { tv.step(1) } else { car.browser.next() }
        case .list:
            car.switchMode(to: .browser)
            car.showVideoList()
        }
    }
}
