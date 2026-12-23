import XCTest
@testable import LyricsCore

/// Answers requests from a closure and records the URLs it was asked for.
private final class StubTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [URL] = []
    private var recordedHeaders: [[String: String]] = []
    private let handler: @Sendable (URL) -> (String, Int)

    init(handler: @escaping @Sendable (URL) -> (String, Int)) {
        self.handler = handler
    }

    var requests: [URL] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }

    var headers: [[String: String]] {
        lock.lock(); defer { lock.unlock() }
        return recordedHeaders
    }

    func get(_ url: URL, headers: [String: String]) async throws -> (Data, Int) {
        record(url, headers)
        let (body, status) = handler(url)
        return (Data(body.utf8), status)
    }

    private func record(_ url: URL, _ headers: [String: String]) {
        lock.lock(); defer { lock.unlock() }
        recorded.append(url)
        recordedHeaders.append(headers)
    }
}

private func queryValue(_ name: String, in url: URL) -> String? {
    URLComponents(url: url, resolvingAgainstBaseURL: false)?
        .queryItems?.first { $0.name == name }?.value
}

final class LRCLIBClientTests: XCTestCase {
    private let track = TrackInfo(title: "Song (feat. Someone)", artist: "AC+DC", album: "Album", duration: 200.4)

    func testExactMatchReturnsParsedLyrics() async throws {
        let transport = StubTransport { _ in
            (#"{"id":1,"duration":200,"syncedLyrics":"[00:01.00]Hello\n[00:02.00]World"}"#, 200)
        }
        let lyrics = try await LRCLIBClient(transport: transport).fetchLyrics(for: track)

        XCTAssertEqual(lyrics?.lines.map(\.text), ["Hello", "World"])
        XCTAssertEqual(transport.requests.count, 1)
        let url = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(url.host, "lrclib.net")
        XCTAssertEqual(url.path, "/api/get")
        XCTAssertEqual(queryValue("track_name", in: url), "Song (feat. Someone)")
        XCTAssertEqual(queryValue("artist_name", in: url), "AC+DC")
        XCTAssertEqual(queryValue("album_name", in: url), "Album")
        XCTAssertEqual(queryValue("duration", in: url), "200")
        XCTAssertTrue(url.absoluteString.contains("AC%2BDC"), "plus sign must be percent-encoded")
        XCTAssertEqual(transport.headers.first?["User-Agent"], "CarLyrics/0.1")
    }

    func testFallsBackToSearchAndPrefersClosestDuration() async throws {
        let transport = StubTransport { url in
            if url.path == "/api/get" { return (#"{"code":404,"name":"TrackNotFound"}"#, 404) }
            return ("""
            [
              {"duration": 260, "syncedLyrics": "[00:01.00]live version"},
              {"duration": 199, "syncedLyrics": null, "plainLyrics": "no timing"},
              {"duration": 201, "syncedLyrics": "[00:01.00]studio version"}
            ]
            """, 200)
        }
        let lyrics = try await LRCLIBClient(transport: transport).fetchLyrics(for: track)

        XCTAssertEqual(lyrics?.lines.map(\.text), ["studio version"])
        XCTAssertEqual(transport.requests.map(\.path), ["/api/get", "/api/search"])
    }

    func testRetriesSearchWithSimplifiedTitle() async throws {
        let transport = StubTransport { url in
            if url.path == "/api/get" { return ("{}", 404) }
            if queryValue("track_name", in: url) == "Song" {
                return (#"[{"duration": 200, "syncedLyrics": "[00:01.00]found"}]"#, 200)
            }
            return ("[]", 200)
        }
        let lyrics = try await LRCLIBClient(transport: transport).fetchLyrics(for: track)

        XCTAssertEqual(lyrics?.lines.map(\.text), ["found"])
        XCTAssertEqual(transport.requests.map { queryValue("track_name", in: $0) },
                       ["Song (feat. Someone)", "Song (feat. Someone)", "Song"])
    }

    func testReturnsNilWhenNothingHasSyncedLyrics() async throws {
        let transport = StubTransport { url in
            url.path == "/api/get"
                ? (#"{"duration":200,"instrumental":true,"syncedLyrics":null}"#, 200)
                : (#"[{"duration":200,"syncedLyrics":""}]"#, 200)
        }
        let lyrics = try await LRCLIBClient(transport: transport).fetchLyrics(for: track)
        XCTAssertNil(lyrics)
    }

    func testOmitsOptionalParametersWhenUnknown() async throws {
        let transport = StubTransport { _ in (#"{"syncedLyrics":"[00:01.00]x"}"#, 200) }
        _ = try await LRCLIBClient(transport: transport).fetchLyrics(for: TrackInfo(title: "T", artist: "A"))

        let url = try XCTUnwrap(transport.requests.first)
        XCTAssertNil(queryValue("album_name", in: url))
        XCTAssertNil(queryValue("duration", in: url))
    }

    func testServerErrorThrows() async {
        let transport = StubTransport { _ in ("oops", 500) }
        do {
            _ = try await LRCLIBClient(transport: transport).fetchLyrics(for: track)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? LRCLIBClient.LookupError, .badStatus(500))
        }
    }

    func testSimplifiedTitle() {
        XCTAssertEqual(TrackInfo(title: "Song (feat. X) [Live]", artist: "A").simplifiedTitle, "Song")
        XCTAssertEqual(TrackInfo(title: "Song - Remastered 2011", artist: "A").simplifiedTitle, "Song")
        XCTAssertEqual(TrackInfo(title: "Up-Tempo Song", artist: "A").simplifiedTitle, "Up-Tempo Song")
        XCTAssertEqual(TrackInfo(title: "(Untitled)", artist: "A").simplifiedTitle, "(Untitled)")
    }
}
