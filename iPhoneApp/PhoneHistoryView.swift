import SwiftUI

/// 履歴：完了・取り消しを日付ごとに。
struct PhoneHistoryView: View {
    @EnvironmentObject private var store: TaskStore

    private struct DayGroup: Identifiable {
        let day: Date
        let tasks: [TaskItem]
        var id: Date { day }
    }

    private var groups: [DayGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: store.historyTasks) {
            calendar.startOfDay(for: $0.completedAt ?? $0.updatedAt)
        }
        return grouped.keys.sorted(by: >).map {
            DayGroup(day: $0, tasks: grouped[$0] ?? [])
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if groups.isEmpty {
                    ContentUnavailableView {
                        Label("履歴はまだありません", systemImage: "clock")
                    } description: {
                        Text("登録して完了したものが、ここに残ります")
                    }
                } else {
                    List {
                        Text("登録したものだけが並びます。その日にしたことすべてではありません。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .listRowBackground(Color.clear)
                        ForEach(groups) { group in
                            Section(group.day.formatted(.dateTime.month().day().weekday())) {
                                ForEach(group.tasks) { task in
                                    HistoryRow(task: task)
                                }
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
            Image(systemName: task.status == .completed ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(task.status == .completed ? AnyShapeStyle(TintShapeStyle()) : AnyShapeStyle(HierarchicalShapeStyle.secondary))
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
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
