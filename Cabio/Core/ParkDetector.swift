import Foundation
import CoreLocation

/// Konum örneklerinden "araç durmuş mu" kararını veren saf mantık (test edilebilir).
/// Kural: emin olunamayan her durum (zayıf GPS, hız yok, veri eski) = hareket halinde.
struct ParkDetector {
    var movingSpeed = AppConfig.Park.movingSpeed
    var requiredStill = AppConfig.Park.requiredStill
    var staleAfter = AppConfig.Park.staleAfter
    var maxAccuracy = AppConfig.Park.maxAccuracy
    /// Yalnızca simülatör: sabit konumda hız bilgisi gelmediği için durgun say.
    var assumeStillWhenSpeedUnknown = false

    private var stillSince: Date?
    private var lastFix: Date?
    private var previous: CLLocation?

    mutating func ingest(_ loc: CLLocation, now: Date = Date()) {
        lastFix = now

        guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= maxAccuracy else {
            previous = nil
            stillSince = nil
            return
        }

        var speed = loc.speed
        if speed < 0 || loc.speedAccuracy < 0 {
            // Hız bilgisi yoksa iki konum arasındaki yer değiştirmeden hesapla.
            speed = assumeStillWhenSpeedUnknown ? 0 : -1
            if let prev = previous {
                let dt = loc.timestamp.timeIntervalSince(prev.timestamp)
                if dt > 0 { speed = loc.distance(from: prev) / dt }
            }
        }
        previous = loc

        guard speed >= 0, speed <= movingSpeed else {
            stillSince = nil
            return
        }
        if stillSince == nil { stillSince = now }
    }

    /// Konum hatası ya da izin kaybı.
    mutating func invalidate() {
        stillSince = nil
        previous = nil
    }

    func isStationary(now: Date = Date()) -> Bool {
        guard let last = lastFix, now.timeIntervalSince(last) <= staleAfter,
              let since = stillSince else { return false }
        return now.timeIntervalSince(since) >= requiredStill
    }
}

/// Görüntü izni: araç durmuş + kullanıcı onayı. Hareket onayı düşürür.
struct ParkGate {
    private(set) var stationary = false
    private(set) var confirmed = false

    var videoAllowed: Bool { stationary && confirmed }
    var canConfirm: Bool { stationary && !confirmed }

    mutating func update(stationary: Bool) {
        self.stationary = stationary
        if !stationary { confirmed = false }
    }

    @discardableResult
    mutating func confirm() -> Bool {
        guard stationary else { return false }
        confirmed = true
        return true
    }
}


/// Navigasyonda kademeli sesli uyarı mantığı (test edilebilir).
struct CalloutPlanner {
    static let distances: [Double] = [1000, 300, 100]

    /// Bir manevra için planlanan uyarı mesafeleri (manevra yeterince uzaksa).
    static func plan(stepDistance: Double) -> [Double] {
        distances.filter { $0 < stepDistance - 50 }
    }

    /// Şu anki mesafede söylenecek uyarı metni varsa döndürür ve listeden düşer.
    static func due(distance: Double, pending: inout [Double], minimum: Double = 60) -> String? {
        guard let next = pending.first, distance <= next, distance > minimum else { return nil }
        pending.removeAll { $0 >= distance }
        return distance >= 900 ? "1 kilometre sonra" : "\(max(50, Int(distance / 50) * 50)) metre sonra"
    }
}
