import Foundation
import SwiftData

@MainActor
enum PlaceResolver {
    static func resolveOrCreate(
        from candidate: MapPlaceCandidate,
        in places: [Place],
        context: ModelContext,
        authorId: UUID = LocalIdentity.current
    ) -> Place {
        if let existing = PlaceMatching.existingPlace(for: candidate, in: places) {
            refresh(existing, with: candidate)
            return existing
        }

        let place = Place(name: candidate.name, location: candidate.location, authorId: authorId)
        place.category = candidate.category
        place.sourceKind = .mapKitConfirmed
        applyMapKitFacts(from: candidate, to: place)
        context.insert(place)
        return place
    }

    private static func refresh(_ place: Place, with candidate: MapPlaceCandidate) {
        place.deletedAt = nil
        place.updatedAt = Date()

        if place.category == nil {
            place.category = candidate.category
        }
        applyMapKitFacts(from: candidate, to: place)
    }

    private static func applyMapKitFacts(from candidate: MapPlaceCandidate, to place: Place) {
        if place.mapItemIdentifier?.isEmpty != false {
            place.mapItemIdentifier = candidate.mapItemIdentifier
        }
        if place.pointOfInterestCategory?.isEmpty != false {
            place.pointOfInterestCategory = candidate.pointOfInterestCategory
        }
        if place.phoneNumber?.isEmpty != false {
            place.phoneNumber = candidate.phoneNumber
        }
        if place.urlString?.isEmpty != false {
            place.urlString = candidate.urlString
        }
    }
}
