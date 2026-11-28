import Foundation
import MapKit
import AVFoundation
import Combine

/// Arama, rota hesabı ve adım adım sesli yönlendirme (Apple Maps verisiyle).
final class NavigationManager: ObservableObject {
    static let shared = NavigationManager()
    private typealias Cfg = AppConfig.Navigation

    @Published private(set) var results: [MKMapItem] = []
    @Published private(set) var routes: [MKRoute] = []
    @Published private(set) var destination: MKMapItem?
    @Published private(set) var isNavigating = false
    @Published private(set) var currentInstruction = ""
    @Published private(set) var remainingText = ""

    private var activeRoute: MKRoute?
    private var routeCoords: [CLLocationCoordinate2D] = []
    private var steps: [MKRoute.Step] = []
    private var stepIndex = 0
    private var announcedNear = false
    /// Bu manevra için henüz söylenmemiş uyarı mesafeleri (m).
    private var pendingCallouts: [CLLocationDistance] = []
    private var offRouteCount = 0
    private var rerouting = false
    private let speech = AVSpeechSynthesizer()
    private var bag = Set<AnyCancellable>()

    private var car: CarSession { CarSession.shared }

    init() {
        LocationService.shared.$location
            .compactMap { $0 }
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.onLocation($0) }
            .store(in: &bag)
    }

    // MARK: Arama ve rota

    func search(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = q
        if let loc = LocationService.shared.location {
            req.region = MKCoordinateRegion(center: loc.coordinate,
                                            latitudinalMeters: Cfg.searchRadius,
                                            longitudinalMeters: Cfg.searchRadius)
        }
        MKLocalSearch(request: req).start { [weak self] resp, _ in
            self?.results = resp?.mapItems ?? []
        }
    }

    func preview(_ item: MKMapItem) {
        destination = item
        calculate(to: item) { [weak self] routes in
            guard let self else { return }
            self.routes = routes
            self.car.showTripPreview(destination: item, routes: routes)
        }
    }

    /// Rotayı yalnızca araç haritasında çizer (yönlendirme başlatmadan).
    func showRouteOnly(to item: MKMapItem) {
        destination = item
        calculate(to: item) { [weak self] routes in
            guard let self, let first = routes.first else { return }
            self.routes = routes
            CarSession.shared.mode = .map
            CarSession.shared.carVC?.showRoute(first)
        }
    }

    private func calculate(to item: MKMapItem, done: @escaping ([MKRoute]) -> Void) {
        let req = MKDirections.Request()
        req.source = MKMapItem.forCurrentLocation()
        req.destination = item
        req.transportType = .automobile
        req.requestsAlternateRoutes = true
        MKDirections(request: req).calculate { resp, _ in
            done(Array((resp?.routes ?? []).prefix(Cfg.maxRoutes)))
        }
    }

    // MARK: Yönlendirme

    func start(routeIndex: Int) {
        guard !isNavigating, routes.indices.contains(routeIndex) else { return }
        let route = routes[routeIndex]
        load(route)
        isNavigating = true
        car.beginNavigation(route: route)
        car.updateTrip(meters: route.distance, seconds: route.expectedTravelTime)
        remainingText = Self.describe(route)
        announceCurrentStep()
    }

    func stop() { finish(silently: true) }

    /// `silently: false` → son anons ("Hedefinize ulaştınız") kesilmez.
    private func finish(silently: Bool) {
        guard isNavigating || activeRoute != nil else { return }
        isNavigating = false
        activeRoute = nil
        steps = []
        routeCoords = []
        currentInstruction = ""
        remainingText = ""
        if silently { speech.stopSpeaking(at: .immediate) }
        car.endNavigation()
    }

    private func load(_ route: MKRoute) {
        activeRoute = route
        routeCoords = route.polyline.coordinates
        steps = route.steps.filter { !$0.instructions.isEmpty }
        stepIndex = 0
        announcedNear = false
        offRouteCount = 0
    }

    private func onLocation(_ loc: CLLocation) {
        guard isNavigating, let route = activeRoute, stepIndex < steps.count else { return }

        if isOffRoute(loc) {
            offRouteCount += 1
            if offRouteCount >= Cfg.offRouteSamples { reroute(); return }
        } else {
            offRouteCount = 0
        }

        let step = steps[stepIndex]
        guard let end = step.polyline.coordinates.last else { return }
        let toManeuver = loc.distance(from: CLLocation(latitude: end.latitude, longitude: end.longitude))

        if toManeuver < Cfg.maneuverReached {
            stepIndex += 1
            announcedNear = false
            if stepIndex >= steps.count {
                say("Hedefinize ulaştınız")
                finish(silently: false)
            } else {
                announceCurrentStep()
            }
            return
        }

        // Mesafeye göre kademeli uyarı: 1 km, 300 m, 100 m (manevra o kadar uzaksa).
        if let text = CalloutPlanner.due(distance: toManeuver, pending: &pendingCallouts,
                                         minimum: Cfg.maneuverReached * 2) {
            say("\(text), \(step.instructions)")
        }

        let rest: CLLocationDistance = steps.dropFirst(stepIndex + 1).reduce(0.0) { $0 + $1.distance } + toManeuver
        let seconds = route.distance > 0 ? route.expectedTravelTime * rest / route.distance : 0
        car.updateManeuver(distance: toManeuver)
        car.updateTrip(meters: rest, seconds: seconds)
        remainingText = Self.format(meters: rest, seconds: seconds)
    }

    private func isOffRoute(_ loc: CLLocation) -> Bool {
        guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy < 40, !routeCoords.isEmpty else { return false }
        let nearest = routeCoords.lazy
            .map { loc.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) }
            .min() ?? 0
        return nearest > Cfg.offRouteDistance
    }

    private func announceCurrentStep() {
        guard stepIndex < steps.count else { return }
        let step = steps[stepIndex]
        pendingCallouts = CalloutPlanner.plan(stepDistance: step.distance)
        currentInstruction = step.instructions
        car.setManeuver(step.instructions, distance: step.distance)
        say(step.instructions)
    }

    private func reroute() {
        guard !rerouting, let dest = destination else { return }
        rerouting = true
        say("Rota yeniden hesaplanıyor")
        calculate(to: dest) { [weak self] routes in
            guard let self else { return }
            self.rerouting = false
            guard self.isNavigating, let first = routes.first else { return }
            self.routes = routes
            self.load(first)
            self.car.reroute(to: first)
            self.announceCurrentStep()
        }
    }

    /// Sesli yönlendirme; varsayılan kapalı (Ayarlar'dan açılır).
    static let voiceKey = "navVoice"

    private func say(_ text: String) {
        guard UserDefaults.standard.bool(forKey: Self.voiceKey) else { return }
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "tr-TR")
        speech.speak(u)
    }

    // MARK: Biçimlendirme

    static func describe(_ r: MKRoute) -> String {
        format(meters: r.distance, seconds: r.expectedTravelTime)
    }

    static func format(meters: CLLocationDistance, seconds: TimeInterval) -> String {
        let km = String(format: "%.1f km", meters / 1000)
        let min = Int((seconds / 60).rounded())
        return min >= 60 ? "\(min / 60) sa \(min % 60) dk • \(km)" : "\(min) dk • \(km)"
    }
}

extension MKPolyline {
    var coordinates: [CLLocationCoordinate2D] {
        var c = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: pointCount)
        getCoordinates(&c, range: NSRange(location: 0, length: pointCount))
        return c
    }
}
