import SwiftUI
import SwiftData
import MapKit

struct MapSearchOverlay: View {
    @Environment(\.modelContext) private var context
    @Environment(LocationManager.self) private var locationManager
    @Query(filter: #Predicate<Place> { $0.deletedAt == nil })
    private var allPlaces: [Place]

    @State private var searchQuery = ""
    @Binding var searchResults: [MapPlaceCandidate]
    @State private var isSearching = false
    @StateObject private var searchCompleter = MapPlaceSearchCompleter()
    @State private var searchTask: Task<Void, Never>?
    @State private var submittedSearchQuery = ""
    @State private var selectedPlace: Place?
    @State private var showingCollectionSheet = false
    
    @Binding var isSearchActive: Bool
    @Binding var selectedSearchCandidate: MapPlaceCandidate?
    let mapCenter: CLLocationCoordinate2D?
    
    @Binding var camera: MapCameraPosition

    var body: some View {
        VStack(spacing: 0) {
            // 検索バー
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("行きたい店を検索", text: $searchQuery)
                    .submitLabel(.search)
                    .onChange(of: searchQuery) { _, newValue in
                        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { isSearchActive = true }
                        if trimmed != submittedSearchQuery {
                            searchTask?.cancel()
                            isSearching = false
                            searchResults = []
                        }
                        if trimmed.isEmpty {
                            submittedSearchQuery = ""
                            searchCompleter.clear()
                            isSearchActive = false
                        }
                    }
                    .onSubmit {
                        performSearch()
                    }
                if isSearching {
                    ProgressView()
                        .controlSize(.small)
                }
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                        searchResults = []
                        isSearchActive = false
                        isSearching = false
                        submittedSearchQuery = ""
                        searchTask?.cancel()
                        searchCompleter.clear()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .shadow(color: .black.opacity(0.1), radius: 5, y: 2)
            .padding(.horizontal)
            .padding(.top, 16)

            if showsSearchPanel {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if searchResults.isEmpty {
                            ForEach(searchSuggestions) { suggestion in
                                Button {
                                    searchQuery = suggestion.title
                                    performSearch(queryOverride: suggestion.searchQuery)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "magnifyingglass")
                                            .font(.az(14, .semibold))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 22)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(suggestion.title)
                                                .font(.az(15, .bold))
                                                .foregroundStyle(.primary)
                                            if suggestion.hasSubtitle {
                                                Text(suggestion.subtitle)
                                                    .font(.az(12))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        Spacer()
                                    }
                                    .padding(.horizontal)
                                    .padding(.vertical, 12)
                                }
                                .buttonStyle(.plain)
                                Divider().padding(.leading)
                            }
                        } else {
                            ForEach(searchResults, id: \.id) { candidate in
                                VStack(spacing: 0) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(candidate.name)
                                                .font(.az(15, .bold))
                                            if let addr = candidate.formattedAddress {
                                                Text(addr)
                                                    .font(.az(12))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                            Text(String(format: "%.0fm", candidate.distanceMeters))
                                                .font(.az(11))
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Button {
                                            handleAddToCollection(candidate)
                                        } label: {
                                            Text("保存")
                                                .font(.az(12, .bold))
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .background(Color.accentColor)
                                                .foregroundStyle(.white)
                                                .clipShape(Capsule())
                                        }
                                    }
                                    .padding(.horizontal)
                                    .padding(.vertical, 12)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        handleAddToCollection(candidate)
                                    }
                                    Divider().padding(.leading)
                                }
                                .background(Color(.systemBackground).opacity(0.95))
                            }
                        }
                    }
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .shadow(color: .black.opacity(0.1), radius: 5, y: 2)
                    .padding(.horizontal)
                    .padding(.top, 8)
                }
                .frame(maxHeight: 300)
            }
        }
        .sheet(isPresented: $showingCollectionSheet) {
            if let place = selectedPlace {
                PlaceCollectionManagerView(place: place)
            }
        }
        .onChange(of: selectedSearchCandidate) { _, newValue in
            if let candidate = newValue {
                handleAddToCollection(candidate)
                selectedSearchCandidate = nil
            }
        }
        .task(id: completionRefreshKey) {
            await refreshSearchSuggestions()
        }
        .onDisappear {
            searchTask?.cancel()
        }
    }

    private var trimmedSearchQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var searchCoordinate: CLLocationCoordinate2D {
        mapCenter ?? locationManager.currentLocation?.coordinate ?? CLLocationCoordinate2D(latitude: 35.6812, longitude: 139.7671)
    }

    private var completionRefreshKey: String {
        let coordinate = searchCoordinate
        let latitude = (coordinate.latitude * 1_000).rounded() / 1_000
        let longitude = (coordinate.longitude * 1_000).rounded() / 1_000
        return "\(trimmedSearchQuery)|\(latitude)|\(longitude)"
    }

    private var searchSuggestions: [MapSearchCompletionSuggestion] {
        guard searchResults.isEmpty, !trimmedSearchQuery.isEmpty else { return [] }
        return Array(searchCompleter.suggestions.prefix(6))
    }

    private var showsSearchPanel: Bool {
        !searchResults.isEmpty || !searchSuggestions.isEmpty
    }

    private func refreshSearchSuggestions() async {
        let query = trimmedSearchQuery
        guard !query.isEmpty else {
            searchCompleter.clear()
            return
        }
        try? await Task.sleep(for: .milliseconds(180))
        guard !Task.isCancelled else { return }
        searchCompleter.update(query: query, near: searchCoordinate)
    }

    private func performSearch(queryOverride: String? = nil) {
        let query = (queryOverride ?? searchQuery).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        let submittedQuery = trimmedSearchQuery
        submittedSearchQuery = submittedQuery
        isSearching = true
        isSearchActive = true
        searchCompleter.clear()

        let coordinate = searchCoordinate
        searchTask?.cancel()
        searchTask = Task {
            // 店名検索は距離で落とさず、MapKit の候補順をアプリ側の関連度ソートに任せる。
            let results = await MapPlaceLookupService.search(query: query, near: coordinate)
            guard !Task.isCancelled else { return }
            let finalResults = Array(results.prefix(10))

            await MainActor.run {
                guard self.submittedSearchQuery == submittedQuery else { return }
                self.searchResults = finalResults
                self.isSearching = false
                
                if !finalResults.isEmpty {
                    var minLat = finalResults[0].latitude
                    var maxLat = finalResults[0].latitude
                    var minLon = finalResults[0].longitude
                    var maxLon = finalResults[0].longitude
                    
                    for r in finalResults {
                        minLat = min(minLat, r.latitude)
                        maxLat = max(maxLat, r.latitude)
                        minLon = min(minLon, r.longitude)
                        maxLon = max(maxLon, r.longitude)
                    }
                    
                    let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
                    let span = MKCoordinateSpan(latitudeDelta: (maxLat - minLat) * 1.3 + 0.005, longitudeDelta: (maxLon - minLon) * 1.3 + 0.005)
                    
                    self.camera = .region(MKCoordinateRegion(center: center, span: span))
                }
            }
        }
    }

    private func handleAddToCollection(_ candidate: MapPlaceCandidate) {
        let place = resolvePlace(for: candidate)
        self.selectedPlace = place
        self.showingCollectionSheet = true
    }

    private func resolvePlace(for candidate: MapPlaceCandidate) -> Place {
        if let existing = PlaceMatching.existingPlace(for: candidate, in: allPlaces) {
            return existing
        }

        let place = Place(name: candidate.name, location: candidate.location, authorId: LocalIdentity.current)
        place.category = candidate.category
        place.sourceKind = .mapKitConfirmed
        place.mapItemIdentifier = candidate.mapItemIdentifier
        place.pointOfInterestCategory = candidate.pointOfInterestCategory
        place.phoneNumber = candidate.phoneNumber
        place.urlString = candidate.urlString
        context.insert(place)
        return place
    }
}
