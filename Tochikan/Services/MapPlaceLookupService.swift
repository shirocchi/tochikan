import CoreLocation
import Foundation
import MapKit

struct MapPlaceCandidate: Identifiable, Sendable {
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
                           radiusMeters: CLLocationDistance = 150,
                           limit: Int = 8) async -> [MapPlaceCandidate] {
        let request = MKLocalPointsOfInterestRequest(center: coordinate, radius: radiusMeters)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: searchableCategories)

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

    private static let searchableCategories: [MKPointOfInterestCategory] = PinCategory.searchableMapKitCategories.compactMap(\.mapKitCategory)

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
