import SwiftUI

/// 予定：月のカレンダーと、選んだ日の予定・タスク
struct PhoneCalendarView: View {
    @EnvironmentObject private var store: TaskStore
    @State private var month = Calendar.current.startOfMonth(for: Date())
    @State private var selectedDay = Calendar.current.startOfDay(for: Date())
    @State private var showAdd = false
    @State private var showSchedules = false

    private let calendar = Calendar.current

    var body: some View {
        NavigationStack {
            List {
                Section {
                    MonthGrid(month: $month, selectedDay: $selectedDay)
                        .listRowSeparator(.hidden)
                }

                Section {
                    let items = store.calendarItems(on: selectedDay)
                    if items.isEmpty {
                        Text("予定はありません")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(items) { item in
                        CalendarItemRow(item: item)
                    }
                } header: {
                    Text(DurationFormatter.monthDay(selectedDay))
                }
            }
            .themedListBackground()
            .navigationTitle("予定")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showSchedules = true
                    } label: {
                        Label("繰り返し", systemImage: "repeat")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAdd = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("予定を追加")
                }
            }
            .sheet(isPresented: $showAdd) {
                PhoneScheduleEditView(day: selectedDay)
            }
            .sheet(isPresented: $showSchedules) {
                PhoneScheduleListView()
            }
        }
        .task {
            // 画面写真用の起動オプション
            if ScreenshotMode.screen == "scheduleAdd" { showAdd = true }
        }
    }
}

/// 月のカレンダー。予定がある日に点を付ける
private struct MonthGrid: View {
    @EnvironmentObject private var store: TaskStore
    @Binding var month: Date
    @Binding var selectedDay: Date

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button {
                    shiftMonth(-1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .accessibilityLabel("前の月")
                Spacer()
                Text(DurationFormatter.yearMonth(month))
                    .font(.headline)
                Spacer()
                Button {
                    shiftMonth(1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .accessibilityLabel("次の月")
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 4)

            // 曜日の見出しは日付と別に並べる（同じ格子に入れると ID が重なって落ちるため）
            HStack(spacing: 0) {
                ForEach(ScheduleEngine.weekdaySymbols, id: \.self) { symbol in
                    Text(symbol)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day {
                        DayCell(
                            day: day,
                            isSelected: calendar.isDate(day, inSameDayAs: selectedDay),
                            isToday: calendar.isDateInToday(day),
                            hasItems: store.hasCalendarItems(on: day)
                        )
                        .onTapGesture { selectedDay = day }
                    } else {
                        Color.clear.frame(height: 40)
                    }
                }
            }

            if !calendar.isDate(month, equalTo: Date(), toGranularity: .month) {
                Button("今日に戻る") {
                    month = calendar.startOfMonth(for: Date())
                    selectedDay = calendar.startOfDay(for: Date())
                }
                .font(.footnote)
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 4)
    }

    /// 1 日の前の空きマスを nil で埋めた、その月の日付
    private var cells: [Date?] {
        let first = calendar.startOfMonth(for: month)
        let leading = calendar.component(.weekday, from: first) - 1
        let count = calendar.range(of: .day, in: .month, for: first)?.count ?? 30
        let days: [Date?] = (0..<count).map { calendar.date(byAdding: .day, value: $0, to: first) }
        return Array(repeating: nil, count: leading) + days
    }

    private func shiftMonth(_ value: Int) {
        if let moved = calendar.date(byAdding: .month, value: value, to: month) {
            month = calendar.startOfMonth(for: moved)
        }
    }
}

private struct DayCell: View {
    @EnvironmentObject private var store: TaskStore
    let day: Date
    let isSelected: Bool
    let isToday: Bool
    let hasItems: Bool

    var body: some View {
        let theme = store.state.settings.themeColor
        VStack(spacing: 3) {
            Text("\(Calendar.current.component(.day, from: day))")
                .font(.callout.weight(isToday || isSelected ? .bold : .regular))
                .foregroundStyle(isSelected ? AnyShapeStyle(theme.onColor) : isToday ? AnyShapeStyle(TintShapeStyle()) : AnyShapeStyle(HierarchicalShapeStyle.primary))
                .frame(width: 32, height: 32)
                .background {
                    if isSelected {
                        Circle().fill(.tint)
                    } else if isToday {
                        Circle().strokeBorder(.tint, lineWidth: 1)
                    }
                }
            Circle()
                .fill(hasItems ? AnyShapeStyle(TintShapeStyle()) : AnyShapeStyle(Color.clear))
                .frame(width: 5, height: 5)
        }
        .frame(maxWidth: .infinity, minHeight: 40)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DurationFormatter.monthDay(day) + (hasItems ? "、予定あり" : ""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// カレンダーの 1 日の中の 1 行
private struct CalendarItemRow: View {
    let item: CalendarItem

    var body: some View {
        HStack(spacing: 12) {
            Text(DurationFormatter.clock(item.date))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 48, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .strikethrough(isCancelled)
                    .foregroundStyle(isDone || isCancelled ? Color.secondary : Color.primary)
                if case .planned(let schedule) = item.kind {
                    Text(ScheduleEngine.describe(schedule.rule))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if item.isRepeating {
                Image(systemName: "repeat")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("繰り返し")
            }
            status
        }
    }

    private var task: TaskItem? {
        if case .task(let task) = item.kind { return task }
        return nil
    }

    private var isDone: Bool { task?.status == .completed }
    private var isCancelled: Bool { task?.status == .cancelled }

    @ViewBuilder
    private var status: some View {
        if let task {
            switch task.status {
            case .completed:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.tint)
                    .accessibilityLabel("完了")
            case .cancelled, .removed:
                Text("取り消し")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .active:
                if task.dueDate <= Date() {
                    Text("未完了")
                        .font(.caption.bold())
                        .foregroundStyle(Theme.overdue)
                }
            }
        }
    }
}

/// 続いている繰り返し予定の一覧。スワイプで「やめる」
struct PhoneScheduleListView: View {
    @EnvironmentObject private var store: TaskStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if store.activeSchedules.isEmpty {
                    Text(store.limits.allowsBulkAndRepeat
                         ? "繰り返しの予定はありません。「予定」画面の＋から、繰り返しを選んで追加できます。"
                         : "繰り返しの予定は有料版の機能です。")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.activeSchedules) { schedule in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(schedule.title)
                            .font(.headline)
                        Text("\(ScheduleEngine.describe(schedule.rule)) \(DurationFormatter.clock(schedule.start))")
                            .font(.subheadline)
                        if let end = schedule.endDate {
                            Text("\(DurationFormatter.monthDay(end)) まで")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            store.stopSchedule(schedule.id)
                        } label: {
                            Label("やめる", systemImage: "stop.circle")
                        }
                    }
                }
            }
            .themedListBackground()
            .navigationTitle("繰り返しの予定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
    }
}

extension Calendar {
    func startOfMonth(for date: Date) -> Date {
        let c = dateComponents([.year, .month], from: date)
        return self.date(from: c) ?? startOfDay(for: date)
    }
}
