import WidgetKit
import SwiftUI
import AppIntents
import ActivityKit

// MARK: - Veri

struct KonsolEntry: TimelineEntry {
    let date: Date
    let state: WidgetState
    let artwork: UIImage?
}

struct KonsolProvider: TimelineProvider {
    func placeholder(in context: Context) -> KonsolEntry {
        var s = WidgetState()
        s.source = .video
        s.title = "Pink Floyd – Another Brick in the Wall"
        s.subtitle = "YouTube"
        return KonsolEntry(date: .now, state: s, artwork: nil)
    }
    func getSnapshot(in context: Context, completion: @escaping (KonsolEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<KonsolEntry>) -> Void) {
        completion(Timeline(entries: [current()], policy: .never))
    }
    private func current() -> KonsolEntry {
        let s = WidgetState.load()
        let img = s.artworkURL.flatMap { try? Data(contentsOf: $0) }.flatMap(UIImage.init(data:))
        return KonsolEntry(date: .now, state: s, artwork: img)
    }
}

// MARK: - Ortak parçalar

private enum Palette {
    static let youtube = LinearGradient(colors: [Color(red: 0.95, green: 0.15, blue: 0.2), Color(red: 0.6, green: 0.05, blue: 0.15)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing)
    static let map = LinearGradient(colors: [Color(red: 0.15, green: 0.7, blue: 0.45), Color(red: 0.05, green: 0.4, blue: 0.35)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing)
    static let tv = LinearGradient(colors: [Color(red: 0.35, green: 0.4, blue: 1.0), Color(red: 0.2, green: 0.1, blue: 0.6)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
    static let night = LinearGradient(colors: [Color(white: 0.16), Color(white: 0.06)], startPoint: .top, endPoint: .bottom)
}

private struct SourceBadge: View {
    let source: WidgetState.Source
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: source == .tv ? "tv.fill" : "play.rectangle.fill")
            Text(source == .tv ? "TV" : "YouTube")
        }
        .font(.caption2.weight(.bold))
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(source == .tv ? Color.indigo : Color.red))
        .foregroundStyle(.white)
    }
}

private struct RoundControl: View {
    let icon: String
    let size: CGFloat
    var prominent = false
    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.42, weight: .bold))
            .frame(width: size, height: size)
            .background(Circle().fill(prominent ? Color.white : Color.white.opacity(0.2)))
            .foregroundStyle(prominent ? Color.black : Color.white)
    }
}

/// Kapak resmi arka plan; yoksa koyu degrade.
private struct ArtworkBackground: View {
    let image: UIImage?
    var body: some View {
        ZStack {
            Palette.night
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
            }
        }
    }
}

// MARK: - 1. Şimdi oynuyor

struct NowPlayingView: View {
    let entry: KonsolEntry
    @Environment(\.widgetFamily) private var family

    private var s: WidgetState { entry.state }

    var body: some View {
        switch family {
        case .accessoryRectangular: lockScreen
        case .systemMedium: medium
        default: small
        }
    }

    private var empty: Bool { s.source == .none || s.title.isEmpty }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if empty { Image(systemName: "play.tv.fill").font(.title3) } else { SourceBadge(source: s.source) }
                Spacer()
            }
            Spacer(minLength: 0)
            Text(empty ? "Konsol" : s.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(3)
                .foregroundStyle(.white)
            if !empty {
                Button(intent: PlayPauseIntent()) {
                    HStack(spacing: 6) {
                        Image(systemName: s.isPlaying ? "pause.fill" : "play.fill")
                        Text(s.isPlaying ? "Durdur" : "Oynat")
                    }
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(.white))
                    .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
            } else {
                Text("Video ya da kanal aç").font(.caption).foregroundStyle(.white.opacity(0.7))
            }
        }
        .foregroundStyle(.white)
        .padding(14)
        .containerBackground(for: .widget) { ArtworkBackground(image: entry.artwork) }
        .widgetURL(KonsolShared.url(s.source == .tv ? .tv : .youtube))
    }

    private var medium: some View {
        HStack(spacing: 14) {
            artworkTile
            VStack(alignment: .leading, spacing: 8) {
                if !empty { SourceBadge(source: s.source) }
                Text(empty ? "Henüz bir şey açılmadı" : s.title)
                    .font(.headline)
                    .lineLimit(2)
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    Button(intent: PlayPauseIntent()) {
                        RoundControl(icon: s.isPlaying ? "pause.fill" : "play.fill", size: 40, prominent: true)
                    }
                    .buttonStyle(.plain)
                    Button(intent: NextIntent()) { RoundControl(icon: "forward.fill", size: 34) }
                        .buttonStyle(.plain)
                    Button(intent: OpenSectionIntent(s.source == .tv ? .tv : .list)) {
                        RoundControl(icon: "list.bullet", size: 34)
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .foregroundStyle(.white)
        .containerBackground(for: .widget) { Palette.night }
    }

    private var artworkTile: some View {
        ZStack {
            if let img = entry.artwork {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                Palette.youtube
                Image(systemName: "play.tv.fill").font(.largeTitle).foregroundStyle(.white)
            }
        }
        .frame(width: 118, height: 118)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var lockScreen: some View {
        HStack(spacing: 8) {
            Image(systemName: s.source == .tv ? "tv.fill" : "play.rectangle.fill").font(.title3)
            VStack(alignment: .leading, spacing: 1) {
                Text(empty ? "Konsol" : s.title).font(.headline).lineLimit(1)
                Text(empty ? "Hazır" : (s.isPlaying ? "Oynuyor" : "Durdu")).font(.caption)
            }
        }
        .containerBackground(for: .widget) { Color.clear }
        .widgetURL(KonsolShared.url(s.source == .tv ? .tv : .youtube))
    }
}

struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "KonsolWidget", provider: KonsolProvider()) { NowPlayingView(entry: $0) }
            .configurationDisplayName("Şimdi oynuyor")
            .description("YouTube videosu ya da TV kanalı; oynat, durdur, sonraki.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
            .contentMarginsDisabled()
    }
}

// MARK: - 2. Hızlı geçiş (YouTube / Harita / TV)

struct QuickLaunchView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if family == .systemSmall {
                VStack(spacing: 6) {
                    tile(.youtube, "YouTube", "play.rectangle.fill", Palette.youtube)
                    HStack(spacing: 6) {
                        tile(.map, "Harita", "map.fill", Palette.map)
                        tile(.tv, "TV", "tv.fill", Palette.tv)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    tile(.youtube, "YouTube", "play.rectangle.fill", Palette.youtube)
                    tile(.map, "Harita", "map.fill", Palette.map)
                    tile(.tv, "TV", "tv.fill", Palette.tv)
                }
            }
        }
        .padding(8)
        .containerBackground(for: .widget) { Palette.night }
    }

    private func tile(_ a: KonsolShared.Action, _ title: String, _ icon: String, _ bg: LinearGradient) -> some View {
        Button(intent: OpenSectionIntent(a)) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.title2.weight(.semibold))
                Text(title).font(.caption.weight(.bold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 16).fill(bg))
        }
        .buttonStyle(.plain)
    }
}

struct QuickLaunchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "KonsolQuick", provider: KonsolProvider()) { _ in QuickLaunchView() }
            .configurationDisplayName("Hızlı geçiş")
            .description("Tek dokunuşla YouTube, Harita ya da TV.")
            .supportedFamilies([.systemSmall, .systemMedium])
            .contentMarginsDisabled()
    }
}

// MARK: - 3. Yol

struct RouteView: View {
    let entry: KonsolEntry
    private var s: WidgetState { entry.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: s.isNavigating ? "arrow.triangle.turn.up.right.diamond.fill" : "location.fill")
                    .font(.title2)
                Spacer()
            }
            Spacer(minLength: 0)
            Text(s.isNavigating ? s.navInstruction : "Nereye?")
                .font(s.isNavigating ? .subheadline.weight(.semibold) : .title2.weight(.bold))
                .lineLimit(3)
            Text(s.isNavigating ? s.navRemaining : "Dokun, hedef seç")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(14)
        .containerBackground(for: .widget) { Palette.map }
        .widgetURL(KonsolShared.url(.map))
    }
}

struct RouteWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "KonsolRoute", provider: KonsolProvider()) { RouteView(entry: $0) }
            .configurationDisplayName("Yol")
            .description("Sıradaki dönüş ve kalan yol; navigasyon yoksa hızlı hedef.")
            .supportedFamilies([.systemSmall])
            .contentMarginsDisabled()
    }
}

// MARK: - Live Activity

struct KonsolLiveActivity: Widget {
    private static func icon(_ s: KonsolActivityAttributes.ContentState) -> String {
        switch s.kind {
        case "nav": return "arrow.triangle.turn.up.right.diamond.fill"
        case "tv": return "tv.fill"
        default: return s.isPlaying ? "play.rectangle.fill" : "pause.rectangle.fill"
        }
    }
    private static func tint(_ s: KonsolActivityAttributes.ContentState) -> Color {
        switch s.kind { case "nav": return .green; case "tv": return .indigo; default: return .red }
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: KonsolActivityAttributes.self) { ctx in
            HStack(spacing: 12) {
                Image(systemName: Self.icon(ctx.state))
                    .font(.title2)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Self.tint(ctx.state)))
                    .foregroundStyle(.white)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ctx.state.title).font(.headline).lineLimit(1)
                    Text(ctx.state.subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if ctx.state.kind != "nav" {
                    Button(intent: PlayPauseIntent()) {
                        Image(systemName: ctx.state.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color.primary.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
            .widgetURL(KonsolShared.url(ctx.state.kind == "nav" ? .map : (ctx.state.kind == "tv" ? .tv : .youtube)))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: Self.icon(ctx.state)).font(.title2).foregroundStyle(Self.tint(ctx.state))
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(ctx.state.title).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if ctx.state.kind != "nav" {
                        Button(intent: PlayPauseIntent()) {
                            Image(systemName: ctx.state.isPlaying ? "pause.fill" : "play.fill").font(.title3)
                        }
                        .buttonStyle(.plain)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(ctx.state.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            } compactLeading: {
                Image(systemName: Self.icon(ctx.state)).foregroundStyle(Self.tint(ctx.state))
            } compactTrailing: {
                Text(ctx.state.kind == "nav"
                     ? (ctx.state.subtitle.components(separatedBy: " •").first ?? "")
                     : (ctx.state.isPlaying ? "▶︎" : "❚❚"))
                    .font(.caption2)
            } minimal: {
                Image(systemName: Self.icon(ctx.state)).foregroundStyle(Self.tint(ctx.state))
            }
        }
    }
}

@main
struct KonsolWidgetBundle: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
        QuickLaunchWidget()
        RouteWidget()
        KonsolLiveActivity()
    }
}
