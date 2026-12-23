import ActivityKit
import Foundation

/// The Live Activity's data. Compiled into both the app, which updates it,
/// and the widget extension, which draws it.
struct LyricsActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        /// The line being sung; empty during instrumental gaps.
        var line: String
        var nextLine: String
    }
}
