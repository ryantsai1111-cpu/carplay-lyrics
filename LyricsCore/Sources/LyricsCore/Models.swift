import Foundation

/// One timed line of lyrics.
public struct LyricLine: Equatable, Sendable, Codable {
    /// Seconds from the start of the track at which this line begins.
    public let time: TimeInterval
    /// The lyric text. Empty for instrumental gaps.
    public let text: String

    public init(time: TimeInterval, text: String) {
        self.time = time
        self.text = text
    }
}

/// Time-synced lyrics for one track, always sorted by ascending time.
public struct SyncedLyrics: Equatable, Sendable, Codable {
    public let lines: [LyricLine]

    public init(lines: [LyricLine]) {
        // Sort by time, keeping the original order of lines that share a timestamp.
        self.lines = lines.enumerated()
            .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
            .map(\.element)
    }

    public var isEmpty: Bool { lines.isEmpty }

    /// Index of the line being sung at `position` seconds into the track,
    /// or `nil` when the position is before the first line.
    public func lineIndex(at position: TimeInterval) -> Int? {
        var low = 0
        var high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].time <= position {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low == 0 ? nil : low - 1
    }
}

/// What we know about a track, as reported by a recognition source.
public struct TrackInfo: Equatable, Hashable, Sendable, Codable {
    public let title: String
    public let artist: String
    public let album: String?
    /// Track length in seconds, when the source knows it.
    public var duration: TimeInterval?
    /// Apple Music / iTunes catalog identifier, when the source provides one.
    public let appleMusicID: String?

    public init(
        title: String,
        artist: String,
        album: String? = nil,
        duration: TimeInterval? = nil,
        appleMusicID: String? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.appleMusicID = appleMusicID
    }

    /// Whether `other` is the same recording, ignoring details that vary
    /// between recognitions (letter case, missing duration or album).
    public func isSameTrack(as other: TrackInfo) -> Bool {
        if let id = appleMusicID, let otherID = other.appleMusicID {
            return id == otherID
        }
        return title.compare(other.title, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            && artist.compare(other.artist, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    /// The title without decorations that recognition services add and lyric
    /// databases usually omit: "(feat. X)", "[Live]", " - Remastered 2011".
    public var simplifiedTitle: String {
        var result = title
        for pattern in [#"\s*\([^)]*\)"#, #"\s*\[[^\]]*\]"#, #"\s+-\s+.*$"#] {
            result = result.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        let trimmed = result.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? title : trimmed
    }
}
