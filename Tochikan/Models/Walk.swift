import Foundation
import SwiftData

/// 街歩きセッション(外出 1 回)。`Pin`(気づき)を **時間で** 束ねる上位エンティティ。
///
/// Place が「同じ場所」を空間で束ねるのに対し、Walk は「ひと続きの外出」を時間で束ねる。
/// 巡った Place は所属ピンの place を集約して **導出** する(Walk→Place の直接参照は持たない)。
///
/// 所属の決め方: 街歩きモード ON 中に記録したピンを自動所属(pin.walk をセット)。
/// 街歩き OFF で記録した単発ピンはどの Walk にも属さない。
///
/// CloudKit 互換ルール遵守(全プロパティに初期値/optional、unique 制約なし、
/// リレーションは optional + inverse、enum は String rawValue)。
@Model
final class Walk {
    var id: UUID = UUID()
    var authorId: UUID = UUID()

    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    var startedAt: Date = Date()
    var endedAt: Date?

    var title: String = ""                       // 自動生成・編集可
    var visibility: String = Visibility.private.rawValue

    // 代表写真。所属ピン群の写真から選んだ Photo.id(緩い参照)。nil なら自動選択。
    var coverPhotoId: UUID?

    // 所属する Pin 群。Walk 削除時は Pin を消さず ungroup(.nullify)。
    @Relationship(deleteRule: .nullify, inverse: \Pin.walk)
    var pins: [Pin]? = []

    init(authorId: UUID, startedAt: Date = Date()) {
        self.id = UUID()
        self.authorId = authorId
        self.createdAt = Date()
        self.updatedAt = Date()
        self.startedAt = startedAt
    }
}

extension Walk {
    var visibilityKind: Visibility {
        get { Visibility(rawValue: visibility) ?? .private }
        set { visibility = newValue.rawValue }
    }

    /// 削除されていない所属ピン(新しい順)。
    var activePins: [Pin] {
        (pins ?? [])
            .filter { $0.deletedAt == nil }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// この街歩きで巡った Place(所属ピンの place を重複排除して導出)。
    var visitedPlaces: [Place] {
        var seen = Set<UUID>()
        var result: [Place] = []
        for pin in activePins {
            guard let place = pin.place, place.deletedAt == nil else { continue }
            if seen.insert(place.id).inserted { result.append(place) }
        }
        return result
    }

    /// 表示用タイトル。手動設定が無ければ「日付 + 主な町名 + 件数」で組み立てる。
    var displayTitle: String {
        if !title.isEmpty { return title }
        let df = DateFormatter()
        df.locale = Locale(identifier: "ja_JP")
        df.dateFormat = "M/d"
        let date = df.string(from: startedAt)
        let area = dominantArea
        let count = activePins.count
        if let area { return "\(date) \(area) \(count)件" }
        return "\(date) の街歩き \(count)件"
    }

    /// 所属ピンで最も多い町名(subLocality)。土地勘の集計粒度。
    private var dominantArea: String? {
        let areas = activePins.compactMap { $0.location.subLocality }
        guard !areas.isEmpty else { return nil }
        let counts = Dictionary(grouping: areas, by: { $0 }).mapValues(\.count)
        return counts.max { $0.value < $1.value }?.key
    }
}
