import SwiftUI

/// テンプレートの一括登録（作成・編集は iPhone で）
struct WatchTemplatesView: View {
    @EnvironmentObject private var store: TaskStore
    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?
    @State private var duplicateCandidate: TaskTemplate?

    var body: some View {
        List {
            if store.state.templates.isEmpty {
                Text("テンプレートはまだありません。iPhone の「お気に入り」→「テンプレート」で作れます。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            ForEach(store.state.templates) { template in
                Button {
                    start(template, allowDuplicate: false)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(template.name)
                            .font(.headline)
                            .lineLimit(1)
                        Text("\(template.items.count)件・" + template.items.map(\.title).joined(separator: "、"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
        }
        .navigationTitle("テンプレート")
        .alert("登録できません", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .alert("もう一度登録しますか？", isPresented: Binding(
            get: { duplicateCandidate != nil },
            set: { if !$0 { duplicateCandidate = nil } }
        )) {
            Button("登録する") {
                if let template = duplicateCandidate { start(template, allowDuplicate: true) }
            }
            Button("やめる", role: .cancel) {}
        } message: {
            Text("このテンプレートは少し前に登録したばかりです。")
        }
    }

    private func start(_ template: TaskTemplate, allowDuplicate: Bool) {
        do {
            try store.startTemplate(template, allowDuplicate: allowDuplicate)
            dismiss()
        } catch TaskError.templateRecentlyStarted {
            duplicateCandidate = template
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
