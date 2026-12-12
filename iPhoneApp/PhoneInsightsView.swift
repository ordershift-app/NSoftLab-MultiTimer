import Charts
import SwiftUI

/// 振り返り（有料版）：自分の忘れ方の傾向を知る
struct PhoneInsightsView: View {
    @EnvironmentObject private var store: TaskStore

    var body: some View {
        let insights = store.insights()
        List {
            if !store.limits.allowsInsights {
                Section {
                    Text("振り返りは有料版の機能です。")
                        .foregroundStyle(.secondary)
                    NavigationLink("有料版について") { PhoneProView() }
                }
            } else {
                Section("直近\(insights.days)日") {
                    LabeledContent("完了した件数", value: "\(insights.completed)件")
                    LabeledContent("時間どおりに完了", value: insights.onTimeRate.map { "\(Int(($0 * 100).rounded()))%" } ?? "―")
                    LabeledContent("やりかけが終わるまで", value: insights.averageOpenMinutes.map { "平均\($0)分" } ?? "―")
                }

                Section {
                    if insights.lateTitles.isEmpty {
                        Text("ありません").foregroundStyle(.secondary)
                    }
                    ForEach(insights.lateTitles, id: \.title) { item in
                        LabeledContent(item.title, value: "\(item.count)回")
                    }
                } header: {
                    Text("時間を過ぎやすいタスク")
                } footer: {
                    Text("予定時刻から5分以上たって完了したもの、いまも過ぎているものを数えています。")
                }

                Section {
                    Chart {
                        ForEach(0..<24, id: \.self) { hour in
                            BarMark(
                                x: .value("時", hour),
                                y: .value("件数", insights.openByHour[hour])
                            )
                            .foregroundStyle(.tint)
                        }
                    }
                    .chartXScale(domain: 0...23)
                    .chartXAxis {
                        AxisMarks(values: [0, 6, 12, 18, 23]) { value in
                            AxisGridLine()
                            AxisValueLabel {
                                if let hour = value.as(Int.self) { Text("\(hour)時") }
                            }
                        }
                    }
                    .frame(height: 160)
                    .accessibilityLabel("やりかけを登録した時間帯のグラフ")
                } header: {
                    Text("やりかけを登録した時間帯")
                } footer: {
                    Text("やりかけが多い時間帯は、中断が起きやすい時間帯の目安になります。")
                }
            }
        }
        .themedListBackground()
        .navigationTitle("振り返り")
    }
}
