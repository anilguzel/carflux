import UIKit
import CarPlay
import MapKit

/// NavigationManager'ın araç ekranına yansıması (rota önizleme, manevralar, tahminler).
extension CarSession {
    func showTripPreview(destination: MKMapItem, routes: [MKRoute]) {
        guard let map = mapTemplate, let first = routes.first else { return }
        mode = .map
        let choices: [CPRouteChoice] = routes.enumerated().map { i, r in
            let info = NavigationManager.describe(r)
            let c = CPRouteChoice(summaryVariants: [r.name.isEmpty ? "Rota \(i + 1)" : r.name],
                                  additionalInformationVariants: [info],
                                  selectionSummaryVariants: [info])
            c.userInfo = i
            return c
        }
        let trip = CPTrip(origin: MKMapItem.forCurrentLocation(), destination: destination, routeChoices: choices)
        currentTrip = trip
        let text = CPTripPreviewTextConfiguration(startButtonTitle: "Başlat",
                                                  additionalRoutesButtonTitle: "Diğer rotalar",
                                                  overviewButtonTitle: "Genel bakış")
        map.showTripPreviews([trip], textConfiguration: text)
        carVC?.showRoute(first)
    }

    /// Yeni yolculuk: önizlemeyi kapatır, CarPlay navigasyon oturumunu başlatır.
    func beginNavigation(route: MKRoute) {
        mode = .map
        carVC?.showRoute(route)
        carVC?.follow()
        guard navSession == nil, let map = mapTemplate, let trip = currentTrip else { return }
        map.hideTripPreviews()
        navSession = map.startNavigationSession(for: trip)
        rebuildButtons()
    }

    /// Yeniden rota: mevcut oturum korunur, sadece çizgi değişir.
    func reroute(to route: MKRoute) {
        carVC?.showRoute(route)
        carVC?.follow()
    }

    func setManeuver(_ text: String, distance: CLLocationDistance) {
        guard let session = navSession else { return }
        let m = CPManeuver()
        m.instructionVariants = [text]
        m.symbolImage = UIImage(systemName: Self.symbol(for: text))
        m.initialTravelEstimates = Self.estimates(distance, 0)
        session.upcomingManeuvers = [m]
        currentManeuver = m
    }

    func updateManeuver(distance: CLLocationDistance) {
        guard let session = navSession, let m = currentManeuver else { return }
        session.updateEstimates(Self.estimates(distance, 0), for: m)
    }

    func updateTrip(meters: CLLocationDistance, seconds: TimeInterval) {
        guard let map = mapTemplate, let trip = currentTrip else { return }
        map.updateEstimates(Self.estimates(meters, seconds), for: trip)
    }

    func endNavigation() {
        navSession?.finishTrip()
        navSession = nil
        currentManeuver = nil
        currentTrip = nil
        mapTemplate?.hideTripPreviews()
        carVC?.clearRoute()
        rebuildButtons()
    }

    private static func estimates(_ meters: CLLocationDistance, _ seconds: TimeInterval) -> CPTravelEstimates {
        CPTravelEstimates(distanceRemaining: Measurement(value: max(0, meters), unit: UnitLength.meters),
                          timeRemaining: max(0, seconds))
    }

    static func symbol(for text: String) -> String {
        let t = text.lowercased(with: Locale(identifier: "tr_TR"))
        if t.contains("kavşak") || t.contains("döner") { return "arrow.triangle.turn.up.right.circle" }
        if t.contains("sağ") { return "arrow.turn.up.right" }
        if t.contains("sol") { return "arrow.turn.up.left" }
        if t.contains("hedef") || t.contains("varış") { return "mappin.circle" }
        return "arrow.up"
    }
}

extension CarSession: CPMapTemplateDelegate {
    func mapTemplate(_ mapTemplate: CPMapTemplate, selectedPreviewFor trip: CPTrip, using routeChoice: CPRouteChoice) {
        guard let i = routeChoice.userInfo as? Int, NavigationManager.shared.routes.indices.contains(i) else { return }
        carVC?.showRoute(NavigationManager.shared.routes[i])
    }

    func mapTemplate(_ mapTemplate: CPMapTemplate, startedTrip trip: CPTrip, using routeChoice: CPRouteChoice) {
        NavigationManager.shared.start(routeIndex: (routeChoice.userInfo as? Int) ?? 0)
    }

    func mapTemplateDidCancelNavigation(_ mapTemplate: CPMapTemplate) {
        // Sistem oturumu zaten kapattı; tekrar finishTrip çağırma.
        navSession = nil
        currentManeuver = nil
        NavigationManager.shared.stop()
    }
}
