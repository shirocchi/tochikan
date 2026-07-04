import Foundation

enum PublishedSpotIdentity {
    static let locationMatchRadiusMeters = PlaceIdentity.publishedSpotMatchRadiusMeters

    static func key(for spot: PublishedSpot) -> String {
        if let mapItemIdentifier = PlaceIdentity.trimmedIdentifier(spot.mapItemIdentifier), !mapItemIdentifier.isEmpty {
            return "mapkit:\(mapItemIdentifier)"
        }
        if let sourcePlaceId = spot.sourcePlaceId {
            return "place:\(sourcePlaceId.uuidString)"
        }
        return "geo:\(PlaceIdentity.roundedCoordinateComponent(spot.location.latitude)):\(PlaceIdentity.roundedCoordinateComponent(spot.location.longitude)):\(PlaceIdentity.normalizedName(spot.name))"
    }

    static func matches(_ lhs: PublishedSpot, _ rhs: PublishedSpot) -> Bool {
        PlaceIdentity.sameSpot(lhs, rhs)
    }

    static func matchingVisitPin(for spot: PublishedSpot, pins: [Pin]) -> Pin? {
        PlaceIdentity.matchingVisitPin(for: spot, pins: pins)
    }

    static func isVisitEvidence(_ pin: Pin) -> Bool {
        guard pin.authorId == LocalIdentity.current else { return false }
        return pin.isVisitEvidence
    }
}
