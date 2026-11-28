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
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
