import SwiftUI
import SwiftData
import CoreLocation

struct CollectionDetailView: View {
    @Bindable var collection: UserCollection
    @Environment(\.modelContext) private var context
    
    @State private var showingEditSheet = false
    @State private var editName = ""
    @State private var editSummary = ""
    @State private var editColor = Color.blue
    @State private var editIcon = "📌"
    @State private var publishedListDestination: PublishedListDestination?
    @State private var runDestination: RunDestination?

    @Query(filter: #Predicate<PublishedList> { $0.deletedAt == nil },
           sort: \PublishedList.updatedAt, order: .reverse)
    private var publishedLists: [PublishedList]
    @Query(filter: #Predicate<ListRun> { $0.deletedAt == nil },
           sort: \ListRun.updatedAt, order: .reverse)
    private var runs: [ListRun]
    @Query(filter: #Predicate<SavedPublishedList> { $0.deletedAt == nil },
           sort: \SavedPublishedList.updatedAt, order: .reverse)
    private var savedLists: [SavedPublishedList]
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil },
           sort: \Pin.createdAt, order: .reverse)
    private var pins: [Pin]

    private struct PublishedListDestination: Hashable, Identifiable {
        let id: UUID
    }

    private struct RunDestination: Hashable, Identifiable {
        let id: UUID
    }

    let commonEmojis = ["📌", "📍", "⭐", "❤️", "🍔", "☕", "🍺", "🍰", "🍜", "🍣", "🍎", "🎒", "🐶", "🐱", "📚", "💻", "🎬", "🎵", "⚽", "🚗", "✈️", "🏖", "🏕", "🗼", "🏰", "♨️", "🛍", "🎁", "🔥", "✨", "💡"]

    var body: some View {
        List {
            if let summary = collection.summary, !summary.isEmpty {
                Section {
                    Text(summary)
                        .font(.az(14))
                        .foregroundStyle(.secondary)
                }
            }

            if !activePlaces.isEmpty {
                Section("店") {
                    ForEach(activePlaces.sorted(by: { $0.updatedAt > $1.updatedAt })) { place in
                        NavigationLink(destination: PlaceView(placeId: place.id)) {
                            placeRow(place)
                        }
                    }
                    .onDelete { indexSet in
                        let sorted = activePlaces.sorted(by: { $0.updatedAt > $1.updatedAt })
                        for i in indexSet {
                            let p = sorted[i]
                            collection.places?.removeAll(where: { $0.id == p.id })
                        }
                        collection.updatedAt = Date()
                        try? context.save()
                    }
                }
            } else {
                Text("このリストにはまだ店が登録されていません。")
                    .font(.az(14))
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }

            Section("後続") {
                if let existing = existingPublishedList {
                    NavigationLink {
                        PublishedListDetailView(listId: existing.id)
                    } label: {
                        Label("共有リストを見る", systemImage: "globe.asia.australia.fill")
                    }
                    Button {
                        startRun(for: existing)
                    } label: {
                        Label("マイリストに追加", systemImage: "checkmark.circle")
                    }
                }
                Button {
                    createOrOpenPublishedList()
                } label: {
                    Label(existingPublishedList == nil ? "共有リストを作成" : "共有リストを更新", systemImage: "square.and.arrow.up")
                }
                .disabled(activePlaces.isEmpty)
            }
        }
        .navigationTitle(collection.name)
        .navigationDestination(item: $publishedListDestination) { destination in
            PublishedListDetailView(listId: destination.id)
        }
        .navigationDestination(item: $runDestination) { destination in
            PublishedListRunView(runId: destination.id)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("編集") {
                    showingEditSheet = true
                }
            }
        }
        .sheet(isPresented: $showingEditSheet) {
            NavigationStack {
                Form {
                    Section(header: Text("リストの名前")) {
                        TextField("例: カフェまとめ", text: $editName)
                    }
                    Section(header: Text("リストのテーマ（説明）")) {
                        TextField("例: 作業しやすかったカフェをまとめる", text: $editSummary)
                    }
                    Section(header: Text("外観（絵文字）")) {
                        ColorPicker("色を選択", selection: $editColor)
                        HStack {
                            Text("リストの絵文字")
                            Spacer()
                            TextField("絵文字", text: $editIcon)
                                .onChange(of: editIcon) { _, newValue in
                                    if newValue.count > 1 {
                                        editIcon = String(newValue.suffix(1))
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
                                                editIcon = emoji
                                            }
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }
                .navigationTitle("リストを編集")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("キャンセル") { showingEditSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            let name = editName.trimmingCharacters(in: .whitespaces)
                            if !name.isEmpty {
                                collection.name = name
                                collection.summary = editSummary.trimmingCharacters(in: .whitespaces)
                                collection.systemIconName = editIcon
                                if let hex = editColor.toHex() {
                                    collection.colorHex = hex
                                }
                                collection.updatedAt = Date()
                                do {
                                    try context.save()
                                } catch {
                                    print("CollectionDetailView save error: \(error)")
                                }
                                showingEditSheet = false
                            }
                        }
                        .disabled(editName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .onAppear {
                    editName = collection.name
                    editSummary = collection.summary ?? ""
                    editColor = Color(hex: collection.colorHex)
                    editIcon = collection.systemIconName
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var activePlaces: [Place] {
        (collection.places ?? []).filter { $0.deletedAt == nil }
    }

    private func placeRow(_ place: Place) -> some View {
        let visits = pins.filter { $0.assignedPlaceId == place.id && $0.isVisitEvidence }
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: place.category?.symbolName ?? "fork.knife")
                .font(.az(15, .bold))
                .foregroundStyle(place.category?.tint ?? Color.secondary)
                .frame(width: 32, height: 32)
                .background((place.category?.tint ?? Color.secondary).opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(place.name.isEmpty ? "(名称未設定の店)" : place.name)
                        .font(.az(16, .bold))
                    Spacer(minLength: 8)
                    Text(visits.isEmpty ? "未訪問" : "訪問済み")
                        .font(.az(11, .bold))
                        .foregroundStyle(visits.isEmpty ? Color.secondary : Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background((visits.isEmpty ? Color.secondary : Color.accentColor).opacity(0.12), in: Capsule())
                }
                if let address = place.location.formattedAddress {
                    Text(address)
                        .font(.az(12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if !visits.isEmpty {
                    Text("\(visits.count)回チェックイン")
                        .font(.az(11))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 3)
    }

    private var existingPublishedList: PublishedList? {
        publishedLists.first { $0.sourceCollectionId == collection.id }
    }

    private func createOrOpenPublishedList() {
        let list = existingPublishedList ?? PublishedList(title: collection.name, authorId: LocalIdentity.current)
        if existingPublishedList == nil {
            list.sourceCollectionId = collection.id
            context.insert(list)
        } else {
            for spot in list.activeSpots {
                spot.deletedAt = Date()
                spot.updatedAt = Date()
            }
        }

        list.title = collection.name
        list.summary = collection.summary ?? ""
        list.theme = collection.summary?.isEmpty == false ? (collection.summary ?? "") : collection.name
        list.emoji = collection.systemIconName
        list.colorHex = collection.colorHex
        list.creatorDisplayName = "自分"
        list.creatorHandle = ""
        list.creatorAvatarEmoji = collection.systemIconName
        list.isOfficial = false
        list.state = .ready
        list.updatedAt = Date()

        for place in activePlaces {
            let spot = PublishedSpot(
                name: place.name.isEmpty ? "(名称未設定)" : place.name,
                location: place.location,
                authorId: LocalIdentity.current
            )
            spot.sourcePlaceId = place.id
            spot.publicNote = ""
            spot.category = place.category
            spot.mapItemIdentifier = place.mapItemIdentifier
            spot.pointOfInterestCategory = place.pointOfInterestCategory
            spot.listId = list.id
            spot.list = list
            context.insert(spot)
        }

        try? context.save()
        publishedListDestination = PublishedListDestination(id: list.id)
    }

    private func startRun(for list: PublishedList) {
        let run = PublishedListMembershipStore.ensureAdded(
            list: list,
            savedLists: savedLists,
            runs: runs,
            pins: pins,
            context: context
        )
        runDestination = RunDestination(id: run.id)
    }
}
