import Foundation
@testable import LyricsCore

/// Answers requests from a closure and records the URLs it was asked for.
final class StubTransport: HTTPTransport, @unchecked Sendable {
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

func queryValue(_ name: String, in url: URL) -> String? {
    URLComponents(url: url, resolvingAgainstBaseURL: false)?
        .queryItems?.first { $0.name == name }?.value
}

/// A lyrics provider whose lookups stay pending until the test releases them,
/// so tests can interleave recognitions with in-flight lookups.
actor GatedLyricsProvider: LyricsProvider {
    private var pending: [String: [CheckedContinuation<Result<SyncedLyrics?, Error>, Never>]] = [:]
    private(set) var requestedTracks: [TrackInfo] = []

    func fetchLyrics(for track: TrackInfo) async throws -> SyncedLyrics? {
        requestedTracks.append(track)
        let result = await withCheckedContinuation { continuation in
            pending[track.title, default: []].append(continuation)
        }
        return try result.get()
    }

    /// Completes the oldest pending lookup for `title`, waiting for it to start if needed.
    func release(_ title: String, with result: Result<SyncedLyrics?, Error>) async {
        while pending[title, default: []].isEmpty {
            await Task.yield()
        }
        pending[title]?.removeFirst().resume(returning: result)
    }
}

struct FixedDuration: TrackMetadataProvider {
    let value: TimeInterval?
    func duration(for track: TrackInfo) async throws -> TimeInterval? { value }
}

struct TestError: Error {}
