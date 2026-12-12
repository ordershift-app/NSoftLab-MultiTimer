import SwiftUI

struct PhoneSettingsView: View {
    @EnvironmentObject private var store: TaskStore
    /// 画面写真用：有料版の案内を開いた状態で始める
    @State private var showPro = ScreenshotMode.screen == "pro"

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
                    LabeledContent("いまのプラン", value: store.state.isPro ? Brand.proName : "無料版")
                    NavigationLink(store.state.isPro ? "契約の確認" : "\(Brand.proName) にする（広告なし）") {
                        PhoneProView()
                    }
                    #if DEBUG
                    Toggle("有料版として動かす（開発用）", isOn: Binding(
                        get: { store.state.isPro },
                        set: {
                            PurchaseService.debugForcePro = $0
                            store.setPro($0)
                        }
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
                    Stepper("やりかけを知らせる間隔：\(store.state.settings.nudgeIntervalMinutes)分",
                            value: settingBinding(\.nudgeIntervalMinutes), in: 5...120, step: 5)
                    Toggle("はじめは早めに知らせる（5分後・15分後）", isOn: settingBinding(\.nudgeEscalation))
                    Toggle("やりかけを知らせない時間帯", isOn: settingBinding(\.nudgeQuietHoursEnabled))
                    if store.state.settings.nudgeQuietHoursEnabled {
                        Picker("始まり", selection: settingBinding(\.nudgeQuietStartHour)) {
                            ForEach(0..<24, id: \.self) { Text("\($0)時").tag($0) }
                        }
                        Picker("終わり", selection: settingBinding(\.nudgeQuietEndHour)) {
                            ForEach(0..<24, id: \.self) { Text("\($0)時").tag($0) }
                        }
                    }
                    Picker("勤務の終わりの確認", selection: settingBinding(\.shiftEndReminderMinutes)) {
                        Text("知らせない").tag(0)
                        ForEach([15, 30, 45, 60], id: \.self) { Text("\($0)分前").tag($0) }
                    }
                    Toggle("ロック画面にやりかけを表示", isOn: settingBinding(\.liveActivityEnabled))
                    Stepper("再通知の間隔：\(store.state.settings.renotifyIntervalMinutes)分",
                            value: settingBinding(\.renotifyIntervalMinutes), in: 1...30)
                    Stepper("再通知の回数：\(store.state.settings.renotifyCount)回",
                            value: settingBinding(\.renotifyCount), in: 0...10)
                    Stepper("あとで通知：\(store.state.settings.snoozeMinutes)分後",
                            value: settingBinding(\.snoozeMinutes), in: 1...60)
                } header: {
                    Text("通知")
                } footer: {
                    Text("時間なしの「やりかけ」は、完了するまで上の間隔で知らせます。時間ありのタスクは、完了するまで再通知の間隔で知らせ直します。一時的に止めたいときは「タスク」画面の左上のベルから止められます（最長12時間）。")
                }

                Section {
                    Toggle("朝の予定まとめ", isOn: settingBinding(\.morningSummaryEnabled))
                    if store.state.settings.morningSummaryEnabled {
                        DatePicker("時刻", selection: Binding(
                            get: {
                                Calendar.current.date(bySettingHour: store.state.settings.morningSummaryHour,
                                                      minute: store.state.settings.morningSummaryMinute,
                                                      second: 0, of: Date()) ?? Date()
                            },
                            set: { date in
                                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                                var settings = store.state.settings
                                settings.morningSummaryHour = c.hour ?? 7
                                settings.morningSummaryMinute = c.minute ?? 0
                                store.updateSettings(settings)
                            }
                        ), displayedComponents: .hourAndMinute)
                        WeekdayPicker(selection: Binding(
                            get: { Set(store.state.settings.morningSummaryWeekdays) },
                            set: { settingBinding(\.morningSummaryWeekdays).wrappedValue = $0.sorted() }
                        ))
                    }
                } header: {
                    Text("朝のまとめ")
                } footer: {
                    Text("「本日の予定は5件です。期限を過ぎた未完了タスクが2件あります。」のようにお知らせし、タップで今日の一覧を開きます。件数はアプリを最後に開いた時点のものです（アプリを開くたびに最新にします）。")
                }

                Section {
                    Toggle("文字盤・ロック画面でタスク名を隠す", isOn: settingBinding(\.hideTaskNamesOnWatchFace))
                } header: {
                    Text("文字盤・ロック画面")
                } footer: {
                    Text("オンにすると、Apple Watch の文字盤と iPhone のロック画面には「やりかけ」「次のタスク」とだけ表示し、どこまでやったかのメモも出しません。通知の中身まで隠すには、iPhone の設定 → 通知 →「プレビューを表示」を「ロックされていないときのみ」にしてください。")
                }

                Section {
                    NavigationLink {
                        PhoneCalendarSyncView()
                    } label: {
                        LabeledContent("カレンダー連携", value: store.state.settings.calendarExportMode == .off
                                       && store.state.settings.calendarImportCalendarIDs.isEmpty ? "オフ" : "オン")
                    }
                } footer: {
                    Text("iPhone のカレンダー（iCloud・Google など、iPhone に追加したアカウントを含む）と予定をやりとりします。")
                }

                Section("プライバシー") {
                    Text("登録した内容（タスク・メモ・勤務・申し送り）は、この iPhone と、ペアリングした Apple Watch の中だけに保存されます。外部のサーバーには送りません。カレンダー連携をオンにした場合だけ、選んだカレンダーと予定の名前・日時をやりとりします。無料版の広告には、登録した内容やカレンダーの情報を一切渡しません。")
                        .font(.footnote)
                    Text("患者さんのお名前など、個人が分かる言葉はタスク名に入れないでください。")
                        .font(.footnote)
                        .foregroundStyle(Theme.caution)
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Brand.name).font(.headline)
                        Text(Brand.tagline).font(.subheadline).foregroundStyle(.secondary)
                    }
                    LabeledContent("バージョン", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-")
                    LabeledContent("開発", value: Brand.developer)
                }
            }
            .themedListBackground()
            .navigationTitle("設定")
            .navigationDestination(isPresented: $showPro) { PhoneProView() }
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
