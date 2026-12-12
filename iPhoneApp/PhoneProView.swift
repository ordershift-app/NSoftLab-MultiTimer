import StoreKit
import SwiftUI

/// 有料版の案内と購入
struct PhoneProView: View {
    @EnvironmentObject private var store: TaskStore
    @ObservedObject private var purchases = PurchaseService.shared
    @State private var manage = false
    /// 無料体験を使えるか（商品 ID ごと）
    @State private var trialEligible: [String: Bool] = [:]

    var body: some View {
        List {
            Section {
                Label("同時に登録できるタスク：無制限（無料版は3件）", systemImage: "checklist")
                Label("テンプレート：無制限（無料版は3種類）", systemImage: "square.stack")
                Label("振り返り（遅れやすいタスク・中断の多い時間帯）", systemImage: "chart.bar")
                Label("履歴：すべて見られる（無料版は7日間）", systemImage: "clock.arrow.circlepath")
                Label("広告なし", systemImage: "nosign")
            } header: {
                Text("\(Brand.proName)（有料版）でできること")
            } footer: {
                Text("やりかけの知らせ、申し送り前の確認、Apple Watch、ロック画面の表示は無料版でも使えます。")
            }

            if store.state.isPro {
                Section {
                    Label("\(Brand.proName) を利用中です", systemImage: "checkmark.seal")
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
                                    if let trial = trialText(product) {
                                        Text(trial).font(.caption.bold()).foregroundStyle(.tint)
                                    }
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
                    Text((trialEligible.values.contains(true) ? "無料体験が終わると、そのまま自動で料金がかかります。終わる24時間前までに解約すれば料金はかかりません。" : "") + "お支払いは購入の確認時に Apple アカウントに請求されます。期間が終わる24時間前までに解約しない限り、自動で更新されます。解約は iPhone の設定 → Apple アカウント → サブスクリプションからいつでもできます。解約しても、登録したタスク・テンプレート・履歴は消えません。")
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
        .navigationTitle(Brand.proName)
        .task {
            await purchases.loadProducts()
            await checkTrials()
        }
        .onChange(of: purchases.products) { _, _ in
            Task { await checkTrials() }
        }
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

    /// 年額プランの無料体験（App Store Connect で「お試しオファー」を設定したときだけ出る）
    private func checkTrials() async {
        for product in purchases.products {
            guard let subscription = product.subscription,
                  subscription.introductoryOffer?.paymentMode == .freeTrial else { continue }
            trialEligible[product.id] = await subscription.isEligibleForIntroOffer
        }
    }

    private func trialText(_ product: Product) -> String? {
        guard trialEligible[product.id] == true,
              let offer = product.subscription?.introductoryOffer,
              offer.paymentMode == .freeTrial else { return nil }
        return "\(Self.periodText(offer.period))無料、その後 \(product.displayPrice) で自動更新"
    }

    static func periodText(_ period: Product.SubscriptionPeriod) -> String {
        switch period.unit {
        case .day: return "\(period.value)日間"
        case .week: return period.value == 2 ? "14日間" : "\(period.value)週間"
        case .month: return "\(period.value)か月"
        case .year: return "\(period.value)年"
        @unknown default: return ""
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

/// どの画面からでも開ける有料版の案内（入力中の内容は残したまま、上に重ねて開く）
struct ProUpsellButton: View {
    @State private var show = false
    var title = "有料版について（入力した内容はそのまま残ります）"

    var body: some View {
        Button(title) { show = true }
            .sheet(isPresented: $show) {
                NavigationStack {
                    PhoneProView()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("閉じる") { show = false }
                            }
                        }
                }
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
