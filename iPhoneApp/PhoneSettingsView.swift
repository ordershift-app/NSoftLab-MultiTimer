import SwiftUI

struct PhoneSettingsView: View {
    @EnvironmentObject private var store: TaskStore

    private func settingBinding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { store.state.settings[keyPath: keyPath] },
            set: { newValue in
                var settings = store.state.settings
                settings[keyPath: keyPath] = newValue
                store.updateSettings(settings)
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("プラン") {
                    LabeledContent("いまのプラン", value: store.state.isPro ? "有料版" : "無料版")
                    if !store.state.isPro {
                        Text("有料版の購入は準備中です。")
                            .foregroundStyle(.secondary)
                    }
                    #if DEBUG
                    Toggle("有料版として動かす（開発用）", isOn: Binding(
                        get: { store.state.isPro },
                        set: { store.setPro($0) }
                    ))
                    #endif
                }

                Section {
                    // テーマカラー：色の丸を並べてタップで選ぶ
                    HStack(spacing: 0) {
                        ForEach(ThemeColor.allCases) { theme in
                            ThemeSwatch(theme: theme, selected: store.state.settings.themeColor == theme) {
                                settingBinding(\.themeColor).wrappedValue = theme
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.vertical, 4)

                    Picker("画面の明るさ", selection: settingBinding(\.appearance)) {
                        ForEach(AppearanceMode.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("見た目")
                } footer: {
                    Text("テーマカラーはボタンや残り時間の色です。Apple Watch にも反映されます（Watch の画面は常に黒）。")
                }

                Section {
                    Picker("いまの勤務", selection: settingBinding(\.currentMode)) {
                        Text("指定なし").tag(WorkMode?.none)
                        ForEach(WorkMode.allCases) { Text($0.label).tag(Optional($0)) }
                    }
                    .disabled(!store.limits.allowsWorkModes)
                } header: {
                    Text("勤務別モード")
                } footer: {
                    Text(store.limits.allowsWorkModes
                         ? "選んだ勤務に合うお気に入りだけを表示します。"
                         : "勤務別モードは有料版の機能です。")
                }

                Section {
                    Stepper("再通知の間隔：\(store.state.settings.renotifyIntervalMinutes)分",
                            value: settingBinding(\.renotifyIntervalMinutes), in: 1...30)
                    Stepper("再通知の回数：\(store.state.settings.renotifyCount)回",
                            value: settingBinding(\.renotifyCount), in: 0...10)
                    Stepper("あとで通知：\(store.state.settings.snoozeMinutes)分後",
                            value: settingBinding(\.snoozeMinutes), in: 1...60)
                } header: {
                    Text("通知")
                } footer: {
                    Text("完了するまで、間隔をあけて自動で知らせ直します。")
                }

                Section("プライバシー") {
                    Text("登録した内容は、この iPhone と、ペアリングした Apple Watch の中だけに保存されます。外部のサーバーには送りません。")
                        .font(.footnote)
                    Text("患者さんのお名前など、個人が分かる言葉はタスク名に入れないでください。")
                        .font(.footnote)
                        .foregroundStyle(Theme.caution)
                }

                Section {
                    LabeledContent("バージョン", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-")
                }
            }
            .themedListBackground()
            .navigationTitle("設定")
        }
    }
}

/// テーマカラーの見本（丸）と名前
private struct ThemeSwatch: View {
    let theme: ThemeColor
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(theme.color)
                        .frame(width: 34, height: 34)
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                        .frame(width: 34, height: 34)
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.footnote.bold())
                            .foregroundStyle(theme.onColor)
                    }
                }
                Text(theme.label)
                    .font(.caption2)
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("テーマカラー \(theme.label)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
