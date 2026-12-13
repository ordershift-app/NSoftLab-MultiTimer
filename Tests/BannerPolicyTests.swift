import XCTest
@testable import MultiTimer

/// 完全無料：画面下は自社の案内だけ。古い保存データ（有料版の印つき）もそのまま読める
@MainActor
final class BannerPolicyTests: XCTestCase {
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    func testHouseBannerOnlyOnTasksHistorySettings() {
        XCTAssertTrue(BannerPolicy.showsBanner(on: .tasks))
        XCTAssertTrue(BannerPolicy.showsBanner(on: .history))
        XCTAssertTrue(BannerPolicy.showsBanner(on: .settings))
        XCTAssertFalse(BannerPolicy.showsBanner(on: .calendar), "予定の画面には出さない")
        XCTAssertFalse(BannerPolicy.showsBanner(on: .favorites), "お気に入りの画面には出さない")
    }

    func testOrderShiftLinkIsOurOwnSite() {
        XCTAssertEqual(AppLinks.orderShift.host, "ordershift.nsoftlab.jp")
    }

    func testOldStateWithProFlagStillDecodes() throws {
        let data = Data(#"{"tasks":[],"isPro":true,"isProUpdatedAt":0}"#.utf8)
        XCTAssertNoThrow(try JSONDecoder().decode(AppState.self, from: data))
    }

    func testFailedAddKeepsNothingHalfRegistered() throws {
        let store = TaskStore(storage: MemoryStorage(), now: { [unowned self] in self.clock })
        XCTAssertThrowsError(try store.addTasks([
            (title: "A", dueDate: clock.addingTimeInterval(60)),
            (title: "B", dueDate: clock.addingTimeInterval(-60)),
        ]))
        XCTAssertTrue(store.activeTasks.isEmpty, "1 件でも過ぎた時刻があれば 1 件も入れない")
    }
}
