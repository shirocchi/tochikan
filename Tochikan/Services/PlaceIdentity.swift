import CoreLocation
import Foundation

enum PlaceIdentity {
    static let nearbyPlaceMatchRadiusMeters: CLLocationDistance = 30
    static let tightLocationMatchRadiusMeters: CLLocationDistance = 12
    static let publishedSpotMatchRadiusMeters: CLLocationDistance = 50

    static func samePlace(_ lhs: Place, _ rhs: Place) -> Bool {
        if sameMapItemIdentifier(lhs.mapItemIdentifier, rhs.mapItemIdentifier) {
            return true
        }

        let distance = distance(from: lhs.location, to: rhs.location)
        guard distance <= nearbyPlaceMatchRadiusMeters else { return false }
        guard namesMatch(lhs.name, rhs.name) else { return false }

        if sameCategory(lhs.pointOfInterestCategory, rhs.pointOfInterestCategory) {
            return true
        }

        return distance <= tightLocationMatchRadiusMeters
    }

    static func samePlace(_ place: Place, _ candidate: MapPlaceCandidate) -> Bool {
        if sameMapItemIdentifier(place.mapItemIdentifier, candidate.mapItemIdentifier) {
            return true
        }

        let distance = distance(from: place.location, to: candidate.location)
        guard distance <= nearbyPlaceMatchRadiusMeters else { return false }
        guard namesMatch(place.name, candidate.name) else { return false }

        if sameCategory(place.pointOfInterestCategory, candidate.pointOfInterestCategory) {
            return true
        }

        return distance <= tightLocationMatchRadiusMeters
    }

    static func sameSpot(_ lhs: PublishedSpot, _ rhs: PublishedSpot) -> Bool {
        if sameMapItemIdentifier(lhs.mapItemIdentifier, rhs.mapItemIdentifier) {
            return true
        }

        if let lhsSourcePlaceId = lhs.sourcePlaceId,
           let rhsSourcePlaceId = rhs.sourcePlaceId,
           lhsSourcePlaceId == rhsSourcePlaceId {
            return true
        }

        guard namesMatch(lhs.name, rhs.name) else { return false }
        return distance(from: lhs.location, to: rhs.location) <= publishedSpotMatchRadiusMeters
    }

    static func spot(_ spot: PublishedSpot, matches place: Place) -> Bool {
        if let sourcePlaceId = spot.sourcePlaceId, sourcePlaceId == place.id {
            return true
        }

        if sameMapItemIdentifier(spot.mapItemIdentifier, place.mapItemIdentifier) {
            return true
        }

        let distance = distance(from: spot.location, to: place.location)
        guard distance <= nearbyPlaceMatchRadiusMeters else { return false }
        guard namesMatch(spot.name, place.name) else { return false }

        if sameCategory(spot.pointOfInterestCategory, place.pointOfInterestCategory) {
            return true
        }

        return distance <= tightLocationMatchRadiusMeters
    }

    static func spot(_ spot: PublishedSpot, matches pin: Pin) -> Bool {
        if let sourcePlaceId = spot.sourcePlaceId,
           pin.assignedPlaceId == sourcePlaceId {
            return true
        }

        if let place = pin.place, Self.spot(spot, matches: place) {
            return true
        }

        let pinDistance = distance(from: spot.location, to: pin.location)
        if namesMatch(spot.name, displayName(for: pin)),
           pinDistance <= publishedSpotMatchRadiusMeters {
            return true
        }

        return pin.assignedPlaceId == nil && pinDistance <= tightLocationMatchRadiusMeters
    }

    static func matchingVisitPin(for spot: PublishedSpot, pins: [Pin]) -> Pin? {
        pins.first { pin in
            pin.authorId == LocalIdentity.current &&
            pin.isVisitEvidence &&
            Self.spot(spot, matches: pin)
        }
    }

    static func distance(from lhs: Place, to rhs: Place) -> CLLocationDistance {
        distance(from: lhs.location, to: rhs.location)
    }

    static func distance(from lhs: PlaceLocation, to rhs: PlaceLocation) -> CLLocationDistance {
        CLLocation(latitude: lhs.latitude, longitude: lhs.longitude)
            .distance(from: CLLocation(latitude: rhs.latitude, longitude: rhs.longitude))
    }

    static func normalizedName(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "ja_JP"))
            .replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
    }

    static func trimmedIdentifier(_ value: String?) -> String? {
        value?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func roundedCoordinateComponent(_ value: Double) -> String {
        String(format: "%.5f", value)
    }

    private static func namesMatch(_ lhs: String, _ rhs: String) -> Bool {
        let lhs = normalizedName(lhs)
        let rhs = normalizedName(rhs)
        return !lhs.isEmpty && lhs == rhs
    }

    private static func displayName(for pin: Pin) -> String {
        if let title = pin.aiTitle, !title.isEmpty { return title }
        return pin.comment
    }

    private static func sameMapItemIdentifier(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let lhs = trimmedIdentifier(lhs),
              let rhs = trimmedIdentifier(rhs),
              !lhs.isEmpty else {
            return false
        }
        return lhs == rhs
    }

    private static func sameCategory(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let lhs = trimmedIdentifier(lhs),
              let rhs = trimmedIdentifier(rhs),
              !lhs.isEmpty else {
            return false
        }
        return lhs == rhs
    }
}
