import SwiftUI

private struct FocusedTask: Identifiable {
    let id: UUID
}

/// 未完了タスク一覧：時間を過ぎたものを上に、進行中を予定時刻順に
struct PhoneTasksView: View {
    @EnvironmentObject private var store: TaskStore
    /// 開いている登録画面の方法（nil は閉じている）
    @State private var addSheet: PhoneAddTaskView.Mode?
    @State private var focused: FocusedTask?
    @State private var showCustomPause = false
    @State private var showReview = false

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                list(now: context.date)
                    .safeAreaInset(edge: .top) {
                        if store.isPaused(at: context.date), let until = store.state.pauseUntil {
                            PhonePauseBanner(until: until, activeCount: store.activeTasks.count)
                        }
                    }
                    .safeAreaInset(edge: .bottom) {
                        if let undo = store.currentUndo(at: context.date) {
                            PhoneUndoBar(message: undo.message) { store.undo() }
                        }
                    }
            }
            .themedListBackground()
            .navigationTitle("タスク")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Section("通知を一時停止") {
                            ForEach(PhonePauseOption.presets, id: \.self) { minutes in
                                Button(PhonePauseOption.label(minutes)) {
                                    store.pauseNotifications(minutes: minutes)
                                }
                            }
                            Button("時間を選ぶ…") { showCustomPause = true }
                        }
                        if store.isPaused() {
                            Button("今すぐ再開") { store.resumeNotifications() }
                        }
                    } label: {
                        Image(systemName: store.isPaused() ? "bell.slash.fill" : "bell")
                    }
                    .accessibilityLabel("通知の一時停止")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showReview = true
                    } label: {
                        Image(systemName: "list.clipboard")
                    }
                    .accessibilityLabel("申し送り前の確認")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        addSheet = .duration
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("タスクを登録")
                }
            }
            .sheet(item: $addSheet) { mode in
                PhoneAddTaskView(initialMode: mode)
            }
            .sheet(isPresented: $showReview) {
                PhoneReviewView()
            }
            .sheet(isPresented: $showCustomPause) {
                PhoneCustomPauseView()
                    .presentationDetents([.medium, .large])
            }
            .sheet(item: $focused) { item in
                PhoneTaskDetailView(taskID: item.id)
                    .presentationDetents([.medium])
            }
        }
        .task {
            // 画面写真用の起動オプション
            switch ScreenshotMode.screen {
            case "add":
                addSheet = .duration
            case "review":
                showReview = true
            case "voiceAdd":
                addSheet = .voice
            case "detail":
                store.focusedTaskID = store.activeTasks.first?.id
            default:
                break
            }
        }
        .onChange(of: store.focusedTaskID) { _, id in
            guard let id else { return }
            focused = FocusedTask(id: id)
            store.focusedTaskID = nil
        }
        .onAppear {
            if store.route == .voice {
                addSheet = .voice
                store.route = nil
            }
        }
        .onChange(of: store.route) { _, route in
            if route == .review {
                showReview = true
                store.route = nil
                return
            }
            if route == .voice {
                addSheet = .voice
                store.route = nil
            }
        }
    }

    @ViewBuilder
    private func list(now: Date) -> some View {
        let overdue = store.overdueTasks(at: now)
        let open = store.openTasks
        let upcomingAll = store.upcomingTasks(at: now)
        // 24 時間以内は残り時間つきで「進行中」、それより先は日付つきで「これからの予定」
        let soonLimit = now.addingTimeInterval(24 * 60 * 60)
        let upcoming = upcomingAll.filter { $0.dueDate <= soonLimit }
        let later = upcomingAll.filter { $0.dueDate > soonLimit }
        if overdue.isEmpty && upcomingAll.isEmpty && open.isEmpty {
            ContentUnavailableView {
                Label("やりかけはありません", systemImage: "checkmark.circle")
            } description: {
                Text("やろうと思ったら、右上の＋で「点滴確認」のように名前だけ登録。終わるまで\(store.state.settings.nudgeIntervalMinutes)分おきに知らせます")
            }
        } else {
            List {
                if !overdue.isEmpty {
                    Section {
                        ForEach(overdue) { task in
                            row(task, now: now)
                        }
                    } header: {
                        Text("未完了（時間を過ぎています）")
                            .foregroundStyle(Theme.overdue)
                    }
                }
                if !open.isEmpty {
                    Section {
                        ForEach(open) { task in row(task, now: now) }
                    } header: {
                        Text("やりかけ")
                    } footer: {
                        Text("時間を決めずに登録したもの。終わるまで\(store.state.settings.nudgeIntervalMinutes)分おきに知らせます")
                    }
                }
                if !upcoming.isEmpty {
                    Section("進行中") {
                        ForEach(upcoming) { task in row(task, now: now) }
                    }
                }
                if !later.isEmpty {
                    Section("これからの予定") {
                        ForEach(later) { task in row(task, now: now) }
                    }
                }
                Section {
                    EmptyView()
                } footer: {
                    if let max = store.limits.maxActiveTasks {
                        Text("無料版は同時に\(max)件まで（いま\(overdue.count + open.count + upcomingAll.count)件）")
                    }
                }
            }
        }
    }

    private func row(_ task: TaskItem, now: Date) -> some View {
        PhoneTaskRow(task: task, now: now) {
            store.complete(task.id)
        }
        .contentShape(Rectangle())
        .onTapGesture { focused = FocusedTask(id: task.id) }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button {
                store.complete(task.id)
            } label: {
                Label("完了", systemImage: "checkmark")
            }
            .tint(Theme.swipePrimary)
            Button {
                store.snooze(task.id)
            } label: {
                Label("あとで", systemImage: "bell")
            }
            .tint(Theme.swipeSecondary)
        }
        .swipeActions(edge: .leading) {
            Button(role: .destructive) {
                store.cancel(task.id)
            } label: {
                Label("取り消し", systemImage: "xmark")
            }
        }
    }
}

struct PhoneTaskRow: View {
    let task: TaskItem
    let now: Date
    let onComplete: () -> Void

    var body: some View {
        let overdue = task.isOverdue(at: now)
        HStack(spacing: 12) {
            // ワンタップ完了
            Button(action: onComplete) {
                Image(systemName: "circle")
                    .font(.title2)
                    .foregroundStyle(overdue ? Theme.overdue : Color.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("\(task.title)を完了")

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(.headline)
                Text(task.isOpenEnded
                     ? "\(DurationFormatter.clock(task.createdAt)) から" + (task.note.map { "・\($0)" } ?? "")
                     : overdue
                     ? "\(DurationFormatter.clock(task.dueDate)) を過ぎています"
                     : "\(DurationFormatter.clock(task.dueDate)) まで")
                    .font(.caption)
                    .foregroundStyle(overdue ? Theme.overdue : Color.secondary)
            }
            Spacer()
            if task.isOpenEnded {
                Text("やりかけ")
                    .font(.subheadline.bold())
                    .foregroundStyle(.tint)
            } else if overdue {
                Text("未完了")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.overdue)
            } else if task.dueDate.timeIntervalSince(now) > 24 * 60 * 60 {
                // 1 日より先は残り時間ではなく日付で
                Text(DurationFormatter.dayClock(task.dueDate))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            } else {
                Text(task.dueDate, style: .timer)
                    .font(.title3.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.tint)
                    .multilineTextAlignment(.trailing)
            }
        }
    }
}

/// 通知をタップしたとき・行をタップしたときの画面
struct PhoneTaskDetailView: View {
    let taskID: UUID
    @EnvironmentObject private var store: TaskStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            if let task = store.task(id: taskID) {
                Text(task.title)
                    .font(.title2.bold())
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    if !task.isActive {
                        Text(task.status == .completed ? "完了済み" : "取り消し済み")
                            .foregroundStyle(.secondary)
                    } else if task.isOpenEnded {
                        Text("やりかけ（終わるまで\(store.state.settings.nudgeIntervalMinutes)分おきに知らせます）")
                            .font(.headline)
                            .foregroundStyle(.tint)
                    } else if task.isOverdue(at: context.date) {
                        Text("まだ完了していません")
                            .font(.headline)
                            .foregroundStyle(Theme.overdue)
                    } else {
                        Text(task.dueDate, style: .timer)
                            .font(.largeTitle.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.tint)
                    }
                }
                if task.isActive {
                    Button {
                        store.complete(taskID)
                        dismiss()
                    } label: {
                        Label("完了", systemImage: "checkmark")
                            .font(.headline)
                            .foregroundStyle(store.state.settings.themeColor.onColor)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button {
                        store.snooze(taskID)
                        dismiss()
                    } label: {
                        Text("あとで通知（\(store.state.settings.snoozeMinutes)分後に再通知）")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    TextField("どこまでやったか（例：ルートまで確認済み）", text: Binding(
                        get: { task.note ?? "" },
                        set: { store.setNote(taskID, $0) }
                    ))
                    .textFieldStyle(.roundedBorder)

                    DatePicker(
                        task.isOpenEnded ? "時刻を決める" : "時刻を変える",
                        selection: Binding(
                            get: { task.dueDate },
                            set: { try? store.changeDueDate(taskID, to: $0) }
                        ),
                        in: Date()...,
                        displayedComponents: [.date, .hourAndMinute]
                    )

                    Toggle("カレンダーに書き出す", isOn: Binding(
                        get: {
                            task.calendarExport ?? CalendarSyncEngine.shouldExport(
                                task, mode: store.state.settings.calendarExportMode, now: Date(), calendar: .current)
                        },
                        set: { store.setCalendarExport(taskID, $0) }
                    ))
                    .disabled(task.importedFromCalendar == true)
                    if task.importedFromCalendar == true {
                        Text("カレンダーから取り込んだタスクです")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("タスクが見つかりません")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
        .padding(.top, 28)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// 直前の操作を取り消すバー（10 秒だけ出る）
struct PhoneUndoBar: View {
    let message: String
    let action: () -> Void

    var body: some View {
        HStack {
            Text(message)
                .font(.subheadline)
            Spacer()
            Button("取り消す", action: action)
                .font(.subheadline.bold())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
}

/// 一時停止中の表示：再開の時刻・残り時間・未完了の件数・今すぐ再開
struct PhonePauseBanner: View {
    @EnvironmentObject private var store: TaskStore
    let until: Date
    let activeCount: Int

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "bell.slash.fill")
                .foregroundStyle(Theme.caution)
            VStack(alignment: .leading, spacing: 2) {
                Text("通知を一時停止中")
                    .font(.subheadline.bold())
                Text("\(DurationFormatter.clock(until)) に再開（あと \(Text(until, style: .timer))）・未完了 \(activeCount)件")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("今すぐ再開") { store.resumeNotifications() }
                .font(.caption.bold())
                .buttonStyle(.bordered)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
    }
}

/// 一時停止の選択肢
enum PhonePauseOption {
    static let presets = [15, 30, 60, 120]

    static func label(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes)分" }
        if minutes % 60 == 0 { return "\(minutes / 60)時間" }
        return "\(minutes / 60)時間\(minutes % 60)分"
    }
}

/// 一時停止の時間を選ぶ（最長 12 時間。無期限にはできない）
struct PhoneCustomPauseView: View {
    @EnvironmentObject private var store: TaskStore
    @Environment(\.dismiss) private var dismiss
    @State private var hours = 0
    @State private var minutes = 45

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 0) {
                        Picker("時間", selection: $hours) {
                            ForEach(0...12, id: \.self) { Text("\($0)時間").tag($0) }
                        }
                        .pickerStyle(.wheel)
                        Picker("分", selection: $minutes) {
                            ForEach(Array(stride(from: 0, to: 60, by: 5)), id: \.self) { Text("\($0)分").tag($0) }
                        }
                        .pickerStyle(.wheel)
                    }
                    .frame(height: 140)
                } footer: {
                    Text("止めている間もタイマーは進み、期限切れも記録します。最長12時間です。")
                }
            }
            .navigationTitle("通知を一時停止")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("やめる") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("止める") {
                        store.pauseNotifications(minutes: max(5, hours * 60 + minutes))
                        dismiss()
                    }
                }
            }
        }
    }
}
