import SwiftUI

/// 音声一括登録：「点滴確認、30分後」「訪室5分後、12時35分に巡回」
struct WatchVoiceAddView: View {
    @EnvironmentObject private var store: TaskStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var parsed: [ParsedTask] = []
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                // タップすると音声入力（音声入力・手書き・キーボード）が開く
                TextField("例：点滴確認、30分後", text: $text)
                    .onChange(of: text) { _, newValue in
                        parsed = VoiceParser.parse(newValue)
                        errorMessage = nil
                    }

                if !text.isEmpty {
                    if parsed.isEmpty {
                        Text(TaskError.nothingRecognized.localizedDescription)
                            .font(.caption2)
                            .foregroundStyle(Theme.snooze)
                    } else {
                        Text("認識結果")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        ForEach(parsed.indices, id: \.self) { i in
                            HStack {
                                Text(parsed[i].title)
                                    .font(.headline)
                                    .lineLimit(1)
                                Spacer()
                                Text(parsed[i].specText)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Button {
                            register()
                        } label: {
                            Text(parsed.count > 1 ? "\(parsed.count)件を登録" : "登録")
                                .frame(maxWidth: .infinity)
                        }
                        .tint(Theme.accent)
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
                text = "点滴確認、30分後"
            }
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
