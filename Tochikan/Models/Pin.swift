import Foundation
import SwiftData

/// 街歩き中に気づいた場所の記録(アプリの中心エンティティ)。
///
/// 入力は最小(写真+ひとことコメント+位置)、意味づけは AI。
///
/// CloudKit 互換ルール(将来の端末間同期・共有を「追加するだけ」にするため最初から遵守):
///   - 全プロパティに初期値 or optional
///   - @Attribute(.unique) は使わない
///   - リレーションは optional + inverse
///
/// クラウド移行ルール:
///   - id は UUID(連番禁止)
///   - createdAt / updatedAt / deletedAt(ソフト削除)を持つ
///   - 全体 Codable な値で構成(enum は String rawValue)
@Model
final class Pin {
    var id: UUID = UUID()
    var authorId: UUID = UUID()          // 所有者(MVP は匿名ローカル ID)

    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?                  // ソフト削除(同期の差分判定に必要)

    var location: PlaceLocation = PlaceLocation(latitude: 0, longitude: 0)
    var comment: String = ""

    var kind: PinKind = PinKind.memo

    // AI 付与・人が直せるラベル
    var category: PinCategory?
    var categorySource: LabelSource = LabelSource.ai
    var tags: [String] = []
    var tagsSource: LabelSource = LabelSource.ai
    var aiTitle: String?                  // AI 生成の短いタイトル
    var flowerMeaning: String?            // 花の場合の花言葉(AI生成)

    var perspective: Perspective = Perspective.local
    var visibility: Visibility = Visibility.private
    var isFavorite: Bool = false

    // 写真(crop 情報を持てるよう別 @Model)。inverse は Photo.pin。
    @Relationship(deleteRule: .cascade, inverse: \Photo.pin)
    var photos: [Photo]? = []

    // 音声(環境音など)。inverse は AudioClip.pin。
    @Relationship(deleteRule: .cascade, inverse: \AudioClip.pin)
    var audioClips: [AudioClip]? = []

    // 代表写真(1ピン内の複数写真からカバーに選んだ Photo.id)。nil なら先頭を使う。
    var coverPhotoId: UUID?

    // 所属Placeの安定参照。SwiftData relationship の再代入が不安定な場面でもIDで扱えるようにする。
    var placeId: UUID?
    var placeDetached: Bool = false

    // 所属する場所(店)。単発の気づきは nil。inverse は Place.pins。
    var place: Place?

    // 所属する街歩きセッション(時間まとめ)。街歩き OFF で記録した単発ピンは nil。
    // inverse は Walk.pins。安定参照のため place と同型で walkId も持つ。
    var walkId: UUID?
    var walk: Walk?

    init(
        location: PlaceLocation,
        authorId: UUID,
        comment: String = "",
        perspective: Perspective = .local
    ) {
        self.id = UUID()
        self.authorId = authorId
        self.createdAt = Date()
        self.updatedAt = Date()
        self.location = location
        self.comment = comment
        self.perspective = perspective
    }
}

extension Pin {
    var assignedPlaceId: UUID? {
        if let placeId { return placeId }
        if placeDetached { return nil }
        return place?.id
    }

    func rememberPlace(_ place: Place?) {
        placeId = place?.id
        placeDetached = place == nil
    }

    var assignedWalkId: UUID? {
        walkId ?? walk?.id
    }

    func rememberWalk(_ walk: Walk?) {
        self.walk = walk
        self.walkId = walk?.id
    }
}
