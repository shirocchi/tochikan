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
    @State private var selectedPlace: Place?
    @State private var showingCollectionSheet = false
    
    @Binding var isSearchActive: Bool
    @Binding var selectedSearchCandidate: MapPlaceCandidate?
    
    @Binding var camera: MapCameraPosition

    var body: some View {
        VStack(spacing: 0) {
            // 検索バー
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("地図から場所を検索", text: $searchQuery)
                    .submitLabel(.search)
                    .onChange(of: searchQuery) { _, newValue in
                        if !newValue.isEmpty { isSearchActive = true }
                        if newValue.isEmpty && searchResults.isEmpty { isSearchActive = false }
                    }
                    .onSubmit {
                        performSearch()
                    }
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                        searchResults = []
                        isSearchActive = false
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

            // 検索結果リスト
            if !searchResults.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 0) {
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
                                        Text("リストに追加")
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
                                    // リストではなくここをタップした場合もリスト追加画面を開く
                                    handleAddToCollection(candidate)
                                }
                                Divider().padding(.leading)
                            }
                            .background(Color(.systemBackground).opacity(0.95))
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
    }

    private func performSearch() {
        guard !searchQuery.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        isSearching = true
        isSearchActive = true
        
        // ユーザーの現在地または仮の座標(東京)を基準とする
        let coordinate = locationManager.currentLocation?.coordinate ?? CLLocationCoordinate2D(latitude: 35.6812, longitude: 139.7671)
        
        Task {
            var results = await MapPlaceLookupService.search(query: searchQuery, near: coordinate)
            
            // 10km圏内、近い順、最大10個に絞り込み
            results = results
                .filter { $0.distanceMeters <= 10000 }
                .sorted { $0.distanceMeters < $1.distanceMeters }
            results = Array(results.prefix(10))
            
            let finalResults = results

            await MainActor.run {
                self.searchResults = finalResults
                self.isSearching = false
                
                if !finalResults.isEmpty {
                    var minLat = finalResults[0].latitude
                    var maxLat = finalResults[0].latitude
                    var minLon = finalResults[0].longitude
                    var maxLon = results[0].longitude
                    
                    for r in results {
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
