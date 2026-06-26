import Foundation
import SwiftData

/// 店・場所。複数の `Pin`(訪問・気づき)を束ねる上位エンティティ。
///
/// 「同じお店の写真をまとめる」「代表写真を選ぶ」「いつ行ったかの訪問履歴を残す」を満たす。
/// 将来のカレンダー振り返り・テーマ別まとめと相性が良い。
///
/// Pin は Place に所属しなくてもよい(place は optional)。単発の気づきはそのまま Pin 単体で持つ。
///
/// CloudKit 互換ルール遵守(全プロパティに初期値/optional、unique 制約なし、リレーションは optional + inverse)。
@Model
final class Place {
    var id: UUID = UUID()
    var authorId: UUID = UUID()

    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    var name: String = ""                       // 店名・場所名
    var location: PlaceLocation = PlaceLocation(latitude: 0, longitude: 0)  // 代表座標
    var category: PinCategory?
    var source: String = PlaceSource.manual.rawValue

    // MapKit 由来の事実情報。感想や料理ジャンルは Note / user tags 側で扱う。
    var mapItemIdentifier: String?
    var pointOfInterestCategory: String?
    var phoneNumber: String?
    var urlString: String?

    // 代表写真。所属 Pin 群の写真の中から選んだ Photo.id(緩い参照)。nil なら自動選択。
    var coverPhotoId: UUID?

    // 所属する Pin 群(訪問・気づき)。Place 削除時は Pin を消さず ungroup(.nullify)。
    @Relationship(deleteRule: .nullify, inverse: \Pin.place)
    var pins: [Pin]? = []

    // この Place が登録されているカスタムリスト(コレクション)。
    var collections: [UserCollection]? = []

    init(name: String, location: PlaceLocation, authorId: UUID) {
        self.id = UUID()
        self.authorId = authorId
        self.createdAt = Date()
        self.updatedAt = Date()
        self.name = name
        self.location = location
    }
}

extension Place {
    var sourceKind: PlaceSource {
        get { PlaceSource(rawValue: source) ?? .manual }
        set { source = newValue.rawValue }
    }
}
