import CoreLocation
import Combine

/// CoreLocation sarmalayıcısı. Kararı ParkDetector verir; bu sınıf yalnızca besler ve yayınlar.
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationService()

    @Published private(set) var location: CLLocation?
    @Published private(set) var isStationary = false
    var hasFix: Bool { location != nil }

    private let manager = CLLocationManager()
    private var detector = ParkDetector()
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        #if targetEnvironment(simulator)
        // Simülatörde sabit konum yalnızca bir kez gelir ve hız içermez.
        detector.staleAfter = .greatestFiniteMagnitude
        detector.assumeStillWhenSpeedUnknown = true
        #endif
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
        // Konum gelmese de "veri eskidi" kontrolü işlesin diye her saniye değerlendir.
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.publish()
        }
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        switch m.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            m.allowsBackgroundLocationUpdates = true
            m.startUpdatingLocation()
        default:
            detector.invalidate()
            publish()
        }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard let loc = locs.last else { return }
        location = loc
        detector.ingest(loc)
        publish()
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        detector.invalidate()
        publish()
    }

    private func publish() {
        let still = detector.isStationary()
        if still != isStationary { isStationary = still }
    }
}
