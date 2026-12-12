import Foundation
import WatchConnectivity

protocol StateSyncing: AnyObject {
    var onReceive: ((AppState) -> Void)? { get set }
    func send(_ state: AppState)
}

/// iPhone と Apple Watch のあいだでデータを受け渡す。
/// 最新の状態を 1 つだけ送る方式（applicationContext）なので、届くのは常に最後に送った状態。
final class WatchSyncService: NSObject, StateSyncing, WCSessionDelegate {
    var onReceive: ((AppState) -> Void)?

    private let session: WCSession?
    private let lock = NSLock()
    private var pending: AppState?

    override init() {
        session = WCSession.isSupported() ? WCSession.default : nil
        super.init()
        session?.delegate = self
        session?.activate()
    }

    func send(_ state: AppState) {
        guard let session else { return }
        guard session.activationState == .activated else {
            lock.withLock { pending = state }
            return
        }
        #if os(iOS)
        guard session.isPaired, session.isWatchAppInstalled else { return }
        #endif
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? session.updateApplicationContext(["state": data])
    }

    private func handle(_ context: [String: Any]) {
        guard let data = context["state"] as? Data,
              let state = try? JSONDecoder().decode(AppState.self, from: data) else { return }
        onReceive?(state)
    }

    // MARK: - WCSessionDelegate

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard activationState == .activated else { return }
        if !session.receivedApplicationContext.isEmpty {
            handle(session.receivedApplicationContext)
        }
        let waiting: AppState? = lock.withLock {
            defer { pending = nil }
            return pending
        }
        if let waiting { send(waiting) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        handle(applicationContext)
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        // Watch を付け替えたときは新しい Watch に向けて再開する
        session.activate()
    }
    #endif
}
