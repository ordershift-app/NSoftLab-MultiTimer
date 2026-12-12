import SwiftUI

/// テンプレート：名前をつけた複数のタスクを、ワンタップでまとめて登録する。
/// 時間の間隔は利用者が決める（アプリが医学的な判断をして決めることはしない）。
struct PhoneTemplatesView: View {
    @EnvironmentObject private var store: TaskStore
    @State private var editing: TaskTemplate?
    @State private var showNew = false
    @State private var message: String?
    @State private var duplicateCandidate: TaskTemplate?

    var body: some View {
        List {
            Section {
                ForEach(store.state.templates) { template in
                    HStack {
                        Button {
                            start(template, allowDuplicate: false)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(template.name)
                                    .font(.headline)
                                    .foregroundStyle(Color.primary)
                                Text(template.items.map { "\($0.title)（\($0.timingText)）" }.joined(separator: "、"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        Spacer()
                        Button {
                            editing = template
                        } label: {
                            Image(systemName: "pencil")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("\(template.name)を編集")
                    }
                }
                .onDelete { offsets in
                    store.deleteTemplates(Set(offsets.map { store.state.templates[$0].id }))
                }
                .onMove { store.moveTemplates(from: $0, to: $1) }
            } footer: {
                if store.state.templates.isEmpty {
                    Text("右上の＋で作れます。例：日勤開始（業務確認・巡回・物品確認・記録確認・申し送り準備）")
                } else if let max = store.limits.maxActiveTasks {
                    Text("タップでまとめて登録。無料版は同時に\(max)件まで動かせます。Apple Watch からも登録できます。")
                } else {
                    Text("タップでまとめて登録。Apple Watch からも登録できます。")
                }
            }
        }
        .themedListBackground()
        .navigationTitle("テンプレート")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showNew = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("テンプレートを追加")
            }
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
            }
        }
        .sheet(isPresented: $showNew) {
            TemplateEditView(original: nil)
        }
        .sheet(item: $editing) { template in
            TemplateEditView(original: template)
        }
        .alert("お知らせ", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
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
            Text("このテンプレートは少し前に登録したばかりです。同じタスクが二重になります。")
        }
    }

    private func start(_ template: TaskTemplate, allowDuplicate: Bool) {
        do {
            let added = try store.startTemplate(template, allowDuplicate: allowDuplicate)
            message = "「\(template.name)」の\(added.count)件を登録しました"
        } catch TaskError.templateRecentlyStarted {
            duplicateCandidate = template
        } catch {
            message = error.localizedDescription
        }
    }
}

/// テンプレートの作成・編集
struct TemplateEditView: View {
    let original: TaskTemplate?
    @EnvironmentObject private var store: TaskStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var items: [EditableItem] = []
    @State private var errorMessage: String?

    struct EditableItem: Identifiable {
        var id = UUID()
        var title = ""
        var useClock = false
        var minutesAfter = 0
        var clock = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()

        init() {}

        init(_ item: TemplateItem) {
            id = item.id
            title = item.title
            switch item.timing {
            case .after(let seconds):
                minutesAfter = Int(seconds / 60)
            case .at(let hour, let minute):
                useClock = true
                clock = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
            }
        }

        var item: TemplateItem {
            let timing: TemplateItem.Timing
            if useClock {
                let c = Calendar.current.dateComponents([.hour, .minute], from: clock)
                timing = .at(hour: c.hour ?? 0, minute: c.minute ?? 0)
            } else {
                timing = .after(TimeInterval(minutesAfter * 60))
            }
            return TemplateItem(id: id, title: title, timing: timing)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("テンプレートの名前") {
                    TextField("例：日勤開始", text: $name)
                }
                Section {
                    ForEach($items) { $item in
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("タスク名（例：巡回）", text: $item.title)
                                .font(.headline)
                            Picker("時間の決め方", selection: $item.useClock) {
                                Text("登録から").tag(false)
                                Text("時刻").tag(true)
                            }
                            .pickerStyle(.segmented)
                            if item.useClock {
                                DatePicker("時刻", selection: $item.clock, displayedComponents: .hourAndMinute)
                            } else {
                                Stepper(item.minutesAfter == 0 ? "すぐ" : "\(PhonePauseOption.label(item.minutesAfter))後",
                                        value: $item.minutesAfter, in: 0...(24 * 60), step: 5)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { items.remove(atOffsets: $0) }
                    .onMove { items.move(fromOffsets: $0, toOffset: $1) }
                    Button {
                        items.append(EditableItem())
                    } label: {
                        Label("タスクを追加", systemImage: "plus")
                    }
                } header: {
                    Text("タスク")
                } footer: {
                    Text("「登録から」は、テンプレートを押した時刻から数えます。「時刻」は、その時刻を過ぎていれば翌日になります。")
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(Theme.overdue)
                        if errorMessage == TaskError.templateLimit(PlanLimits.freeMaxTemplates).localizedDescription && !store.state.isPro {
                            ProUpsellButton()
                        }
                    }
                }
            }
            .themedListBackground()
            .navigationTitle(original == nil ? "テンプレートを作る" : "テンプレートを編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("やめる") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                }
            }
            .onAppear {
                guard items.isEmpty else { return }
                if let original {
                    name = original.name
                    items = original.items.map(EditableItem.init)
                } else {
                    items = [EditableItem()]
                }
            }
        }
    }

    private func save() {
        let cleaned = items
            .filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
            .map(\.item)
        do {
            if var template = original {
                template.name = name
                template.items = cleaned
                try store.updateTemplate(template)
            } else {
                try store.addTemplate(name: name, items: cleaned)
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
