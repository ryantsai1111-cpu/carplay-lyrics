import Foundation
import Observation

/// In-app log, shown on screen. On a sideloaded build there is no console to
/// read, so anything worth knowing while testing in the car goes here.
@MainActor
@Observable
final class DiagnosticsLog {
    static let shared = DiagnosticsLog()

    private(set) var lines: [String] = []

    func add(_ message: String) {
        let time = Date().formatted(date: .omitted, time: .standard)
        lines.append("\(time)  \(message)")
        if lines.count > 200 {
            lines.removeFirst(lines.count - 200)
        }
    }

    /// Callable from any thread.
    nonisolated static func log(_ message: String) {
        Task { @MainActor in
            shared.add(message)
        }
    }
}
