import SwiftUI
import WebKit
import CoreLocation

struct ContentView: View {
    @AppStorage("onboarded") private var onboarded = false

    var body: some View {
        if onboarded {
            TabView {
                RemoteView()
                    .tabItem { Label("YouTube", systemImage: "play.rectangle.fill") }
                NavView()
                    .tabItem { Label("Navigasyon", systemImage: "map") }
                TVView()
                    .tabItem { Label("TV", systemImage: "tv") }
            }
            .tint(Brand.accent)
        } else {
            OnboardingView()
                .tint(Brand.accent)
        }
    }
}

// MARK: - Google hesabı (YouTube oturumu)

/// YouTube ve Google oturumu tarayıcının çerez deposunda tutulur; araç ekranındaki
/// tarayıcı aynı depoyu kullandığı için bir kez giriş yapmak yeterli.
final class GoogleAccount: ObservableObject {
    static let shared = GoogleAccount()
    @Published private(set) var isConnected = false

    static let signInURL = URL(string:
        "https://accounts.google.com/ServiceLogin?service=youtube&hl=tr&continue=https%3A%2F%2Fm.youtube.com%2F")!

    /// Google gömülü tarayıcılarda girişi engelleyebildiği için Safari kimliğiyle açıyoruz.
    static let safariUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1"

    init() { refresh() }

    func refresh() {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            let names: Set<String> = ["SAPISID", "__Secure-3PAPISID", "LOGIN_INFO"]
            let ok = cookies.contains { c in
                (c.domain.hasSuffix("youtube.com") || c.domain.hasSuffix("google.com")) && names.contains(c.name)
            }
            DispatchQueue.main.async { self.isConnected = ok }
        }
    }

    func signOut() {
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        store.fetchDataRecords(ofTypes: types) { records in
            let google = records.filter { $0.displayName.contains("google") || $0.displayName.contains("youtube") }
            store.removeData(ofTypes: types, for: google) {
                DispatchQueue.main.async {
                    self.refresh()
                    CarSession.shared.browser.reload()
                }
            }
        }
    }
}

/// Google giriş sayfası. YouTube'a dönünce giriş tamamlanmış sayılır.
struct GoogleSignInView: UIViewRepresentable {
    var onDone: () -> Void

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.customUserAgent = GoogleAccount.safariUserAgent
        wv.navigationDelegate = context.coordinator
        wv.load(URLRequest(url: GoogleAccount.signInURL))
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onDone: () -> Void
        private var finished = false
        init(onDone: @escaping () -> Void) { self.onDone = onDone }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !finished, let host = webView.url?.host, host.hasSuffix("youtube.com") else { return }
            finished = true
            GoogleAccount.shared.refresh()
            CarSession.shared.browser.reload()
            onDone()
        }
    }
}

struct GoogleSignInSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            GoogleSignInView { dismiss() }
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Google ile bağlan")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } }
                }
        }
    }
}

// MARK: - Tanıtım

struct OnboardingView: View {
    @AppStorage("onboarded") private var onboarded = false
    @AppStorage(NavPreference.key) private var navPref = NavPreference.ask.rawValue
    @ObservedObject private var account = GoogleAccount.shared
    @ObservedObject private var location = LocationService.shared
    @State private var step = 0
    @State private var showSignIn = false

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $step) {
                welcome.tag(0)
                locationPage.tag(1)
                accountPage.tag(2)
                mapsPage.tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            .animation(.easeInOut, value: step)
        }
        .sheet(isPresented: $showSignIn, onDismiss: { account.refresh() }) { GoogleSignInSheet() }
    }

    private func page<Content: View>(_ icon: String, _ title: String, _ text: String,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: icon).font(.system(size: 64)).foregroundStyle(.tint)
            Text(title).font(.title2.bold()).multilineTextAlignment(.center)
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center)
            content()
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 28)
    }

    private var welcome: some View {
        page("car.rear.and.tire.marks", "Cabio'ya hoş geldin",
             "Araç ekranında YouTube ve navigasyon. Görüntü park halindeyken açılır, sürüşte ses devam eder.") {
            Button("Başlayalım") { step = 1 }.buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    private var locationPage: some View {
        page("location.circle", "Konum",
             "Haritada nerede olduğunu göstermek, rota çizmek ve aracın park halinde olduğunu anlamak için.") {
            if location.isAuthorized {
                Label("İzin verildi", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Button("Devam") { step = 2 }.buttonStyle(.borderedProminent).controlSize(.large)
            } else {
                Button("Konuma izin ver") { location.requestPermission() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                Button("Sonra") { step = 2 }
            }
        }
    }

    private var accountPage: some View {
        page("person.crop.circle.badge.checkmark", "Google ile bağlan",
             "YouTube'da aboneliklerin, oynatma listelerin ve önerilerin araç ekranında da seninle olsun. Bir kez giriş yeterli.") {
            if account.isConnected {
                Label("Google hesabı bağlı", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Button("Devam") { step = 3 }.buttonStyle(.borderedProminent).controlSize(.large)
            } else {
                Button { showSignIn = true } label: {
                    Label("Google ile bağlan", systemImage: "g.circle.fill")
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                Button("Şimdilik geç") { step = 3 }
            }
        }
    }

    private var mapsPage: some View {
        page("map", "Navigasyon",
             "Bir yere gitmek istediğinde hangi uygulama açılsın? Google Maps kendi Google hesabınla açılır.") {
            Picker("Varsayılan", selection: $navPref) {
                ForEach(NavPreference.available) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            .frame(maxHeight: 220)
            Button("Cabio'yu aç") {
                UserDefaults.standard.set(true, forKey: "onboarded")
                LocationService.shared.start()
                onboarded = true
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
        }
    }
}

// MARK: - Ayarlar

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("onboarded") private var onboarded = true
    @AppStorage(NavPreference.key) private var navPref = NavPreference.ask.rawValue
    @AppStorage(NavigationManager.voiceKey) private var navVoice = false
    @ObservedObject private var account = GoogleAccount.shared
    @State private var showSignIn = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Google hesabı") {
                    if account.isConnected {
                        Label("Bağlı: YouTube oturumu açık", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Button("Çıkış yap", role: .destructive) { account.signOut() }
                    } else {
                        Button { showSignIn = true } label: { Label("Google ile bağlan", systemImage: "g.circle.fill") }
                    }
                }
                Section {
                    Picker("Rota şununla açılsın", selection: $navPref) {
                        ForEach(NavPreference.available) { Text($0.title).tag($0.rawValue) }
                    }
                    .pickerStyle(.navigationLink)
                    Toggle("Sesli yönlendirme", isOn: $navVoice)
                } header: {
                    Text("Navigasyon")
                } footer: {
                    Text("Google Maps, telefondaki kendi Google hesabıyla açılır.")
                }
                #if targetEnvironment(simulator)
                Section("Test") {
                    Toggle("Sürüş modunu dene", isOn: Binding(get: { CarSession.shared.simulatorDriving },
                                                                set: { CarSession.shared.simulatorDriving = $0 }))
                }
                #endif
                Section {
                    Button("Tanıtımı yeniden göster") { onboarded = false; dismiss() }
                }
            }
            .navigationTitle("Ayarlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
            .sheet(isPresented: $showSignIn, onDismiss: { account.refresh() }) { GoogleSignInSheet() }
            .onAppear { account.refresh() }
        }
    }
}
