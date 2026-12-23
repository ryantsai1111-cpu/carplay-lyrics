import XCTest
@testable import LyricsCore

final class SharedNowPlayingTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private let track = TrackInfo(title: "晴天", artist: "周杰倫", duration: 269, appleMusicID: "42")
    private let lyrics = SyncedLyrics(lines: [
        LyricLine(time: 10, text: "A"),
        LyricLine(time: 20, text: ""),
        LyricLine(time: 30, text: "C"),
    ])

    private func shared(songPosition: TimeInterval, leadTime: TimeInterval = 0) -> SharedNowPlaying {
        SharedNowPlaying(track: track, engine: SyncEngine(
            lyrics: lyrics,
            anchor: PlaybackAnchor(songPosition: songPosition, capturedAt: t0),
            leadTime: leadTime
        ))
    }

    func testFramesCarryCurrentAndNextLine() {
        let frames = shared(songPosition: 5).frames(from: t0)
        XCTAssertEqual(frames.map(\.line), ["", "A", "", "C"])
        XCTAssertEqual(frames.map(\.nextLine), ["A", "", "C", ""])
        XCTAssertEqual(frames.map(\.date), [0, 5, 15, 25].map { t0.addingTimeInterval($0) })
        XCTAssertTrue(frames.allSatisfy { $0.title == "晴天" && $0.artist == "周杰倫" })
    }

    func testFramesHonourLeadTime() {
        let frames = shared(songPosition: 5, leadTime: 2).frames(from: t0)
        XCTAssertEqual(frames.map(\.date), [0, 3, 13, 23].map { t0.addingTimeInterval($0) })
    }

    func testFramesRespectLimit() {
        let frames = shared(songPosition: 5).frames(from: t0, limit: 2)
        XCTAssertEqual(frames.map(\.line), ["", "A"])
    }

    func testFramesWithoutLyricsShowOnlyTheTrack() {
        let frames = SharedNowPlaying(track: track, engine: nil).frames(from: t0)
        XCTAssertEqual(frames, [LyricsFrame(date: t0, title: "晴天", artist: "周杰倫", line: "", nextLine: "")])
    }

    func testEstimatedEndUsesDurationWhenKnown() {
        XCTAssertEqual(shared(songPosition: 69).estimatedEnd, t0.addingTimeInterval(200))
    }

    func testEstimatedEndFallsBackToLastLine() {
        var value = shared(songPosition: 5)
        value.track = TrackInfo(title: "T", artist: "A")
        XCTAssertEqual(value.estimatedEnd, t0.addingTimeInterval(25 + 20))
        XCTAssertNil(SharedNowPlaying(track: track, engine: nil).estimatedEnd)
    }

    func testNeedsRefresh() {
        let base = shared(songPosition: 10)
        XCTAssertTrue(base.needsRefresh(comparedTo: nil))
        XCTAssertFalse(base.needsRefresh(comparedTo: base))

        // Same song re-recognized 30 s later, in agreement with the schedule.
        var agreeing = base
        agreeing.engine?.anchor = PlaybackAnchor(songPosition: 40.2, capturedAt: t0.addingTimeInterval(30))
        XCTAssertFalse(agreeing.needsRefresh(comparedTo: base))

        // The listener skipped ahead.
        var skipped = base
        skipped.engine?.anchor = PlaybackAnchor(songPosition: 90, capturedAt: t0.addingTimeInterval(30))
        XCTAssertTrue(skipped.needsRefresh(comparedTo: base))

        var retimed = base
        retimed.engine?.leadTime = 1
        XCTAssertTrue(retimed.needsRefresh(comparedTo: base))

        let withoutLyrics = SharedNowPlaying(track: track, engine: nil)
        XCTAssertTrue(base.needsRefresh(comparedTo: withoutLyrics))
        XCTAssertFalse(withoutLyrics.needsRefresh(comparedTo: withoutLyrics))

        let otherSong = SharedNowPlaying(track: TrackInfo(title: "Other", artist: "Someone"), engine: nil)
        XCTAssertTrue(otherSong.needsRefresh(comparedTo: withoutLyrics))
    }

    func testStoreRoundTripsAndClears() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LyricsCoreTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SharedNowPlayingStore(directory: directory)

        XCTAssertNil(store.load())

        let value = shared(songPosition: 12.5, leadTime: 0.75)
        try store.save(value)
        XCTAssertEqual(store.load(), value)

        try store.save(nil)
        XCTAssertNil(store.load())
        try store.save(nil) // clearing twice is not an error
    }

    func testStoreIgnoresCorruptFile() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LyricsCoreTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SharedNowPlayingStore(directory: directory)

        try Data("not json".utf8).write(to: store.fileURL)
        XCTAssertNil(store.load())
    }
}
