import SwiftUI

@main
struct MultiTimerWatchApp: App {
    @StateObject private var store = AppEnvironment.shared.store
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            WatchHomeView()
                .environmentObject(store)
                .tint(store.state.settings.themeColor.color)
                .environment(\.locale, Locale(identifier: "ja_JP"))
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { store.refresh() }
                }
                .onOpenURL { url in
                    // 文字盤のコンプリケーションから
                    store.route = AppRoute(url: url)
                }
        }
    }
}
