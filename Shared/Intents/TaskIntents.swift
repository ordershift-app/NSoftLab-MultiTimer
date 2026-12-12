import AppIntents
import Foundation

/// Siri・ショートカットから話してタスクを登録する（「TaskSave でタスクを登録」）。
/// 内容は音声登録と同じ読み取り方（「点滴確認、30分後」「明日の午前10時に歯医者」）。
struct AddTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "タスクを登録"
    static var description = IntentDescription("名前と時間を話して、タスクを登録します。例：点滴確認、30分後")

    @Parameter(title: "内容", requestValueDialog: IntentDialog("何をいつ知らせますか？ 例：点滴確認、30分後"))
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$text) を登録")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let parsed = VoiceParser.parse(text)
        guard !parsed.isEmpty else { throw TaskError.nothingRecognized }
        // 日付や午前・午後を推測したときは、確かめずに登録しない
        if parsed.contains(where: \.needsConfirmation) {
            let lines = parsed.map { "\($0.title)：\($0.specText)" }.joined(separator: "、")
            if #available(iOS 18.0, watchOS 11.0, *) {
                try await requestConfirmation(dialog: IntentDialog("\(lines) で登録しますか？"))
            } else {
                // 古い OS には確認の仕組みがないため、推測を含むときは登録せずに伝える
                return .result(dialog: IntentDialog("\(lines) と読み取りました。日時を確かめるため、アプリの音声登録から登録してください"))
            }
        }
        let added = try AppEnvironment.shared.store.addParsed(parsed)
        let summary = zip(added, parsed).map { "\($0.title)（\($1.specText)）" }.joined(separator: "、")
        return .result(dialog: IntentDialog("\(summary)を登録しました"))
    }
}

/// 未完了のタスクの件数を聞く
struct ActiveCountIntent: AppIntent {
    static var title: LocalizedStringResource = "未完了の件数"
    static var description = IntentDescription("未完了のタスクと、期限を過ぎたタスクの件数を伝えます。")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = AppEnvironment.shared.store
        store.refresh()
        let active = store.activeTasks.count
        let overdue = store.overdueTasks(at: Date()).count
        if active == 0 { return .result(dialog: "未完了のタスクはありません") }
        if overdue == 0 { return .result(dialog: IntentDialog("未完了のタスクは\(active)件です")) }
        return .result(dialog: IntentDialog("未完了のタスクは\(active)件、そのうち期限を過ぎたものが\(overdue)件です"))
    }
}

/// 音声登録の画面を開く（文字盤・アクションボタン・ショートカットから）
struct OpenVoiceAddIntent: AppIntent {
    static var title: LocalizedStringResource = "音声で登録を開く"
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppEnvironment.shared.store.route = .voice
        return .result()
    }
}

struct MultiTimerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddTaskIntent(),
            phrases: [
                "\(.applicationName)でタスクを登録",
                "\(.applicationName)に登録",
            ],
            shortTitle: "タスクを登録",
            systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: ActiveCountIntent(),
            phrases: ["\(.applicationName)の未完了は？"],
            shortTitle: "未完了の件数",
            systemImageName: "checklist"
        )
        AppShortcut(
            intent: OpenVoiceAddIntent(),
            phrases: ["\(.applicationName)で音声登録"],
            shortTitle: "音声で登録",
            systemImageName: "mic"
        )
    }
}
