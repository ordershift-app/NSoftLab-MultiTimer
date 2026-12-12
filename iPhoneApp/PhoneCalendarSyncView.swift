import EventKit
import SwiftUI

/// カレンダー連携の設定。初期値は「連携しない」。
/// 無料版は手動で取り込み・書き出し、有料版は自動でも同期できる（PlanLimits で切り替え）。
struct PhoneCalendarSyncView: View {
    @EnvironmentObject private var store: TaskStore
    @ObservedObject private var service = CalendarService.shared
    @State private var message: String?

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
        Form {
            if !service.hasAccess {
                Section {
                    Button("カレンダーへのアクセスを許可する") {
                        Task { _ = await service.requestAccess() }
                    }
                } footer: {
                    Text(service.status == .denied || service.status == .restricted
                         ? "アクセスが許可されていません。iPhone の設定アプリ →「TaskSave」→「カレンダー」で「フルアクセス」を選んでください。"
                         : "予定の名前と日時だけを読み書きします。場所・メモ・参加者などは読み取りません。")
                }
            } else {
                exportSection
                importSection
                syncSection
            }

            Section("同期のきまり") {
                Text("・タスクを完了・取り消ししても、カレンダーの予定は消しません。")
                Text("・予定の名前や時刻をどちらかで変えると、もう一方にも反映します。")
                Text("・アプリが書き出した予定は取り込まないので、二重になりません。")
                Text("・同期に失敗してもタスクは消えません。次回もう一度試します。")
                Text("・Siri で iPhone のカレンダーに入れた予定も、取り込むカレンダーに選べば取り込めます。")
                Text("・終日の予定は取り込みません。")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .themedListBackground()
        .navigationTitle("カレンダー連携")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var exportSection: some View {
        Section {
            Picker("書き出す予定", selection: settingBinding(\.calendarExportMode)) {
                ForEach(CalendarExportMode.allCases) { Text($0.label).tag($0) }
            }
            if store.state.settings.calendarExportMode != .off {
                Picker("書き出し先", selection: settingBinding(\.calendarExportCalendarID)) {
                    Text("既定（\(service.defaultCalendarTitle)）").tag(String?.none)
                    ForEach(service.writableCalendars(), id: \.calendarIdentifier) { calendar in
                        Text("\(calendar.title)（\(calendar.source.title)）").tag(Optional(calendar.calendarIdentifier))
                    }
                }
            }
        } header: {
            Text("書き出し")
        } footer: {
            Text("「翌日以降の予定のみ」は、当日中の短いタイマーでカレンダーが埋まらないようにします。タスクごとに、詳細画面で書き出す・書き出さないを選べます。")
        }
    }

    private var importSection: some View {
        Section {
            ForEach(service.allCalendars(), id: \.calendarIdentifier) { calendar in
                let id = calendar.calendarIdentifier
                Toggle(isOn: Binding(
                    get: { store.state.settings.calendarImportCalendarIDs.contains(id) },
                    set: { on in
                        var ids = store.state.settings.calendarImportCalendarIDs
                        if on { ids.append(id) } else { ids.removeAll { $0 == id } }
                        settingBinding(\.calendarImportCalendarIDs).wrappedValue = ids
                    }
                )) {
                    VStack(alignment: .leading) {
                        Text(calendar.title)
                        Text(calendar.source.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("取り込むカレンダー")
        } footer: {
            Text("選んだカレンダーの、これから60日間の予定をタスクとして取り込みます。")
        }
    }

    private var syncSection: some View {
        Section {
            Button {
                let settings = store.state.settings
                message = service.sync(
                    store: store,
                    exporting: true,
                    importing: !settings.calendarImportCalendarIDs.isEmpty
                )
            } label: {
                Label("今すぐ同期", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(service.isSyncing)
            if let message = message ?? service.lastMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Toggle("自動で同期", isOn: settingBinding(\.calendarAutoSync))
                .disabled(!store.limits.allowsCalendarAutoSync)
        } header: {
            Text("同期")
        } footer: {
            Text(store.limits.allowsCalendarAutoSync
                 ? "アプリを開いたとき・カレンダーやタスクが変わったときに同期します。すぐには反映されないことがあります。"
                 : "手動の同期は無料で使えます。自動の同期は有料版の機能です。")
        }
    }
}
