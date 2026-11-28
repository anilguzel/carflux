import SwiftUI
import MapKit

/// Telefondan hedef arama, rota seçme ve navigasyonu yönetme.
struct NavView: View {
    @ObservedObject private var nav = NavigationManager.shared
    @State private var query = ""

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

                Section("Sonuçlar") {
                    ForEach(nav.results, id: \.self) { item in
                        Button { nav.preview(item) } label: {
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
            .searchable(text: $query, prompt: "Adres veya yer ara")
            .onSubmit(of: .search) { nav.search(query) }
            .navigationTitle("Navigasyon")
        }
    }
}
