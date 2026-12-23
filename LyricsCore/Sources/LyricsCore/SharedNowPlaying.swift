import Foundation

/// What the app hands to its widget: the track and, when lyrics were found,
/// everything needed to compute which line shows at any moment.
public struct SharedNowPlaying: Equatable, Sendable, Codable {
    public var track: TrackInfo
    public var engine: SyncEngine?

    public init(track: TrackInfo, engine: SyncEngine?) {
        self.track = track
        self.engine = engine
    }
}

/// One frame of a lyrics display.
public struct LyricsFrame: Equatable, Sendable {
    public let date: Date
    public let title: String
    public let artist: String
    /// The line being sung; empty during instrumental gaps and before the first line.
    public let line: String
    /// The line that follows, or empty at the end of the song.
    public let nextLine: String

    public init(date: Date, title: String, artist: String, line: String, nextLine: String) {
        self.date = date
        self.title = title
        self.artist = artist
        self.line = line
        self.nextLine = nextLine
    }
}

extension SharedNowPlaying {
    /// Frames from `start` to the end of the song, one per line change.
    /// Returns a single frame without lyrics when there is no engine.
    public func frames(from start: Date, limit: Int = 200) -> [LyricsFrame] {
        guard let engine else {
            return [LyricsFrame(date: start, title: track.title, artist: track.artist, line: "", nextLine: "")]
        }
        let lines = engine.lyrics.lines
        return engine.schedule(from: start).prefix(limit).map { entry in
            let next = (entry.index ?? -1) + 1
            return LyricsFrame(
                date: entry.date,
                title: track.title,
                artist: track.artist,
                line: entry.line?.text ?? "",
                nextLine: next < lines.count ? lines[next].text : ""
            )
        }
    }
}

extension SharedNowPlaying {
    /// When the song is expected to finish, so displays can go idle instead
    /// of showing the last line forever. `nil` when there are no lyrics.
    public var estimatedEnd: Date? {
        guard let engine else { return nil }
        if let duration = track.duration {
            return engine.anchor.capturedAt.addingTimeInterval(duration - engine.anchor.songPosition)
        }
        guard !engine.lyrics.isEmpty else { return nil }
        return engine.date(forLineAt: engine.lyrics.lines.count - 1).addingTimeInterval(20)
    }

    /// Whether displays showing `previous` must be rebuilt to show `self`.
    ///
    /// Re-recognitions of the same song arrive every few seconds and mostly
    /// agree with what is already scheduled; rebuilding for each one would
    /// burn the widget reload budget. Only a timing disagreement larger than
    /// `tolerance` seconds counts.
    public func needsRefresh(comparedTo previous: SharedNowPlaying?, tolerance: TimeInterval = 0.5) -> Bool {
        guard let previous, previous.track.isSameTrack(as: track) else { return true }
        switch (previous.engine, engine) {
        case (nil, nil):
            return false
        case (let old?, let new?):
            return old.lyrics != new.lyrics
                || old.leadTime != new.leadTime
                || abs(old.drift(of: new.anchor)) > tolerance
        default:
            return true
        }
    }
}

/// Reads and writes `SharedNowPlaying` as a JSON file, e.g. in an app-group
/// container shared between an app and its widget extension.
public struct SharedNowPlayingStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public init(directory: URL) {
        self.init(fileURL: directory.appendingPathComponent("now-playing.json"))
    }

    /// Returns `nil` when nothing is stored or the file cannot be read.
    public func load() -> SharedNowPlaying? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(SharedNowPlaying.self, from: data)
    }

    /// Stores `value`, or removes the file when `value` is `nil`.
    public func save(_ value: SharedNowPlaying?) throws {
        guard let value else {
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try FileManager.default.removeItem(at: fileURL)
            }
            return
        }
        let data = try JSONEncoder().encode(value)
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS)
        // The widget must be able to read this while the iPhone is locked,
        // which is the normal state when driving with CarPlay.
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        try data.write(to: fileURL, options: options)
    }
}
