import LyricsCore
import SwiftUI

struct ContentView: View {
    @State private var model = LyricsViewModel()
    /// Seconds to show each line ahead of its timestamp; tuned by ear in the car.
    @AppStorage("leadTime") private var leadTime = 0.0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                controls
                Divider()
                lyrics
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                footer
            }
            .navigationTitle("CarLyrics")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: leadTime) {
                model.refreshOutputs()
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("辨識來源", selection: $model.sourceKind) {
                ForEach(LyricsViewModel.SourceKind.allCases) { kind in
                    Text(kind.label).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .disabled(model.isListening)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: model.state?.track.title ?? (model.isListening ? "聆聽中…" : "尚未開始"))
                        .font(.headline)
                    Text(verbatim: model.state?.track.artist ?? " ")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(model.isListening ? "停止" : "開始") {
                    if model.isListening {
                        model.stop()
                    } else {
                        model.start()
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
    }

    @ViewBuilder
    private var lyrics: some View {
        switch model.state?.status {
        case .synced(let engine):
            TimelineView(.periodic(from: .now, by: 0.2)) { context in
                LyricsListView(engine: adjusted(engine), date: context.date)
            }
        case .loading:
            ProgressView("正在找歌詞…")
        case .unavailable:
            ContentUnavailableView("找不到同步歌詞", systemImage: "text.badge.xmark")
        case .failed(let message):
            ContentUnavailableView("歌詞查詢失敗", systemImage: "wifi.exclamationmark", description: Text(verbatim: message))
        case nil:
            ContentUnavailableView(
                model.isListening ? "聆聽中…" : "按「開始」辨識正在播放的歌",
                systemImage: "waveform"
            )
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Stepper(value: $leadTime, in: -5...5, step: 0.25) {
                Text("歌詞提前 \(leadTime, specifier: "%+.2f") 秒")
            }
            DisclosureGroup("診斷紀錄") {
                ScrollView {
                    Text(verbatim: DiagnosticsLog.shared.lines.suffix(40).joined(separator: "\n"))
                        .font(.caption.monospaced())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(height: 140)
            }
        }
        .padding()
    }

    private func adjusted(_ engine: SyncEngine) -> SyncEngine {
        var copy = engine
        copy.leadTime = leadTime
        return copy
    }
}

/// The whole song, with the line being sung highlighted and kept centered.
struct LyricsListView: View {
    let engine: SyncEngine
    let date: Date

    var body: some View {
        let current = engine.currentLineIndex(at: date)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 14) {
                    ForEach(Array(engine.lyrics.lines.enumerated()), id: \.offset) { index, line in
                        Text(verbatim: line.text.isEmpty ? "♪" : line.text)
                            .font(index == current ? .title2.bold() : .body)
                            .foregroundStyle(index == current ? .primary : .secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .id(index)
                    }
                }
                .padding(.vertical, 120)
                .padding(.horizontal)
            }
            .onChange(of: current, initial: true) { _, newValue in
                guard let newValue else { return }
                withAnimation(.easeInOut(duration: 0.3)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }
}
