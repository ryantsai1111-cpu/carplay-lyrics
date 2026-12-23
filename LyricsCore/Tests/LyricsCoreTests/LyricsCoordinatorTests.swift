import XCTest
@testable import LyricsCore

final class LyricsCoordinatorTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private let lyricsA = SyncedLyrics(lines: [LyricLine(time: 1, text: "a")])
    private let lyricsB = SyncedLyrics(lines: [LyricLine(time: 1, text: "b")])

    private func match(_ title: String, at position: TimeInterval, after seconds: TimeInterval = 0) -> RecognizedTrack {
        RecognizedTrack(
            track: TrackInfo(title: title, artist: "Artist"),
            anchor: PlaybackAnchor(songPosition: position, capturedAt: t0.addingTimeInterval(seconds))
        )
    }

    /// Waits until the coordinator's state satisfies `condition`.
    private func waitForState(
        _ coordinator: LyricsCoordinator,
        where condition: @Sendable (NowPlayingState?) -> Bool
    ) async -> NowPlayingState? {
        while true {
            let state = await coordinator.state
            if condition(state) { return state }
            await Task.yield()
        }
    }

    func testNewTrackLoadsThenSyncs() async {
        let provider = GatedLyricsProvider()
        let coordinator = LyricsCoordinator(lyrics: provider, metadata: FixedDuration(value: 200))

        let handling = Task { await coordinator.handle(match("A", at: 10)) }
        let loading = await waitForState(coordinator) { $0 != nil }
        XCTAssertEqual(loading?.status, .loading)

        await provider.release("A", with: .success(lyricsA))
        await handling.value

        let state = await coordinator.state
        XCTAssertEqual(state?.status, .synced(SyncEngine(lyrics: lyricsA, anchor: match("A", at: 10).anchor)))
        XCTAssertEqual(state?.track.duration, 200, "duration from the metadata provider is kept")
        let requested = await provider.requestedTracks
        XCTAssertEqual(requested.map(\.duration), [200], "lyrics lookup uses the enriched track")
    }

    func testSameTrackOnlyReanchors() async {
        let provider = GatedLyricsProvider()
        let coordinator = LyricsCoordinator(lyrics: provider)

        let first = Task { await coordinator.handle(match("A", at: 10)) }
        await provider.release("A", with: .success(lyricsA))
        await first.value

        let again = match("a", at: 42, after: 30) // different letter case, same track
        await coordinator.handle(again)

        let state = await coordinator.state
        XCTAssertEqual(state?.status, .synced(SyncEngine(lyrics: lyricsA, anchor: again.anchor)))
        let requested = await provider.requestedTracks
        XCTAssertEqual(requested.count, 1, "no second lookup for the same track")
    }

    func testReanchorDuringLookupIsKept() async {
        let provider = GatedLyricsProvider()
        let coordinator = LyricsCoordinator(lyrics: provider)

        let first = Task { await coordinator.handle(match("A", at: 10)) }
        _ = await waitForState(coordinator) { $0 != nil }
        let newer = match("A", at: 15, after: 5.2)
        await coordinator.handle(newer)

        await provider.release("A", with: .success(lyricsA))
        await first.value

        let state = await coordinator.state
        XCTAssertEqual(state?.status, .synced(SyncEngine(lyrics: lyricsA, anchor: newer.anchor)))
    }

    func testStaleLookupIsDiscardedWhenTrackChanges() async {
        let provider = GatedLyricsProvider()
        let coordinator = LyricsCoordinator(lyrics: provider)

        let first = Task { await coordinator.handle(match("A", at: 10)) }
        _ = await waitForState(coordinator) { $0?.track.title == "A" }
        let second = Task { await coordinator.handle(match("B", at: 3, after: 20)) }
        _ = await waitForState(coordinator) { $0?.track.title == "B" }

        await provider.release("A", with: .success(lyricsA))
        await first.value
        let afterStale = await coordinator.state
        XCTAssertEqual(afterStale?.track.title, "B")
        XCTAssertEqual(afterStale?.status, .loading, "A's lyrics must not be shown for B")

        await provider.release("B", with: .success(lyricsB))
        await second.value
        let final = await coordinator.state
        XCTAssertEqual(final?.status, .synced(SyncEngine(lyrics: lyricsB, anchor: match("B", at: 3, after: 20).anchor)))
    }

    func testNoSyncedLyricsIsUnavailableAndNotRetried() async {
        let provider = GatedLyricsProvider()
        let coordinator = LyricsCoordinator(lyrics: provider)

        let first = Task { await coordinator.handle(match("A", at: 10)) }
        await provider.release("A", with: .success(nil))
        await first.value
        await coordinator.handle(match("A", at: 20, after: 10))

        let state = await coordinator.state
        XCTAssertEqual(state?.status, .unavailable)
        let requested = await provider.requestedTracks
        XCTAssertEqual(requested.count, 1)
    }

    func testFailedLookupIsRetriedOnNextRecognition() async {
        let provider = GatedLyricsProvider()
        let coordinator = LyricsCoordinator(lyrics: provider)

        let first = Task { await coordinator.handle(match("A", at: 10)) }
        await provider.release("A", with: .failure(TestError()))
        await first.value
        let failed = await coordinator.state
        guard case .failed = failed?.status else { return XCTFail("expected .failed, got \(String(describing: failed?.status))") }

        let retry = Task { await coordinator.handle(match("A", at: 20, after: 10)) }
        await provider.release("A", with: .success(lyricsA))
        await retry.value

        let state = await coordinator.state
        XCTAssertEqual(state?.status, .synced(SyncEngine(lyrics: lyricsA, anchor: match("A", at: 20, after: 10).anchor)))
    }

    func testUpdatesStreamReportsEveryState() async {
        let provider = GatedLyricsProvider()
        let coordinator = LyricsCoordinator(lyrics: provider)

        let first = Task { await coordinator.handle(match("A", at: 10)) }
        await provider.release("A", with: .success(lyricsA))
        await first.value

        var iterator = coordinator.updates.makeAsyncIterator()
        let one = await iterator.next()
        let two = await iterator.next()
        XCTAssertEqual(one?.status, .loading)
        XCTAssertEqual(two?.status, .synced(SyncEngine(lyrics: lyricsA, anchor: match("A", at: 10).anchor)))
    }

    func testIsSameTrack() {
        let base = TrackInfo(title: "Song", artist: "Artist", appleMusicID: "1")
        XCTAssertTrue(base.isSameTrack(as: TrackInfo(title: "Other name", artist: "Artist", appleMusicID: "1")))
        XCTAssertFalse(base.isSameTrack(as: TrackInfo(title: "Song", artist: "Artist", appleMusicID: "2")))
        XCTAssertTrue(base.isSameTrack(as: TrackInfo(title: "SONG", artist: "artist", duration: 100)))
        XCTAssertFalse(base.isSameTrack(as: TrackInfo(title: "Song", artist: "Someone else")))
    }
}
