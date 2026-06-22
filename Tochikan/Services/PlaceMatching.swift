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
        if let placeIdentifier = place.mapItemIdentifier,
           let candidateIdentifier = candidate.mapItemIdentifier,
           !placeIdentifier.isEmpty,
           placeIdentifier == candidateIdentifier {
            return true
        }

        let distance = distance(from: place, toLatitude: candidate.latitude, longitude: candidate.longitude)
        guard distance <= 30 else { return false }

        let placeName = normalizedName(place.name)
        let candidateName = normalizedName(candidate.name)
        guard !placeName.isEmpty, placeName == candidateName else { return false }

        if let placeCategory = place.pointOfInterestCategory,
           let candidateCategory = candidate.pointOfInterestCategory,
           placeCategory == candidateCategory {
            return true
        }

        return distance <= 12
    }

    static func isSamePlace(_ lhs: Place, _ rhs: Place) -> Bool {
        if let lhsIdentifier = lhs.mapItemIdentifier,
           let rhsIdentifier = rhs.mapItemIdentifier,
           !lhsIdentifier.isEmpty,
           lhsIdentifier == rhsIdentifier {
            return true
        }

        let distance = distance(from: lhs, to: rhs)
        guard distance <= 30 else { return false }

        let lhsName = normalizedName(lhs.name)
        let rhsName = normalizedName(rhs.name)
        guard !lhsName.isEmpty, lhsName == rhsName else { return false }

        if let lhsCategory = lhs.pointOfInterestCategory,
           let rhsCategory = rhs.pointOfInterestCategory,
           lhsCategory == rhsCategory {
            return true
        }

        return distance <= 12
    }

    static func distance(from lhs: Place, to rhs: Place) -> CLLocationDistance {
        distance(from: lhs, toLatitude: rhs.location.latitude, longitude: rhs.location.longitude)
    }

    static func normalizedName(_ name: String) -> String {
        name
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func distance(from place: Place, toLatitude latitude: Double, longitude: Double) -> CLLocationDistance {
        CLLocation(latitude: place.location.latitude, longitude: place.location.longitude)
            .distance(from: CLLocation(latitude: latitude, longitude: longitude))
    }
}
