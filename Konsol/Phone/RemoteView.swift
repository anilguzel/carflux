import SwiftUI

/// Telefon kumandası. Araç ekranı artık kendi listesi ve butonlarıyla yönetildiği için
/// telefonda öne çıkan şey "şimdi oynatılan" ve büyük oynatma tuşları; trackpad ve klavye
/// yalnızca gerektiğinde açılan yedek araçlar.
struct RemoteView: View {
    @ObservedObject private var car = CarSession.shared
    @ObservedObject private var browser = CarSession.shared.browser
    @State private var query = ""
    @State private var typed = ""
    @State private var showSettings = false
    @State private var showPad = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                searchBar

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
                    .controlSize(.large)
                }

                if !car.carConnected {
                    Label("Telefonu arabaya bağlayınca Konsol araç ekranında açılır. Buradan arayıp oynatabilirsin; görüntü araçta park halindeyken gösterilir.",
                          systemImage: "car")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                }

                nowPlaying

                DisclosureGroup(isExpanded: $showPad) {
                    VStack(spacing: 10) {
                        TrackpadView()
                            .frame(height: 240)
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
                        HStack {
                            IconButton("chevron.left") { browser.back() }
                            IconButton("chevron.right") { browser.forward() }
                            IconButton("arrow.clockwise") { browser.reload() }
                            IconButton("house") { browser.home(); car.mode = .browser }
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    Label("Trackpad ve klavye", systemImage: "hand.point.up.left")
                        .font(.subheadline)
                }
            }
            .padding()
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }

    // MARK: Parçalar

    private var header: some View {
        HStack {
            Circle().fill(status.color).frame(width: 10, height: 10)
            Text(status.text).font(.subheadline).lineLimit(1)
            Spacer()
            Picker("Mod", selection: $car.mode) {
                Text("Harita").tag(CarMode.map)
                Text("YouTube").tag(CarMode.browser)
            }
            .pickerStyle(.segmented)
            .frame(width: 160)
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

    private var nowPlaying: some View {
        VStack(spacing: 14) {
            Text(browser.title.isEmpty ? "Henüz bir şey açılmadı" : browser.title)
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)

            HStack(spacing: 28) {
                bigButton("gobackward.10", size: 26) { browser.seek(by: -10) }
                bigButton(browser.isPlaying ? "pause.circle.fill" : "play.circle.fill", size: 58) { browser.playPause() }
                bigButton("goforward.10", size: 26) { browser.seek(by: 10) }
            }

            HStack(spacing: 10) {
                pill(browser.videoFullscreen ? "Küçült" : "Büyüt",
                     browser.videoFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                    browser.toggleFullscreen()
                }
                pill("Liste", "list.bullet.rectangle") {
                    car.mode = .browser
                    car.showVideoList()
                }
                pill(browser.isMuted ? "Sesi aç" : "Ses açık",
                     browser.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill") { browser.unmute() }
                    .tint(browser.isMuted ? .red : .accentColor)
            }

            if browser.videoFullscreen && !browser.fullscreenHasVideo {
                Label("Tam ekran açık ama sayfada video yok. Bir video aç, otomatik büyür.",
                      systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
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

    private func bigButton(_ icon: String, size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: size)) }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
    }

    private func pill(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.footnote).frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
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
