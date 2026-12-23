import ActivityKit
import Foundation
import LyricsCore
import WidgetKit

/// Drives the Live Activity: one update per lyric line, sent at the moment
/// the line starts.
///
/// iOS only lets an app *start* a Live Activity while it is in the
/// foreground, so the activity is requested as soon as listening begins and
/// then only updated, which is allowed from the background.
@MainActor
final class LiveActivityController {
    private var activity: Activity<LyricsActivityAttributes>?
    private var ticker: Task<Void, Never>?

    /// Ends activities left behind by an earlier launch of the app.
    func endLeftovers() {
        Task {
            for leftover in Activity<LyricsActivityAttributes>.activities {
                await leftover.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    func begin() {
        guard activity == nil else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            DiagnosticsLog.shared.add("live activity: disabled in Settings")
            return
        }
        let waiting = LyricsActivityAttributes.ContentState(title: "聆聽中…", artist: "", line: "", nextLine: "")
        do {
            activity = try Activity.request(
                attributes: LyricsActivityAttributes(),
                content: ActivityContent(state: waiting, staleDate: nil),
                pushType: nil
            )
            DiagnosticsLog.shared.add("live activity: started")
        } catch {
            DiagnosticsLog.shared.add("live activity: start failed \(error.localizedDescription)")
        }
    }

    /// Replaces whatever is scheduled with the frames of `shared`.
    func show(_ shared: SharedNowPlaying) {
        ticker?.cancel()
        guard let activity else { return }
        let frames = shared.frames(from: .now)
        ticker = Task {
            for frame in frames {
                let delay = frame.date.timeIntervalSinceNow
                if delay > 0 {
                    try? await Task.sleep(for: .seconds(delay))
                }
                if Task.isCancelled { return }
                let state = LyricsActivityAttributes.ContentState(
                    title: frame.title,
                    artist: frame.artist,
                    line: frame.line,
                    nextLine: frame.nextLine
                )
                await activity.update(ActivityContent(state: state, staleDate: nil))
            }
        }
    }

    func end() {
        ticker?.cancel()
        ticker = nil
        guard let ending = activity else { return }
        activity = nil
        Task {
            await ending.end(nil, dismissalPolicy: .immediate)
        }
        DiagnosticsLog.shared.add("live activity: ended")
    }
}

/// Hands the current song to the widget extension and asks WidgetKit to
/// rebuild the widget's timeline.
@MainActor
enum WidgetUpdater {
    private static var reportedMissingContainer = false

    static func publish(_ shared: SharedNowPlaying?) {
        guard let store = AppGroup.store else {
            if !reportedMissingContainer {
                reportedMissingContainer = true
                DiagnosticsLog.shared.add("widget: no app-group container, widget cannot update")
            }
            return
        }
        do {
            try store.save(shared)
            WidgetCenter.shared.reloadTimelines(ofKind: AppGroup.widgetKind)
        } catch {
            DiagnosticsLog.shared.add("widget: save failed \(error.localizedDescription)")
        }
    }
}
