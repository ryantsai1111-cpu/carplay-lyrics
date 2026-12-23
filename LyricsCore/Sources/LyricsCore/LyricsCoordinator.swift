import Foundation

/// Anything that can find time-synced lyrics for a track.
public protocol LyricsProvider: Sendable {
    /// Returns `nil` when the provider has no synced lyrics for the track.
    func fetchLyrics(for track: TrackInfo) async throws -> SyncedLyrics?
}

extension LRCLIBClient: LyricsProvider {}

public enum LyricsStatus: Equatable, Sendable {
    case loading
    case synced(SyncEngine)
    /// The lookup succeeded but nobody has synced lyrics for this track.
    case unavailable
    /// The lookup itself failed (network, server).
    case failed(String)
}

/// What is playing and how far we got with its lyrics.
public struct NowPlayingState: Equatable, Sendable {
    public var track: TrackInfo
    public var anchor: PlaybackAnchor
    public var status: LyricsStatus

    public init(track: TrackInfo, anchor: PlaybackAnchor, status: LyricsStatus) {
        self.track = track
        self.anchor = anchor
        self.status = status
    }
}

/// Turns a stream of recognitions into a stream of display states.
///
/// A recognition of a new track triggers a lyrics lookup; a recognition of the
/// track already showing only re-anchors the timing. Calls to `handle` may
/// overlap: a lookup that finishes after the track has changed is discarded.
public actor LyricsCoordinator {
    public nonisolated let updates: AsyncStream<NowPlayingState>

    private let lyrics: any LyricsProvider
    private let metadata: (any TrackMetadataProvider)?
    private let continuation: AsyncStream<NowPlayingState>.Continuation
    private var current: NowPlayingState?

    public init(lyrics: any LyricsProvider, metadata: (any TrackMetadataProvider)? = nil) {
        self.lyrics = lyrics
        self.metadata = metadata
        let stream = AsyncStream.makeStream(of: NowPlayingState.self)
        self.updates = stream.stream
        self.continuation = stream.continuation
    }

    public var state: NowPlayingState? { current }

    public func handle(_ match: RecognizedTrack) async {
        if var state = current, state.track.isSameTrack(as: match.track) {
            if case .failed = state.status {
                // Same track, but the last lookup failed: fall through and retry.
            } else {
                state.anchor = match.anchor
                if case .synced(var engine) = state.status {
                    engine.anchor = match.anchor
                    state.status = .synced(engine)
                }
                publish(state)
                return
            }
        }

        publish(NowPlayingState(track: match.track, anchor: match.anchor, status: .loading))

        var track = match.track
        if track.duration == nil, let metadata {
            // Duration only improves version matching; a failure here is not fatal.
            track.duration = try? await metadata.duration(for: track)
        }

        let found: Result<SyncedLyrics?, Error>
        do {
            found = .success(try await lyrics.fetchLyrics(for: track))
        } catch {
            found = .failure(error)
        }

        // The track may have changed, or been re-anchored, while we were waiting.
        guard var latest = current, latest.track.isSameTrack(as: match.track), latest.status == .loading else {
            return
        }
        latest.track = track
        switch found {
        case .success(let lyrics?):
            latest.status = .synced(SyncEngine(lyrics: lyrics, anchor: latest.anchor))
        case .success(nil):
            latest.status = .unavailable
        case .failure(let error):
            latest.status = .failed(String(describing: error))
        }
        publish(latest)
    }

    /// Forgets the current track, e.g. when listening stops.
    public func reset() {
        current = nil
    }

    private func publish(_ state: NowPlayingState) {
        current = state
        continuation.yield(state)
    }
}
