import SwiftUI

/// タスクの詳細：完了 / あとで通知（［完了］を上に置く）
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
                        } else if task.isOpenEnded {
                            Text("やりかけ")
                                .font(.headline)
                                .foregroundStyle(.tint)
                        } else if task.isOverdue(at: context.date) {
                            Text("時間切れ・まだ終わっていません")
                                .font(.headline)
                                .foregroundStyle(Theme.overdue)
                                .multilineTextAlignment(.center)
                        } else {
                            Text(task.dueDate, style: .timer)
                                .font(.title2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.tint)
                            Text("\(DurationFormatter.clock(task.dueDate)) まで")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        // いちばん大事な［完了］は、下へ動かさなくても押せる場所に置く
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

                        if task.isActive && task.isOpenEnded {
                            // どこまでやったかを話して残す
                            TextField("どこまでやったか", text: Binding(
                                get: { task.note ?? "" },
                                set: { store.setNote(taskID, $0) }
                            ))
                            Text("終わるまで\(store.state.settings.nudgeIntervalMinutes)分おきに知らせます")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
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
