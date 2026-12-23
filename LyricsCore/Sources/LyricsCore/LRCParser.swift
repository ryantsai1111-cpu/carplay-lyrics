import Foundation

/// Parses LRC-format lyrics (`[mm:ss.xx]text`) into `SyncedLyrics`.
///
/// Handles several timestamps on one line, the `[offset:±ms]` tag, metadata
/// tags such as `[ar:...]`, and enhanced-LRC word tags (`<mm:ss.xx>`), which
/// are stripped.
public enum LRCParser {
    public static func parse(_ text: String) -> SyncedLyrics {
        var offsetSeconds: TimeInterval = 0
        var lines: [LyricLine] = []

        for rawLine in text.split(whereSeparator: \.isNewline) {
            var rest = rawLine.drop(while: { $0 == " " || $0 == "\t" || $0 == "\u{FEFF}" })
            var stamps: [TimeInterval] = []

            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let stamp = parseTimestamp(tag) {
                    stamps.append(stamp)
                } else if !stamps.isEmpty {
                    // A bracket after the timestamps is lyric text, e.g. "[Chorus]".
                    break
                } else if let offset = parseOffset(tag) {
                    offsetSeconds = offset
                }
                rest = rest[rest.index(after: close)...]
            }

            guard !stamps.isEmpty else { continue }
            let lyric = String(rest)
                .replacingOccurrences(of: #"<\d{1,3}:\d{1,2}([.,]\d{1,3})?>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            for stamp in stamps {
                lines.append(LyricLine(time: stamp, text: lyric))
            }
        }

        // A positive offset means the lyrics should appear sooner.
        if offsetSeconds != 0 {
            lines = lines.map { LyricLine(time: max(0, $0.time - offsetSeconds), text: $0.text) }
        }
        return SyncedLyrics(lines: lines)
    }

    /// Parses `mm:ss`, `mm:ss.xx` or `mm:ss.xxx` into seconds.
    static func parseTimestamp(_ tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let minutesText = parts[0]
        let secondsText = parts[1].replacingOccurrences(of: ",", with: ".")
        guard !minutesText.isEmpty, minutesText.allSatisfy(\.isASCIIDigit),
              !secondsText.isEmpty, secondsText.allSatisfy({ $0.isASCIIDigit || $0 == "." }),
              let minutes = Double(minutesText), let seconds = Double(secondsText)
        else { return nil }
        return minutes * 60 + seconds
    }

    /// Parses `offset:+250` / `offset:-250` (milliseconds) into seconds.
    static func parseOffset(_ tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":", maxSplits: 1)
        guard parts.count == 2,
              parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "offset",
              let milliseconds = Double(parts[1].trimmingCharacters(in: .whitespaces))
        else { return nil }
        return milliseconds / 1000
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
