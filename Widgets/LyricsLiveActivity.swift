import ActivityKit
import SwiftUI
import WidgetKit

struct LyricsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsActivityAttributes.self) { context in
            LyricsActivityView(state: context.state)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    Text(verbatim: context.state.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(verbatim: context.state.displayLine)
                        .font(.headline)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
            } compactLeading: {
                Image(systemName: "music.note")
            } compactTrailing: {
                Text(verbatim: context.state.displayLine)
                    .lineLimit(1)
                    .frame(maxWidth: 120)
            } minimal: {
                Image(systemName: "music.note")
            }
        }
        // CarPlay draws Live Activities in the small family (the same one the
        // Apple Watch Smart Stack uses). Without it, CarPlay falls back to the
        // compact Dynamic Island views.
        .supplementalActivityFamilies([.small])
    }
}

struct LyricsActivityView: View {
    @Environment(\.activityFamily) private var family
    let state: LyricsActivityAttributes.ContentState

    var body: some View {
        switch family {
        case .small:
            small
        default:
            regular
        }
    }

    /// CarPlay Dashboard and Apple Watch: the current line only.
    private var small: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: state.title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(verbatim: state.displayLine)
                .font(.headline)
                .minimumScaleFactor(0.6)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
    }

    /// iPhone Lock Screen: the current line and the one after it.
    private var regular: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: state.artist.isEmpty ? state.title : "\(state.title) — \(state.artist)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(verbatim: state.displayLine)
                .font(.title3.bold())
                .minimumScaleFactor(0.6)
                .lineLimit(2)
            if !state.nextLine.isEmpty {
                Text(verbatim: state.nextLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
}

extension LyricsActivityAttributes.ContentState {
    var displayLine: String {
        line.isEmpty ? "♪" : line
    }
}
