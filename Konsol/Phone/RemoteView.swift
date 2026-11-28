import SwiftUI

/// Telefon kumandası: YouTube'u telefonda gez, dokunduğun video araç ekranında oynasın.
/// Üstte oynatılan video ve tuşları, altında arama ve kapak resimli video listesi.
/// İmleç ve klavye ayrı bir tam ekranda (yalnızca gerektiğinde).
struct RemoteView: View {
    @ObservedObject private var car = CarSession.shared
    @ObservedObject private var browser = CarSession.shared.browser
    @State private var query = ""
    @State private var feed: Feed = .home
    @State private var videos: [WebVideo] = []
    @State private var loading = false
    @State private var showSettings = false
    @State private var showManual = false

    enum Feed: String, CaseIterable, Identifiable {
        case home = "Ana sayfa", subs = "Abonelikler", history = "Geçmiş", search = "Arama"
        var id: String { rawValue }
        var url: URL? {
            switch self {
            case .home: return URL(string: "https://m.youtube.com/")
            case .subs: return URL(string: "https://m.youtube.com/feed/subscriptions")
            case .history: return URL(string: "https://m.youtube.com/feed/history")
            case .search: return nil
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let notice { notice }
                    if browser.videoID != nil { nowPlaying }
                    feedChips
                    videoList
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .refreshable { await reload() }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "YouTube'da video ara")
            .onSubmit(of: .search) { search() }
            .navigationTitle("YouTube")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { statusDot }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showManual = true } label: { Image(systemName: "cursorarrow.rays") }
                        .accessibilityLabel("İmleç ve klavye")
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView().tint(Brand.accent) }
            .fullScreenCover(isPresented: $showManual) { ManualControlView() }
            .task {
                guard videos.isEmpty else { return }
                browser.loadHomeIfNeeded()
                await fetchVideos(retries: 5)
            }
        }
    }

    // MARK: Durum

    private var statusDot: some View {
        HStack(spacing: 6) {
            Circle().fill(status.color).frame(width: 8, height: 8)
            Text(status.short).font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Yalnızca bir şey yapılması gerekiyorsa görünen tek satırlık uyarı.
    private var notice: AnyView? {
        if car.mode == .browser && car.canConfirmPark {
            return AnyView(
                Button { car.confirmPark() } label: {
                    Label("Park halindeyim, görüntüyü aç", systemImage: "parkingsign.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            )
        }
        if !car.carConnected {
            return AnyView(
                Label("Araca bağlanınca seçtiğin video araç ekranında açılır.", systemImage: "car")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            )
        }
        return nil
    }

    // MARK: Oynatılan

    private var nowPlaying: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                thumbnail(browser.videoID, width: 96)
                Text(browser.title.replacingOccurrences(of: " - YouTube", with: ""))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                control("gobackward.10") { browser.seek(by: -10) }
                Spacer()
                Button { browser.playPause() } label: {
                    Image(systemName: browser.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title)
                        .frame(width: 64, height: 64)
                        .background(Circle().fill(Brand.accentGradient))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                Spacer()
                control("goforward.10") { browser.seek(by: 10) }
            }
            .padding(.horizontal, 8)
            HStack(spacing: 10) {
                chip(browser.videoFullscreen ? "Küçült" : "Tam ekran",
                     browser.videoFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                     active: browser.videoFullscreen) {
                    if !browser.videoFullscreen { car.mode = .browser }
                    browser.toggleFullscreen()
                }
                chip(browser.isMuted ? "Ses kapalı" : "Ses açık",
                     browser.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                     active: !browser.isMuted, warn: browser.isMuted) { browser.unmute() }
            }
        }
        .padding(14)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    private func control(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title2).frame(width: 52, height: 52)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
    }

    private func chip(_ title: String, _ icon: String, active: Bool, warn: Bool = false,
                      _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.footnote.weight(.medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12)
                    .fill(warn ? Color.red.opacity(0.15) : (active ? Brand.accent.opacity(0.15) : Color.secondary.opacity(0.12))))
                .foregroundStyle(warn ? Color.red : (active ? Brand.accent : Color.primary))
        }
        .buttonStyle(.plain)
    }

    // MARK: Liste

    private var feedChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Feed.allCases.filter { $0 != .search || feed == .search }) { f in
                    Button { open(f) } label: {
                        Text(f.rawValue)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(feed == f ? Color.primary : Color.secondary.opacity(0.15)))
                            .foregroundStyle(feed == f ? Color(.systemBackground) : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var videoList: some View {
        if videos.isEmpty {
            VStack(spacing: 10) {
                if loading { ProgressView() }
                Text(loading ? "Videolar yükleniyor" : emptyText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 160)
        } else {
            LazyVStack(spacing: 12) {
                ForEach(videos) { v in
                    Button { play(v) } label: { row(v) }
                        .buttonStyle(.plain)
                }
                Button {
                    browser.loadMore()
                    Task { try? await Task.sleep(for: .seconds(1.5)); await fetchVideos(retries: 1) }
                } label: {
                    Label("Daha fazla", systemImage: "arrow.down.circle")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
            }
        }
    }

    @State private var homeFallbackTried = false

    private var emptyText: String {
        if (feed == .subs || feed == .history) && !GoogleAccount.shared.isConnected {
            return "Bunun için Google hesabını bağla (sağ üstte ayarlar)."
        }
        return "Video bulunamadı. Aşağı çekip yenile."
    }

    private func row(_ v: WebVideo) -> some View {
        HStack(alignment: .top, spacing: 12) {
            thumbnail(v.id, width: 140)
                .overlay(alignment: .center) {
                    if v.id == browser.videoID {
                        Image(systemName: browser.isPlaying ? "speaker.wave.2.fill" : "pause.fill")
                            .padding(8)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                }
            Text(v.title)
                .font(.subheadline)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
    }

    private func thumbnail(_ id: String?, width: CGFloat) -> some View {
        AsyncImage(url: id.flatMap { URL(string: "https://i.ytimg.com/vi/\($0)/mqdefault.jpg") }) { img in
            img.resizable().scaledToFill()
        } placeholder: {
            Rectangle().fill(Color.secondary.opacity(0.15))
                .overlay(Image(systemName: "play.rectangle").foregroundStyle(.secondary))
        }
        .frame(width: width, height: width * 9 / 16)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    // MARK: İşlemler

    private func play(_ v: WebVideo) {
        car.play(v)
    }

    private func open(_ f: Feed) {
        feed = f
        homeFallbackTried = false
        if let url = f.url {
            browser.setFullscreen(false)
            browser.open(url: url)
            car.mode = .browser
        }
        Task { await reload() }
    }

    private func search() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        feed = .search
        browser.setFullscreen(false)
        browser.open(text)
        car.mode = .browser
        Task { await reload() }
    }

    private func reload() async {
        videos = []
        try? await Task.sleep(for: .seconds(1.5))
        await fetchVideos(retries: 4)
    }

    @MainActor private func fetchVideos(retries: Int) async {
        loading = true
        defer { loading = false }
        for attempt in 0...retries {
            let list: [WebVideo] = await withCheckedContinuation { c in browser.listVideos { c.resume(returning: $0) } }
            if !list.isEmpty { videos = list; return }
            if attempt < retries { try? await Task.sleep(for: .seconds(1.2)) }
        }
        // Yeni kurulumda (izleme geçmişi yok) YouTube ana sayfası boş geliyor:
        // popüler videolarla doldur.
        if feed == .home, !homeFallbackTried {
            homeFallbackTried = true
            browser.open("popüler videolar")
            try? await Task.sleep(for: .seconds(1.5))
            await fetchVideos(retries: 4)
        }
    }

    private var status: (short: String, color: Color) {
        if !car.carConnected { return ("Araç yok", .gray) }
        if car.videoAllowed { return ("Park", .green) }
        if car.isStationary { return ("Durdu", .yellow) }
        return ("Sürüş", .orange)
    }
}

/// İmleç ve klavye: araç ekranındaki sayfada elle gezinmek için.
/// Koyu, tam ekran trackpad; altta tek sıra büyük tuş. Klavye yalnızca istenince açılır.
struct ManualControlView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var car = CarSession.shared
    @ObservedObject private var browser = CarSession.shared.browser
    @State private var typed = ""
    @State private var keyboard = false
    @FocusState private var typing: Bool

    private var ready: Bool { car.carConnected && car.videoAllowed && car.mode == .browser }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                Spacer()
                Text(ready ? "Araç ekranını kontrol ediyorsun" : hint)
                    .font(.footnote)
                    .foregroundStyle(ready ? Color.white.opacity(0.6) : .orange)
                Spacer()
                Color.clear.frame(width: 40, height: 40)
            }

            TrackpadView()
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .overlay {
                    VStack(spacing: 6) {
                        Image(systemName: "hand.point.up.left").font(.largeTitle)
                        Text("Sürükle: imleç  •  Dokun: tıkla").font(.footnote)
                    }
                    .foregroundStyle(Color.white.opacity(0.25))
                    .allowsHitTesting(false)
                }
                .overlay(alignment: .trailing) {
                    Text("KAYDIR")
                        .font(.caption2.weight(.bold))
                        .kerning(2)
                        .foregroundStyle(Color.white.opacity(0.3))
                        .rotationEffect(.degrees(90))
                        .fixedSize()
                        .frame(width: 30)
                        .padding(.trailing, 20)
                        .allowsHitTesting(false)
                }
                .opacity(ready ? 1 : 0.5)

            if keyboard {
                HStack(spacing: 8) {
                    TextField("", text: $typed, prompt: Text("Araç ekranına yaz").foregroundStyle(.white.opacity(0.4)))
                        .focused($typing)
                        .submitLabel(.send)
                        .onSubmit(send)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.12)))
                    round("delete.left") { browser.backspace() }
                }
            }

            HStack(spacing: 14) {
                round("chevron.left") { browser.back() }
                round("house") { browser.home(); car.mode = .browser }
                round(keyboard ? "keyboard.chevron.compact.down" : "keyboard", active: keyboard) {
                    keyboard.toggle()
                    typing = keyboard
                }
                round("arrow.clockwise") { browser.reload() }
                round("return") { browser.enter() }
            }
        }
        .padding()
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private var hint: String {
        if !car.carConnected { return "Araç bağlı değil" }
        if !car.videoAllowed { return "Sürüşte kapalı" }
        return "Araçta YouTube açık değil"
    }

    private func send() {
        guard !typed.isEmpty else { browser.enter(); return }
        browser.type(typed)
        browser.enter()
        typed = ""
    }

    private func round(_ icon: String, active: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title3.weight(.medium))
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(Circle().fill(active ? Brand.accent : Color.white.opacity(0.12)).frame(width: 54, height: 54))
        }
        .buttonStyle(.plain)
    }
}
