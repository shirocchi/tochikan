import Foundation
import CoreLocation

/// Place(店・場所)へのまとめロジック。
///
/// 決定事項:
///   - 近接半径 50m 以内の既存 Place / 未所属 Pin を「まとめ候補」として提示する。
///   - まとめは **提案 + ユーザー確定**(自動結合はしない)。誤結合を防ぐ。
///   - 未所属ピン同士をまとめるときは、その場で新規 Place を作って両方を入れる。
///   - Place の代表写真は **最新ピンの代表写真**(手動上書き = place.coverPhotoId が優先)。
///   - (将来)共有で件数が増えたら郵便番号レイヤーで粗くまとめる。今はスキップ。
enum PlaceGrouping {

    /// 「近く」と見なす半径(メートル)。
    static let nearbyRadiusMeters: CLLocationDistance = 50

    /// あるピンの位置に対するまとめ候補。
    struct Candidates {
        /// 近接する既存 Place(優先的に提示)。
        var places: [Place]
        /// 近接するが Place 未所属のピン(これらと新規 Place を作れる)。
        var looseNearbyPins: [Pin]

        var isEmpty: Bool { places.isEmpty && looseNearbyPins.isEmpty }
    }

    /// 指定座標の近くにある「まとめ候補」を距離の近い順で返す。
    static func candidates(
        near coordinate: CLLocationCoordinate2D,
        places: [Place],
        pins: [Pin],
        radius: CLLocationDistance = nearbyRadiusMeters
    ) -> Candidates {
        let origin = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)

        func distance(_ loc: PlaceLocation) -> CLLocationDistance {
            CLLocation(latitude: loc.latitude, longitude: loc.longitude).distance(from: origin)
        }

        let nearPlaces = places
            .filter { $0.deletedAt == nil && distance($0.location) <= radius }
            .sorted { distance($0.location) < distance($1.location) }

        let nearLoosePins = pins
            .filter { $0.deletedAt == nil && $0.assignedPlaceId == nil && distance($0.location) <= radius }
            .sorted { distance($0.location) < distance($1.location) }

        return Candidates(places: nearPlaces, looseNearbyPins: nearLoosePins)
    }

    /// Place の「表示すべき代表写真」を解決する。
    /// 手動指定(place.coverPhotoId)があればそれを優先。
    /// 無ければ最新ピン(createdAt 降順)の代表写真 → その先頭写真の順に探す。
    static func resolveCoverPhotoId(for place: Place) -> UUID? {
        if let manual = place.coverPhotoId { return manual }

        let pins = (place.pins ?? [])
            .filter { $0.deletedAt == nil }
            .sorted { $0.createdAt > $1.createdAt }

        for pin in pins {
            if let cover = pin.coverPhotoId { return cover }
            if let first = (pin.photos ?? []).sorted(by: { $0.order < $1.order }).first {
                return first.id
            }
        }
        return nil
    }
}
