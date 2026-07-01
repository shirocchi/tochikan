import Foundation

// 全データの書き出し/読み込み用 DTO(JSON)。
// 写真・音声は base64 で埋め込み、1ファイルで完結(バックアップ・端末移行用)。

struct ExportBundle: Codable {
    var version: Int = 2
    var exportedAt: Date = Date()
    var places: [PlaceDTO]
    var pins: [PinDTO]
    var collections: [UserCollectionDTO]
    var diaries: [DailyDiaryDTO]
    var publishedLists: [PublishedListDTO]
    var savedPublishedLists: [SavedPublishedListDTO]
    var listRuns: [ListRunDTO]
    var publishedListReviews: [PublishedListReviewDTO]

    init(places: [PlaceDTO],
         pins: [PinDTO],
         collections: [UserCollectionDTO] = [],
         diaries: [DailyDiaryDTO] = [],
         publishedLists: [PublishedListDTO] = [],
         savedPublishedLists: [SavedPublishedListDTO] = [],
         listRuns: [ListRunDTO] = [],
         publishedListReviews: [PublishedListReviewDTO] = []) {
        self.places = places
        self.pins = pins
        self.collections = collections
        self.diaries = diaries
        self.publishedLists = publishedLists
        self.savedPublishedLists = savedPublishedLists
        self.listRuns = listRuns
        self.publishedListReviews = publishedListReviews
    }

    enum CodingKeys: String, CodingKey {
        case version
        case exportedAt
        case places
        case pins
        case collections
        case diaries
        case publishedLists
        case savedPublishedLists
        case listRuns
        case publishedListReviews
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        exportedAt = try container.decodeIfPresent(Date.self, forKey: .exportedAt) ?? Date()
        places = try container.decode([PlaceDTO].self, forKey: .places)
        pins = try container.decode([PinDTO].self, forKey: .pins)
        collections = try container.decodeIfPresent([UserCollectionDTO].self, forKey: .collections) ?? []
        diaries = try container.decodeIfPresent([DailyDiaryDTO].self, forKey: .diaries) ?? []
        publishedLists = try container.decodeIfPresent([PublishedListDTO].self, forKey: .publishedLists) ?? []
        savedPublishedLists = try container.decodeIfPresent([SavedPublishedListDTO].self, forKey: .savedPublishedLists) ?? []
        listRuns = try container.decodeIfPresent([ListRunDTO].self, forKey: .listRuns) ?? []
        publishedListReviews = try container.decodeIfPresent([PublishedListReviewDTO].self, forKey: .publishedListReviews) ?? []
    }
}

struct PlaceDTO: Codable {
    var id: UUID
    var authorId: UUID
    var createdAt: Date
    var updatedAt: Date
    var name: String
    var location: PlaceLocation
    var category: String?
    var coverPhotoId: UUID?
    var source: String?
    var mapItemIdentifier: String?
    var pointOfInterestCategory: String?
    var phoneNumber: String?
    var urlString: String?
}

struct PinDTO: Codable {
    var id: UUID
    var authorId: UUID
    var createdAt: Date
    var updatedAt: Date
    var placeId: UUID?
    var location: PlaceLocation
    var comment: String
    var companions: [String]?
    var kind: String
    var category: String?
    var tags: [String]
    var aiTitle: String?
    var flowerMeaning: String?
    var perspective: String
    var visibility: String
    var isFavorite: Bool
    var coverPhotoId: UUID?
    var photos: [PhotoDTO]
    var audioClips: [AudioDTO]
    var videoClips: [VideoDTO]?
}

struct PhotoDTO: Codable {
    var id: UUID
    var captureStyle: String
    var pairId: UUID?
    var isDithered: Bool?
    var order: Int
    var width: Int
    var height: Int
    var dataBase64: String
}

struct AudioDTO: Codable {
    var id: UUID
    var order: Int
    var duration: Double
    var title: String?
    var dataBase64: String
}

struct VideoDTO: Codable {
    var id: UUID
    var order: Int
    var duration: Double
    var width: Int
    var height: Int
    var dataBase64: String
}

struct UserCollectionDTO: Codable {
    var id: UUID
    var authorId: UUID
    var createdAt: Date
    var updatedAt: Date
    var name: String
    var summary: String?
    var systemIconName: String
    var colorHex: String
    var isMagazine: Bool
    var magazineId: String?
    var magazineCoverImage: String?
    var placeIds: [UUID]
}

struct DailyDiaryDTO: Codable {
    var id: UUID
    var date: Date
    var text: String
    var createdAt: Date
    var updatedAt: Date
}

struct PublishedListDTO: Codable {
    var id: UUID
    var authorId: UUID
    var createdAt: Date
    var updatedAt: Date
    var title: String
    var summary: String
    var theme: String
    var emoji: String
    var colorHex: String
    var sourceCollectionId: UUID?
    var externalSourceId: String?
    var creatorDisplayName: String?
    var creatorHandle: String?
    var creatorAvatarEmoji: String?
    var isOfficial: Bool?
    var publicationState: String
    var publishedAt: Date?
    var publicRecordName: String?
    var currentPublicVersionRecordName: String?
    var publicVersionNumber: Int?
    var spots: [PublishedSpotDTO]
}

struct PublishedSpotDTO: Codable {
    var id: UUID
    var authorId: UUID
    var createdAt: Date
    var updatedAt: Date
    var sourcePlaceId: UUID?
    var name: String
    var publicNote: String
    var location: PlaceLocation
    var category: String?
    var mapItemIdentifier: String?
    var pointOfInterestCategory: String?
    var listId: UUID?
}

struct SavedPublishedListDTO: Codable {
    var id: UUID
    var authorId: UUID
    var createdAt: Date
    var updatedAt: Date
    var listId: UUID?
    var titleSnapshot: String
    var summarySnapshot: String
    var emojiSnapshot: String
    var colorHexSnapshot: String
}

struct ListRunDTO: Codable {
    var id: UUID
    var authorId: UUID
    var createdAt: Date
    var updatedAt: Date
    var listId: UUID?
    var titleSnapshot: String
    var startedAt: Date
    var completedAt: Date?
    var isMapVisible: Bool?
    var archivedAt: Date?
    var mapAddedAt: Date?
    var checkIns: [SpotCheckInDTO]
}

struct SpotCheckInDTO: Codable {
    var id: UUID
    var authorId: UUID
    var createdAt: Date
    var updatedAt: Date
    var runId: UUID?
    var spotId: UUID
    var localPinId: UUID?
    var checkedInAt: Date
}

struct PublishedListReviewDTO: Codable {
    var id: UUID
    var authorId: UUID
    var createdAt: Date
    var updatedAt: Date
    var listId: UUID?
    var rating: Int
    var comment: String
}
