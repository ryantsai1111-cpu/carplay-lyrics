import AVFAudio
import Foundation
import LyricsCore
import ShazamKit

extension RecognizedTrack {
    /// Builds a recognition from a Shazam match, stamped with the current time.
    init?(_ match: SHMatch) {
        guard let item = match.mediaItems.first, let title = item.title else { return nil }
        self.init(
            track: TrackInfo(title: title, artist: item.artist ?? "", appleMusicID: item.appleMusicID),
            anchor: PlaybackAnchor(songPosition: item.predictedCurrentMatchOffset, capturedAt: Date())
        )
    }
}

/// Recognition through `SHManagedSession`: ShazamKit owns the microphone and
/// the audio session. Least code, but no control over how recording coexists
/// with the music that is playing.
struct ManagedShazamSource: NowPlayingSource {
    func matches() -> AsyncStream<RecognizedTrack> {
        AsyncStream { continuation in
            let session = SHManagedSession()
            let task = Task {
                DiagnosticsLog.log("managed: listening")
                for await result in session.results {
                    switch result {
                    case .match(let match):
                        if let recognized = RecognizedTrack(match) {
                            continuation.yield(recognized)
                        }
                    case .noMatch:
                        DiagnosticsLog.log("managed: no match")
                    case .error(let error, _):
                        DiagnosticsLog.log("managed: error \(error.localizedDescription)")
                    }
                }
                DiagnosticsLog.log("managed: stopped")
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
                session.cancel()
            }
        }
    }
}

/// Recognition through our own microphone tap feeding `SHSession`.
///
/// Owning the audio session lets us ask iOS to keep other apps' music playing
/// (`mixWithOthers`), keep Bluetooth output in high quality (A2DP), and prefer
/// the phone's built-in microphone over a car or headset microphone.
final class MicShazamSource: NSObject, NowPlayingSource, SHSessionDelegate, @unchecked Sendable {
    private struct NoInput: Error {}

    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var session: SHSession?
    private var continuation: AsyncStream<RecognizedTrack>.Continuation?
    private var isRunning = false

    func matches() -> AsyncStream<RecognizedTrack> {
        AsyncStream { continuation in
            continuation.onTermination = { [weak self] _ in
                self?.stop()
            }
            Task { [weak self] in
                guard await AVAudioApplication.requestRecordPermission() else {
                    DiagnosticsLog.log("mic: permission denied")
                    continuation.finish()
                    return
                }
                do {
                    try self?.start(continuation)
                } catch {
                    DiagnosticsLog.log("mic: start failed \(error.localizedDescription)")
                    continuation.finish()
                }
            }
        }
    }

    private func start(_ continuation: AsyncStream<RecognizedTrack>.Continuation) throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .allowBluetoothA2DP])
        if let builtIn = audio.availableInputs?.first(where: { $0.portType == .builtInMic }) {
            try? audio.setPreferredInput(builtIn)
        }
        try audio.setActive(true)

        let route = audio.currentRoute
        let inputs = route.inputs.map(\.portName).joined(separator: ", ")
        let outputs = route.outputs.map(\.portName).joined(separator: ", ")
        DiagnosticsLog.log("mic: input [\(inputs)] output [\(outputs)]")

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw NoInput()
        }

        let session = SHSession()
        session.delegate = self
        input.installTap(onBus: 0, bufferSize: 8192, format: format) { buffer, time in
            session.matchStreamingBuffer(buffer, at: time)
        }
        engine.prepare()
        try engine.start()

        lock.withLock {
            self.session = session
            self.continuation = continuation
            self.isRunning = true
        }
        DiagnosticsLog.log("mic: listening")
    }

    private func stop() {
        let wasRunning = lock.withLock {
            let running = isRunning
            isRunning = false
            session = nil
            continuation = nil
            return running
        }
        guard wasRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        DiagnosticsLog.log("mic: stopped")
    }

    func session(_ session: SHSession, didFind match: SHMatch) {
        guard let recognized = RecognizedTrack(match) else { return }
        lock.withLock { continuation }?.yield(recognized)
    }

    func session(_ session: SHSession, didNotFindMatchFor signature: SHSignature, error: (any Error)?) {
        if let error {
            DiagnosticsLog.log("mic: error \(error.localizedDescription)")
        } else {
            DiagnosticsLog.log("mic: no match")
        }
    }
}
