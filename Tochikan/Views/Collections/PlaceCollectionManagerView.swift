import SwiftUI
import SwiftData

struct PlaceCollectionManagerView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(filter: #Predicate<UserCollection> { $0.deletedAt == nil },
           sort: \UserCollection.updatedAt, order: .reverse)
    private var collections: [UserCollection]

    let place: Place
    
    @State private var showingNewListAlert = false
    @State private var newListName = ""
    @State private var newListIcon = "list.bullet.rectangle"
    @State private var newListColor = Color.blue

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("『\(place.name)』をリストに追加します")
                        .font(.az(15, .bold))
                        .foregroundStyle(.primary)
                }
                
                if collections.isEmpty {
                    Text("まだリストがありません。\n(右上の＋ボタンから新しいリストを作成できます)")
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
                            Image(systemName: collection.systemIconName)
                                .foregroundStyle(Color(hex: collection.colorHex))
                            Text(collection.name).font(.az(15)).foregroundStyle(.primary)
                            Spacer()
                            if isContained {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                            }
                        }
                    }
                }
            }
            .navigationTitle("リストの管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("閉じる") { dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: {
                        newListName = ""
                        showingNewListAlert = true
                    }) {
                        Image(systemName: "plus")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $showingNewListAlert) {
            NavigationStack {
                Form {
                    Section(header: Text("リストの名前")) {
                        TextField("リストの名前", text: $newListName)
                    }
                    Section(header: Text("リストの色")) {
                        ColorPicker("色を選択", selection: $newListColor)
                    }
                }
                .navigationTitle("新しいリスト")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("キャンセル") { showingNewListAlert = false }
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
                                context.insert(newCollection)
                                try? context.save()
                                showingNewListAlert = false
                            }
                        }
                        .disabled(newListName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .presentationDetents([.height(300)])
        }
    }
}
