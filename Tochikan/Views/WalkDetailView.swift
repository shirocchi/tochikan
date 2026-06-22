import SwiftUI
import SwiftData
import MapKit
import CoreLocation

/// 街歩きセッション(Walk)のページ。Place の上のまとめ階層。
/// その外出で歩いた範囲の地図・時間・件数、巡った Place、記録(ピン)一覧を見せる。
/// 呼び出し側(カレンダータブの NavigationStack)に push される前提で、内部に Stack は持たない。
struct WalkDetailView: View {
    let walkId: UUID

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil }) private var allPins: [Pin]

    @State private var walk: Walk?
    @State private var photoImages: [UUID: UIImage] = [:]   // photo.id -> image
    @State private var isRenaming = false
    @State private var editTitle = ""
    @State private var pendingRemoval: IndexSet?            // 最後の1件を外す前の確認用
    @State private var confirmLastRemoval = false

    var body: some View {
        Group {
            if let walk {
                List {
                    headerSection(walk)
                    placesSection(walk)
                    recordsSection(walk)
                }
            } else {
                ContentUnavailableView("街歩きが見つかりません", systemImage: "figure.walk")
            }
        }
        .navigationTitle(walk?.displayTitle ?? "街歩き")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if walk != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("名前") { beginRenaming() }
                }
            }
        }
        .alert("街歩きの名前", isPresented: $isRenaming) {
            TextField("例: 下北沢さんぽ", text: $editTitle)
            Button("保存") { saveTitle() }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("空にすると日付・町名から自動でつけます")
        }
        .confirmationDialog("最後の記録です", isPresented: $confirmLastRemoval, titleVisibility: .visible) {
            Button("外して街歩きも削除", role: .destructive) {
                if let walk, let offsets = pendingRemoval { applyRemoval(offsets, walk: walk) }
                pendingRemoval = nil
            }
            Button("キャンセル", role: .cancel) { pendingRemoval = nil }
        } message: {
            Text("この記録を外すと所属ピンが無くなるため、街歩きも削除されます(記録そのものは残ります)。")
        }
        .task { await load() }
    }

    // MARK: - ヘッダー(地図 + 時間 + 件数)

    @ViewBuilder
    private func headerSection(_ walk: Walk) -> some View {
        let pins = walk.activePins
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

            Label(timeRangeText(walk), systemImage: "clock")
                .font(.az(15)).foregroundStyle(.secondary)
            Label("\(pins.count) 件の記録 ・ \(walk.visitedPlaces.count) か所",
                  systemImage: "mappin.and.ellipse")
                .font(.az(13)).foregroundStyle(.secondary)
        }
    }

    private func timeRangeText(_ walk: Walk) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ja_JP")
        df.dateFormat = "M月d日 HH:mm"
        let start = df.string(from: walk.startedAt)
        guard let ended = walk.endedAt else { return "\(start) 〜 (記録中)" }
        let tf = DateFormatter()
        tf.locale = Locale(identifier: "ja_JP")
        tf.dateFormat = "HH:mm"
        return "\(start) 〜 \(tf.string(from: ended))"
    }

    // MARK: - 巡った場所

    @ViewBuilder
    private func placesSection(_ walk: Walk) -> some View {
        let places = walk.visitedPlaces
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

    private func recordsSection(_ walk: Walk) -> some View {
        Section("記録") {
            ForEach(walk.activePins) { pin in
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
            .onDelete { offsets in removeFromWalk(at: offsets, walk: walk) }
        }
    }

    /// セッションからピンを外す(ピン自体は消さず ungroup)。
    /// 最後の1件を外すとセッションが空になるため、確認してから実行する。
    private func removeFromWalk(at offsets: IndexSet, walk: Walk) {
        if walk.activePins.count - offsets.count <= 0 {
            pendingRemoval = offsets
            confirmLastRemoval = true
        } else {
            applyRemoval(offsets, walk: walk)
        }
    }

    private func applyRemoval(_ offsets: IndexSet, walk: Walk) {
        let pins = walk.activePins
        let now = Date()
        for i in offsets where pins.indices.contains(i) {
            pins[i].rememberWalk(nil)
            pins[i].updatedAt = now
        }
        // 所属ピンが無くなったら街歩きごと削除して閉じる。
        if walk.activePins.isEmpty {
            walk.deletedAt = now
            walk.updatedAt = now
            try? context.save()
            dismiss()
            return
        }
        try? context.save()
        Task { await load() }
    }

    // MARK: - 名前の編集

    private func beginRenaming() {
        editTitle = walk?.title ?? ""
        isRenaming = true
    }

    private func saveTitle() {
        guard let walk else { return }
        walk.title = editTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        walk.updatedAt = Date()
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

    /// すべてのピンが収まる地図領域。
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

    // MARK: - データ

    private func load() async {
        let descriptor = FetchDescriptor<Walk>(predicate: #Predicate { $0.id == walkId })
        guard let found = try? context.fetch(descriptor).first else { return }

        // 既に終了済みで所属ピンが無い(他画面でピン削除など)なら、セッションごと片付ける。
        if found.endedAt != nil && found.activePins.isEmpty {
            found.deletedAt = Date()
            found.updatedAt = Date()
            try? context.save()
            dismiss()
            return
        }
        walk = found

        // 記録一覧・巡った場所のアイコン写真を読み込む
        var photoIds: [UUID] = []
        for pin in found.activePins {
            if let cid = coverPhotoId(of: pin) { photoIds.append(cid) }
        }
        for place in found.visitedPlaces {
            if let cid = placeCoverId(place) { photoIds.append(cid) }
        }
        for pin in found.activePins {
            for photo in (pin.photos ?? []) where photoIds.contains(photo.id) && photoImages[photo.id] == nil {
                if let data = MediaStore.load(photo.fileName), let img = UIImage(data: data) {
                    photoImages[photo.id] = img
                }
            }
        }
    }
}
