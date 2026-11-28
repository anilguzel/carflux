import SwiftUI
import MapKit

/// Telefondan hedef arama, uygulama seçme, rota seçme ve navigasyonu yönetme.
struct NavView: View {
    @ObservedObject private var nav = NavigationManager.shared
    @State private var query = ""
    @State private var picked: MKMapItem?
    @State private var apps: [ExternalNavApp] = []
    @AppStorage(NavPreference.key) private var navPref = NavPreference.ask.rawValue
    @AppStorage("navAsked") private var navAsked = false
    @State private var showPicker = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { showPicker = true } label: {
                        HStack {
                            Image(systemName: "arrow.triangle.turn.up.right.diamond.fill").foregroundStyle(.tint)
                            Text("Rota şununla açılır")
                            Spacer()
                            Text(NavPreference.current.title).foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                    .foregroundStyle(.primary)
                }
                if nav.isNavigating {
                    Section("Yolda") {
                        Text(nav.currentInstruction).font(.headline)
                        Text(nav.remainingText).foregroundStyle(.secondary)
                        Button("Navigasyonu bitir", role: .destructive) { nav.stop() }
                    }
                } else if !nav.routes.isEmpty {
                    Section("Rotalar: \(nav.destination?.name ?? "")") {
                        ForEach(nav.routes.indices, id: \.self) { i in
                            Button { nav.start(routeIndex: i) } label: {
                                VStack(alignment: .leading) {
                                    Text(nav.routes[i].name.isEmpty ? "Rota \(i + 1)" : nav.routes[i].name)
                                        .font(.headline)
                                    Text(NavigationManager.describe(nav.routes[i]))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                if nav.results.isEmpty && !nav.isNavigating && nav.routes.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Nereye gitmek istersin?", systemImage: "magnifyingglass")
                                .font(.headline)
                            Text("Yukarıdan adres ya da yer ara. Araçta da \"Nereye?\" ile arayabilirsin.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
                if !nav.results.isEmpty {
                Section("Sonuçlar") {
                    ForEach(nav.results, id: \.self) { item in
                        Button {
                            if !nav.go(to: item) {
                                apps = ExternalNavApp.installed
                                picked = item
                            }
                        } label: {
                            VStack(alignment: .leading) {
                                Text(item.name ?? "-")
                                Text(item.placemark.title ?? "")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                }
            }
            .searchable(text: $query, prompt: "Adres veya yer ara")
            .onSubmit(of: .search) { nav.search(query) }
            .navigationTitle("Navigasyon")
            .onAppear {
                // İlk açılışta: telefondaki navigasyon uygulamalarından birini seçtir.
                if !navAsked { showPicker = true }
            }
            .sheet(isPresented: $showPicker, onDismiss: { navAsked = true }) {
                NavAppPicker(selection: $navPref)
                    .tint(Brand.accent)
                    .presentationDetents([.medium, .large])
            }
            .confirmationDialog("Hangi uygulamayla gidelim?",
                                isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } }),
                                titleVisibility: .visible,
                                presenting: picked) { item in
                Button("Cabio (araç ekranında)") { nav.preview(item) }
                ForEach(apps) { app in
                    Button(app.title) { nav.handOff(item, to: app) }
                }
                Button("Vazgeç", role: .cancel) {}
            } message: { item in
                Text(item.name ?? "")
            }
        }
    }
}

/// Varsayılan navigasyon uygulaması seçimi: yalnızca telefonda kurulu olanlar.
struct NavAppPicker: View {
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(NavPreference.available.filter { $0 != .ask }) { p in
                        row(p)
                    }
                } footer: {
                    Text("Telefonunda kurulu olanlar listelenir. Hedef seçince rota seçtiğin uygulamada açılır; istersen buradan değiştirebilirsin.")
                }
                Section { row(.ask) }
            }
            .navigationTitle("Hangi navigasyon?")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func row(_ p: NavPreference) -> some View {
        Button {
            selection = p.rawValue
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon(p))
                    .font(.title3)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 8).fill(color(p).opacity(0.15)))
                    .foregroundStyle(color(p))
                Text(p.title)
                Spacer()
                if selection == p.rawValue { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
        }
        .foregroundStyle(.primary)
    }

    private func icon(_ p: NavPreference) -> String {
        switch p {
        case .ask: return "questionmark.circle"
        case .konsol: return "car.fill"
        case .appleMaps: return "map.fill"
        case .googleMaps: return "mappin.and.ellipse"
        case .waze: return "location.fill"
        case .yandexNavi: return "location.north.line.fill"
        }
    }

    private func color(_ p: NavPreference) -> Color {
        switch p {
        case .ask: return .gray
        case .konsol: return .red
        case .appleMaps: return .green
        case .googleMaps: return .blue
        case .waze: return .cyan
        case .yandexNavi: return .orange
        }
    }
}
