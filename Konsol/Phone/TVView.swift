import SwiftUI

/// Telefon: canlı TV. Kanal seç, araç ekranında oynasın.
struct TVView: View {
    @ObservedObject private var svc = IPTVService.shared
    @ObservedObject private var tv = TVPlayer.shared
    @ObservedObject private var car = CarSession.shared
    @State private var query = ""
    @State private var category: String? = "recent"
    @State private var showAccount = false

    var body: some View {
        NavigationStack {
            Group {
                if svc.isConfigured {
                    channelsScreen
                } else {
                    TVAccountForm()
                }
            }
            .navigationTitle("TV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if svc.isConfigured {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showAccount = true } label: { Image(systemName: "person.crop.circle") }
                    }
                }
            }
            .sheet(isPresented: $showAccount) {
                NavigationStack { TVAccountForm(editing: true) }.tint(Brand.accent)
            }
        }
    }

    // MARK: Kanallar

    private var channelsScreen: some View {
        List {
            if tv.channel != nil {
                Section { nowPlaying }
            }
            if query.isEmpty {
                Section { chips.listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
            }
            Section {
                if svc.loading && svc.channels.isEmpty {
                    HStack { Spacer(); ProgressView("Kanallar yükleniyor"); Spacer() }
                } else if let e = svc.error {
                    Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    Button("Tekrar dene") { Task { await svc.load() } }
                } else if shown.isEmpty {
                    Text(category == "recent" ? "Henüz kanal izlemedin. Bir kategori seç." : "Kanal yok")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(shown) { c in
                        Button { play(c) } label: { row(c) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Kanal ara")
        .refreshable { await svc.load() }
        .task {
            await svc.loadIfNeeded()
            if category == "recent" && svc.recent.isEmpty { category = svc.categories.first?.id }
        }
    }

    private var shown: [TVChannel] {
        if !query.isEmpty { return svc.search(query) }
        if category == "recent" { return svc.recent }
        return svc.channels(in: category)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if !svc.recent.isEmpty { chip("Son izlenenler", id: "recent") }
                ForEach(svc.categories.filter { !svc.channels(in: $0.id).isEmpty }) { chip($0.name, id: $0.id) }
            }
            .padding(.vertical, 4)
        }
    }

    private func chip(_ title: String, id: String) -> some View {
        Button { category = id } label: {
            Text(title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(category == id ? Color.primary : Color.secondary.opacity(0.15)))
                .foregroundStyle(category == id ? Color(.systemBackground) : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private func row(_ c: TVChannel) -> some View {
        HStack(spacing: 12) {
            logo(c, size: 44)
            Text(c.name).font(.body).lineLimit(2)
            Spacer()
            if tv.channel == c {
                Image(systemName: tv.isPlaying ? "speaker.wave.2.fill" : "pause.fill").foregroundStyle(.tint)
            }
        }
        .contentShape(Rectangle())
    }

    private func logo(_ c: TVChannel?, size: CGFloat) -> some View {
        AsyncImage(url: c?.logo) { img in
            img.resizable().scaledToFit()
        } placeholder: {
            Image(systemName: "tv").foregroundStyle(.secondary)
        }
        .frame(width: size, height: size)
        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: Oynatılan

    private var nowPlaying: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                logo(tv.channel, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tv.channel?.name ?? "").font(.headline).lineLimit(2)
                    Text(stateText).font(.caption).foregroundStyle(tv.failed ? .red : .secondary)
                }
                Spacer()
            }
            HStack {
                key("chevron.up") { tv.step(-1) }
                Spacer()
                Button { tv.playPause() } label: {
                    Image(systemName: tv.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title)
                        .frame(width: 64, height: 64)
                        .background(Circle().fill(Brand.accentGradient))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                Spacer()
                key("chevron.down") { tv.step(1) }
            }
            .padding(.horizontal, 8)
        }
        .padding(.vertical, 6)
    }

    private var stateText: String {
        if tv.failed { return "Yayın açılamadı" }
        if tv.buffering { return "Yükleniyor…" }
        if !car.carConnected { return tv.isPlaying ? "Ses oynuyor • araca bağlanınca görüntü gelir" : "Durdu" }
        if !car.videoAllowed { return "Sürüşte yalnızca ses" }
        return tv.isPlaying ? "Araç ekranında oynuyor" : "Durdu"
    }

    private func key(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title2).frame(width: 52, height: 52)
        }
        .buttonStyle(.plain)
    }

    private func play(_ c: TVChannel) {
        CarSession.shared.playChannel(c, list: shown)
    }
}

/// IPTV hesabı ekleme / düzenleme.
struct TVAccountForm: View {
    var editing = false
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var svc = IPTVService.shared
    @State private var kind: IPTVService.Kind = IPTVService.shared.kind
    @State private var server = IPTVService.shared.server
    @State private var username = IPTVService.shared.username
    @State private var password = ""
    @State private var m3u = IPTVService.shared.m3uURL

    var body: some View {
        Form {
            Section {
                Picker("Bağlantı", selection: $kind) {
                    ForEach(IPTVService.Kind.allCases) { Text($0 == .xtream ? "Kullanıcı adı" : "M3U").tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("IPTV sağlayıcının verdiği bilgileri gir. Şifre yalnızca bu telefonda, güvenli olarak saklanır.")
            }

            if kind == .xtream {
                Section("Hesap") {
                    TextField("Sunucu (örn. http://sunucu.com:8080)", text: $server)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Kullanıcı adı", text: $username)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField(editing && !svc.password.isEmpty ? "Şifre (değiştirmek için yaz)" : "Şifre", text: $password)
                }
            } else {
                Section("M3U bağlantısı") {
                    TextField("http://…/get.php?…&type=m3u_plus", text: $m3u, axis: .vertical)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
            }

            Section {
                Button {
                    let pass = password.isEmpty ? svc.password : password
                    svc.save(kind: kind, server: server, username: username, password: pass, m3u: m3u)
                    if editing { dismiss() }
                } label: {
                    HStack { Spacer(); Text("Bağlan").bold(); Spacer() }
                }
                .disabled(!canSave)
            }

            if let e = svc.error, !svc.isConfigured {
                Section { Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }

            if editing && svc.isConfigured {
                Section {
                    Button("Hesabı kaldır", role: .destructive) { svc.signOut(); dismiss() }
                }
            }
        }
        .navigationTitle(editing ? "TV hesabı" : "TV")
        .toolbar {
            if editing { ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } } }
        }
    }

    private var canSave: Bool {
        kind == .m3u ? !m3u.trimmingCharacters(in: .whitespaces).isEmpty
                     : !server.isEmpty && !username.isEmpty && !(password.isEmpty && svc.password.isEmpty)
    }
}
