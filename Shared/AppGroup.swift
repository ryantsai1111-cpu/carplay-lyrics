import Foundation
import LyricsCore

/// The container the app and its widget extension share.
enum AppGroup {
    static let identifier = "group.dev.carlyrics.CarLyrics"
    static let widgetKind = "LyricsWidget"

    static var containerURL: URL? {
        // Sideloading tools rename app groups when they re-sign; AltStore
        // records the new names under ALTAppGroups in Info.plist.
        let renamed = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        for candidate in [identifier] + renamed {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: candidate) {
                return url
            }
        }
        return nil
    }

    /// `nil` when the build has no app-group entitlement.
    static var store: SharedNowPlayingStore? {
        containerURL.map { SharedNowPlayingStore(directory: $0) }
    }
}
