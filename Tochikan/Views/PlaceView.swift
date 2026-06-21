import SwiftUI
import SwiftData
import MapKit
import CoreLocation

/// 場所(Place)のページ。代表写真・地図・その場所に紐づく記録(訪問)一覧。
/// 代表アイコンも選べ、近くの未所属ピンを後から組み込める。
struct PlaceView: View {
    let placeId: UUID

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil }) private var allPins: [Pin]
    @State private var place: Place?
    @State private var photoImages: [UUID: UIImage] = [:]   // photo.id -> image

    /// 後から組み込める範囲(手動操作なので少し広め)。
    private let addRadius: CLLocationDistance = 150

    var body: some View {
        Group {
            if let place {
                VStack(spacing: 0) {
                    CoverHeader(image: placeCoverImage(place), category: place.category ?? .other)
                    List {
                        headerSection(place)
                        iconSection(place)
                        recordsSection(place)
                        addNearbySection(place)
                    }
                }
            } else {
                ContentUnavailableView("場所が見つかりません", systemImage: "mappin.slash")
            }
        }
        .navigationTitle(place?.name.isEmpty == false ? place!.name : "場所")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    // MARK: - ヘッダー(地図 + 住所)

    private func headerSection(_ place: Place) -> some View {
        Section {
            Map(initialPosition: .region(MKCoordinateRegion(
                center: place.location.coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.003, longitudeDelta: 0.003)
            ))) {
                Marker(place.name.isEmpty ? "ここ" : place.name, coordinate: place.location.coordinate)
            }
            .frame(height: 140)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .listRowInsets(EdgeInsets())

            if let address = place.location.formattedAddress {
                Label(address, systemImage: "mappin.and.ellipse")
                    .font(.az(15)).foregroundStyle(.secondary)
            }
            if let phoneNumber = place.phoneNumber, !phoneNumber.isEmpty {
                Label(phoneNumber, systemImage: "phone")
                    .font(.az(15)).foregroundStyle(.secondary)
            }
            if let urlString = place.urlString, let url = URL(string: urlString) {
                Link(destination: url) {
                    Label("Webサイト", systemImage: "safari")
                        .font(.az(15))
                }
            }
            Text("\(activePins(place).count) 件の記録")
                .font(.az(13)).foregroundStyle(.secondary)
        }
    }

    // MARK: - アイコン選択

    @ViewBuilder
    private func iconSection(_ place: Place) -> some View {
        let candidates = candidatePhotos(place)
        if candidates.count > 1 {
            Section("アイコン") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(candidates) { photo in
                            let isCover = photo.id == currentCoverId(place)
                            iconCircle(photoId: photo.id)
                                .overlay(Circle().stroke(isCover ? Color.accentColor : .white, lineWidth: isCover ? 3 : 1.5))
                                .overlay(alignment: .topTrailing) {
                                    if isCover {
                                        Image(systemName: "star.fill")
                                            .font(.az(10)).foregroundStyle(.yellow)
                                            .padding(3).background(.black.opacity(0.4), in: Circle())
                                    }
                                }
                                .onTapGesture {
                                    place.coverPhotoId = photo.id
                                    place.updatedAt = Date()
                                }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    // MARK: - 記録一覧

    private func recordsSection(_ place: Place) -> some View {
        Section("記録") {
            ForEach(activePins(place)) { pin in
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
                            Text(pin.createdAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.az(11)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .onDelete { offsets in deleteRecords(at: offsets, place: place) }
        }
    }

    private func deleteRecords(at offsets: IndexSet, place: Place) {
        let pins = activePins(place)
        let now = Date()
        for i in offsets where pins.indices.contains(i) {
            pins[i].deletedAt = now
            pins[i].updatedAt = now
        }
        if activePins(place).isEmpty {
            place.deletedAt = now
            place.updatedAt = now
            try? context.save()
            dismiss()
        }
    }

    // MARK: - 近くのピンを後から追加

    @ViewBuilder
    private func addNearbySection(_ place: Place) -> some View {
        let nearby = nearbyLoosePins(place)
        if !nearby.isEmpty {
            Section {
                ForEach(nearby) { pin in
                    Button {
                        pin.place = place
                        pin.updatedAt = Date()
                        place.updatedAt = Date()
                    } label: {
                        HStack(spacing: 12) {
                            iconCircle(photoId: coverPhotoId(of: pin), fallback: pin.category ?? .other)
                                .frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pin.displayName).font(.az(15))
                                Text(pin.createdAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.az(11)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "plus.circle.fill").foregroundStyle(.tint)
                        }
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("近くのピンを追加")
            } footer: {
                Text("半径\(Int(addRadius))m以内の、どこにも属していないピン")
            }
        }
    }

    private func nearbyLoosePins(_ place: Place) -> [Pin] {
        let origin = CLLocation(latitude: place.location.latitude, longitude: place.location.longitude)
        return allPins
            .filter { $0.place == nil && $0.deletedAt == nil }
            .map { (pin: $0, dist: CLLocation(latitude: $0.location.latitude, longitude: $0.location.longitude).distance(from: origin)) }
            .filter { $0.dist <= addRadius }
            .sorted { $0.dist < $1.dist }
            .map { $0.pin }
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

    // MARK: - データ

    private func activePins(_ place: Place) -> [Pin] {
        (place.pins ?? []).filter { $0.deletedAt == nil }.sorted { $0.createdAt > $1.createdAt }
    }

    private func candidatePhotos(_ place: Place) -> [Photo] {
        activePins(place).flatMap { ($0.photos ?? []).sorted { $0.order < $1.order } }
    }

    private func coverPhotoId(of pin: Pin) -> UUID? {
        if let cid = pin.coverPhotoId { return cid }
        return (pin.photos ?? []).sorted { $0.order < $1.order }.first?.id
    }

    private func currentCoverId(_ place: Place) -> UUID? {
        PlaceGrouping.resolveCoverPhotoId(for: place)
    }

    private func placeCoverImage(_ place: Place) -> UIImage? {
        guard let cid = currentCoverId(place) else { return nil }
        return photoImages[cid]
    }

    private func load() async {
        let descriptor = FetchDescriptor<Place>(predicate: #Predicate { $0.id == placeId })
        guard let found = try? context.fetch(descriptor).first else { return }
        place = found
        var photos = candidatePhotos(found)
        // 近くの未所属ピンの代表写真も読み込む(追加候補の表示用)
        for pin in nearbyLoosePins(found) {
            if let cid = coverPhotoId(of: pin),
               let p = (pin.photos ?? []).first(where: { $0.id == cid }) {
                photos.append(p)
            }
        }
        for photo in photos where photoImages[photo.id] == nil {
            if let data = MediaStore.load(photo.fileName), let img = UIImage(data: data) {
                photoImages[photo.id] = img
            }
        }
    }
}
