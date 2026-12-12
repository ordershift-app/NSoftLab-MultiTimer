import StoreKit
import SwiftUI

/// 有料版のサブスクリプション（StoreKit 2）。
/// 契約の状態は iPhone で確かめ、Apple Watch には同期で伝える。
/// 契約が切れても、登録済みのタスク・通知・テンプレート・履歴は消さない（TaskStore.setPro）。
@MainActor
final class PurchaseService: ObservableObject {
    static let shared = PurchaseService()

    @Published private(set) var products: [Product] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isPurchasing = false
    @Published var message: String?

    private weak var store: TaskStore?
    private var updates: Task<Void, Never>?

    #if DEBUG
    /// 開発用：契約がなくても有料版として動かす
    static var debugForcePro: Bool {
        get { UserDefaults.standard.bool(forKey: "debugForcePro") }
        set { UserDefaults.standard.set(newValue, forKey: "debugForcePro") }
    }
    #endif

    func start(store: TaskStore) {
        guard self.store == nil else { return }
        self.store = store
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                }
                await self?.refreshEntitlement()
            }
        }
        Task {
            await refreshEntitlement()
            await loadProducts()
        }
    }

    func loadProducts() async {
        guard products.isEmpty, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let loaded = try await Product.products(for: ProSubscription.productIDs)
            products = loaded.sorted { $0.price < $1.price }
        } catch {
            products = []
        }
    }

    /// App Store の契約を確かめて、有料版かどうかを反映する
    func refreshEntitlement() async {
        var entitlements: [ProSubscription.Entitlement] = []
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            entitlements.append(.init(
                productID: transaction.productID,
                expirationDate: transaction.expirationDate,
                revocationDate: transaction.revocationDate
            ))
        }
        var isPro = ProSubscription.isActive(entitlements, now: Date())
        #if DEBUG
        isPro = isPro || Self.debugForcePro
        #endif
        store?.setPro(isPro)
    }

    func purchase(_ product: Product) async {
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                    message = "\(Brand.proName) になりました。ありがとうございます。"
                } else {
                    message = "購入を確かめられませんでした。時間をおいて「購入を復元」をお試しください。"
                }
                await refreshEntitlement()
            case .pending:
                message = "購入の承認待ちです。承認されると自動で有料版になります。"
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = "購入できませんでした。通信の状態を確かめて、もう一度お試しください。"
        }
    }

    func restore() async {
        do {
            try await AppStore.sync()
            await refreshEntitlement()
            message = store?.state.isPro == true ? "購入を復元しました。" : "復元できる購入は見つかりませんでした。"
        } catch {
            message = "復元できませんでした。通信の状態を確かめて、もう一度お試しください。"
        }
    }
}
