import SwiftUI

/// 予定の登録：日付と時刻を決めて入れる。繰り返し（毎日・毎週・毎月○日・毎月 第○△曜日）は有料版
struct PhoneScheduleEditView: View {
    enum RepeatChoice: String, CaseIterable, Identifiable {
        case none, daily, weekly, monthlyDay, monthlyWeekday

        var id: String { rawValue }

        var label: String {
            switch self {
            case .none: return "しない"
            case .daily: return "毎日"
            case .weekly: return "毎週"
            case .monthlyDay: return "毎月（日付）"
            case .monthlyWeekday: return "毎月（第○曜日）"
            }
        }
    }

    @EnvironmentObject private var store: TaskStore
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var date: Date
    @State private var repeatChoice: RepeatChoice = .none
    @State private var weekdays: Set<Int>
    @State private var ordinal: Int
    @State private var weekday: Int
    @State private var hasEnd = false
    @State private var endDate: Date
    @State private var errorMessage: String?

    private let calendar = Calendar.current

    init(day: Date) {
        let calendar = Calendar.current
        // 初期値：選んだ日の、いまの次のちょうどの時刻（例：いま 10:24 → 11:00）
        let nextHour = calendar.component(.hour, from: Date()) + 1
        let start = calendar.date(bySettingHour: min(nextHour, 23), minute: 0, second: 0, of: day) ?? day
        _date = State(initialValue: start)
        let weekday = calendar.component(.weekday, from: start)
        _weekdays = State(initialValue: [weekday])
        _weekday = State(initialValue: weekday)
        let ordinal = ScheduleEngine.weekdayOrdinal(of: start, calendar: calendar)
        _ordinal = State(initialValue: min(ordinal, 4))
        _endDate = State(initialValue: calendar.date(byAdding: .month, value: 3, to: start) ?? start)
        if ScreenshotMode.screen == "scheduleAdd" {
            _title = State(initialValue: "勉強会")
            _repeatChoice = State(initialValue: .monthlyWeekday)
        }
    }

    private var canRepeat: Bool { store.limits.allowsBulkAndRepeat }

    var body: some View {
        NavigationStack {
            Form {
                Section("予定") {
                    TextField("タスク名（例：点滴確認）", text: $title)
                    DatePicker("日付", selection: $date, displayedComponents: .date)
                    DatePicker("時刻", selection: $date, displayedComponents: .hourAndMinute)
                }

                Section {
                    Picker("繰り返し", selection: $repeatChoice) {
                        ForEach(RepeatChoice.allCases) { Text($0.label).tag($0) }
                    }
                    .disabled(!canRepeat)

                    switch repeatChoice {
                    case .weekly:
                        WeekdayPicker(selection: $weekdays)
                    case .monthlyDay:
                        LabeledContent("日付", value: "毎月 \(calendar.component(.day, from: date))日")
                    case .monthlyWeekday:
                        Picker("週", selection: $ordinal) {
                            ForEach(1...4, id: \.self) { Text("第\($0)").tag($0) }
                            Text("最終").tag(RepeatRule.lastOrdinal)
                        }
                        Picker("曜日", selection: $weekday) {
                            ForEach(1...7, id: \.self) { Text("\(ScheduleEngine.weekdaySymbols[$0 - 1])曜日").tag($0) }
                        }
                    case .none, .daily:
                        EmptyView()
                    }

                    if repeatChoice != .none {
                        Toggle("終わりの日を決める", isOn: $hasEnd)
                        if hasEnd {
                            DatePicker("終わりの日", selection: $endDate, in: date..., displayedComponents: .date)
                        }
                    }
                } header: {
                    Text("繰り返し")
                } footer: {
                    if !canRepeat {
                        Text("繰り返しは有料版の機能です。1 回だけの予定は無料版でも入れられます。")
                    } else if let rule {
                        Text("\(ScheduleEngine.describe(rule)) \(DurationFormatter.clock(date)) にタスクを作って通知します。")
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(Theme.overdue)
                    }
                }
            }
            .themedListBackground()
            .navigationTitle("予定を追加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("やめる") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .bold()
                }
            }
            .onChange(of: date) { _, newDate in
                // 日付を変えたら、曜日や「第○」も合わせる
                let newWeekday = calendar.component(.weekday, from: newDate)
                if weekdays.count <= 1 { weekdays = [newWeekday] }
                weekday = newWeekday
                ordinal = min(ScheduleEngine.weekdayOrdinal(of: newDate, calendar: calendar), 4)
            }
        }
    }

    /// 選んだ繰り返し。「しない」なら nil
    private var rule: RepeatRule? {
        switch repeatChoice {
        case .none: return nil
        case .daily: return .daily
        case .weekly: return .weekly(weekdays: weekdays.sorted())
        case .monthlyDay: return .monthlyDay(day: calendar.component(.day, from: date))
        case .monthlyWeekday: return .monthlyWeekday(ordinal: ordinal, weekday: weekday)
        }
    }

    private func save() {
        do {
            if let rule {
                try store.addSchedule(title: title, start: date, rule: rule, endDate: hasEnd ? endDate : nil)
            } else {
                try store.addTask(title: title, dueDate: date)
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// 曜日を複数選ぶ（日〜土の丸）
private struct WeekdayPicker: View {
    @EnvironmentObject private var store: TaskStore
    @Binding var selection: Set<Int>

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...7, id: \.self) { day in
                let isOn = selection.contains(day)
                Button {
                    if isOn { selection.remove(day) } else { selection.insert(day) }
                } label: {
                    Text(ScheduleEngine.weekdaySymbols[day - 1])
                        .font(.subheadline.weight(isOn ? .bold : .regular))
                        .foregroundStyle(isOn ? AnyShapeStyle(store.state.settings.themeColor.onColor) : AnyShapeStyle(HierarchicalShapeStyle.primary))
                        .frame(width: 36, height: 36)
                        .background {
                            if isOn {
                                Circle().fill(.tint)
                            } else {
                                Circle().strokeBorder(Color.secondary.opacity(0.4), lineWidth: 1)
                            }
                        }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("\(ScheduleEngine.weekdaySymbols[day - 1])曜日")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}
