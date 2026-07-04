import CoreLocation
import Foundation

enum PlaceMatching {
    static func existingPlace(for candidate: MapPlaceCandidate, in places: [Place]) -> Place? {
        places.first { isSameMapPlace($0, candidate) }
    }

    static func duplicatePlaces(for place: Place, in places: [Place]) -> [Place] {
        places
            .filter { $0.id != place.id && $0.deletedAt == nil && isSamePlace(place, $0) }
            .sorted { distance(from: place, to: $0) < distance(from: place, to: $1) }
    }

    static func isSameMapPlace(_ place: Place, _ candidate: MapPlaceCandidate) -> Bool {
        PlaceIdentity.samePlace(place, candidate)
    }

    static func isSamePlace(_ lhs: Place, _ rhs: Place) -> Bool {
        PlaceIdentity.samePlace(lhs, rhs)
    }

    static func distance(from lhs: Place, to rhs: Place) -> CLLocationDistance {
        PlaceIdentity.distance(from: lhs, to: rhs)
    }

    static func normalizedName(_ name: String) -> String {
        PlaceIdentity.normalizedName(name)
    }
}
