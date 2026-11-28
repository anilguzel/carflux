import SwiftUI
import MapKit

/// Telefondan hedef arama, uygulama seçme, rota seçme ve navigasyonu yönetme.
struct NavView: View {
    @ObservedObject private var nav = NavigationManager.shared
    @State private var query = ""
    @State private var picked: MKMapItem?
    @State private var apps: [ExternalNavApp] = []

    var body: some View {
        NavigationStack {
            List {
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
            .confirmationDialog("Hangi uygulamayla gidelim?",
                                isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } }),
                                titleVisibility: .visible,
                                presenting: picked) { item in
                Button("Konsol (araç ekranında)") { nav.preview(item) }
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
