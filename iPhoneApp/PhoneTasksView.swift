import SwiftUI

private struct FocusedTask: Identifiable {
    let id: UUID
}

/// 未完了タスク一覧：時間を過ぎたものを上に、進行中を予定時刻順に
struct PhoneTasksView: View {
    @EnvironmentObject private var store: TaskStore
    @State private var showAdd = false
    @State private var focused: FocusedTask?

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                list(now: context.date)
            }
            .themedListBackground()
            .navigationTitle("タスク")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAdd = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("タスクを登録")
                }
            }
            .sheet(isPresented: $showAdd) {
                PhoneAddTaskView()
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
                showAdd = true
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
    }

    @ViewBuilder
    private func list(now: Date) -> some View {
        let overdue = store.overdueTasks(at: now)
        let upcomingAll = store.upcomingTasks(at: now)
        // 24 時間以内は残り時間つきで「進行中」、それより先は日付つきで「これからの予定」
        let soonLimit = now.addingTimeInterval(24 * 60 * 60)
        let upcoming = upcomingAll.filter { $0.dueDate <= soonLimit }
        let later = upcomingAll.filter { $0.dueDate > soonLimit }
        if overdue.isEmpty && upcomingAll.isEmpty {
            ContentUnavailableView {
                Label("タスクはありません", systemImage: "checkmark.circle")
            } description: {
                Text("右上の＋か、お気に入りから登録できます")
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
                        Text("無料版は同時に\(max)件まで（いま\(overdue.count + upcomingAll.count)件）")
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
                Text(overdue
                     ? "\(DurationFormatter.clock(task.dueDate)) を過ぎています"
                     : "\(DurationFormatter.clock(task.dueDate)) まで")
                    .font(.caption)
                    .foregroundStyle(overdue ? Theme.overdue : Color.secondary)
            }
            Spacer()
            if overdue {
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
