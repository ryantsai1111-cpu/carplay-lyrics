import Foundation
import LyricsCore

/// Pretends a known song is playing, so the lyrics pipeline can be exercised
/// in the Simulator, where there is no music to listen to.
struct DemoSource: NowPlayingSource {
    func matches() -> AsyncStream<RecognizedTrack> {
        AsyncStream { continuation in
            let started = Date()
            let task = Task {
                while !Task.isCancelled {
                    let now = Date()
                    continuation.yield(RecognizedTrack(
                        track: TrackInfo(title: "Yellow", artist: "Coldplay", duration: 267),
                        anchor: PlaybackAnchor(
                            songPosition: 28 + now.timeIntervalSince(started),
                            capturedAt: now
                        )
                    ))
                    try? await Task.sleep(for: .seconds(15))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}
