import SwiftUI

/// 音声一括登録：「点滴確認、30分後」「訪室5分後、12時35分に巡回」
struct WatchVoiceAddView: View {
    @EnvironmentObject private var store: TaskStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var parsed: [ParsedTask] = []
    @State private var errorMessage: String?
    @FocusState private var inputFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                // タップすると音声入力（音声入力・手書き・キーボード）が開く
                TextField("例：点滴確認／点滴確認、30分後", text: $text)
                    .focused($inputFocused)
                    .onChange(of: text) { _, newValue in
                        parsed = VoiceParser.parse(newValue)
                        errorMessage = nil
                    }

                if !text.isEmpty {
                    if parsed.isEmpty {
                        Text(TaskError.nothingRecognized.localizedDescription)
                            .font(.caption2)
                            .foregroundStyle(Theme.caution)
                    } else {
                        Text("認識結果")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        ForEach(parsed.indices, id: \.self) { i in
                            ParsedTaskRow(task: parsed[i])
                        }
                        Button {
                            register()
                        } label: {
                            Text(parsed.registerLabel)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption2)
                        .foregroundStyle(Theme.overdue)
                }
            }
        }
        .navigationTitle("音声で登録")
        .task {
            // 画面写真用：話しかけたあとの状態を見本で表示
            if ScreenshotMode.screen == "voice", text.isEmpty {
                text = "点滴確認、30分後、明日の10時に申し送り"
                return
            }
            // 文字盤から開いたときなど、すぐ入力できるよう入力欄を選んだ状態にする
            if text.isEmpty { inputFocused = true }
        }
    }

    private func register() {
        do {
            try store.addParsed(parsed)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
