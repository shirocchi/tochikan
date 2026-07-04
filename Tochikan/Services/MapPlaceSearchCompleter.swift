import Combine
import CoreLocation
import Foundation
import MapKit

struct MapSearchCompletionSuggestion: Identifiable, Sendable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let searchQuery: String

    var hasSubtitle: Bool {
        !subtitle.isEmpty
    }
}

@MainActor
final class MapPlaceSearchCompleter: NSObject, ObservableObject {
    @Published private(set) var suggestions: [MapSearchCompletionSuggestion] = []
    @Published private(set) var isCompleting = false

    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.pointOfInterest]
        completer.pointOfInterestFilter = .includingAll
    }

    func update(query: String, near coordinate: CLLocationCoordinate2D) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clear()
            return
        }

        completer.region = MKCoordinateRegion(
            center: coordinate,
            latitudinalMeters: 30_000,
            longitudinalMeters: 30_000
        )
        isCompleting = true
        completer.queryFragment = trimmed
    }

    func clear() {
        completer.queryFragment = ""
        suggestions = []
        isCompleting = false
    }
}

extension MapPlaceSearchCompleter: MKLocalSearchCompleterDelegate {
    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let suggestions = completer.results.map { completion in
            let title = completion.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let subtitle = completion.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let searchQuery = subtitle.isEmpty ? title : "\(title) \(subtitle)"
            return MapSearchCompletionSuggestion(
                id: "\(title)|\(subtitle)",
                title: title,
                subtitle: subtitle,
                searchQuery: searchQuery
            )
        }
        .filter { !$0.title.isEmpty }

        Task { @MainActor in
            self.suggestions = suggestions
            self.isCompleting = false
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in
            self.suggestions = []
            self.isCompleting = false
        }
    }
}
