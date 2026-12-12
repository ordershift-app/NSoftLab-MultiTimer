import SwiftUI

enum WatchRoute: Hashable {
    case task(UUID)
    case voice
    case favorites
}

/// ホーム画面：タスクの一覧と残り時間、未完了の件数
struct WatchHomeView: View {
    @EnvironmentObject private var store: TaskStore
    @State private var path: [WatchRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                content(now: context.date)
            }
            .navigationTitle("タスク")
            .navigationDestination(for: WatchRoute.self) { route in
                switch route {
                case .task(let id): WatchTaskDetailView(taskID: id)
                case .voice: WatchVoiceAddView()
                case .favorites: WatchFavoritesView()
                }
            }
            .toolbar {
                // 下に置くとタスクの行に重なるため、上の左右に置く
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink(value: WatchRoute.voice) {
                        Image(systemName: "mic.fill")
                            .foregroundStyle(.black)
                    }
                    .accessibilityLabel("音声で登録")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: WatchRoute.favorites) {
                        Image(systemName: "star.fill")
                            .foregroundStyle(.black)
                    }
                    .accessibilityLabel("お気に入り")
                }
            }
        }
        .task {
            // 画面写真用の起動オプション
            switch ScreenshotMode.screen {
            case "detail":
                if let id = store.activeTasks.first?.id { path = [.task(id)] }
            case "voice":
                path = [.voice]
            case "favorites":
                path = [.favorites]
            default:
                break
            }
        }
        .onChange(of: store.focusedTaskID) { _, id in
            guard let id else { return }
            path = [.task(id)]
            store.focusedTaskID = nil
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let tasks = store.activeTasks
        if tasks.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "checkmark.circle")
                    .font(.title)
                    .foregroundStyle(.tint)
                Text("タスクはありません")
                    .font(.headline)
                Text("下のマイクかお気に入りから登録できます")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        } else {
            List {
                Section {
                    ForEach(tasks) { task in
                        NavigationLink(value: WatchRoute.task(task.id)) {
                            WatchTaskRow(task: task, now: now)
                        }
                        .swipeActions(edge: .trailing) {
                            Button {
                                store.complete(task.id)
                            } label: {
                                Label("完了", systemImage: "checkmark")
                            }
                            .tint(Theme.swipePrimary)
                        }
                    }
                } footer: {
                    let overdue = store.overdueTasks(at: now).count
                    HStack {
                        Text("未完了")
                        Spacer()
                        Text("\(overdue) / \(tasks.count) 件")
                            .foregroundStyle(overdue > 0 ? Theme.overdue : Color.secondary)
                    }
                    .font(.footnote)
                }
            }
        }
    }
}

struct WatchTaskRow: View {
    let task: TaskItem
    let now: Date

    var body: some View {
        let overdue = task.isOverdue(at: now)
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(.headline)
                    .lineLimit(1)
                if overdue {
                    Text("未完了")
                        .font(.caption2)
                        .foregroundStyle(Theme.overdue)
                } else {
                    Text("\(DurationFormatter.clock(task.dueDate)) まで")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            if overdue {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(Theme.overdue)
                    .font(.title3)
            } else if task.dueDate.timeIntervalSince(now) > 24 * 60 * 60 {
                // 1 日より先は残り時間ではなく日付で
                Text(DurationFormatter.dayClock(task.dueDate))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            } else {
                Text(task.dueDate, style: .timer)
                    .font(.title3.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.tint)
                    .multilineTextAlignment(.trailing)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
