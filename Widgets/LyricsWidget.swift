import LyricsCore
import SwiftUI
import WidgetKit

struct LyricsEntry: TimelineEntry {
    let date: Date
    /// `nil` when nothing is playing.
    let frame: LyricsFrame?
    var hasLyrics = true
}

/// Builds the whole song as one timeline: an entry per lyric line, dated at
/// the moment the line starts. WidgetKit then flips lines on its own, with no
/// further work from the app until the song or its timing changes.
struct LyricsTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> LyricsEntry {
        LyricsEntry(
            date: .now,
            frame: LyricsFrame(date: .now, title: "歌名", artist: "歌手", line: "歌詞會顯示在這裡", nextLine: "下一句歌詞")
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (LyricsEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
        } else {
            completion(entries(from: .now)[0])
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LyricsEntry>) -> Void) {
        completion(Timeline(entries: entries(from: .now), policy: .never))
    }

    private func entries(from start: Date) -> [LyricsEntry] {
        let idle = LyricsEntry(date: start, frame: nil)
        guard let shared = AppGroup.store?.load() else { return [idle] }

        let end = shared.estimatedEnd
        if let end, end <= start {
            return [idle]
        }
        var entries = shared.frames(from: start).map {
            LyricsEntry(date: $0.date, frame: $0, hasLyrics: shared.engine != nil)
        }
        if let end, let last = entries.last, end > last.date {
            entries.append(LyricsEntry(date: end, frame: nil))
        }
        return entries
    }
}

struct LyricsWidgetView: View {
    let entry: LyricsEntry

    var body: some View {
        if let frame = entry.frame {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: frame.title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(verbatim: currentText(frame))
                    .font(.headline)
                    .minimumScaleFactor(0.6)
                    .lineLimit(3)
                if !frame.nextLine.isEmpty {
                    Text(verbatim: frame.nextLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            VStack(spacing: 6) {
                Image(systemName: "music.note")
                    .font(.title2)
                Text("開啟 CarLyrics 開始辨識")
                    .font(.caption)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.secondary)
        }
    }

    private func currentText(_ frame: LyricsFrame) -> String {
        if !entry.hasLyrics { return "找不到同步歌詞" }
        return frame.line.isEmpty ? "♪" : frame.line
    }
}

struct LyricsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: AppGroup.widgetKind, provider: LyricsTimelineProvider()) { entry in
            LyricsWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("歌詞")
        .description("顯示正在播放歌曲的同步歌詞。")
        // CarPlay shows widgets in the systemSmall family.
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
