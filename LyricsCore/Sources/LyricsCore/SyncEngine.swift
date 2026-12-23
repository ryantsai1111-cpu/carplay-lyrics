import Foundation

/// A known playback position at a known moment: "the track was `songPosition`
/// seconds in at `capturedAt`". Everything else is extrapolated from this.
public struct PlaybackAnchor: Equatable, Sendable, Codable {
    public let songPosition: TimeInterval
    public let capturedAt: Date

    public init(songPosition: TimeInterval, capturedAt: Date) {
        self.songPosition = songPosition
        self.capturedAt = capturedAt
    }

    /// The extrapolated track position at `date`, assuming uninterrupted playback.
    public func position(at date: Date) -> TimeInterval {
        songPosition + date.timeIntervalSince(capturedAt)
    }
}

/// A lyric line together with the wall-clock moment it should appear.
public struct ScheduledLine: Equatable, Sendable, Codable {
    public let date: Date
    /// Index into `SyncedLyrics.lines`, or `nil` for "nothing to show yet".
    public let index: Int?
    public let line: LyricLine?

    public init(date: Date, index: Int?, line: LyricLine?) {
        self.date = date
        self.index = index
        self.line = line
    }
}

/// Maps wall-clock time to lyric lines for one track.
public struct SyncEngine: Equatable, Sendable, Codable {
    public let lyrics: SyncedLyrics
    public var anchor: PlaybackAnchor
    /// Seconds to show each line ahead of its timestamp. Compensates for
    /// recognition and display latency; tune on a real device.
    public var leadTime: TimeInterval

    public init(lyrics: SyncedLyrics, anchor: PlaybackAnchor, leadTime: TimeInterval = 0) {
        self.lyrics = lyrics
        self.anchor = anchor
        self.leadTime = leadTime
    }

    /// The track position used for display at `date` (includes `leadTime`).
    public func position(at date: Date) -> TimeInterval {
        anchor.position(at: date) + leadTime
    }

    public func currentLineIndex(at date: Date) -> Int? {
        lyrics.lineIndex(at: position(at: date))
    }

    public func currentLine(at date: Date) -> LyricLine? {
        currentLineIndex(at: date).map { lyrics.lines[$0] }
    }

    public func nextLine(at date: Date) -> LyricLine? {
        let next = (currentLineIndex(at: date) ?? -1) + 1
        return next < lyrics.lines.count ? lyrics.lines[next] : nil
    }

    /// The wall-clock moment at which the line at `index` should appear.
    public func date(forLineAt index: Int) -> Date {
        anchor.capturedAt.addingTimeInterval(lyrics.lines[index].time - leadTime - anchor.songPosition)
    }

    /// Everything a widget timeline needs from `start` onward: one entry for
    /// what is showing at `start`, then one entry per upcoming line at the
    /// moment it begins.
    public func schedule(from start: Date) -> [ScheduledLine] {
        let current = currentLineIndex(at: start)
        var entries = [ScheduledLine(date: start, index: current, line: current.map { lyrics.lines[$0] })]
        let firstUpcoming = (current ?? -1) + 1
        for index in firstUpcoming..<max(firstUpcoming, lyrics.lines.count) {
            entries.append(ScheduledLine(date: date(forLineAt: index), index: index, line: lyrics.lines[index]))
        }
        return entries
    }

    /// How far a fresh recognition disagrees with the current extrapolation,
    /// in seconds. Positive means playback is further along than we assumed.
    /// Use it to decide whether a re-anchor is worth a widget timeline reload.
    public func drift(of newAnchor: PlaybackAnchor) -> TimeInterval {
        newAnchor.songPosition - anchor.position(at: newAnchor.capturedAt)
    }
}

/// A track recognition together with the playback position it implies.
public struct RecognizedTrack: Equatable, Sendable {
    public let track: TrackInfo
    public let anchor: PlaybackAnchor

    public init(track: TrackInfo, anchor: PlaybackAnchor) {
        self.track = track
        self.anchor = anchor
    }
}

/// Anything that can tell us what is playing and where in the track we are
/// (ShazamKit, MusicKit, ...). Emits again on every re-recognition.
public protocol NowPlayingSource: Sendable {
    func matches() -> AsyncStream<RecognizedTrack>
}
