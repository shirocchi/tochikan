import Foundation
import CoreLocation

/// 逆ジオコーディング(座標→住所)。
///
/// 保存後にバックグラウンドで実行し、PlaceLocation の住所スナップショットを埋める。
/// 通信失敗(オフライン等)時は geocodeStatus=.failed にして後でリトライ可能にする。
enum GeocodingService {
    /// 既存の PlaceLocation に住所を埋めた新しいコピーを返す。座標は保持。
    static func filledLocation(from location: PlaceLocation) async -> PlaceLocation {
        var result = location
        let clLocation = CLLocation(latitude: location.latitude, longitude: location.longitude)
        let geocoder = CLGeocoder()
        let locale = Locale(identifier: "ja_JP")

        do {
            let placemarks: [CLPlacemark] = try await withCheckedThrowingContinuation { cont in
                geocoder.reverseGeocodeLocation(clLocation, preferredLocale: locale) { marks, error in
                    if let error { cont.resume(throwing: error) }
                    else { cont.resume(returning: marks ?? []) }
                }
            }
            if let pm = placemarks.first {
                result.name = pm.name
                result.adminArea = pm.administrativeArea
                result.locality = pm.locality
                result.subLocality = pm.subLocality
                result.formattedAddress = composeAddress(pm)
                result.geocodeStatus = .resolved
            } else {
                result.geocodeStatus = .failed
            }
        } catch {
            result.geocodeStatus = .failed
        }
        return result
    }

    private static func composeAddress(_ pm: CLPlacemark) -> String {
        // 日本の住所順(都道府県→市区町村→町名)で組み立て。
        let parts = [pm.administrativeArea, pm.locality, pm.subLocality, pm.thoroughfare]
            .compactMap { $0 }
        return parts.joined()
    }
}
