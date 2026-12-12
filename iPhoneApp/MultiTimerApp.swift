import SwiftUI

@main
struct MultiTimerApp: App {
    @StateObject private var store = AppEnvironment.shared.store
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            PhoneRootView()
                .environmentObject(store)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { store.refresh() }
                }
        }
    }
}

struct PhoneRootView: View {
    @EnvironmentObject private var store: TaskStore

    var body: some View {
        VStack(spacing: 0) {
            TabView {
                PhoneTasksView()
                    .tabItem { Label("タスク", systemImage: "checklist") }
                PhoneFavoritesView()
                    .tabItem { Label("お気に入り", systemImage: "star") }
                PhoneHistoryView()
                    .tabItem { Label("履歴", systemImage: "clock.arrow.circlepath") }
                PhoneSettingsView()
                    .tabItem { Label("設定", systemImage: "gearshape") }
            }
            if store.limits.showsPhoneAds {
                AdBannerPlaceholder()
            }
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
