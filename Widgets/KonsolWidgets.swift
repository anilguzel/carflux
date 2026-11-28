import WidgetKit
import SwiftUI
import ActivityKit

// MARK: - Widget (iPhone ana ekran / kilit ekranı ve iOS 26 ile CarPlay ekranı)

struct KonsolEntry: TimelineEntry {
    let date: Date
    let title: String
    let playing: Bool
    let navText: String?
}

struct KonsolProvider: TimelineProvider {
    func placeholder(in context: Context) -> KonsolEntry {
        KonsolEntry(date: .now, title: "YouTube", playing: false, navText: nil)
    }
    func getSnapshot(in context: Context, completion: @escaping (KonsolEntry) -> Void) {
        completion(current())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<KonsolEntry>) -> Void) {
        completion(Timeline(entries: [current()], policy: .never))
    }
    private func current() -> KonsolEntry {
        let d = KonsolShared.defaults
        let nav = d.string(forKey: KonsolShared.Key.navText)
        return KonsolEntry(date: .now,
                           title: d.string(forKey: KonsolShared.Key.lastTitle) ?? "Henüz video açılmadı",
                           playing: d.bool(forKey: KonsolShared.Key.isPlaying),
                           navText: (nav?.isEmpty ?? true) ? nil : nav)
    }
}

struct KonsolWidgetView: View {
    var entry: KonsolEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "play.rectangle.fill").foregroundStyle(.red)
                Text("Konsol").font(.caption.bold())
                Spacer(minLength: 0)
                if entry.playing { Image(systemName: "speaker.wave.2.fill").font(.caption2) }
            }
            if let nav = entry.navText {
                Label(nav, systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .font(.caption).lineLimit(2)
            }
            Text(entry.title).font(.caption).foregroundStyle(.secondary).lineLimit(family == .systemSmall ? 2 : 1)
            Spacer(minLength: 0)
            if family != .systemSmall {
                // Orta boyutta ayrı dokunulabilir düğmeler (küçük widget tek dokunuş destekler).
                HStack(spacing: 10) {
                    Link(destination: KonsolShared.url(.playpause)) {
                        Label(entry.playing ? "Durdur" : "Oynat", systemImage: entry.playing ? "pause.fill" : "play.fill")
                    }
                    Link(destination: KonsolShared.url(.list)) { Label("Videolar", systemImage: "list.bullet") }
                    Link(destination: KonsolShared.url(.map)) { Label("Harita", systemImage: "map.fill") }
                }
                .font(.caption.bold())
                .labelStyle(.titleAndIcon)
            }
        }
        .widgetURL(KonsolShared.url(.list))
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct KonsolWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "KonsolWidget", provider: KonsolProvider()) { entry in
            KonsolWidgetView(entry: entry)
        }
        .configurationDisplayName("Konsol")
        .description("Son video, navigasyon ve hızlı kontroller.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Live Activity

struct KonsolLiveActivity: Widget {
    private static func icon(_ s: KonsolActivityAttributes.ContentState) -> String {
        s.kind == "nav" ? "arrow.triangle.turn.up.right.diamond.fill" : (s.isPlaying ? "play.rectangle.fill" : "pause.rectangle.fill")
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: KonsolActivityAttributes.self) { ctx in
            HStack(spacing: 12) {
                Image(systemName: Self.icon(ctx.state)).font(.title2).foregroundStyle(ctx.state.kind == "nav" ? .blue : .red)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ctx.state.title).font(.headline).lineLimit(1)
                    Text(ctx.state.subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding()
            .widgetURL(KonsolShared.url(ctx.state.kind == "nav" ? .map : .youtube))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: Self.icon(ctx.state)).font(.title2)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(ctx.state.title).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(ctx.state.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            } compactLeading: {
                Image(systemName: Self.icon(ctx.state))
            } compactTrailing: {
                Text(ctx.state.kind == "nav"
                     ? (ctx.state.subtitle.components(separatedBy: " •").first ?? "")
                     : (ctx.state.isPlaying ? "▶︎" : "❚❚"))
                    .font(.caption2)
            } minimal: {
                Image(systemName: Self.icon(ctx.state))
            }
        }
    }
}

@main
struct KonsolWidgetBundle: WidgetBundle {
    var body: some Widget {
        KonsolWidget()
        KonsolLiveActivity()
    }
}
