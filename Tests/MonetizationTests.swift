import XCTest
@testable import MultiTimer

/// 広告を出す場所・有料版の契約・契約が切れたときの扱い
@MainActor
final class MonetizationTests: XCTestCase {
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    func testBannerOnlyOnTasksHistorySettingsForFreePlan() {
        let free = PlanLimits(isPro: false)
        XCTAssertTrue(AdPolicy.showsBanner(on: .tasks, limits: free))
        XCTAssertTrue(AdPolicy.showsBanner(on: .history, limits: free))
        XCTAssertTrue(AdPolicy.showsBanner(on: .settings, limits: free))
        XCTAssertFalse(AdPolicy.showsBanner(on: .calendar, limits: free))
        XCTAssertFalse(AdPolicy.showsBanner(on: .favorites, limits: free))
    }

    func testNoAdsForProPlan() {
        let pro = PlanLimits(isPro: true)
        for tab in PhoneTab.allCases {
            XCTAssertFalse(AdPolicy.showsBanner(on: tab, limits: pro), "\(tab)")
        }
    }

    func testEntitlementActiveOnlyWhenNotExpiredOrRevoked() {
        typealias E = ProSubscription.Entitlement
        XCTAssertFalse(ProSubscription.isActive([], now: clock))
        XCTAssertTrue(ProSubscription.isActive([E(productID: ProSubscription.yearlyID, expirationDate: clock.addingTimeInterval(60))], now: clock))
        XCTAssertFalse(ProSubscription.isActive([E(productID: ProSubscription.monthlyID, expirationDate: clock.addingTimeInterval(-1))], now: clock), "期限切れ")
        XCTAssertFalse(ProSubscription.isActive([E(productID: ProSubscription.monthlyID, expirationDate: clock.addingTimeInterval(60), revocationDate: clock)], now: clock), "返金・取り消し")
        XCTAssertFalse(ProSubscription.isActive([E(productID: "other.product", expirationDate: nil)], now: clock), "ほかの商品")
    }

    func testEndingProKeepsEverythingAndOnlyBlocksNewOnes() throws {
        var state = AppState()
        state.isPro = true
        let store = TaskStore(storage: MemoryStorage(state), now: { [unowned self] in self.clock })
        for i in 0..<5 { try store.addTask(title: "タスク\(i)", dueDate: clock.addingTimeInterval(Double(i + 1) * 600)) }
        let item = TemplateItem(title: "検温", timing: .after(600))
        for i in 0..<4 { try store.addTemplate(name: "T\(i)", items: [item]) }

        store.setPro(false)
        XCTAssertEqual(store.activeTasks.count, 5, "登録済みのタスクは消さない")
        XCTAssertEqual(store.state.templates.count, 4, "テンプレートも消さない")
        XCTAssertThrowsError(try store.addTask(title: "6件目", dueDate: clock.addingTimeInterval(60)), "新しい登録だけ止める")
        XCTAssertThrowsError(try store.addTemplate(name: "T4", items: [item]))
        XCTAssertTrue(store.limits.showsPhoneAds, "無料版に戻ったら広告を出す")
    }

    func testSetProSameValueDoesNothing() {
        let notifier = RecordingNotifier()
        let store = TaskStore(storage: MemoryStorage(), notifier: notifier, now: { [unowned self] in self.clock })
        let before = store.state.isProUpdatedAt
        store.setPro(false)
        XCTAssertEqual(store.state.isProUpdatedAt, before, "起動のたびに確かめても、変わらなければ同期しない")
    }

    func testPlanLimitErrorsOfferUpgrade() {
        XCTAssertTrue(TaskError.activeTaskLimit(3).isPlanLimit)
        XCTAssertTrue(TaskError.templateLimit(3).isPlanLimit)
        XCTAssertTrue(TaskError.templateOverLimit(needed: 5, available: 1, max: 3).isPlanLimit)
        XCTAssertFalse(TaskError.pastDate.isPlanLimit, "時刻の誤りなどで課金を案内しない")
        XCTAssertFalse(TaskError.nothingRecognized.isPlanLimit)
    }

    func testFailedAddKeepsNothingHalfRegistered() throws {
        let store = TaskStore(storage: MemoryStorage(), now: { [unowned self] in self.clock })
        for i in 0..<3 { try store.addTask(title: "T\(i)", dueDate: clock.addingTimeInterval(600)) }
        XCTAssertThrowsError(try store.addTasks([
            (title: "A", dueDate: clock.addingTimeInterval(60)),
            (title: "B", dueDate: clock.addingTimeInterval(120)),
        ]))
        XCTAssertEqual(store.activeTasks.count, 3, "上限で止まったら 1 件も入れない（入力は画面に残る）")
        store.setPro(true)
        XCTAssertNoThrow(try store.addTasks([(title: "A", dueDate: clock.addingTimeInterval(60))]), "購入後はそのまま登録できる")
    }
}
