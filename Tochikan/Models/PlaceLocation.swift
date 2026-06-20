import Foundation
import CoreLocation

/// 場所の位置情報。
///
/// 設計の肝:
///   - 緯度経度が「真実の源」。地図 SDK 非依存(MapKit→MapLibre 移行でも不変)。
///   - 住所は逆ジオコーディングの**スナップショット**を非正規化保存する。
///     理由: 逆ジオコーディングは通信必要・レート制限あり・オフラインで失敗する。
///     街歩き中は電波が弱いことがあるため「座標は即保存、住所は後から埋める」。
///   - `subLocality`(町名・丁目)が土地勘育成の集計粒度。
struct PlaceLocation: Codable, Hashable {
    // 機械用(SDK 非依存・真実の源)
    var latitude: Double
    var longitude: Double

    // 人間用・集計用(逆ジオコーディングのスナップショット)
    var name: String?            // POI 名「○○カフェ」
    var adminArea: String?       // 都道府県
    var locality: String?        // 市区町村
    var subLocality: String?     // 町名・丁目 ← 土地勘の粒度
    var formattedAddress: String?

    var geocodeStatus: GeocodeStatus = .pending

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    init(coordinate: CLLocationCoordinate2D) {
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
    }
}
