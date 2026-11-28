import Foundation
import CoreLocation

/// Ayarlanabilir sabitler tek yerde.
enum AppConfig {
    static let homeURL = URL(string: "https://m.youtube.com")!
    static let searchURL = "https://m.youtube.com/results"

    enum Park {
        /// Bu hızın üstü hareket sayılır (m/s). 1,5 m/s ≈ 5 km/s.
        static let movingSpeed: CLLocationSpeed = 1.5
        /// Park onayı verilebilmesi için kesintisiz durma süresi.
        static let requiredStill: TimeInterval = 10
        /// Bu süre boyunca konum gelmezse hareket halinde sayılır.
        static let staleAfter: TimeInterval = 8
        /// Bundan kötü yatay doğruluk güvenilmez sayılır (metre).
        static let maxAccuracy: CLLocationAccuracy = 65
    }

    enum Navigation {
        static let maneuverReached: CLLocationDistance = 30
        static let announceWithin: CLLocationDistance = 300
        static let offRouteDistance: CLLocationDistance = 70
        static let offRouteSamples = 4
        static let searchRadius: CLLocationDistance = 60_000
        static let maxRoutes = 3
    }

    enum Video {
        /// Tam ekranda bu orandan az kırpılacaksa ekranı doldur; fazlaysa sığdır.
        static let maxCropToFill: CGFloat = 0.15
    }

    enum Trackpad {
        static let pointerGain: CGFloat = 1.6
        static let scrollGain: CGFloat = 2
    }
}
