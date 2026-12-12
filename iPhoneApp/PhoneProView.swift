import StoreKit
import SwiftUI

/// 有料版の案内と購入
struct PhoneProView: View {
    @EnvironmentObject private var store: TaskStore
    @ObservedObject private var purchases = PurchaseService.shared
    @State private var manage = false

    var body: some View {
        List {
            Section {
                Label("同時に登録できるタスク：無制限（無料版は3件）", systemImage: "checklist")
                Label("テンプレート：無制限（無料版は3種類）", systemImage: "square.stack")
                Label("振り返り（遅れやすいタスク・中断の多い時間帯）", systemImage: "chart.bar")
                Label("履歴：すべて見られる（無料版は7日間）", systemImage: "clock.arrow.circlepath")
                Label("広告なし", systemImage: "nosign")
            } header: {
                Text("有料版でできること")
            } footer: {
                Text("やりかけの知らせ、申し送り前の確認、Apple Watch、ロック画面の表示は無料版でも使えます。")
            }

            if store.state.isPro {
                Section {
                    Label("有料版を利用中です", systemImage: "checkmark.seal")
                    Button("契約の確認・解約") { manage = true }
                }
            } else {
                Section {
                    if purchases.products.isEmpty {
                        if purchases.isLoading {
                            ProgressView()
                        } else {
                            Text("いまは購入できません。通信の状態を確かめてください。（月額\(ProSubscription.plannedMonthlyPrice)・年額\(ProSubscription.plannedYearlyPrice)の予定）")
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(purchases.products, id: \.id) { product in
                        Button {
                            Task { await purchases.purchase(product) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(product.displayName)
                                    if let note = periodNote(product) {
                                        Text(note).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Text(product.displayPrice).bold()
                            }
                        }
                        .disabled(purchases.isPurchasing)
                    }
                } header: {
                    Text("プランを選ぶ")
                } footer: {
                    Text("お支払いは購入の確認時に Apple アカウントに請求されます。期間が終わる24時間前までに解約しない限り、自動で更新されます。解約は iPhone の設定 → Apple アカウント → サブスクリプションからいつでもできます。解約しても、登録したタスク・テンプレート・履歴は消えません。")
                }
            }

            Section {
                Button("購入を復元") { Task { await purchases.restore() } }
                if let url = AppLinks.privacyPolicy {
                    Link("プライバシーポリシー", destination: url)
                }
                Link("利用規約", destination: AppLinks.terms)
            }
        }
        .themedListBackground()
        .navigationTitle("有料版")
        .task { await purchases.loadProducts() }
        .manageSubscriptionsSheet(isPresented: $manage)
        .alert("お知らせ", isPresented: Binding(
            get: { purchases.message != nil },
            set: { if !$0 { purchases.message = nil } }
        )) {
            Button("OK") { purchases.message = nil }
        } message: {
            Text(purchases.message ?? "")
        }
    }

    private func periodNote(_ product: Product) -> String? {
        guard let period = product.subscription?.subscriptionPeriod else { return nil }
        switch period.unit {
        case .year: return "1年ごとに更新・月あたり約\(Int((NSDecimalNumber(decimal: product.price).doubleValue / 12).rounded()))円"
        case .month: return "1か月ごとに更新"
        default: return nil
        }
    }
}

/// 外部のページ
enum AppLinks {
    /// プライバシーポリシー（Info.plist の MTPrivacyPolicyURL。NsoftLab のホームページに置く）
    static var privacyPolicy: URL? {
        guard let text = Bundle.main.object(forInfoDictionaryKey: "MTPrivacyPolicyURL") as? String,
              !text.isEmpty else { return nil }
        return URL(string: text)
    }
    /// 利用規約（Apple 標準の使用許諾契約）
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}
