import SwiftUI

/// 履歴：完了・取り消しを日付ごとに。無料版は直近 7 日間。
struct PhoneHistoryView: View {
    @EnvironmentObject private var store: TaskStore

    private struct DayGroup: Identifiable {
        let day: Date
        let tasks: [TaskItem]
        var notes: [ShiftNote] = []
        var id: Date { day }
    }

    private var groups: [DayGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: store.historyTasks) {
            calendar.startOfDay(for: $0.completedAt ?? $0.updatedAt)
        }
        let notes = Dictionary(grouping: store.historyNotes) {
            calendar.startOfDay(for: $0.createdAt)
        }
        return Set(grouped.keys).union(notes.keys).sorted(by: >).map {
            DayGroup(day: $0, tasks: grouped[$0] ?? [], notes: (notes[$0] ?? []).sorted { $0.createdAt < $1.createdAt })
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if groups.isEmpty {
                    ContentUnavailableView {
                        Label("履歴はまだありません", systemImage: "clock")
                    } description: {
                        Text("完了したタスクがここに残ります")
                    }
                } else {
                    List {
                        ForEach(groups) { group in
                            Section(group.day.formatted(.dateTime.month().day().weekday())) {
                                ForEach(group.notes) { note in
                                    Label {
                                        Text(note.text)
                                    } icon: {
                                        Text(DurationFormatter.clock(note.createdAt))
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    .labelStyle(NoteLabelStyle())
                                }
                                ForEach(group.tasks) { task in
                                    HistoryRow(task: task)
                                }
                            }
                        }
                        if let days = store.limits.historyRetentionDays {
                            Section {
                                EmptyView()
                            } footer: {
                                Text("無料版は直近\(days)日間の履歴を表示します。それより前の記録も\(PlanLimits.freeStorageRetentionDays)日間は端末に残り、有料版にするとまた見られます。")
                            }
                        }
                    }
                }
            }
            .themedListBackground()
            .navigationTitle("履歴")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        PhoneInsightsView()
                    } label: {
                        Label("振り返り", systemImage: "chart.bar")
                    }
                }
            }
        }
    }
}

private struct HistoryRow: View {
    let task: TaskItem

    var body: some View {
        HStack {
            Image(systemName: task.status == .completed ? "checkmark.circle.fill" : task.isHandedOver ? "arrowshape.turn.up.right.circle" : "xmark.circle")
                .foregroundStyle(task.status == .completed ? AnyShapeStyle(TintShapeStyle()) : AnyShapeStyle(HierarchicalShapeStyle.secondary))
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                if task.isHandedOver {
                    Text("申し送り")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if task.snoozeCount > 0 {
                    Text("あとで通知 \(task.snoozeCount)回")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let done = task.completedAt {
                Text(DurationFormatter.clock(done))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }
}

/// 時刻を左、メモを右に並べる
private struct NoteLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            configuration.icon
            Image(systemName: "square.and.pencil")
                .font(.caption)
                .foregroundStyle(.secondary)
            configuration.title
        }
    }
}
