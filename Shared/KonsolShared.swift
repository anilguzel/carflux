import Foundation
import ActivityKit
import AppIntents

/// Uygulama ile widget/Live Activity arasında paylaşılan sabitler ve modeller.
enum KonsolShared {
    static let appGroup = "group.app.cabio"
    static var defaults: UserDefaults { UserDefaults(suiteName: appGroup) ?? .standard }
    static var container: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) }

    /// Widget düğmelerinin açtığı derin bağlantılar: cabio://youtube, cabio://map ...
    enum Action: String {
        case youtube, map, tv, playpause, next, list
    }

    static func url(_ action: Action) -> URL { URL(string: "cabio://\(action.rawValue)")! }

    /// Uygulama açılışta bağlar; widget düğmeleri (intent) uygulama sürecinde bunu çağırır.
    nonisolated(unsafe) static var handler: ((Action) -> Void)?
}

/// Widget'ların okuduğu anlık durum (App Group'ta JSON).
struct WidgetState: Codable, Equatable {
    enum Source: String, Codable { case none, video, tv }
    var source: Source = .none
    var title: String = ""
    var subtitle: String = ""
    var isPlaying = false
    var navInstruction: String = ""
    var navRemaining: String = ""
    /// Kapak/logo dosyası App Group klasöründe (widget uzak resim indiremez).
    var artwork: String?

    private static let key = "w.state"

    static func load() -> WidgetState {
        guard let d = KonsolShared.defaults.data(forKey: key),
              let s = try? JSONDecoder().decode(WidgetState.self, from: d) else { return WidgetState() }
        return s
    }

    func save() {
        if let d = try? JSONEncoder().encode(self) { KonsolShared.defaults.set(d, forKey: Self.key) }
    }

    var artworkURL: URL? { artwork.flatMap { KonsolShared.container?.appendingPathComponent($0) } }
    var isNavigating: Bool { !navInstruction.isEmpty }
}

// MARK: - Widget düğmeleri (iOS 17 etkileşimli widget)

/// Oynat/durdur: uygulamayı açmadan, uygulamanın sürecinde çalışır (ses uygulaması niyeti).
struct PlayPauseIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Oynat / durdur"
    func perform() async throws -> some IntentResult {
        await MainActor.run { KonsolShared.handler?(.playpause) }
        return .result()
    }
}

/// Sonraki: TV'de sonraki kanal, YouTube'da sıradaki video.
struct NextIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Sonraki"
    func perform() async throws -> some IntentResult {
        await MainActor.run { KonsolShared.handler?(.next) }
        return .result()
    }
}

/// Bölüm aç: uygulamayı açar ve araç ekranını o bölüme geçirir.
struct OpenSectionIntent: AppIntent {
    static var title: LocalizedStringResource = "Bölüm aç"
    static var openAppWhenRun = true
    @Parameter(title: "Bölüm") var section: String
    init() {}
    init(_ section: KonsolShared.Action) { self.section = section.rawValue }
    func perform() async throws -> some IntentResult {
        await MainActor.run {
            if let a = KonsolShared.Action(rawValue: section) { KonsolShared.handler?(a) }
        }
        return .result()
    }
}

/// Live Activity: oynayan video/TV ya da süren navigasyon (kilit ekranı, Dynamic Island, CarPlay).
struct KonsolActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// "video", "tv" ya da "nav"
        var kind: String
        var title: String
        var subtitle: String
        var isPlaying: Bool
    }
    var name: String = "Cabio"
}

// MARK: - Cabio marka renkleri
import SwiftUI

enum Brand {
    /// Ana vurgu: Monte Carlo kırmızısı (düğmeler, oynat, seçili ögeler).
    static let accent = Color(red: 0.89, green: 0.11, blue: 0.17)
    /// Vurgunun koyu ucu (degradeler için).
    static let accentWarm = Color(red: 0.70, green: 0.06, blue: 0.12)
    /// Koyu zemin: siyah → koyu antrasit.
    static let night = Color(red: 0.05, green: 0.05, blue: 0.06)
    static let petrol = Color(red: 0.14, green: 0.10, blue: 0.12)

    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, accentWarm], startPoint: .top, endPoint: .bottom)
    }
    static var nightGradient: LinearGradient {
        LinearGradient(colors: [night, petrol], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
