import CoreLocation
import Foundation
import MapKit

struct MapPlaceCandidate: Identifiable, Sendable, Equatable {
    let id: String
    let name: String
    let latitude: Double
    let longitude: Double
    let distanceMeters: CLLocationDistance
    let mapItemIdentifier: String?
    let pointOfInterestCategory: String?
    let phoneNumber: String?
    let urlString: String?
    let formattedAddress: String?
    let category: PinCategory?

    var chipTitle: String {
        "\(name) \(Int(distanceMeters.rounded()))m"
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var location: PlaceLocation {
        var location = PlaceLocation(coordinate: coordinate)
        location.name = name
        location.formattedAddress = formattedAddress
        location.geocodeStatus = formattedAddress == nil ? .pending : .resolved
        return location
    }
}

enum MapPlaceLookupService {
    static func candidates(near coordinate: CLLocationCoordinate2D,
                           radiusMeters: CLLocationDistance = 30,
                           limit: Int = 25) async -> [MapPlaceCandidate] {
        // MapKit の POI 検索は半径が小さすぎると結果を返さない(一番近い店すら出ない)。
        // 広めに検索して、距離は candidate() 側で radiusMeters に厳密に絞り込む。
        let searchRadius = max(radiusMeters, 500)
        let request = MKLocalPointsOfInterestRequest(center: coordinate, radius: searchRadius)
        // カテゴリで絞らず、半径内の POI を全部拾う(目的の店が漏れないように)。
        request.pointOfInterestFilter = .includingAll

        do {
            let response = try await MKLocalSearch(request: request).start()
            let origin = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            return response.mapItems
                .compactMap { candidate(from: $0, origin: origin, radiusMeters: radiusMeters) }
                .sorted { $0.distanceMeters < $1.distanceMeters }
                .prefix(limit)
                .map { $0 }
        } catch {
            return []
        }
    }

    /// 店名などのテキストで検索する(距離で絞らない)。
    /// 近接候補に出ない遠い店・取りこぼした店を、名前で探して紐付けるための逃げ道。
    static func search(query: String,
                       near coordinate: CLLocationCoordinate2D,
                       limit: Int = 25) async -> [MapPlaceCandidate] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let origin = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let queryVariants = searchQueryVariants(for: trimmed)
        let searchRegions: [CLLocationDistance] = [3_000, 30_000, 80_000]
        var candidates: [MapPlaceCandidate] = []

        searchLoop: for queryVariant in queryVariants {
            for meters in searchRegions {
                let results = await search(query: queryVariant,
                                           near: coordinate,
                                           regionMeters: meters,
                                           origin: origin)
                candidates.append(contentsOf: results)
                if candidates.contains(where: { isStrongMatch($0, queries: queryVariants) }) {
                    break searchLoop
                }
            }
        }

        return deduplicated(candidates)
            .sorted { lhs, rhs in
                let lhsScore = relevanceScore(lhs, queries: queryVariants)
                let rhsScore = relevanceScore(rhs, queries: queryVariants)
                if lhsScore != rhsScore { return lhsScore < rhsScore }
                return lhs.distanceMeters < rhs.distanceMeters
            }
            .prefix(limit)
            .map { $0 }
    }

    private static func search(query: String,
                               near coordinate: CLLocationCoordinate2D,
                               regionMeters: CLLocationDistance,
                               origin: CLLocation) async -> [MapPlaceCandidate] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = .pointOfInterest
        request.region = MKCoordinateRegion(center: coordinate,
                                            latitudinalMeters: regionMeters,
                                            longitudinalMeters: regionMeters)

        do {
            let response = try await MKLocalSearch(request: request).start()
            return response.mapItems
                .compactMap { candidate(from: $0, origin: origin, radiusMeters: .greatestFiniteMagnitude) }
        } catch {
            return []
        }
    }

    private static func deduplicated(_ candidates: [MapPlaceCandidate]) -> [MapPlaceCandidate] {
        var seen = Set<String>()
        var unique: [MapPlaceCandidate] = []

        for candidate in candidates {
            let roundedLatitude = (candidate.latitude * 100_000).rounded() / 100_000
            let roundedLongitude = (candidate.longitude * 100_000).rounded() / 100_000
            let key = candidate.mapItemIdentifier ?? "\(candidate.name)-\(roundedLatitude)-\(roundedLongitude)"
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            unique.append(candidate)
        }

        return unique
    }

    private static func relevanceScore(_ candidate: MapPlaceCandidate, queries: [String]) -> Int {
        queries
            .map { relevanceScore(candidate, query: $0) }
            .min() ?? 4
    }

    private static func relevanceScore(_ candidate: MapPlaceCandidate, query: String) -> Int {
        let candidateName = normalized(candidate.name)
        let query = normalized(query)
        guard !query.isEmpty else { return 4 }

        if candidateName == query { return 0 }
        if candidateName.contains(query) { return 1 }
        if query.contains(candidateName), candidateName.count >= 3 { return 2 }
        return 3
    }

    private static func isStrongMatch(_ candidate: MapPlaceCandidate, queries: [String]) -> Bool {
        relevanceScore(candidate, queries: queries) <= 1
    }

    private static func normalized(_ value: String) -> String {
        value
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "ja_JP"))
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "　", with: "")
    }

    private static func searchQueryVariants(for query: String) -> [String] {
        var variants: [String] = []
        func append(_ value: String?) {
            guard let value else { return }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            guard !variants.contains(where: { normalized($0) == normalized(trimmed) }) else { return }
            variants.append(trimmed)
        }

        append(query)
        append(transformed(query, kCFStringTransformHiraganaKatakana))
        append(transformed(query, kCFStringTransformHiraganaKatakana, reverse: true))
        if containsJapaneseText(query) {
            append(romanized(query))
        }
        return variants
    }

    private static func romanized(_ value: String) -> String? {
        guard let latin = transformed(value, kCFStringTransformToLatin) else { return nil }
        return transformed(latin, kCFStringTransformStripCombiningMarks)?
            .replacingOccurrences(of: "'", with: "")
    }

    private static func transformed(_ value: String, _ transform: CFString, reverse: Bool = false) -> String? {
        let mutable = NSMutableString(string: value)
        guard CFStringTransform(mutable as CFMutableString, nil, transform, reverse) else { return nil }
        let transformed = String(mutable).trimmingCharacters(in: .whitespacesAndNewlines)
        return transformed == value ? nil : transformed
    }

    private static func containsJapaneseText(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            (0x3040...0x30FF).contains(Int(scalar.value)) ||
            (0x4E00...0x9FFF).contains(Int(scalar.value))
        }
    }

    private static func candidate(from item: MKMapItem,
                                  origin: CLLocation,
                                  radiusMeters: CLLocationDistance) -> MapPlaceCandidate? {
        guard let name = item.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return nil
        }

        let location = item.location
        let distance = location.distance(from: origin)
        guard distance <= radiusMeters else { return nil }

        let category = item.pointOfInterestCategory
        let categoryRaw = category?.rawValue
        let identifier = item.identifier?.rawValue
        let fallbackId = "\(name)-\(location.coordinate.latitude)-\(location.coordinate.longitude)"

        return MapPlaceCandidate(
            id: identifier ?? fallbackId,
            name: name,
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            distanceMeters: distance,
            mapItemIdentifier: identifier,
            pointOfInterestCategory: categoryRaw,
            phoneNumber: item.phoneNumber,
            urlString: item.url?.absoluteString,
            formattedAddress: item.address?.fullAddress,
            category: pinCategory(for: category)
        )
    }

    private static func pinCategory(for category: MKPointOfInterestCategory?) -> PinCategory? {
        guard let category else { return nil }
        return PinCategory(mapKitRawValue: category.rawValue)
    }
}
