import SwiftUI
import SwiftData

struct CollectionListView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<UserCollection> { $0.deletedAt == nil },
           sort: \UserCollection.updatedAt, order: .reverse)
    private var collections: [UserCollection]

    @State private var showingAddSheet = false
    @State private var newCollectionName = ""
    @State private var newCollectionSummary = ""
    @State private var newCollectionColor = Color.blue
    @State private var newCollectionIcon = "📌"

    let commonEmojis = ["📌", "📍", "⭐", "❤️", "🍔", "☕", "🍺", "🍰", "🍜", "🍣", "🍎", "🎒", "🐶", "🐱", "📚", "💻", "🎬", "🎵", "⚽", "🚗", "✈️", "🏖", "🏕", "🗼", "🏰", "♨️", "🛍", "🎁", "🔥", "✨", "💡"]

    var body: some View {
        List {
            ForEach(collections) { collection in
                NavigationLink(destination: CollectionDetailView(collection: collection)) {
                    HStack {
                        if UIImage(systemName: collection.systemIconName) != nil {
                            Image(systemName: collection.systemIconName)
                                .foregroundStyle(Color(hex: collection.colorHex))
                                .frame(width: 24)
                        } else {
                            Text(collection.systemIconName)
                                .font(.system(size: 20))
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
                    showingAddSheet = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showingAddSheet) {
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
                                .font(.title2)
                        }
                        
                        VStack(alignment: .leading) {
                            Text("よく使う絵文字から選ぶ")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(commonEmojis, id: \.self) { emoji in
                                        Text(emoji)
                                            .font(.title)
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
                        Button("キャンセル") { showingAddSheet = false }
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
                                showingAddSheet = false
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
