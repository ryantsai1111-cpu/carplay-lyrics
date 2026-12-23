import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Minimal HTTP GET abstraction so the client can be tested without a network.
public protocol HTTPTransport: Sendable {
    /// Returns the response body and HTTP status code.
    func get(_ url: URL, headers: [String: String]) async throws -> (Data, Int)
}

public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func get(_ url: URL, headers: [String: String]) async throws -> (Data, Int) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

/// Fetches time-synced lyrics from LRCLIB (https://lrclib.net).
public struct LRCLIBClient: Sendable {
    public enum LookupError: Error, Equatable {
        case invalidURL
        case badStatus(Int)
    }

    private let transport: any HTTPTransport
    private let baseURL: URL
    private let userAgent: String

    public init(
        transport: any HTTPTransport = URLSessionTransport(),
        baseURL: URL = URL(string: "https://lrclib.net")!,
        userAgent: String = "CarLyrics/0.1"
    ) {
        self.transport = transport
        self.baseURL = baseURL
        self.userAgent = userAgent
    }

    /// Returns synced lyrics for `track`, or `nil` when LRCLIB has none.
    ///
    /// Tries an exact lookup first, then falls back to a search with the
    /// original title and finally the simplified title.
    public func fetchLyrics(for track: TrackInfo) async throws -> SyncedLyrics? {
        if let exact = try await exactMatch(for: track) {
            return exact
        }
        var titles = [track.title]
        if track.simplifiedTitle != track.title {
            titles.append(track.simplifiedTitle)
        }
        for title in titles {
            if let found = try await search(title: title, artist: track.artist, duration: track.duration) {
                return found
            }
        }
        return nil
    }

    private func exactMatch(for track: TrackInfo) async throws -> SyncedLyrics? {
        var query = ["track_name": track.title, "artist_name": track.artist]
        if let album = track.album { query["album_name"] = album }
        if let duration = track.duration { query["duration"] = String(Int(duration.rounded())) }

        let (data, status) = try await request(path: "/api/get", query: query)
        if status == 404 { return nil }
        guard status == 200 else { throw LookupError.badStatus(status) }
        return try lyrics(from: JSONDecoder().decode(Record.self, from: data))
    }

    private func search(title: String, artist: String, duration: TimeInterval?) async throws -> SyncedLyrics? {
        let (data, status) = try await request(
            path: "/api/search",
            query: ["track_name": title, "artist_name": artist]
        )
        guard status == 200 else { throw LookupError.badStatus(status) }

        let candidates = try JSONDecoder().decode([Record].self, from: data)
            .filter { !($0.syncedLyrics ?? "").isEmpty }
        let best: Record?
        if let duration {
            // Different releases of a song have different timings: prefer the
            // one whose length is closest to what is actually playing.
            best = candidates.min {
                abs(($0.duration ?? .infinity) - duration) < abs(($1.duration ?? .infinity) - duration)
            }
        } else {
            best = candidates.first
        }
        return best.flatMap(lyrics(from:))
    }

    private func lyrics(from record: Record) -> SyncedLyrics? {
        guard let text = record.syncedLyrics, !text.isEmpty else { return nil }
        let parsed = LRCParser.parse(text)
        return parsed.isEmpty ? nil : parsed
    }

    private func request(path: String, query: [String: String]) async throws -> (Data, Int) {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw LookupError.invalidURL
        }
        components.path = path
        components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // URLComponents leaves "+" unescaped, which servers decode as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { throw LookupError.invalidURL }
        return try await transport.get(url, headers: ["User-Agent": userAgent, "Accept": "application/json"])
    }

    private struct Record: Decodable {
        let duration: Double?
        let syncedLyrics: String?
    }
}
