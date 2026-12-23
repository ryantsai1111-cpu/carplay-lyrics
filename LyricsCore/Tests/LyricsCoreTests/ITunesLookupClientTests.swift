import XCTest
@testable import LyricsCore

final class ITunesLookupClientTests: XCTestCase {
    func testReturnsDurationOfTheMatchingTrack() async throws {
        let transport = StubTransport { _ in
            ("""
            {"resultCount": 2, "results": [
              {"wrapperType": "collection", "collectionId": 1},
              {"wrapperType": "track", "trackId": 42, "trackTimeMillis": 269500}
            ]}
            """, 200)
        }
        let track = TrackInfo(title: "T", artist: "A", appleMusicID: "42")
        let duration = try await ITunesLookupClient(transport: transport).duration(for: track)

        XCTAssertEqual(duration, 269.5)
        let url = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(url.host, "itunes.apple.com")
        XCTAssertEqual(url.path, "/lookup")
        XCTAssertEqual(queryValue("id", in: url), "42")
    }

    func testIgnoresOtherTracksInTheResponse() async throws {
        let transport = StubTransport { _ in
            (#"{"results": [{"trackId": 7, "trackTimeMillis": 1000}]}"#, 200)
        }
        let track = TrackInfo(title: "T", artist: "A", appleMusicID: "42")
        let duration = try await ITunesLookupClient(transport: transport).duration(for: track)
        XCTAssertNil(duration)
    }

    func testSkipsRequestWithoutAUsableID() async throws {
        let transport = StubTransport { _ in ("{}", 200) }
        let client = ITunesLookupClient(transport: transport)

        let withoutID = try await client.duration(for: TrackInfo(title: "T", artist: "A"))
        let withBadID = try await client.duration(for: TrackInfo(title: "T", artist: "A", appleMusicID: "42&x=1"))

        XCTAssertNil(withoutID)
        XCTAssertNil(withBadID)
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testServerErrorMeansUnknown() async throws {
        let transport = StubTransport { _ in ("oops", 503) }
        let track = TrackInfo(title: "T", artist: "A", appleMusicID: "42")
        let duration = try await ITunesLookupClient(transport: transport).duration(for: track)
        XCTAssertNil(duration)
    }
}
