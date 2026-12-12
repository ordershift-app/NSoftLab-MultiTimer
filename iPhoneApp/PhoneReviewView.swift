import SwiftUI

/// 申し送り前の一覧：この勤務（または今日）にやったこと・残っていること
struct PhoneReviewView: View {
    @EnvironmentObject private var store: TaskStore
    @Environment(\.dismiss) private var dismiss
    @State private var shiftEnd = PhoneReviewView.defaultShiftEnd()
    @State private var showStart = false
    @State private var newNote = ""
    @State private var askEnd = false
    @State private var editing: ShiftNote?
    @State private var editText = ""
    @FocusState private var noteFocused: Bool

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let review = store.shiftReview(at: context.date)
                List {
                    shiftSection(now: context.date)

                    Section {
                        if review.remaining.isEmpty {
                            Label("残っていることはありません", systemImage: "checkmark.circle")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(review.remaining) { task in
                            ReviewRow(task: task, kind: .remaining)
                                .swipeActions {
                                    Button("完了") { store.complete(task.id) }
                                        .tint(Theme.swipePrimary)
                                    Button("申し送り") { store.handOver(task.id) }
                                        .tint(Theme.swipeSecondary)
                                }
                        }
                    } header: {
                        Text("残っていること（\(review.remaining.count)件）")
                            .foregroundStyle(review.remaining.isEmpty ? Color.secondary : Theme.overdue)
                    } footer: {
                        if !review.remaining.isEmpty {
                            Text("左にスワイプして、終わったものは「完了」、次の人に頼んだものは「申し送り」。")
                        }
                    }

                    Section {
                        ForEach(review.notes) { note in
                            Button {
                                editText = note.text
                                editing = note
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(DurationFormatter.clock(note.createdAt))
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Text(note.text)
                                        .foregroundStyle(.primary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .swipeActions {
                                Button("削除", role: .destructive) { store.deleteNote(note.id) }
                            }
                        }
                        HStack {
                            TextField("気になったこと・特徴的だったこと", text: $newNote, axis: .vertical)
                                .focused($noteFocused)
                                .submitLabel(.done)
                                .onSubmit(addNote)
                            Button("追加", action: addNote)
                                .disabled(newNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    } header: {
                        Text("メモ（\(review.notes.count)件）")
                    } footer: {
                        Text("いまの時刻をつけて残し、申し送りの文章にも入ります。患者さんの名前など、個人が分かることは書かないでください。")
                    }

                    if !review.upcoming.isEmpty {
                        Section("これからの予定（12時間以内）") {
                            ForEach(review.upcoming) { ReviewRow(task: $0, kind: .upcoming) }
                        }
                    }

                    Section("やったこと（\(review.done.count)件）") {
                        if review.done.isEmpty {
                            Text("まだありません").foregroundStyle(.secondary)
                        }
                        ForEach(review.done) { ReviewRow(task: $0, kind: .done) }
                    }

                    if !review.handedOver.isEmpty {
                        Section("申し送ったこと（\(review.handedOver.count)件）") {
                            ForEach(review.handedOver) { ReviewRow(task: $0, kind: .handedOver) }
                        }
                    }

                    if !review.cancelled.isEmpty {
                        Section("取り消し（\(review.cancelled.count)件）") {
                            ForEach(review.cancelled) { ReviewRow(task: $0, kind: .cancelled) }
                        }
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(item: review.handoverText(now: context.date)) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("文章にして共有・コピー")
                    }
                }
            }
            .themedListBackground()
            .alert("メモを直す", isPresented: Binding(
                get: { editing != nil },
                set: { if !$0 { editing = nil } }
            )) {
                TextField("メモ", text: $editText)
                Button("保存") {
                    if let editing { store.updateNote(editing.id, text: editText) }
                    editing = nil
                }
                Button("削除", role: .destructive) {
                    if let editing { store.deleteNote(editing.id) }
                    editing = nil
                }
                Button("やめる", role: .cancel) { editing = nil }
            } message: {
                if let editing { Text("\(DurationFormatter.clock(editing.createdAt)) のメモ") }
            }
            .navigationTitle("申し送り前の確認")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func shiftSection(now: Date) -> some View {
        Section {
            if let shift = store.activeShift(at: now) {
                LabeledContent("勤務中", value: "\(DurationFormatter.clock(shift.start))〜\(DurationFormatter.clock(shift.end))")
                Button("勤務を終える") {
                    if store.shiftReview(at: now).remaining.isEmpty {
                        store.endShift()
                    } else {
                        askEnd = true
                    }
                }
                .confirmationDialog("残っていることが\(store.shiftReview(at: now).remaining.count)件あります", isPresented: $askEnd, titleVisibility: .visible) {
                    Button("すべて申し送った（一覧から外す）") { store.endShift(remaining: .handOverAll) }
                    Button("次の勤務へ持ち越す（勤務外は知らせない）") { store.endShift(remaining: .carryOver) }
                    Button("戻る", role: .cancel) {}
                } message: {
                    Text("1件ずつ分けるときは、戻って左にスワイプしてください。")
                }
            } else if showStart {
                DatePicker("終わる時刻", selection: $shiftEnd, in: now..., displayedComponents: [.date, .hourAndMinute])
                Button("この時刻までの勤務を始める") {
                    store.startShift(end: shiftEnd)
                    showStart = false
                }
            } else {
                Button("勤務を始める") {
                    shiftEnd = Self.defaultShiftEnd()
                    showStart = true
                }
            }
        } footer: {
            Text(store.activeShift(at: now) != nil
                 ? "勤務が終わる\(store.state.settings.shiftEndReminderMinutes)分前に「申し送り前の確認」をお知らせします。やりかけの知らせは勤務の終わりで止まります。"
                 : "勤務を始めると、その時刻からの「やったこと」をまとめ、終わる前にお知らせします。始めていなければ今日の0時から数えます。")
        }
    }

    private func addNote() {
        if store.addNote(newNote) != nil {
            newNote = ""
        }
        noteFocused = false
    }

    /// 9 時間後を 30 分単位に丸めた時刻
    static func defaultShiftEnd() -> Date {
        let target = Date().addingTimeInterval(9 * 60 * 60)
        let interval: TimeInterval = 30 * 60
        return Date(timeIntervalSinceReferenceDate: (target.timeIntervalSinceReferenceDate / interval).rounded() * interval)
    }
}

private struct ReviewRow: View {
    enum Kind { case remaining, upcoming, done, cancelled, handedOver }
    let task: TaskItem
    let kind: Kind

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .strikethrough(kind == .cancelled)
                if let note = task.note, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(detail)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(kind == .remaining && !task.isOpenEnded ? Theme.overdue : Color.secondary)
        }
    }

    private var detail: String {
        switch kind {
        case .remaining:
            let base = task.isOpenEnded ? "やりかけ" : "\(DurationFormatter.clock(task.dueDate))〜未完了"
            return task.isCarriedOver ? "持ち越し・" + base : base
        case .upcoming:
            return DurationFormatter.clock(task.dueDate)
        case .done:
            return task.completedAt.map { "\(DurationFormatter.clock($0)) 完了" } ?? "完了"
        case .cancelled:
            return "取り消し"
        case .handedOver:
            return "申し送り"
        }
    }
}
