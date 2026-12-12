import SwiftUI

/// 音声の認識結果 1 件分。推測で補ったところがあれば「要確認」と理由を出す
struct ParsedTaskRow: View {
    let task: ParsedTask

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(task.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Text(task.specText)
                    .foregroundStyle(.secondary)
            }
            if task.needsConfirmation {
                Text("要確認：" + (task.note ?? "日時を確かめてください"))
                    .font(.caption2)
                    .foregroundStyle(Theme.caution)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension Array where Element == ParsedTask {
    /// 登録ボタンの文字。推測を含むときは「この内容で登録」にして、確かめてから押してもらう
    var registerLabel: String {
        if contains(where: \.needsConfirmation) {
            return count > 1 ? "この内容で\(count)件を登録" : "この内容で登録"
        }
        return count > 1 ? "\(count)件を登録" : "登録"
    }
}
