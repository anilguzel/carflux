import Foundation
import ActivityKit

/// Uygulama ile widget/Live Activity arasında paylaşılan sabitler ve modeller.
enum KonsolShared {
    static let appGroup = "group.com.anil.konsol"
    static var defaults: UserDefaults { UserDefaults(suiteName: appGroup) ?? .standard }

    enum Key {
        static let lastTitle = "w.lastTitle"
        static let isPlaying = "w.isPlaying"
        static let navText = "w.navText"
    }

    /// Widget düğmelerinin açtığı derin bağlantılar: konsol://youtube, konsol://map ...
    enum Action: String {
        case youtube, map, playpause, list
    }

    static func url(_ action: Action) -> URL { URL(string: "konsol://\(action.rawValue)")! }
}

/// Live Activity: oynayan video ya da süren navigasyon (kilit ekranı, Dynamic Island, CarPlay).
struct KonsolActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// "video" ya da "nav"
        var kind: String
        var title: String
        var subtitle: String
        var isPlaying: Bool
    }
    var name: String = "Konsol"
}
