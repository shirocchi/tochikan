import SwiftUI
import SwiftData
import MapKit
import CoreLocation

/// その日のセッション(=1日)のページ。Place の上のまとめ階層。
/// セッションはモデルを持たず、ピンを「記録日(createdAt)が同じ日」で導出してまとめる。
struct DayDetailView: View {
    let date: Date   // その日の startOfDay

    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil }) private var allPins: [Pin]
    @State private var photoImages: [UUID: UIImage] = [:]

    var body: some View {
        List {
            headerSection
            placesSection
            recordsSection
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if dayPins.isEmpty {
                ContentUnavailableView("この日の記録がありません", systemImage: "calendar.badge.minus")
            }
        }
        .task { await loadPhotos() }
    }

    // MARK: - 導出データ

    private var dayPins: [Pin] {
        let calendar = Calendar.current
        return allPins
            .filter { calendar.isDate($0.createdAt, inSameDayAs: date) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    private var visitedPlaces: [Place] {
        var seen = Set<UUID>()
        var result: [Place] = []
        for pin in dayPins {
            guard let place = pin.place, place.deletedAt == nil else { continue }
            if seen.insert(place.id).inserted { result.append(place) }
        }
        return result
    }

    private var title: String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ja_JP")
        df.dateFormat = "M月d日(E)"
        return df.string(from: date)
    }

    // MARK: - ヘッダー(地図 + 件数)

    @ViewBuilder
    private var headerSection: some View {
        let pins = dayPins
        Section {
            if let region = boundingRegion(for: pins) {
                Map(initialPosition: .region(region), interactionModes: []) {
                    ForEach(pins) { pin in
                        Marker(pin.displayName, coordinate: pin.location.coordinate)
                    }
                }
                .frame(height: 160)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .listRowInsets(EdgeInsets())
            }
            Label("\(pins.count) 件の記録 ・ \(visitedPlaces.count) か所",
                  systemImage: "mappin.and.ellipse")
                .font(.az(13)).foregroundStyle(.secondary)
        }
    }

    // MARK: - 巡った場所

    @ViewBuilder
    private var placesSection: some View {
        let places = visitedPlaces
        if !places.isEmpty {
            Section("巡った場所") {
                ForEach(places) { place in
                    NavigationLink {
                        PlaceView(placeId: place.id)
                    } label: {
                        HStack(spacing: 12) {
                            iconCircle(photoId: placeCoverId(place), fallback: place.category ?? .other)
                                .frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.name.isEmpty ? "(名称未設定の場所)" : place.name)
                                    .font(.az(15, .bold))
                                if let area = place.location.subLocality {
                                    Text(area).font(.az(12)).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 記録一覧

    private var recordsSection: some View {
        Section("記録") {
            ForEach(dayPins) { pin in
                NavigationLink {
                    PinDetailView(pinId: pin.id)
                } label: {
                    HStack(spacing: 12) {
                        iconCircle(photoId: coverPhotoId(of: pin), fallback: pin.category ?? .other)
                            .frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pin.displayName).font(.az(15, .bold))
                            if !pin.comment.isEmpty {
                                Text(pin.comment).font(.az(12)).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Text(pin.createdAt.formatted(date: .omitted, time: .shortened))
                                .font(.az(11)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .onDelete { offsets in deletePins(at: offsets) }
        }
    }

    private func deletePins(at offsets: IndexSet) {
        let pins = dayPins
        let now = Date()
        for i in offsets where pins.indices.contains(i) {
            pins[i].deletedAt = now
            pins[i].updatedAt = now
        }
        try? context.save()
    }

    // MARK: - 小物

    @ViewBuilder
    private func iconCircle(photoId: UUID?, fallback: PinCategory? = nil) -> some View {
        if let photoId, let img = photoImages[photoId] {
            Image(uiImage: img).resizable().scaledToFill()
                .frame(width: 60, height: 60).clipShape(Circle())
        } else if let fallback {
            Image(systemName: fallback.symbolName).foregroundStyle(.white)
                .frame(width: 60, height: 60).background(fallback.tint, in: Circle())
        } else {
            Color.gray.opacity(0.2).frame(width: 60, height: 60).clipShape(Circle())
        }
    }

    private func coverPhotoId(of pin: Pin) -> UUID? {
        if let cid = pin.coverPhotoId { return cid }
        return (pin.photos ?? []).sorted { $0.order < $1.order }.first?.id
    }

    private func placeCoverId(_ place: Place) -> UUID? {
        if let manual = place.coverPhotoId { return manual }
        let pins = (place.pins ?? []).filter { $0.deletedAt == nil }.sorted { $0.createdAt > $1.createdAt }
        for pin in pins {
            if let cid = coverPhotoId(of: pin) { return cid }
        }
        return nil
    }

    private func boundingRegion(for pins: [Pin]) -> MKCoordinateRegion? {
        let coords = pins.map(\.location.coordinate)
        guard let first = coords.first else { return nil }
        var minLat = first.latitude, maxLat = first.latitude
        var minLon = first.longitude, maxLon = first.longitude
        for c in coords {
            minLat = min(minLat, c.latitude); maxLat = max(maxLat, c.latitude)
            minLon = min(minLon, c.longitude); maxLon = max(maxLon, c.longitude)
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2,
                                            longitude: (minLon + maxLon) / 2)
        let span = MKCoordinateSpan(latitudeDelta: max((maxLat - minLat) * 1.4, 0.003),
                                    longitudeDelta: max((maxLon - minLon) * 1.4, 0.003))
        return MKCoordinateRegion(center: center, span: span)
    }

    private func loadPhotos() async {
        var ids: [UUID] = []
        for pin in dayPins { if let cid = coverPhotoId(of: pin) { ids.append(cid) } }
        for place in visitedPlaces { if let cid = placeCoverId(place) { ids.append(cid) } }
        for pin in dayPins {
            for photo in (pin.photos ?? []) where ids.contains(photo.id) && photoImages[photo.id] == nil {
                if let data = MediaStore.load(photo.fileName), let img = UIImage(data: data) {
                    photoImages[photo.id] = img
                }
            }
        }
    }
}
