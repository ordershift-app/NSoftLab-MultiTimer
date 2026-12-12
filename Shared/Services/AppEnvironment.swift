import Foundation
import UserNotifications

/// アプリ起動時に 1 度だけ作る部品のまとめ。iPhone・Watch 共通。
@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let store: TaskStore
    let scheduler: NotificationScheduler
    private let responder: NotificationResponder
    private let sync: WatchSyncService

    private init() {
        let scheduler = NotificationScheduler()
        let sync = WatchSyncService()
        let store: TaskStore
        if ScreenshotMode.isActive {
            // 画面写真用：見本データだけで動かし、保存・通知・同期はしない
            store = TaskStore(storage: ScreenshotMode.Storage(state: ScreenshotMode.demoState()))
        } else {
            store = TaskStore(storage: FileStateStorage.shared(), notifier: scheduler, sync: sync)
        }
        let responder = NotificationResponder()
        responder.store = store
        UNUserNotificationCenter.current().delegate = responder

        self.scheduler = scheduler
        self.sync = sync
        self.store = store
        self.responder = responder

        if !Self.isRunningTests && !ScreenshotMode.isActive {
            scheduler.requestAuthorization()
            store.refresh()
        }
    }

    static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
}
