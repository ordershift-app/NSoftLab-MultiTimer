import SwiftUI

/// 通知の一時停止：15分・30分・1時間・2時間・任意。無期限の停止はできない
struct WatchPauseView: View {
    @EnvironmentObject private var store: TaskStore
    @Environment(\.dismiss) private var dismiss
    @State private var customMinutes = 45

    var body: some View {
        List {
            Section {
                ForEach(PauseOption.presets, id: \.self) { minutes in
                    Button(PauseOption.label(minutes)) { pause(minutes) }
                }
            } footer: {
                Text("止めている間もタイマーは進み、時間切れも記録します。再開したときに未完了があれば 1 回だけお知らせします。")
            }
            Section("時間を選ぶ") {
                Stepper(value: $customMinutes, in: 5...PlanLimits.maxPauseMinutes, step: 5) {
                    Text(PauseOption.label(customMinutes))
                }
                Button("この時間止める") { pause(customMinutes) }
            }
        }
        .navigationTitle("一時停止")
    }

    private func pause(_ minutes: Int) {
        store.pauseNotifications(minutes: minutes)
        dismiss()
    }
}

/// 一時停止の選択肢（iPhone と共通）
enum PauseOption {
    static let presets = [15, 30, 60, 120]

    static func label(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes)分" }
        if minutes % 60 == 0 { return "\(minutes / 60)時間" }
        return "\(minutes / 60)時間\(minutes % 60)分"
    }
}
