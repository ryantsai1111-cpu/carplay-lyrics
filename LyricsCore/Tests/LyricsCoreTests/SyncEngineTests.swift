import XCTest
@testable import LyricsCore

final class SyncEngineTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private let lyrics = SyncedLyrics(lines: [
        LyricLine(time: 10, text: "A"),
        LyricLine(time: 20, text: "B"),
        LyricLine(time: 30, text: "C"),
    ])

    private func engine(songPosition: TimeInterval, leadTime: TimeInterval = 0) -> SyncEngine {
        SyncEngine(
            lyrics: lyrics,
            anchor: PlaybackAnchor(songPosition: songPosition, capturedAt: t0),
            leadTime: leadTime
        )
    }

    func testLineIndexBoundaries() {
        XCTAssertNil(lyrics.lineIndex(at: 9.99))
        XCTAssertEqual(lyrics.lineIndex(at: 10), 0)
        XCTAssertEqual(lyrics.lineIndex(at: 19.99), 0)
        XCTAssertEqual(lyrics.lineIndex(at: 20), 1)
        XCTAssertEqual(lyrics.lineIndex(at: 999), 2)
        XCTAssertNil(SyncedLyrics(lines: []).lineIndex(at: 5))
    }

    func testCurrentAndNextLineFollowTheClock() {
        let engine = engine(songPosition: 5)
        XCTAssertNil(engine.currentLine(at: t0))
        XCTAssertEqual(engine.nextLine(at: t0)?.text, "A")

        let later = t0.addingTimeInterval(16) // 21 s into the track
        XCTAssertEqual(engine.currentLine(at: later)?.text, "B")
        XCTAssertEqual(engine.nextLine(at: later)?.text, "C")

        let end = t0.addingTimeInterval(60)
        XCTAssertEqual(engine.currentLine(at: end)?.text, "C")
        XCTAssertNil(engine.nextLine(at: end))
    }

    func testLeadTimeShowsLinesEarly() {
        let engine = engine(songPosition: 9, leadTime: 1.5)
        XCTAssertEqual(engine.currentLine(at: t0)?.text, "A")
        XCTAssertEqual(engine.date(forLineAt: 1), t0.addingTimeInterval(9.5))
    }

    func testScheduleStartsWithCurrentLineThenUpcomingLines() {
        let engine = engine(songPosition: 15)
        let schedule = engine.schedule(from: t0)
        XCTAssertEqual(schedule.map(\.index), [0, 1, 2])
        XCTAssertEqual(schedule.map(\.date), [t0, t0.addingTimeInterval(5), t0.addingTimeInterval(15)])
        XCTAssertEqual(schedule.map { $0.line?.text }, ["A", "B", "C"])
    }

    func testScheduleBeforeFirstLineStartsBlank() {
        let schedule = engine(songPosition: 0).schedule(from: t0)
        XCTAssertEqual(schedule.map(\.index), [nil, 0, 1, 2])
        XCTAssertNil(schedule[0].line)
        XCTAssertEqual(schedule[1].date, t0.addingTimeInterval(10))
    }

    func testScheduleAfterLastLineHasOnlyTheCurrentEntry() {
        let schedule = engine(songPosition: 100).schedule(from: t0)
        XCTAssertEqual(schedule.map(\.index), [2])
    }

    func testScheduleMatchesCurrentLineAtEveryEntry() {
        let engine = engine(songPosition: 3, leadTime: 0.8)
        for entry in engine.schedule(from: t0) {
            XCTAssertEqual(engine.currentLineIndex(at: entry.date), entry.index)
        }
    }

    func testDriftComparesNewAnchorWithExtrapolation() {
        let engine = engine(songPosition: 10)
        let onTime = PlaybackAnchor(songPosition: 40, capturedAt: t0.addingTimeInterval(30))
        let skippedAhead = PlaybackAnchor(songPosition: 55, capturedAt: t0.addingTimeInterval(30))
        XCTAssertEqual(engine.drift(of: onTime), 0, accuracy: 1e-9)
        XCTAssertEqual(engine.drift(of: skippedAhead), 15, accuracy: 1e-9)
    }

    func testLyricsKeepOrderOfLinesSharingATimestamp() {
        let lyrics = SyncedLyrics(lines: [
            LyricLine(time: 5, text: "original"),
            LyricLine(time: 5, text: "translation"),
            LyricLine(time: 1, text: "intro"),
        ])
        XCTAssertEqual(lyrics.lines.map(\.text), ["intro", "original", "translation"])
    }
}
