import Foundation

/// Supplies details a recognition source does not report.
public protocol TrackMetadataProvider: Sendable {
    /// The track length in seconds, or `nil` when unknown.
    func duration(for track: TrackInfo) async throws -> TimeInterval?
}

/// Looks up track length in Apple's public iTunes catalog by Apple Music ID.
/// Needs no account or token.
public struct ITunesLookupClient: TrackMetadataProvider {
    private let transport: any HTTPTransport
    private let baseURL: URL

    public init(
        transport: any HTTPTransport = URLSessionTransport(),
        baseURL: URL = URL(string: "https://itunes.apple.com")!
    ) {
        self.transport = transport
        self.baseURL = baseURL
    }

    public func duration(for track: TrackInfo) async throws -> TimeInterval? {
        guard let id = track.appleMusicID, !id.isEmpty, id.allSatisfy({ $0.isASCII && $0.isNumber }),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        else { return nil }
        components.path = "/lookup"
        components.queryItems = [URLQueryItem(name: "id", value: id)]
        guard let url = components.url else { return nil }

        let (data, status) = try await transport.get(url, headers: ["Accept": "application/json"])
        guard status == 200 else { return nil }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let match = response.results.first { $0.trackId.map(String.init) == id && $0.trackTimeMillis != nil }
        return match?.trackTimeMillis.map { $0 / 1000 }
    }

    private struct Response: Decodable {
        let results: [Item]
    }

    private struct Item: Decodable {
        let trackId: Int?
        let trackTimeMillis: Double?
    }
}
