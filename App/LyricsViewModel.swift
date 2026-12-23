import Foundation
import LyricsCore
import Observation
import UIKit

@MainActor
@Observable
final class LyricsViewModel {
    enum SourceKind: String, CaseIterable, Identifiable {
        case demo
        case micShazam
        case managedShazam

        var id: String { rawValue }

        var label: String {
            switch self {
            case .demo: "示範"
            case .micShazam: "聽歌辨識"
            case .managedShazam: "聽歌辨識 B"
            }
        }
    }

    var sourceKind: SourceKind = LyricsViewModel.defaultSourceKind

    private static var defaultSourceKind: SourceKind {
        #if targetEnvironment(simulator)
        return .demo
        #else
        return .micShazam
        #endif
    }

    private(set) var isListening = false
    private(set) var state: NowPlayingState?

    private var listenTask: Task<Void, Never>?
    /// Bumped on every start/stop so work from an earlier run cannot touch the UI.
    private var generation = 0

    private let liveActivity = LiveActivityController()
    /// What the Live Activity and the widget are currently showing.
    private var published: SharedNowPlaying?

    init() {
        liveActivity.endLeftovers()
        WidgetUpdater.publish(nil)
    }

    func start() {
        guard !isListening else { return }
        generation += 1
        let run = generation
        isListening = true
        state = nil
        UIApplication.shared.isIdleTimerDisabled = true
        DiagnosticsLog.shared.add("start: \(sourceKind.rawValue)")
        liveActivity.begin()

        let source = makeSource()
        let coordinator = LyricsCoordinator(lyrics: LRCLIBClient(), metadata: ITunesLookupClient())

        listenTask = Task { [weak self] in
            let updates = Task { [weak self] in
                for await state in coordinator.updates {
                    self?.apply(state, run: run)
                }
            }
            for await match in source.matches() {
                Task {
                    await coordinator.handle(match)
                }
            }
            updates.cancel()
            self?.finish(run: run)
        }
    }

    func stop() {
        guard isListening else { return }
        generation += 1
        listenTask?.cancel()
        listenTask = nil
        isListening = false
        state = nil
        UIApplication.shared.isIdleTimerDisabled = false
        DiagnosticsLog.shared.add("stop")
        clearOutputs()
    }

    /// Pushes the current song to the Live Activity and the widget, unless
    /// they already show it with the same timing.
    func refreshOutputs() {
        guard isListening, let state else { return }
        var engine: SyncEngine?
        if case .synced(let synced) = state.status {
            engine = synced
            engine?.leadTime = UserDefaults.standard.double(forKey: "leadTime")
        }
        let shared = SharedNowPlaying(track: state.track, engine: engine)
        guard shared.needsRefresh(comparedTo: published) else { return }
        published = shared
        liveActivity.show(shared)
        WidgetUpdater.publish(shared)
    }

    private func clearOutputs() {
        published = nil
        liveActivity.end()
        WidgetUpdater.publish(nil)
    }

    private func makeSource() -> any NowPlayingSource {
        switch sourceKind {
        case .demo: return DemoSource()
        case .micShazam: return MicShazamSource()
        case .managedShazam: return ManagedShazamSource()
        }
    }

    private func apply(_ newState: NowPlayingState, run: Int) {
        guard run == generation else { return }
        if state?.track != newState.track || state?.status.summary != newState.status.summary {
            let position = String(format: "%.1f", newState.anchor.songPosition)
            DiagnosticsLog.shared.add("\(newState.track.title) — \(newState.track.artist) @\(position)s: \(newState.status.summary)")
        }
        state = newState
        refreshOutputs()
    }

    /// The source ended on its own (permission denied, no microphone).
    private func finish(run: Int) {
        guard run == generation else { return }
        isListening = false
        UIApplication.shared.isIdleTimerDisabled = false
        DiagnosticsLog.shared.add("source ended")
        clearOutputs()
    }
}

private extension LyricsStatus {
    var summary: String {
        switch self {
        case .loading: "loading"
        case .synced(let engine): "synced (\(engine.lyrics.lines.count) lines)"
        case .unavailable: "no synced lyrics"
        case .failed(let message): "failed: \(message)"
        }
    }
}
