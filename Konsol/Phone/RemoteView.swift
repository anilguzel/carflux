import SwiftUI

/// Telefon kumandası: arama, medya tuşları, trackpad, klavye.
struct RemoteView: View {
    @ObservedObject private var car = CarSession.shared
    @State private var query = ""
    @State private var typed = ""
    @State private var showSettings = false

    @ObservedObject private var browser = CarSession.shared.browser

    var body: some View {
        VStack(spacing: 12) {
            header
            searchBar
            mediaButtons

            if browser.videoFullscreen && !browser.fullscreenHasVideo {
                Label("Tam ekran açık ama sayfada video yok. Bir video aç, otomatik büyür.",
                      systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            #if targetEnvironment(simulator)
            Toggle("Sürüş modunu dene (simülatör)", isOn: $car.simulatorDriving)
                .font(.subheadline)
            #endif

            if car.mode == .browser && car.canConfirmPark {
                Button { car.confirmPark() } label: {
                    Label("Park halindeyim, görüntüyü aç", systemImage: "parkingsign.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }

            TrackpadView()
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(alignment: .bottom) {
                    Text(car.videoAllowed && car.mode == .browser
                         ? "Sürükle: imleç • dokun: tıkla • sağ şerit: kaydır"
                         : "Trackpad görüntü açıkken çalışır")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(8)
                        .allowsHitTesting(false)
                }

            keyboardBar
        }
        .padding()
        .sheet(isPresented: $showSettings) { SettingsView() }
    }

    private var header: some View {
        HStack {
            Circle().fill(status.color).frame(width: 10, height: 10)
            Text(status.text).font(.subheadline)
            Spacer()
            Picker("Mod", selection: $car.mode) {
                Text("Harita").tag(CarMode.map)
                Text("YouTube").tag(CarMode.browser)
            }
            .pickerStyle(.segmented)
            .frame(width: 170)
            Button { showSettings = true } label: { Image(systemName: "gearshape") }
        }
    }

    private var searchBar: some View {
        HStack {
            TextField("YouTube'da ara veya adres", text: $query)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.search)
                .onSubmit(openQuery)
            Button(action: openQuery) { Image(systemName: "magnifyingglass") }
                .buttonStyle(.bordered)
        }
    }

    private var mediaButtons: some View {
        HStack {
            IconButton("chevron.left") { browser.back() }
            IconButton("chevron.right") { browser.forward() }
            IconButton("arrow.clockwise") { browser.reload() }
            IconButton("gobackward.10") { browser.seek(by: -10) }
            IconButton("playpause.fill") { browser.playPause() }
            IconButton("goforward.10") { browser.seek(by: 10) }
            IconButton(browser.videoFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                browser.toggleFullscreen()
            }
            IconButton("house") { browser.home(); car.mode = .browser }
        }
    }

    private var keyboardBar: some View {
        HStack {
            TextField("Araç ekranına yaz", text: $typed)
                .textFieldStyle(.roundedBorder)
                .onSubmit(sendTyped)
            Button("Gönder", action: sendTyped).buttonStyle(.bordered)
            IconButton("delete.left") { browser.backspace() }
            IconButton("return") { browser.enter() }
        }
    }

    private func openQuery() {
        browser.open(query)
        car.mode = .browser
    }

    private func sendTyped() {
        browser.type(typed)
        typed = ""
    }

    private var status: (text: String, color: Color) {
        if !car.carConnected { return ("CarPlay bağlı değil", .gray) }
        if car.videoAllowed { return ("Park: görüntü açık", .green) }
        if car.isStationary { return ("Durdu: park onayı bekleniyor", .yellow) }
        return ("Sürüş: yalnızca ses", .orange)
    }
}

private struct IconButton: View {
    let icon: String
    let action: () -> Void
    init(_ icon: String, action: @escaping () -> Void) {
        self.icon = icon
        self.action = action
    }
    var body: some View {
        Button(action: action) { Image(systemName: icon).frame(maxWidth: .infinity) }
            .buttonStyle(.bordered)
    }
}
