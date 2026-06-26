import SwiftUI
import SwiftData

struct MagazineListView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<UserCollection> { $0.deletedAt == nil && $0.isMagazine == true })
    private var subscribedCollections: [UserCollection]
    
    private let columns = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16)
    ]
    
    var body: some View {
        List {
            ForEach(mockMagazines) { magazine in
                let isSubscribed = subscribedCollections.contains { $0.magazineId == magazine.id }
                
                HStack {
                    Text(magazine.emoji)
                        .font(.system(size: 20))
                        .frame(width: 24)
                    
                    VStack(alignment: .leading) {
                        Text(magazine.title)
                            .font(.az(16, .bold))
                        Text(magazine.summary)
                            .font(.az(12))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    
                    Spacer()
                    
                    Button(action: {
                        if isSubscribed {
                            unsubscribe(magazine: magazine)
                        } else {
                            subscribe(magazine: magazine)
                        }
                    }) {
                        Image(systemName: isSubscribed ? "heart.fill" : "heart")
                            .foregroundColor(isSubscribed ? .red : .gray)
                            .font(.title2)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 4)
            }
        }
        .navigationTitle("人気リスト")
        .overlay {
            if mockMagazines.isEmpty {
                ContentUnavailableView("現在人気リストはありません", systemImage: "star.slash", description: Text("今後新しい公式リストが追加されます"))
            }
        }
    }
    
    // MARK: - 購読 / 解除 ロジック
    
    private func subscribe(magazine: MockMagazine) {
        // 新しい UserCollection を作成
        let collection = UserCollection(name: magazine.title, authorId: LocalIdentity.current)
        collection.summary = magazine.summary
        collection.systemIconName = magazine.emoji
        collection.colorHex = magazine.colorHex
        collection.isMagazine = true
        collection.magazineId = magazine.id
        collection.magazineCoverImage = magazine.imageName
        
        context.insert(collection)
        
        // マガジン内の Place / Pin を生成
        for mockPlace in magazine.places {
            let location = PlaceLocation(latitude: mockPlace.latitude, longitude: mockPlace.longitude)
            let place = Place(name: mockPlace.name, location: location, authorId: LocalIdentity.current)
            place.sourceKind = .manual
            
            // コレクションに追加
            place.collections?.append(collection)
            context.insert(place)
            
            // Pin（モックの感想）を追加
            let pin = Pin(
                location: location,
                authorId: LocalIdentity.current,
                comment: mockPlace.comment
            )
            pin.place = place
            pin.rememberPlace(place)
            context.insert(pin)
        }
        
        try? context.save()
    }
    
    private func unsubscribe(magazine: MockMagazine) {
        // 該当の UserCollection と、それに紐づく Place/Pin をソフト削除
        guard let collection = subscribedCollections.first(where: { $0.magazineId == magazine.id }) else { return }
        
        collection.deletedAt = Date()
        collection.updatedAt = Date()
        
        if let places = collection.places {
            for place in places {
                place.deletedAt = Date()
                place.updatedAt = Date()
                if let pins = place.pins {
                    for pin in pins {
                        pin.deletedAt = Date()
                        pin.updatedAt = Date()
                    }
                }
            }
        }
        
        try? context.save()
    }
}


