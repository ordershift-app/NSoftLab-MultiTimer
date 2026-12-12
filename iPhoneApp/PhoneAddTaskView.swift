import SwiftUI

/// タスクの登録：時間指定 / 時刻指定 / 音声・まとめて登録、繰り返し（有料版）
struct PhoneAddTaskView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case duration = "時間"
        case clock = "時刻"
        case voice = "音声・まとめて"
        var id: String { rawValue }
    }

    @EnvironmentObject private var store: TaskStore
    @Environment(\.dismiss) private var dismiss

    @State private var mode: Mode = .duration
    @State private var title = ""
    @State private var hours = 0
    @State private var minutes = 30
    @State private var clockTime = Date().addingTimeInterval(60 * 60)
    @State private var voiceText = ""
    @State private var repeatOn = false
    @State private var repeatIntervalMinutes = 120
    @State private var repeatCount = 4
    @State private var errorMessage: String?
    /// 無料版の上限で止まったか（有料版の案内を出す）
    @State private var hitPlanLimit = false

    private var parsed: [ParsedTask] { VoiceParser.parse(voiceText) }

    init(initialMode: Mode = .duration) {
        _mode = State(initialValue: initialMode)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("登録方法", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                switch mode {
                case .duration:
                    Section("タスク") {
                        TextField("タスク名（例：点滴確認）", text: $title)
                    }
                    Section("何分後に知らせるか") {
                        HStack(spacing: 0) {
                            Picker("時間", selection: $hours) {
                                ForEach(0..<24, id: \.self) { Text("\($0)時間").tag($0) }
                            }
                            .pickerStyle(.wheel)
                            Picker("分", selection: $minutes) {
                                ForEach(0..<60, id: \.self) { Text("\($0)分").tag($0) }
                            }
                            .pickerStyle(.wheel)
                        }
                        .frame(height: 140)
                    }
                    repeatSection

                case .clock:
                    Section("タスク") {
                        TextField("タスク名（例：巡回）", text: $title)
                    }
                    Section("知らせる時刻") {
                        DatePicker("時刻", selection: $clockTime, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                    }
                    repeatSection

                case .voice:
                    Section {
                        TextField("例：点滴確認（時間なし）／訪室5分後、12時35分に巡回", text: $voiceText, axis: .vertical)
                            .lineLimit(3...6)
                    } header: {
                        Text("話す・書く")
                    } footer: {
                        Text("キーボードのマイクで話すと入力できます。時間を言わなければ「やりかけ」として、終わるまでときどき知らせます。「、」で区切ると何件でもまとめて登録できます。")
                    }
                    if !voiceText.isEmpty {
                        Section("認識結果") {
                            if parsed.isEmpty {
                                Text(TaskError.nothingRecognized.localizedDescription)
                                    .foregroundStyle(Theme.caution)
                            } else {
                                ForEach(parsed.indices, id: \.self) { i in
                                    ParsedTaskRow(task: parsed[i])
                                }
                            }
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(Theme.overdue)
                        if hitPlanLimit && !store.state.isPro {
                            ProUpsellButton()
                        }
                    } footer: {
                        if hitPlanLimit && store.state.isPro {
                            Text("有料版になりました。そのままもう一度「登録」を押してください。")
                        }
                    }
                }
            }
            .themedListBackground()
            .task {
                // 画面写真用：日時つきの音声登録の見本
                if ScreenshotMode.screen == "voiceAdd", voiceText.isEmpty {
                    voiceText = "点滴確認、30分後、明日の午前10時に歯医者、来週の月曜日、9時に打ち合わせ"
                }
            }
            .navigationTitle("タスクを登録")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("やめる") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(mode == .voice && parsed.contains(where: \.needsConfirmation) ? "この内容で登録" : "登録") { register() }
                        .disabled(mode == .voice && parsed.isEmpty)
                }
            }
            .onChange(of: mode) { _, _ in errorMessage = nil }
        }
    }

    @ViewBuilder
    private var repeatSection: some View {
        Section {
            Toggle("繰り返す", isOn: $repeatOn)
                .disabled(!store.limits.allowsBulkAndRepeat)
            if repeatOn {
                Stepper("間隔：\(DurationFormatter.text(Double(repeatIntervalMinutes) * 60))ごと",
                        value: $repeatIntervalMinutes, in: 5...720, step: 5)
                Stepper("回数：\(repeatCount)回", value: $repeatCount, in: 2...24)
            }
        } header: {
            Text("繰り返し登録")
        } footer: {
            if !store.limits.allowsBulkAndRepeat {
                Text("繰り返し登録は有料版の機能です。")
            }
        }
    }

    private func register() {
        let now = Date()
        do {
            switch mode {
            case .duration:
                let seconds = Double(hours * 3600 + minutes * 60)
                guard seconds > 0 else { throw TaskError.invalidDuration }
                try add(firstDue: now.addingTimeInterval(seconds))
            case .clock:
                try add(firstDue: clockTime)
            case .voice:
                try store.addParsed(parsed)
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            hitPlanLimit = (error as? TaskError)?.isPlanLimit == true
        }
    }

    private func add(firstDue: Date) throws {
        if repeatOn && store.limits.allowsBulkAndRepeat {
            try store.addRepeating(
                title: title,
                firstDue: firstDue,
                interval: Double(repeatIntervalMinutes) * 60,
                count: repeatCount
            )
        } else {
            try store.addTask(title: title, dueDate: firstDue)
        }
    }
}
