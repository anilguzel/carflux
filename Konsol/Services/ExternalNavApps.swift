import UIKit
import MapKit

/// Telefonda kurulu harita uygulamaları ve onlara rota devretme.
enum ExternalNavApp: String, CaseIterable, Identifiable {
    case appleMaps, googleMaps, waze, yandexNavi, yandexMaps

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appleMaps: return "Apple Haritalar"
        case .googleMaps: return "Google Maps"
        case .waze: return "Waze"
        case .yandexNavi: return "Yandex Navigasyon"
        case .yandexMaps: return "Yandex Haritalar"
        }
    }

    /// Kurulu mu kontrolü için şema. Info.plist → LSApplicationQueriesSchemes ile eşleşmeli.
    private var probe: URL? {
        switch self {
        case .appleMaps: return nil // her zaman kurulu
        case .googleMaps: return URL(string: "comgooglemaps://")
        case .waze: return URL(string: "waze://")
        case .yandexNavi: return URL(string: "yandexnavi://")
        case .yandexMaps: return URL(string: "yandexmaps://")
        }
    }

    var isInstalled: Bool {
        guard let probe else { return true }
        return UIApplication.shared.canOpenURL(probe)
    }

    static var installed: [ExternalNavApp] { allCases.filter(\.isInstalled) }

    /// Hedefe araçla yol tarifi başlatan derin bağlantı.
    func directionsURL(to item: MKMapItem) -> URL? {
        let c = item.placemark.coordinate
        let lat = c.latitude, lon = c.longitude
        let name = (item.name ?? "").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        switch self {
        case .appleMaps:
            return URL(string: "maps://?daddr=\(lat),\(lon)&dirflg=d&q=\(name)")
        case .googleMaps:
            return URL(string: "comgooglemaps://?daddr=\(lat),\(lon)&directionsmode=driving")
        case .waze:
            return URL(string: "waze://?ll=\(lat),\(lon)&navigate=yes")
        case .yandexNavi:
            return URL(string: "yandexnavi://build_route_on_map?lat_to=\(lat)&lon_to=\(lon)")
        case .yandexMaps:
            return URL(string: "yandexmaps://maps.yandex.ru/?rtext=~\(lat),\(lon)&rtt=auto")
        }
    }
}

extension NavigationManager {
    /// Rotayı başka bir uygulamaya devreder. CarPlay bağlıysa araç ekranında açmayı dener,
    /// olmazsa telefonda açar.
    func handOff(_ item: MKMapItem, to app: ExternalNavApp) {
        if isNavigating { stop() }
        guard let url = app.directionsURL(to: item) else { return }
        // Seçilen uygulama ayrı çalışsa da rota Konsol'un araç haritasında da görünsün.
        showRouteOnly(to: item)
        CarSession.shared.openOnCar(url) { _ in
            // Rotayı telefonda da başlat: araçta uygulama açılamasa bile navigasyon
            // telefonda başlar ve harita uygulaması kendini CarPlay'e yansıtır.
            if app == .appleMaps {
                item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
            } else {
                UIApplication.shared.open(url)
            }
        }
    }
}

/// Varsayılan navigasyon tercihi (tanıtımda ve ayarlarda seçilir).
enum NavPreference: String, CaseIterable, Identifiable {
    case ask, konsol, appleMaps, googleMaps, waze, yandexNavi

    static let key = "navPreference"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .ask: return "Her seferinde sor"
        case .konsol: return "Konsol (araç ekranında)"
        default: return external?.title ?? rawValue
        }
    }

    var external: ExternalNavApp? { ExternalNavApp(rawValue: rawValue) }

    static var current: NavPreference {
        NavPreference(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .ask
    }

    /// Yalnızca telefonda kurulu olanlar.
    static var available: [NavPreference] {
        allCases.filter { $0.external?.isInstalled ?? true }
    }
}

extension NavigationManager {
    /// Tercihe göre rotayı başlatır. "Her seferinde sor" ise false döner (arayan sorar).
    @discardableResult
    func go(to item: MKMapItem) -> Bool {
        let pref = NavPreference.current
        switch pref {
        case .ask:
            return false
        case .konsol:
            preview(item)
        default:
            if let app = pref.external, app.isInstalled { handOff(item, to: app) } else { preview(item) }
        }
        return true
    }

    /// Araç ekranındaki arama için sonuçları doğrudan döndürür.
    func searchPlaces(_ query: String, completion: @escaping ([MKMapItem]) -> Void) {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { completion([]); return }
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = q
        if let loc = LocationService.shared.location {
            req.region = MKCoordinateRegion(center: loc.coordinate, latitudinalMeters: 60_000, longitudinalMeters: 60_000)
        }
        MKLocalSearch(request: req).start { resp, _ in completion(Array((resp?.mapItems ?? []).prefix(12))) }
    }
}
