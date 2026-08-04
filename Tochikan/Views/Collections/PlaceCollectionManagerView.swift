import SwiftUI
import SwiftData

struct PlaceCollectionManagerView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(filter: #Predicate<UserCollection> { $0.deletedAt == nil },
           sort: \UserCollection.updatedAt, order: .reverse)
    private var collections: [UserCollection]

    let place: Place
    
    @State private var presentedSheet: PlaceCollectionManagerSheet?
    @State private var newListName = ""
    @State private var newListIcon = "📌"
    @State private var newListColor = Color.blue

    private let commonEmojis = ["📌", "📍", "⭐", "❤️", "🍔", "☕", "🍺", "🍰", "🍜", "🍣", "🍎", "🎒", "📚", "💻", "🎬", "🎵", "⚽", "🚗", "✈️", "🏖", "🏕", "🗼", "🏰", "♨️", "🛍", "🎁", "🔥", "✨", "💡"]

    private enum PlaceCollectionManagerSheet: Identifiable {
        case createList

        var id: String {
            switch self {
            case .createList: "createList"
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("『\(place.name)』の保存先")
                        .font(.az(15, .bold))
                        .foregroundStyle(.primary)
                }
                
                if collections.isEmpty {
                    Text("まだリストがありません")
                        .font(.az(13))
                        .foregroundStyle(.secondary)
                }
                ForEach(collections) { collection in
                    let isContained = collection.places?.contains(where: { $0.id == place.id }) ?? false
                    Button {
                        if isContained {
                            collection.places?.removeAll(where: { $0.id == place.id })
                        } else {
                            if collection.places == nil { collection.places = [] }
                            collection.places?.append(place)
                        }
                        collection.updatedAt = Date()
                        try? context.save()
                    } label: {
                        HStack {
                            collectionIcon(collection)
                            Text(collection.name).font(.az(15)).foregroundStyle(.primary)
                            Spacer()
                            if isContained {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                            }
                        }
                    }
                }
            }
            .navigationTitle("リストに保存")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("閉じる") { dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: {
                        newListName = ""
                        newListIcon = "📌"
                        newListColor = .blue
                        presentedSheet = .createList
                    }) {
                        Image(systemName: "plus")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sheet(item: $presentedSheet) { _ in
            NavigationStack {
                Form {
                    Section(header: Text("リストの名前")) {
                        TextField("リストの名前", text: $newListName)
                    }
                    Section(header: Text("リストの色")) {
                        ColorPicker("色を選択", selection: $newListColor)
                    }
                    Section(header: Text("リストの絵文字")) {
                        HStack {
                            Text("絵文字")
                            Spacer()
                            TextField("絵文字", text: $newListIcon)
                                .onChange(of: newListIcon) { _, newValue in
                                    if newValue.count > 1 {
                                        newListIcon = String(newValue.suffix(1))
                                    }
                                }
                                .multilineTextAlignment(.trailing)
                                .frame(width: 50)
                                .font(.az(22))
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(commonEmojis, id: \.self) { emoji in
                                    Text(emoji)
                                        .font(.az(28))
                                        .onTapGesture {
                                            newListIcon = emoji
                                        }
                                }
                            }
                            .padding(.vertical, 4)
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
                            let trimmed = newListName.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty {
                                let newCollection = UserCollection(name: trimmed, authorId: LocalIdentity.current)
                                newCollection.systemIconName = newListIcon
                                if let hex = newListColor.toHex() {
                                    newCollection.colorHex = hex
                                }
                                newCollection.places = [place]
                                place.deletedAt = nil
                                place.updatedAt = Date()
                                context.insert(newCollection)
                                try? context.save()
                                presentedSheet = nil
                            }
                        }
                        .disabled(newListName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    @ViewBuilder
    private func collectionIcon(_ collection: UserCollection) -> some View {
        if UIImage(systemName: collection.systemIconName) != nil {
            Image(systemName: collection.systemIconName)
                .foregroundStyle(Color(hex: collection.colorHex))
                .frame(width: 24)
        } else {
            Text(collection.systemIconName)
                .font(.az(20))
                .frame(width: 24)
        }
    }
}
