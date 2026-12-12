import SwiftUI

/// お気に入り：タップですぐ開始。有料版は複数選んでまとめて開始できる。
struct PhoneFavoritesView: View {
    @EnvironmentObject private var store: TaskStore
    @State private var editing: Favorite?
    @State private var showNew = ScreenshotMode.screen == "favoriteAdd"
    @State private var selecting = false
    @State private var selection: Set<UUID> = []
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                if store.limits.allowsWorkModes, let mode = store.state.settings.currentMode {
                    Section {
                        Label("勤務モード：\(mode.label)", systemImage: "person.badge.clock")
                    }
                }
                Section {
                    NavigationLink {
                        PhoneTemplatesView()
                    } label: {
                        Label("テンプレート（まとめて登録）", systemImage: "square.stack")
                    }
                }
                Section {
                    if store.state.favorites.isEmpty {
                        Text("右上の＋から追加できます。「点滴確認」「服薬」などのよく使う項目から選べます。")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(store.visibleFavorites) { favorite in
                        row(favorite)
                    }
                    .onDelete { offsets in
                        let ids = Set(offsets.map { store.visibleFavorites[$0].id })
                        store.deleteFavorites(ids)
                    }
                } footer: {
                    if let max = store.limits.maxFavorites {
                        Text("無料版は\(max)種類まで（いま\(store.state.favorites.count)種類）")
                    } else {
                        Text(selecting ? "開始するものを選んでください" : "タップですぐ開始")
                    }
                }
            }
            .themedListBackground()
            .navigationTitle("お気に入り")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if store.limits.allowsBulkAndRepeat {
                        Button(selecting ? "やめる" : "まとめて開始") {
                            selecting.toggle()
                            selection = []
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showNew = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("お気に入りを追加")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if selecting && !selection.isEmpty {
                    Button {
                        startSelected()
                    } label: {
                        Text("選んだ\(selection.count)件を開始")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding()
                }
            }
            .sheet(isPresented: $showNew) {
                FavoriteEditView(original: nil)
            }
            .sheet(item: $editing) { favorite in
                FavoriteEditView(original: favorite)
            }
            .alert(
                "お知らせ",
                isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
        }
    }

    private func row(_ favorite: Favorite) -> some View {
        HStack {
            if selecting {
                Image(systemName: selection.contains(favorite.id) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(.tint)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(favorite.title)
                    .font(.headline)
                if let mode = favorite.mode, store.limits.allowsWorkModes {
                    Text(mode.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(DurationFormatter.text(favorite.duration))
                .foregroundStyle(.secondary)
            if !selecting {
                Image(systemName: "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.tint)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if selecting {
                if selection.contains(favorite.id) {
                    selection.remove(favorite.id)
                } else {
                    selection.insert(favorite.id)
                }
            } else {
                start(favorite)
            }
        }
        .swipeActions(edge: .leading) {
            Button("編集") { editing = favorite }
                .tint(Theme.swipeSecondary)
        }
    }

    private func start(_ favorite: Favorite) {
        do {
            try store.startFavorite(favorite)
            message = "「\(favorite.title)」を開始しました（\(DurationFormatter.text(favorite.duration))後）"
        } catch {
            message = error.localizedDescription
        }
    }

    private func startSelected() {
        let chosen = store.visibleFavorites.filter { selection.contains($0.id) }
        do {
            try store.startFavorites(chosen)
            message = "\(chosen.count)件を開始しました"
            selecting = false
            selection = []
        } catch {
            message = error.localizedDescription
        }
    }
}

struct FavoriteEditView: View {
    let original: Favorite?
    @EnvironmentObject private var store: TaskStore
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var hours = 0
    @State private var minutes = 5
    @State private var mode: WorkMode?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("名前") {
                    TextField("例：点滴確認", text: $title)
                }
                if original == nil {
                    Section {
                        Picker("職種", selection: Binding(
                            get: { store.state.settings.occupation },
                            set: { value in
                                var settings = store.state.settings
                                settings.occupation = value
                                store.updateSettings(settings)
                            }
                        )) {
                            ForEach(Occupation.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        SuggestionGrid(
                            names: store.state.settings.occupation.suggestions,
                            selected: title,
                            existing: Set(store.state.favorites.map(\.title))
                        ) { name in
                            title = name
                        }
                    } header: {
                        Text("よく使う項目から選ぶ")
                    } footer: {
                        Text("選ぶと名前に入ります。時間はご自身の業務に合わせて決めてください。職種は候補を切り替えるだけで、使える機能は同じです。")
                    }
                }
                Section("時間") {
                    HStack(spacing: 0) {
                        Picker("時間", selection: $hours) {
                            ForEach(0..<24, id: \.self) { Text("\($0)時間").tag($0) }
                        }
                        .pickerStyle(.wheel)
                        Picker("分", selection: $minutes) {
                            ForEach(0..<60, id: \.self) { Text("\($0)分").tag($0) }
                        }
                        .pickerStyle(.wheel)
                    }
                    .frame(height: 140)
                }
                Section {
                    Picker("表示する勤務モード", selection: $mode) {
                        Text("すべて").tag(WorkMode?.none)
                        ForEach(WorkMode.allCases) { Text($0.label).tag(Optional($0)) }
                    }
                    .disabled(!store.limits.allowsWorkModes)
                } footer: {
                    if !store.limits.allowsWorkModes {
                        Text("勤務別モードは有料版の機能です。")
                    }
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(Theme.overdue)
                    }
                }
            }
            .themedListBackground()
            .navigationTitle(original == nil ? "お気に入りを追加" : "お気に入りを編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("やめる") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard let original else { return }
        title = original.title
        let total = Int(original.duration)
        hours = total / 3600
        minutes = (total % 3600) / 60
        mode = original.mode
    }

    private func save() {
        let duration = Double(hours * 3600 + minutes * 60)
        do {
            if var favorite = original {
                favorite.title = title
                favorite.duration = duration
                favorite.mode = mode
                try store.updateFavorite(favorite)
            } else {
                try store.addFavorite(title: title, duration: duration, mode: mode)
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// よく使う項目を並べたボタン。すでにお気に入りにあるものには印をつける
private struct SuggestionGrid: View {
    let names: [String]
    let selected: String
    let existing: Set<String>
    let pick: (String) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
            ForEach(names, id: \.self) { name in
                Button {
                    pick(name)
                } label: {
                    HStack(spacing: 4) {
                        if existing.contains(name) {
                            Image(systemName: "checkmark").font(.caption2)
                        }
                        Text(name).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(selected == name ? Color.accentColor : Color.secondary.opacity(0.4),
                                          lineWidth: selected == name ? 2 : 1)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(existing.contains(name) ? "\(name)（追加済み）" : name)
            }
        }
        .padding(.vertical, 4)
    }
}
