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
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onOpenURL { DeepLink.handle($0) }
        }
    }
}

/// Widget / Live Activity düğmeleri: konsol://youtube, map, playpause, list
enum DeepLink {
    static func handle(_ url: URL) {
        guard url.scheme == "konsol", let action = KonsolShared.Action(rawValue: url.host ?? "") else { return }
        let car = CarSession.shared
        switch action {
        case .youtube: car.mode = .browser
        case .map: car.mode = .map
        case .playpause: car.browser.playPause()
        case .list:
            car.mode = .browser
            car.showVideoList()
        }
    }
}
