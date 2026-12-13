import SwiftUI

/// ワンタップ登録：タップですぐ開始
struct WatchFavoritesView: View {
    @EnvironmentObject private var store: TaskStore
    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                if store.state.favorites.isEmpty {
                    Text("iPhone の「お気に入り」で追加できます")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(store.state.favorites) { favorite in
                    Button {
                        start(favorite)
                    } label: {
                        HStack {
                            Text(favorite.title)
                                .lineLimit(1)
                            Spacer()
                            Text(DurationFormatter.text(favorite.duration))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } footer: {
                Text("タップですぐ開始")
            }
        }
        .navigationTitle("お気に入り")
        .alert(
            "登録できません",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func start(_ favorite: Favorite) {
        do {
            try store.startFavorite(favorite)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
