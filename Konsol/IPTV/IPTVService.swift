import Foundation
import Security

/// IPTV kanalı.
struct TVChannel: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let logo: URL?
    let category: String
    let url: URL
}

struct TVCategory: Identifiable, Hashable {
    let id: String
    let name: String
}

/// IPTV hesabı: Xtream Codes (sunucu + kullanıcı + şifre) ya da M3U bağlantısı.
/// Şifre Keychain'de, diğerleri UserDefaults'ta tutulur.
final class IPTVService: ObservableObject {
    static let shared = IPTVService()

    enum Kind: String, CaseIterable, Identifiable {
        case xtream = "Kullanıcı adı ve şifre", m3u = "M3U bağlantısı"
        var id: String { rawValue }
    }

    @Published private(set) var categories: [TVCategory] = []
    @Published private(set) var channels: [TVChannel] = []
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    @Published private(set) var recentIDs: [String] = UserDefaults.standard.stringArray(forKey: "tv.recent") ?? []

    private let d = UserDefaults.standard
    var kind: Kind { Kind(rawValue: d.string(forKey: "tv.kind") ?? "") ?? .xtream }
    var server: String { d.string(forKey: "tv.server") ?? "" }
    var username: String { d.string(forKey: "tv.user") ?? "" }
    var m3uURL: String { d.string(forKey: "tv.m3u") ?? "" }
    var password: String { Keychain.get("tv.pass") ?? "" }
    var isConfigured: Bool {
        kind == .m3u ? !m3uURL.isEmpty : (!server.isEmpty && !username.isEmpty && !password.isEmpty)
    }

    func save(kind: Kind, server: String, username: String, password: String, m3u: String) {
        d.set(kind.rawValue, forKey: "tv.kind")
        d.set(Self.normalize(server), forKey: "tv.server")
        d.set(username.trimmingCharacters(in: .whitespaces), forKey: "tv.user")
        d.set(m3u.trimmingCharacters(in: .whitespaces), forKey: "tv.m3u")
        Keychain.set(password, for: "tv.pass")
        objectWillChange.send()
        Task { await load() }
    }

    func signOut() {
        ["tv.kind", "tv.server", "tv.user", "tv.m3u", "tv.recent"].forEach { d.removeObject(forKey: $0) }
        Keychain.set(nil, for: "tv.pass")
        categories = []; channels = []; recentIDs = []; error = nil
        TVPlayer.shared.stop()
    }

    func channels(in category: String?) -> [TVChannel] {
        guard let category else { return channels }
        return channels.filter { $0.category == category }
    }

    var recent: [TVChannel] {
        recentIDs.compactMap { id in channels.first { $0.id == id } }
    }

    func markPlayed(_ c: TVChannel) {
        var r = recentIDs.filter { $0 != c.id }
        r.insert(c.id, at: 0)
        recentIDs = Array(r.prefix(8))
        d.set(recentIDs, forKey: "tv.recent")
    }

    func search(_ text: String) -> [TVChannel] {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        return channels.filter { $0.name.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    // MARK: Yükleme

    @MainActor func loadIfNeeded() async {
        if channels.isEmpty && isConfigured && !loading { await load() }
    }

    @MainActor func load() async {
        guard isConfigured else { return }
        loading = true
        error = nil
        defer { loading = false }
        do {
            if kind == .m3u {
                guard let url = URL(string: m3uURL) else { throw TVError.message("M3U bağlantısı geçersiz") }
                let (data, _) = try await URLSession.shared.data(from: url)
                let parsed = M3U.parse(String(decoding: data, as: UTF8.self))
                channels = parsed
                var seen = Set<String>()
                categories = parsed.compactMap { c in seen.insert(c.category).inserted ? TVCategory(id: c.category, name: c.category) : nil }
            } else {
                let info: [String: Any] = try await api(action: nil)
                if let user = info["user_info"] as? [String: Any], "\(user["auth"] ?? 1)" == "0" {
                    throw TVError.message("Kullanıcı adı ya da şifre hatalı")
                }
                let cats: [[String: Any]] = try await api(action: "get_live_categories")
                let streams: [[String: Any]] = try await api(action: "get_live_streams")
                categories = cats.map { TVCategory(id: Self.str($0["category_id"]), name: Self.str($0["category_name"])) }
                channels = streams.compactMap { s in
                    let sid = Self.str(s["stream_id"])
                    guard !sid.isEmpty,
                          let url = URL(string: "\(server)/live/\(Self.enc(username))/\(Self.enc(password))/\(sid).m3u8")
                    else { return nil }
                    let logo = Self.str(s["stream_icon"])
                    return TVChannel(id: sid, name: Self.str(s["name"]), logo: logo.isEmpty ? nil : URL(string: logo),
                                     category: Self.str(s["category_id"]), url: url)
                }
            }
            if channels.isEmpty { error = "Hesapta kanal bulunamadı" }
        } catch let e as TVError {
            if case .message(let m) = e { error = m }
        } catch {
            self.error = "Bağlanılamadı: \(error.localizedDescription)"
        }
    }

    private func api<T>(action: String?) async throws -> T {
        var c = URLComponents(string: "\(server)/player_api.php")
        c?.queryItems = [URLQueryItem(name: "username", value: username), URLQueryItem(name: "password", value: password)]
        if let action { c?.queryItems?.append(URLQueryItem(name: "action", value: action)) }
        guard let url = c?.url else { throw TVError.message("Sunucu adresi geçersiz") }
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode >= 400 {
            throw TVError.message(h.statusCode == 401 || h.statusCode == 403 ? "Kullanıcı adı ya da şifre hatalı" : "Sunucu hatası (\(h.statusCode))")
        }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? T else {
            throw TVError.message("Sunucudan beklenmeyen yanıt")
        }
        return obj
    }

    enum TVError: Error { case message(String) }

    static func normalize(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty && !t.contains("://") { t = "http://" + t }
        while t.hasSuffix("/") { t.removeLast() }
        return t
    }
    private static func str(_ v: Any?) -> String {
        switch v {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        default: return ""
        }
    }
    private static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? s
    }
}

/// #EXTM3U listesi ayrıştırıcı (tvg-logo, group-title, ad).
enum M3U {
    static func parse(_ text: String) -> [TVChannel] {
        var out: [TVChannel] = []
        var pending: (name: String, logo: String, group: String)?
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#EXTINF") {
                let name = line.split(separator: ",", maxSplits: 1).last.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? "Kanal"
                pending = (name, attr("tvg-logo", line), attr("group-title", line))
            } else if !line.isEmpty, !line.hasPrefix("#"), let p = pending, let url = URL(string: line) {
                out.append(TVChannel(id: "\(out.count)-\(p.name)", name: p.name, logo: URL(string: p.logo),
                                     category: p.group.isEmpty ? "Diğer" : p.group, url: url))
                pending = nil
            }
        }
        return out
    }

    private static func attr(_ key: String, _ line: String) -> String {
        guard let r = line.range(of: "\(key)=\"") else { return "" }
        let rest = line[r.upperBound...]
        return rest.firstIndex(of: "\"").map { String(rest[..<$0]) } ?? ""
    }
}

/// Basit Keychain sarmalayıcı.
enum Keychain {
    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func set(_ value: String?, for key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
        guard let value, !value.isEmpty else { return }
        var add = q
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}
