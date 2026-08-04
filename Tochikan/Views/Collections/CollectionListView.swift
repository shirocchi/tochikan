import SwiftUI
import SwiftData

struct CollectionListView: View {
    @Environment(\.modelContext) private var context
    @Environment(RouterPath.self) private var routerPath: RouterPath?
    @Query(filter: #Predicate<UserCollection> { $0.deletedAt == nil },
           sort: \UserCollection.updatedAt, order: .reverse)
    private var collections: [UserCollection]

    @State private var presentedSheet: CollectionListSheet?
    @State private var newCollectionName = ""
    @State private var newCollectionSummary = ""
    @State private var newCollectionColor = Color.blue
    @State private var newCollectionIcon = "📌"

    let commonEmojis = ["📌", "📍", "⭐", "❤️", "🍔", "☕", "🍺", "🍰", "🍜", "🍣", "🍎", "🎒", "🐶", "🐱", "📚", "💻", "🎬", "🎵", "⚽", "🚗", "✈️", "🏖", "🏕", "🗼", "🏰", "♨️", "🛍", "🎁", "🔥", "✨", "💡"]

    private enum CollectionListSheet: Identifiable {
        case create

        var id: String {
            switch self {
            case .create: "create"
            }
        }
    }

    var body: some View {
        List {
            ForEach(collections) { collection in
                Button {
                    TochikanHaptics.selection()
                    routerPath?.navigate(to: .collectionDetail(collection.id))
                } label: {
                    HStack {
                        if UIImage(systemName: collection.systemIconName) != nil {
                            Image(systemName: collection.systemIconName)
                                .foregroundStyle(Color(hex: collection.colorHex))
                                .frame(width: 24)
                        } else {
                            Text(collection.systemIconName)
                                .font(.az(20))
                                .frame(width: 24)
                        }
                        VStack(alignment: .leading) {
                            Text(collection.name)
                                .font(.az(16, .bold))
                            if let summary = collection.summary, !summary.isEmpty {
                                Text(summary)
                                    .font(.az(12))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Text("\((collection.places ?? []).count)件")
                            .font(.az(12))
                            .foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(TochikanPressButtonStyle(scale: 0.985, opacity: 0.96))
                .swipeActions {
                    Button(role: .destructive) {
                        delete(collection)
                    } label: {
                        Label("削除", systemImage: "trash")
                    }
                }
            }
        }
        .navigationTitle("リスト")
        .overlay {
            if collections.isEmpty {
                ContentUnavailableView("リストがありません", systemImage: "list.bullet.clipboard", description: Text("右上の＋ボタンから新しいリストを作成できます"))
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    newCollectionName = ""
                    newCollectionSummary = ""
                    newCollectionColor = .blue
                    newCollectionIcon = "📌"
                    presentedSheet = .create
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(item: $presentedSheet) { _ in
            NavigationStack {
                Form {
                    Section(header: Text("リストの名前")) {
                        TextField("例: カフェまとめ", text: $newCollectionName)
                    }
                    Section(header: Text("リストのテーマ（説明）")) {
                        TextField("例: 作業しやすかったカフェをまとめる", text: $newCollectionSummary)
                    }
                    Section(header: Text("外観（絵文字）")) {
                        ColorPicker("色を選択", selection: $newCollectionColor)
                        HStack {
                            Text("リストの絵文字")
                            Spacer()
                            TextField("絵文字", text: $newCollectionIcon)
                                .onChange(of: newCollectionIcon) { _, newValue in
                                    // 複数文字入力されたら最後の文字にする
                                    if newValue.count > 1 {
                                        newCollectionIcon = String(newValue.suffix(1))
                                    }
                                }
                                .multilineTextAlignment(.trailing)
                                .frame(width: 50)
                                .font(.az(22))
                        }
                        
                        VStack(alignment: .leading) {
                            Text("よく使う絵文字から選ぶ")
                                .font(.az(12))
                                .foregroundStyle(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(commonEmojis, id: \.self) { emoji in
                                        Text(emoji)
                                            .font(.az(28))
                                            .onTapGesture {
                                                newCollectionIcon = emoji
                                            }
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }
                .navigationTitle("新しいリスト")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("キャンセル") { presentedSheet = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("作成") {
                            let name = newCollectionName.trimmingCharacters(in: .whitespaces)
                            if !name.isEmpty {
                                let newCollection = UserCollection(name: name, authorId: LocalIdentity.current)
                                newCollection.summary = newCollectionSummary.trimmingCharacters(in: .whitespaces)
                                newCollection.systemIconName = newCollectionIcon
                                if let hex = newCollectionColor.toHex() {
                                    newCollection.colorHex = hex
                                }
                                context.insert(newCollection)
                                try? context.save()
                                presentedSheet = nil
                            }
                        }
                        .disabled(newCollectionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func delete(_ collection: UserCollection) {
        collection.deletedAt = Date()
        collection.updatedAt = Date()
        try? context.save()
    }
}
