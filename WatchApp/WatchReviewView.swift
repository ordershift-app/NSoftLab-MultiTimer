import SwiftUI

/// 申し送り前の確認（Watch）：残っていること・やったこと・勤務の開始と終了
struct WatchReviewView: View {
    @EnvironmentObject private var store: TaskStore
    @State private var askEnd = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let review = store.shiftReview(at: context.date)
            List {
                Section {
                    if let shift = store.activeShift(at: context.date) {
                        Text("勤務中 \(DurationFormatter.clock(shift.start))〜\(DurationFormatter.clock(shift.end))")
                            .font(.caption2)
                        Button("勤務を終える") {
                            if review.remaining.isEmpty { store.endShift() } else { askEnd = true }
                        }
                    } else {
                        NavigationLink("勤務を始める") { WatchShiftStartView() }
                    }
                }

                Section("残っていること \(review.remaining.count)件") {
                    if review.remaining.isEmpty {
                        Text("ありません").foregroundStyle(.secondary)
                    }
                    ForEach(review.remaining) { task in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(task.title).font(.headline).lineLimit(1)
                            Text((task.isCarriedOver ? "持ち越し・" : "") + (task.isOpenEnded ? (task.note ?? "やりかけ") : "\(DurationFormatter.clock(task.dueDate))〜未完了"))
                                .font(.caption2)
                                .foregroundStyle(task.isOpenEnded ? Color.secondary : Theme.overdue)
                        }
                        .swipeActions {
                            Button { store.complete(task.id) } label: { Label("完了", systemImage: "checkmark") }
                                .tint(Theme.swipePrimary)
                            Button { store.handOver(task.id) } label: { Label("申し送り", systemImage: "arrowshape.turn.up.right") }
                                .tint(Theme.swipeSecondary)
                        }
                    }
                }

                Section("メモ \(review.notes.count)件") {
                    ForEach(review.notes) { note in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note.text).lineLimit(3)
                            Text(DurationFormatter.clock(note.createdAt))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .swipeActions {
                            Button(role: .destructive) { store.deleteNote(note.id) } label: {
                                Label("削除", systemImage: "trash")
                            }
                        }
                    }
                    NavigationLink {
                        WatchNoteAddView()
                    } label: {
                        Label("メモを残す", systemImage: "square.and.pencil")
                    }
                }

                Section("やったこと \(review.done.count)件") {
                    ForEach(review.done) { task in
                        HStack {
                            Text(task.title).lineLimit(1)
                            Spacer()
                            Text(task.completedAt.map { DurationFormatter.clock($0) } ?? "")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("申し送り前")
        .confirmationDialog("残っていることがあります", isPresented: $askEnd, titleVisibility: .visible) {
            Button("すべて申し送った") { store.endShift(remaining: .handOverAll) }
            Button("次の勤務へ持ち越す") { store.endShift(remaining: .carryOver) }
            Button("戻る", role: .cancel) {}
        }
    }
}

/// 勤務を始める：終わるまでの時間を選ぶ
struct WatchShiftStartView: View {
    @EnvironmentObject private var store: TaskStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            ForEach([8, 9, 12, 16], id: \.self) { hours in
                Button {
                    store.startShift(end: Date().addingTimeInterval(Double(hours) * 60 * 60))
                    dismiss()
                } label: {
                    HStack {
                        Text("\(hours)時間")
                        Spacer()
                        Text("〜\(DurationFormatter.clock(Date().addingTimeInterval(Double(hours) * 60 * 60)))")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("勤務を始める")
    }
}

/// メモを残す（話して入力）
struct WatchNoteAddView: View {
    @EnvironmentObject private var store: TaskStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                TextField("気になったこと", text: $text)
                    .focused($focused)
                Text("個人が分かることは話さないでください")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("残す") {
                    store.addNote(text)
                    dismiss()
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .navigationTitle("メモ")
        .onAppear { focused = true }
    }
}
