import CoreLocation
import Foundation

enum PublishedSpotIdentity {
    static let locationMatchRadiusMeters: CLLocationDistance = 50

    static func key(for spot: PublishedSpot) -> String {
        if let mapItemIdentifier = trimmed(spot.mapItemIdentifier), !mapItemIdentifier.isEmpty {
            return "mapkit:\(mapItemIdentifier)"
        }
        if let sourcePlaceId = spot.sourcePlaceId {
            return "place:\(sourcePlaceId.uuidString)"
        }
        return "geo:\(rounded(spot.location.latitude)):\(rounded(spot.location.longitude)):\(normalizedName(spot.name))"
    }

    static func matches(_ lhs: PublishedSpot, _ rhs: PublishedSpot) -> Bool {
        if let lhsMapItemIdentifier = trimmed(lhs.mapItemIdentifier),
           let rhsMapItemIdentifier = trimmed(rhs.mapItemIdentifier),
           !lhsMapItemIdentifier.isEmpty,
           lhsMapItemIdentifier == rhsMapItemIdentifier {
            return true
        }

        if let lhsSourcePlaceId = lhs.sourcePlaceId,
           let rhsSourcePlaceId = rhs.sourcePlaceId,
           lhsSourcePlaceId == rhsSourcePlaceId {
            return true
        }

        guard normalizedName(lhs.name) == normalizedName(rhs.name) else { return false }
        let lhsLocation = CLLocation(latitude: lhs.location.latitude, longitude: lhs.location.longitude)
        let rhsLocation = CLLocation(latitude: rhs.location.latitude, longitude: rhs.location.longitude)
        return lhsLocation.distance(from: rhsLocation) <= locationMatchRadiusMeters
    }

    static func matchingVisitPin(for spot: PublishedSpot, pins: [Pin]) -> Pin? {
        let candidates = pins.filter(isVisitEvidence)

        if let sourcePlaceId = spot.sourcePlaceId,
           let exactPlacePin = candidates.first(where: { $0.assignedPlaceId == sourcePlaceId }) {
            return exactPlacePin
        }

        let target = CLLocation(latitude: spot.location.latitude, longitude: spot.location.longitude)
        return candidates.first { pin in
            let pinLocation = CLLocation(latitude: pin.location.latitude, longitude: pin.location.longitude)
            return pinLocation.distance(from: target) <= locationMatchRadiusMeters
        }
    }

    static func isVisitEvidence(_ pin: Pin) -> Bool {
        guard pin.authorId == LocalIdentity.current else { return false }
        return pin.isVisitEvidence
    }

    private static func trimmed(_ value: String?) -> String? {
        value?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalizedName(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }

    private static func rounded(_ value: Double) -> String {
        String(format: "%.5f", value)
    }
}
