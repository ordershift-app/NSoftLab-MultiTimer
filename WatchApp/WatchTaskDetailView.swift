import SwiftUI

/// 未完了通知画面：完了 / あとで通知
struct WatchTaskDetailView: View {
    let taskID: UUID
    @EnvironmentObject private var store: TaskStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let task = store.task(id: taskID) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                ScrollView {
                    VStack(spacing: 10) {
                        Text(task.title)
                            .font(.title3.bold())
                            .multilineTextAlignment(.center)

                        if !task.isActive {
                            Label(task.status == .completed ? "完了済み" : "取り消し済み",
                                  systemImage: "checkmark.circle")
                                .foregroundStyle(.secondary)
                        } else if task.isOverdue(at: context.date) {
                            Text("まだ完了していません")
                                .foregroundStyle(Theme.overdue)
                        } else {
                            Text(task.dueDate, style: .timer)
                                .font(.title2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(Theme.accent)
                            Text("\(DurationFormatter.clock(task.dueDate)) まで")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        if task.isActive {
                            Button {
                                store.complete(taskID)
                                dismiss()
                            } label: {
                                Label("完了", systemImage: "checkmark")
                                    .font(.headline)
                                    .foregroundStyle(.black)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.accent)

                            Button {
                                store.snooze(taskID)
                                dismiss()
                            } label: {
                                VStack(spacing: 2) {
                                    Text("あとで通知")
                                    Text("\(store.state.settings.snoozeMinutes)分後に再通知")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            }
        } else {
            Text("タスクが見つかりません")
                .foregroundStyle(.secondary)
        }
    }
}
