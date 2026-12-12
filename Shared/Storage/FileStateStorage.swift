import Foundation

protocol StateStorage {
    func load() -> AppState?
    func save(_ state: AppState)
}

/// アプリグループ内の JSON ファイルに保存する。
/// Watch アプリと文字盤ウィジェットが同じファイルを読むため、アプリグループを使う。
struct FileStateStorage: StateStorage {
    static let appGroupID = "group.com.nsoftlab.multitimer"

    let url: URL

    static func shared() -> FileStateStorage {
        let fm = FileManager.default
        // 署名なしのビルド（CI・シミュレーター）ではアプリグループが使えないので、アプリ内の保存場所に切り替える
        let base = fm.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
            ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        return FileStateStorage(url: base.appendingPathComponent("state.json"))
    }

    func load() -> AppState? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(AppState.self, from: data)
    }

    func save(_ state: AppState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: url, options: [.atomic])
    }
}
