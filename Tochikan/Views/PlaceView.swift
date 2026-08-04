import SwiftUI
import SwiftData
import MapKit
import CoreLocation

/// 場所(Place)のページ。代表写真・地図・その場所に紐づく記録(訪問)一覧。
/// 代表アイコンも選べ、近くの未所属ピンを後から組み込める。
struct PlaceView: View {
    let placeId: UUID

    @Environment(AppRouter.self) private var router
    @Environment(RouterPath.self) private var routerPath: RouterPath?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Place> { $0.deletedAt == nil },
           sort: \Place.updatedAt, order: .reverse)
    private var allPlaces: [Place]
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil }) private var allPins: [Pin]
    @Query(filter: #Predicate<UserCollection> { $0.deletedAt == nil },
           sort: \UserCollection.updatedAt, order: .reverse)
    private var collections: [UserCollection]
    @State private var place: Place?
    @State private var photoImages: [UUID: UIImage] = [:]   // photo.id -> image
    @State private var editorContext: PlaceEditorContext?
    @State private var mergeTarget: MergeTarget?
    @State private var editName = ""
    @State private var editCategory: PinCategory = .other
    @State private var editPhoneNumber = ""
    @State private var editURLString = ""
    @State private var editMapItemIdentifier = ""
    @State private var editPointOfInterestCategory = ""
    @State private var editSourceLabel = ""
    @State private var collectionSheetPlace: Place?

    /// 後から組み込める範囲(手動操作なので少し広め)。
    private let addRadius: CLLocationDistance = 150

    private struct PlaceEditorContext: Identifiable {
        let placeId: UUID
        var id: UUID { placeId }
    }

    private struct MergeTarget: Identifiable {
        let placeId: UUID
        var id: UUID { placeId }
    }

    var body: some View {
        Group {
            if let place {
                VStack(spacing: 0) {
                    CoverHeader(image: placeCoverImage(place), category: place.category ?? .other)
                    List {
                        headerSection(place)
                        checkInSection(place)
                        collectionMembershipSection(place)
                        duplicateMergeSection(place)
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
        .toolbar {
            if let place {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("リストに追加・管理", systemImage: "list.bullet.rectangle") { collectionSheetPlace = place }
                        Button("編集", systemImage: "pencil") { beginEditing(place) }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.az(13))
                            .foregroundStyle(.primary)
                    }
                }
            }
        }
        .sheet(item: $collectionSheetPlace) { place in
            PlaceCollectionManagerView(place: place)
        }
        .sheet(item: $editorContext) { editorContext in
            placeEditor(for: editorContext)
        }
        .confirmationDialog("重複Placeを統合しますか?", isPresented: Binding(get: {
            mergeTarget != nil
        }, set: { isPresented in
            if !isPresented { mergeTarget = nil }
        }), titleVisibility: .visible) {
            if let mergeTarget, let place {
                Button("この場所に統合", role: .destructive) {
                    mergePlace(mergeTarget.placeId, into: place.id)
                    self.mergeTarget = nil
                }
            }
            Button("キャンセル", role: .cancel) { mergeTarget = nil }
        } message: {
            Text("候補Placeの記録をこのPlaceへ移し、候補Placeは非表示にします。")
        }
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
            if isFoodPlace(place), let tabelog = tabelogSearchURL(for: place) {
                Link(destination: tabelog) {
                    Label("食べログで探す", systemImage: "fork.knife")
                        .font(.az(15))
                }
            }
            Text(statusText(for: place))
                .font(.az(13)).foregroundStyle(.secondary)
        }
    }

    private func statusText(for place: Place) -> String {
        let visits = activePins(place).count
        return visits == 0 ? "未チェックイン" : "\(visits) 件のチェックイン"
    }

    private func checkInSection(_ place: Place) -> some View {
        Section {
            Button {
                router.requestCapture(preferredPlaceId: place.id)
            } label: {
                Label("この店にチェックイン", systemImage: "camera.fill")
                    .font(.az(15, .bold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    private func collectionMembershipSection(_ place: Place) -> some View {
        let memberships = collections.filter { collection in
            collection.deletedAt == nil && (collection.places ?? []).contains(where: { $0.id == place.id })
        }

        if !memberships.isEmpty {
            Section("入っているリスト") {
                ForEach(memberships) { collection in
                    Button {
                        TochikanHaptics.selection()
                        routerPath?.navigate(to: .collectionDetail(collection.id))
                    } label: {
                        HStack(spacing: 10) {
                            if UIImage(systemName: collection.systemIconName) != nil {
                                Image(systemName: collection.systemIconName)
                                    .foregroundStyle(Color(hex: collection.colorHex))
                                    .frame(width: 24)
                            } else {
                                Text(collection.systemIconName)
                                    .font(.az(18))
                                    .frame(width: 24)
                            }
                            Text(collection.name)
                                .font(.az(15, .bold))
                            Spacer()
                        }
                    }
                    .buttonStyle(TochikanPressButtonStyle(scale: 0.985, opacity: 0.96))
                }
            }
        }
    }

    // MARK: - 食べログ検索リンク

    /// 飲食系カテゴリ。
    private func isFoodPlace(_ place: Place) -> Bool {
        let food: Set<PinCategory> = [.restaurant, .cafe, .bakery, .brewery, .distillery, .foodMarket, .nightlife, .winery]
        guard let category = place.category else { return false }
        return food.contains(category)
    }

    /// 店名＋エリアで食べログのキーワード検索URLを作る(公式APIが無いので“検索”まで)。
    private func tabelogSearchURL(for place: Place) -> URL? {
        let name = place.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let area = place.location.subLocality ?? place.location.locality ?? ""
        let query = area.isEmpty ? name : "\(name) \(area)"
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        return URL(string: "https://tabelog.com/rstLst/?sw=\(encoded)")
    }

    // MARK: - Place編集

    private func beginEditing(_ place: Place) {
        editName = place.name
        editCategory = place.category ?? .other
        editPhoneNumber = place.phoneNumber ?? ""
        editURLString = place.urlString ?? ""
        editMapItemIdentifier = place.mapItemIdentifier ?? ""
        editPointOfInterestCategory = place.pointOfInterestCategory ?? ""
        editSourceLabel = editMapItemIdentifier.isEmpty && editPointOfInterestCategory.isEmpty ? "手動" : "MapKit"
        editorContext = PlaceEditorContext(placeId: place.id)
    }

    private func placeEditor(for editorContext: PlaceEditorContext) -> some View {
        NavigationStack {
            Form {
                Section("基本") {
                    TextField("場所名", text: $editName)
                    Picker("カテゴリ", selection: $editCategory) {
                        ForEach(PinCategory.allCases, id: \.self) { category in
                            Label(category.label, systemImage: category.symbolName).tag(category)
                        }
                    }
                }

                Section("連絡先") {
                    TextField("電話番号", text: $editPhoneNumber)
                        .keyboardType(.phonePad)
                    TextField("Webサイト", text: $editURLString)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                if !editMapItemIdentifier.isEmpty || !editPointOfInterestCategory.isEmpty {
                    Section("MapKit") {
                        if !editMapItemIdentifier.isEmpty {
                            LabeledContent("ID", value: editMapItemIdentifier)
                        }
                        if !editPointOfInterestCategory.isEmpty {
                            LabeledContent("POI", value: editPointOfInterestCategory)
                        }
                        LabeledContent("作成元", value: editSourceLabel)
                    }
                }
            }
            .navigationTitle("場所を編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("キャンセル") { self.editorContext = nil }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { savePlaceEdit(placeId: editorContext.placeId) }
                }
            }
        }
    }

    private func savePlaceEdit(placeId: UUID) {
        guard let place = fetchPlace(id: placeId) else { return }
        place.name = editName.trimmingCharacters(in: .whitespacesAndNewlines)
        place.category = editCategory
        place.phoneNumber = trimmedOptional(editPhoneNumber)
        place.urlString = trimmedOptional(editURLString)
        place.updatedAt = Date()
        try? context.save()
        self.place = place
        editorContext = nil
    }

    private func trimmedOptional(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: - 重複Place統合

    @ViewBuilder
    private func duplicateMergeSection(_ place: Place) -> some View {
        let duplicates = duplicatePlaces(for: place)
        if !duplicates.isEmpty {
            Section {
                ForEach(duplicates) { duplicate in
                    Button {
                        mergeTarget = MergeTarget(placeId: duplicate.id)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: duplicate.category?.symbolName ?? "mappin.circle")
                                .font(.az(16, .semibold))
                                .foregroundStyle(duplicate.category?.tint ?? Color.secondary)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(duplicate.name.isEmpty ? "(名称未設定の場所)" : duplicate.name)
                                    .font(.az(15))
                                    .foregroundStyle(.primary)
                                Text(mergeSubtitle(for: duplicate, into: place))
                                    .font(.az(12))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "arrow.triangle.merge")
                                .foregroundStyle(.tint)
                        }
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("重複候補")
            } footer: {
                Text("同じPOIと思われるPlaceをこの場所に統合できます")
            }
        }
    }

    private func duplicatePlaces(for place: Place) -> [Place] {
        PlaceMatching.duplicatePlaces(for: place, in: allPlaces)
    }

    private func mergeSubtitle(for duplicate: Place, into place: Place) -> String {
        let pinCount = activePins(duplicate).count
        let distance = PlaceMatching.distance(from: place, to: duplicate)
        return "\(pinCount)件 / \(Int(distance.rounded()))m"
    }

    private func mergePlace(_ duplicateId: UUID, into primaryId: UUID) {
        guard let primary = fetchPlace(id: primaryId),
              let duplicate = fetchPlace(id: duplicateId),
              primary.id != duplicate.id else { return }

        let now = Date()
        for pin in activePins(duplicate) {
            pin.rememberPlace(primary)
            pin.updatedAt = now
        }

        if primary.category == nil { primary.category = duplicate.category }
        if primary.mapItemIdentifier == nil { primary.mapItemIdentifier = duplicate.mapItemIdentifier }
        if primary.pointOfInterestCategory == nil { primary.pointOfInterestCategory = duplicate.pointOfInterestCategory }
        if primary.phoneNumber == nil { primary.phoneNumber = duplicate.phoneNumber }
        if primary.urlString == nil { primary.urlString = duplicate.urlString }
        if primary.coverPhotoId == nil { primary.coverPhotoId = duplicate.coverPhotoId }

        primary.deletedAt = nil
        primary.updatedAt = now
        duplicate.deletedAt = now
        duplicate.updatedAt = now

        try? context.save()
        place = primary
        Task { await load() }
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
                                    try? context.save()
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
        Section("チェックイン履歴") {
            let pins = activePins(place)
            if pins.isEmpty {
                Text("まだ訪問記録がありません。")
                    .font(.az(14))
                    .foregroundStyle(.secondary)
            }
            ForEach(pins) { pin in
                Button {
                    TochikanHaptics.selection()
                    routerPath?.navigate(to: .pinDetail(pin.id))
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
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(TochikanPressButtonStyle(scale: 0.985, opacity: 0.96))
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
        if activePins(place).isEmpty && !isSavedInAnyList(place) {
            place.deletedAt = now
            place.updatedAt = now
        }
        try? context.save()
        if place.deletedAt != nil {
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
                        assign(pin, to: place)
                        Task { await load() }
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
            .filter { $0.assignedPlaceId == nil && $0.deletedAt == nil }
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
        allPins
            .filter { $0.assignedPlaceId == place.id && $0.deletedAt == nil }
            .sorted { $0.createdAt > $1.createdAt }
    }

    private func isSavedInAnyList(_ place: Place) -> Bool {
        collections.contains { collection in
            (collection.places ?? []).contains { $0.id == place.id }
        }
    }

    private func candidatePhotos(_ place: Place) -> [Photo] {
        activePins(place).flatMap { ($0.photos ?? []).sorted { $0.order < $1.order } }
    }

    private func coverPhotoId(of pin: Pin) -> UUID? {
        if let cid = pin.coverPhotoId { return cid }
        return (pin.photos ?? []).sorted { $0.order < $1.order }.first?.id
    }

    private func currentCoverId(_ place: Place) -> UUID? {
        let pins = activePins(place)
        if let manual = place.coverPhotoId,
           pins.contains(where: { pin in (pin.photos ?? []).contains { $0.id == manual } }) {
            return manual
        }

        for pin in pins {
            if let cover = pin.coverPhotoId { return cover }
            if let first = (pin.photos ?? []).sorted(by: { $0.order < $1.order }).first {
                return first.id
            }
        }
        return nil
    }

    private func placeCoverImage(_ place: Place) -> UIImage? {
        guard let cid = currentCoverId(place) else { return nil }
        return photoImages[cid]
    }

    private func assign(_ pin: Pin, to place: Place) {
        let now = Date()
        pin.rememberPlace(place)
        pin.updatedAt = now
        place.deletedAt = nil
        place.updatedAt = now
        try? context.save()
    }

    private func fetchPlace(id: UUID) -> Place? {
        let descriptor = FetchDescriptor<Place>(predicate: #Predicate { $0.id == id })
        return try? context.fetch(descriptor).first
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
