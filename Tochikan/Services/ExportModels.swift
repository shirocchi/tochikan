import Foundation

// 全データの書き出し/読み込み用 DTO(JSON)。
// 写真・音声は base64 で埋め込み、1ファイルで完結(バックアップ・端末移行用)。

struct ExportBundle: Codable {
    var version: Int = 1
    var exportedAt: Date = Date()
    var places: [PlaceDTO]
    var pins: [PinDTO]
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
