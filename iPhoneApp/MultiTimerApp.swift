import SwiftUI

@main
struct MultiTimerApp: App {
    @StateObject private var store = AppEnvironment.shared.store
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            PhoneRootView()
                .environmentObject(store)
                .tint(store.state.settings.themeColor.color)
                .environment(\.locale, Locale(identifier: "ja_JP"))
                .preferredColorScheme(store.state.settings.appearance.colorScheme)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        store.refresh()
                        CalendarService.shared.autoSyncIfEnabled()
                    }
                    syncLiveActivity()
                }
                .onChange(of: store.state) { _, _ in
                    syncLiveActivity()
                }
                .onOpenURL { url in
                    store.route = AppRoute(url: url)
                }
                .task {
                    if !ScreenshotMode.isActive && !AppEnvironment.isRunningTests {
                        CalendarService.shared.startAutoSync(store: store)
                    }
                    syncLiveActivity()
                }
        }
    }

    /// ロック画面・ダイナミックアイランドの「やりかけ」表示を合わせる
    private func syncLiveActivity() {
        guard !AppEnvironment.isRunningTests else { return }
        LiveActivityController.shared.sync(state: store.state, canStart: scenePhase == .active)
    }
}

struct PhoneRootView: View {
    @EnvironmentObject private var store: TaskStore
    @State private var tab = PhoneRootView.initialTab

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $tab) {
                PhoneTasksView()
                    .tabItem { Label("タスク", systemImage: "checklist") }
                    .tag(0)
                PhoneCalendarView()
                    .tabItem { Label("予定", systemImage: "calendar") }
                    .tag(1)
                PhoneFavoritesView()
                    .tabItem { Label("お気に入り", systemImage: "star") }
                    .tag(2)
                PhoneHistoryView()
                    .tabItem { Label("履歴", systemImage: "clock.arrow.circlepath") }
                    .tag(3)
                PhoneSettingsView()
                    .tabItem { Label("設定", systemImage: "gearshape") }
                    .tag(4)
            }
            if store.limits.showsPhoneAds {
                AdBannerPlaceholder()
            }
        }
        .onChange(of: store.route) { _, route in
            // 通知・ショートカットから開いたとき
            switch route {
            case .voice, .active, .today, .review:
                tab = 0
                if route != .voice && route != .review { store.route = nil }
            case .templates:
                tab = 2
                store.route = nil
            case nil:
                break
            }
        }
    }
}

extension PhoneRootView {
    /// 画面写真用の起動オプションで最初に開くタブ。ふだんは「タスク」
    static var initialTab: Int {
        switch ScreenshotMode.screen {
        case "calendar", "scheduleAdd": return 1
        case "favorites": return 2
        case "history": return 3
        case "settings": return 4
        default: return 0
        }
    }
}

/// 無料版の iPhone にだけ出す広告枠。広告 SDK は未導入のため、いまは場所だけ確保している。
struct AdBannerPlaceholder: View {
    var body: some View {
        Text("広告枠（無料版のみ・準備中）")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Color(.secondarySystemBackground))
            .accessibilityLabel("広告")
    }
}
