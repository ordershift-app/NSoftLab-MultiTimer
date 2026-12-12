import SwiftUI

enum WatchRoute: Hashable {
    case task(UUID)
    case voice
    case favorites
    case templates
    case pause
    case review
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
                case .templates: WatchTemplatesView()
                case .pause: WatchPauseView()
                case .review: WatchReviewView()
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
            case "templates":
                path = [.templates]
            case "review":
                path = [.review]
            default:
                break
            }
        }
        .onChange(of: store.focusedTaskID) { _, id in
            guard let id else { return }
            path = [.task(id)]
            store.focusedTaskID = nil
        }
        .onChange(of: store.route) { _, route in
            guard let route else { return }
            open(route)
        }
        .onAppear {
            if let route = store.route { open(route) }
        }
    }

    /// 文字盤・通知から開いたとき
    private func open(_ route: AppRoute) {
        switch route {
        case .voice: path = [.voice]
        case .active, .today: path = []
        case .templates: path = [.templates]
        case .review: path = [.review]
        }
        store.route = nil
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let tasks = store.activeTasks
        List {
            if store.isPaused(at: now), let until = store.state.pauseUntil {
                Section {
                    WatchPauseBanner(until: until, activeCount: tasks.count)
                }
            }
            if tasks.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.circle")
                        .font(.title)
                        .foregroundStyle(.tint)
                    Text("未完了なし")
                        .font(.headline)
                    Text("やろうと思ったら、上のマイクで「点滴確認」と言うだけ。終わるまで\(store.state.settings.nudgeIntervalMinutes)分おきに知らせます")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            } else {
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

            Section {
                NavigationLink(value: WatchRoute.review) {
                    Label("申し送り前の確認", systemImage: "list.clipboard")
                }
                NavigationLink(value: WatchRoute.templates) {
                    Label("テンプレート", systemImage: "square.stack")
                }
                if !store.isPaused(at: now) {
                    NavigationLink(value: WatchRoute.pause) {
                        Label("通知を一時停止", systemImage: "bell.slash")
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let undo = store.currentUndo(at: now) {
                UndoBar(message: undo.message) { store.undo() }
            }
        }
    }
}

/// 直前の操作を取り消すバー（10 秒だけ出る）
struct UndoBar: View {
    let message: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text(message)
                .font(.caption2)
                .lineLimit(1)
            Spacer(minLength: 2)
            Button("取り消す", action: action)
                .font(.caption2.bold())
                .buttonStyle(.borderedProminent)
                .foregroundStyle(.black)
                .fixedSize()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.thinMaterial, in: Capsule())
    }
}

/// 一時停止中の表示：再開の時刻・残り時間・未完了の件数・今すぐ再開
struct WatchPauseBanner: View {
    @EnvironmentObject private var store: TaskStore
    let until: Date
    let activeCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("通知を一時停止中", systemImage: "bell.slash.fill")
                .font(.headline)
                .foregroundStyle(Theme.caution)
            Text("\(DurationFormatter.clock(until)) に再開（あと \(Text(until, style: .timer))）")
                .font(.caption2)
            Text("未完了 \(activeCount)件")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Button("今すぐ再開") { store.resumeNotifications() }
                .font(.caption.bold())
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
                if task.isOpenEnded {
                    Text(task.note ?? "やりかけ")
                        .font(.caption2)
                        .foregroundStyle(.tint)
                        .lineLimit(1)
                } else if overdue {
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
            if task.isOpenEnded {
                Image(systemName: "hand.point.up.left.fill")
                    .foregroundStyle(.tint)
                    .font(.title3)
            } else if overdue {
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
