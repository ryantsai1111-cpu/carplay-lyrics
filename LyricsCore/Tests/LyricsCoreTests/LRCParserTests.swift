import XCTest
@testable import LyricsCore

final class LRCParserTests: XCTestCase {
    func testParsesBasicLines() {
        let lyrics = LRCParser.parse("""
        [00:12.50]First line
        [01:05.00]Second line
        """)
        XCTAssertEqual(lyrics.lines, [
            LyricLine(time: 12.5, text: "First line"),
            LyricLine(time: 65, text: "Second line"),
        ])
    }

    func testSkipsMetadataAndUntimedLines() {
        let lyrics = LRCParser.parse("""
        [ar:Some Artist]
        [ti:Some Title]
        [length:03:20]
        plain text without a timestamp
        [00:01.00]Only line
        """)
        XCTAssertEqual(lyrics.lines, [LyricLine(time: 1, text: "Only line")])
    }

    func testRepeatedTimestampsExpandAndSort() {
        let lyrics = LRCParser.parse("""
        [00:30.00][00:10.00]Chorus
        [00:20.00]Verse
        """)
        XCTAssertEqual(lyrics.lines.map(\.time), [10, 20, 30])
        XCTAssertEqual(lyrics.lines.map(\.text), ["Chorus", "Verse", "Chorus"])
    }

    func testTimestampFormats() {
        let lyrics = LRCParser.parse("""
        [00:05]no fraction
        [00:06.5]tenths
        [00:07.123]millis
        [00:08,25]comma
        [100:00.00]long track
        """)
        XCTAssertEqual(lyrics.lines.map(\.time), [5, 6.5, 7.123, 8.25, 6000])
    }

    func testPositiveOffsetShowsLyricsSooner() {
        let lyrics = LRCParser.parse("""
        [offset:+500]
        [00:00.20]Clamped to zero
        [00:10.00]Shifted
        """)
        XCTAssertEqual(lyrics.lines.map(\.time), [0, 9.5])
    }

    func testNegativeOffsetDelaysLyrics() {
        let lyrics = LRCParser.parse("[offset:-1000]\n[00:10.00]Later")
        XCTAssertEqual(lyrics.lines.map(\.time), [11])
    }

    func testBracketedTextAfterTimestampIsLyric() {
        let lyrics = LRCParser.parse("[00:10.00][Chorus] la la")
        XCTAssertEqual(lyrics.lines, [LyricLine(time: 10, text: "[Chorus] la la")])
    }

    func testStripsEnhancedWordTags() {
        let lyrics = LRCParser.parse("[00:10.00]<00:10.00>Hello <00:10.50>world")
        XCTAssertEqual(lyrics.lines, [LyricLine(time: 10, text: "Hello world")])
    }

    func testKeepsEmptyLinesForInstrumentalGaps() {
        let lyrics = LRCParser.parse("[00:10.00]Sung\n[00:20.00]\n[00:30.00]Sung again")
        XCTAssertEqual(lyrics.lines.map(\.text), ["Sung", "", "Sung again"])
    }

    func testHandlesWindowsLineEndingsAndNonLatinText() {
        let lyrics = LRCParser.parse("[00:01.00]第一句\r\n[00:02.00]第二句\r\n")
        XCTAssertEqual(lyrics.lines.map(\.text), ["第一句", "第二句"])
    }

    func testEmptyInput() {
        XCTAssertTrue(LRCParser.parse("").isEmpty)
    }
}
