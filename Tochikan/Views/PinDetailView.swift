import SwiftUI
import SwiftData
import CoreLocation
import AVKit

/// Visit詳細(ボトムシート)。
///   - 上部: 写真/動画を大きいカードで見せる
///   - 主表示: 選択中メディア。BeReal ペアは DualPhotoView(タップで前後入替)
///   - 下スクロール: タグ・コメント・audio・住所・日付
@MainActor
struct PinDetailView: View {
    let pinId: UUID

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Place> { $0.deletedAt == nil },
           sort: \Place.updatedAt, order: .reverse)
    private var allPlaces: [Place]
    @Query(filter: #Predicate<UserCollection> { $0.deletedAt == nil },
           sort: \UserCollection.updatedAt, order: .reverse)
    private var collections: [UserCollection]
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil }) private var allActivePins: [Pin]
    @State private var pin: Pin?
    @State private var images: [UUID: UIImage] = [:]
    @State private var selectedUnitId: UUID?
    @State private var player = AudioPlayer()
    @State private var confirmDelete = false
    @State private var placePickerContext: PlacePickerContext?
    @State private var placePickerMapCandidates: [MapPlaceCandidate] = []
    @State private var placePickerLoadedPinId: UUID?
    @State private var isLoadingPlacePickerMapCandidates = false
    @State private var placeSearchText = ""
    @State private var placeSearchResults: [MapPlaceCandidate] = []
    @State private var isSearchingPlaces = false
    @State private var editingTitle = false
    @State private var titleDraft = ""
    @State private var addingTag = false
    @State private var tagDraft = ""
    @State private var saveResult: String?

    /// 表示単位(単独写真 or BeReal ペア)。
    private struct MediaUnit: Identifiable {
        let id: UUID
        let photos: [Photo]
        var isPair: Bool { photos.count == 2 }
        var cover: Photo? { photos.first(where: { $0.captureStyle == .dualBack }) ?? photos.first }
        var back: Photo? { photos.first(where: { $0.captureStyle == .dualBack }) }
        var front: Photo? { photos.first(where: { $0.captureStyle == .dualFront }) }
    }

    private struct PlacePickerContext: Identifiable {
        let pinId: UUID
        var id: UUID { pinId }
    }

    private struct PlaceChoice: Identifiable {
        let id: UUID
        let title: String
        let subtitle: String
        let systemImage: String
        let isCurrent: Bool
        let distanceMeters: CLLocationDistance
        let updatedAt: Date
    }

    var body: some View {
        Group {
            if let pin {
                content(for: pin)
            } else {
                ContentUnavailableView("チェックインが見つかりません", systemImage: "mappin.slash")
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let pin {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        pin.isFavorite.toggle()
                        pin.updatedAt = Date()
                        try? context.save()
                    } label: {
                        Image(systemName: pin.isFavorite ? "heart.fill" : "heart")
                            .font(.az(13))
                            .foregroundStyle(pin.isFavorite ? .red : .primary)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: shareText(pin)) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.az(13))
                            .foregroundStyle(.primary)
                    }
                }
            }
        }
        .confirmationDialog("このチェックインを削除しますか?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("削除", role: .destructive) { deletePin() }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("元に戻せません")
        }
        .alert("タイトルを編集", isPresented: $editingTitle) {
            TextField("タイトル", text: $titleDraft)
            Button("保存") {
                guard let pin else { return }
                pin.aiTitle = titleDraft.isEmpty ? nil : titleDraft
                pin.updatedAt = Date()
                try? context.save()
                Task { await relabel(pin) }   // 名前に合わせてタグ等をAIが更新
            }
            Button("キャンセル", role: .cancel) {}
        }
        .alert("タグを追加", isPresented: $addingTag) {
            TextField("タグ", text: $tagDraft)
            Button("追加") {
                guard let pin else { return }
                let t = tagDraft.trimmingCharacters(in: CharacterSet(charactersIn: "#＃ \n"))
                if !t.isEmpty {
                    pin.tags = TagMerge.merge(pin.tags, [t])
                    pin.updatedAt = Date()
                    try? context.save()
                }
            }
            Button("キャンセル", role: .cancel) {}
        }
        .alert(saveResult ?? "", isPresented: Binding(get: { saveResult != nil }, set: { if !$0 { saveResult = nil } })) {
            Button("OK") {}
        }
        .sheet(item: $placePickerContext) { pickerContext in
            placePicker(for: pickerContext)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .withGlobalKeyboardToolbar()
        .task { await load() }
        .onDisappear { player.stop() }
    }

    private func saveToCameraRoll(_ pin: Pin) async {
        let datas = (pin.photos ?? []).sorted { $0.order < $1.order }.compactMap { MediaStore.load($0.fileName) }
        let location = CLLocationCoordinate2D(latitude: pin.location.latitude, longitude: pin.location.longitude)
        switch await PhotoExporter.saveToLibrary(datas, date: pin.createdAt, location: location) {
        case .saved:  saveResult = "カメラロールに保存しました"
        case .denied: saveResult = "写真の追加が許可されていません(設定で許可してください)"
        case .failed: saveResult = "保存に失敗しました"
        }
    }

    private func deletePin() {
        guard let pin else { return }
        let now = Date()
        let place = assignedPlace(for: pin)
        pin.deletedAt = now
        pin.updatedAt = now
        if let place,
           activePins(in: place, excludingPinId: pin.id).isEmpty,
           !isSavedInAnyList(place) {
            place.deletedAt = now
            place.updatedAt = now
        }
        try? context.save()
        player.stop()
        dismiss()
    }

    // MARK: - 本体

    private func content(for pin: Pin) -> some View {
        let units = mediaUnits(for: pin)
        let cover = coverPhoto(for: pin, units: units)
        let coverImg = cover.flatMap { images[$0.id] }
        let currentCoverId = pin.coverPhotoId ?? units.first?.cover?.id
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                visitHeroCard(pin: pin, units: units, coverImage: coverImg)

                if units.count > 1 {
                    photoIcons(units, currentCoverId: currentCoverId)
                }
                if !units.isEmpty {
                    coverButton(pin: pin, units: units, currentCoverId: currentCoverId)
                }

                visitCaptionEditor(pin)

                placeAssignmentSection(pin)
                    .frame(maxWidth: .infinity, alignment: .leading)

                editableTagRail(pin)

                if !pin.companions.isEmpty {
                    section("with") {
                        companionChips(pin.companions)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let meaning = pin.flowerMeaning, !meaning.isEmpty {
                    Label(meaning, systemImage: "sparkle")
                        .font(.az(14, .bold))
                        .foregroundStyle(Color.accentColor)
                        .multilineTextAlignment(.leading)
                }

                // ── audio
                if let clips = pin.audioClips, !clips.isEmpty {
                    section("audio") { audioList(clips.sorted { $0.order < $1.order }, coverImage: coverImg) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let clips = pin.videoClips, !clips.isEmpty {
                    section("video") { videoList(clips.sorted { $0.order < $1.order }) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                // ── メタ情報
                VStack(spacing: 6) {
                    Label(pin.location.formattedAddress ?? "住所取得中…", systemImage: "mappin.and.ellipse")
                        .font(.az(13)).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Text("チェックイン: \(pin.createdAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.az(12)).foregroundStyle(.secondary)
                }
                .padding(.top, 4)

                // ── カメラロールに保存
                if !(pin.photos ?? []).isEmpty {
                    Button {
                        Task { await saveToCameraRoll(pin) }
                    } label: {
                        Label("カメラロールに保存", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .padding(.top, 8)
                }

                // ── 削除
                Button(role: .destructive) { confirmDelete = true } label: {
                    Text("このチェックインを削除").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(.red)
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal)
            .padding(.top, 14)
            .padding(.bottom, 28)
        }
        .background(Color(.systemBackground))
    }

    @ViewBuilder
    private func categoryMenuItems(for pin: Pin) -> some View {
        ForEach(PinCategory.allCases, id: \.self) { c in
            Button {
                pin.category = c
                pin.categorySource = .userEdited
                pin.updatedAt = Date()
                try? context.save()
            } label: {
                Label(c.label, systemImage: c.symbolName)
            }
        }
    }

    private func visitHeroCard(pin: Pin, units: [MediaUnit], coverImage: UIImage?) -> some View {
        let unit = units.first(where: { $0.id == selectedUnitId }) ?? units.first
        let videoClips = (pin.videoClips ?? []).sorted { $0.order < $1.order }

        return VisitPhotoCard(
            title: visitTitle(for: pin),
            caption: pin.comment,
            timestamp: pin.createdAt.formatted(date: .omitted, time: .shortened),
            dateText: visitDateText(pin.createdAt),
            locationText: pin.location.formattedAddress,
            categoryText: (pin.category ?? .other).label,
            categorySystemImage: (pin.category ?? .other).symbolName,
            tags: pin.tags,
            onTitleTap: {
                titleDraft = pin.aiTitle ?? visitTitle(for: pin)
                editingTitle = true
            }
        ) {
            if let unit,
               unit.isPair,
               let back = unit.back,
               let front = unit.front,
               let backImg = images[back.id],
               let frontImg = images[front.id] {
                DualPhotoView(back: backImg,
                              front: frontImg,
                              backIsDithered: back.isDithered,
                              frontIsDithered: front.isDithered,
                              cornerRadius: 30,
                              fill: true)
            } else if let cover = unit?.cover, let image = images[cover.id] {
                Image(uiImage: image)
                    .interpolation(cover.isDithered ? .none : .high)
                    .resizable()
                    .scaledToFill()
            } else if let firstVideo = videoClips.first, let url = MediaStore.url(for: firstVideo.fileName) {
                VideoPlayer(player: AVPlayer(url: url))
            } else if let coverImage {
                Image(uiImage: coverImage)
                    .resizable()
                    .scaledToFill()
            } else {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(Color(.secondarySystemBackground))
                    .overlay {
                        Image(systemName: "camera.fill")
                            .font(.az(44, .bold))
                            .foregroundStyle(.secondary)
                    }
            }
        }
    }

    private func visitCaptionEditor(_ pin: Pin) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("caption")
                .font(.az(12, .bold))
                .foregroundStyle(.secondary)
            PinCommentField(pin: pin)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.black.opacity(0.06), lineWidth: 1)
        }
    }

    private func editableTagRail(_ pin: Pin) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Menu {
                    categoryMenuItems(for: pin)
                } label: {
                    Label((pin.category ?? .other).label, systemImage: (pin.category ?? .other).symbolName)
                        .font(.az(12, .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.black, in: Capsule())
                }

                ForEach(pin.tags, id: \.self) { tag in
                    Button {
                        pin.tags.removeAll { $0 == tag }
                        pin.updatedAt = Date()
                        try? context.save()
                    } label: {
                        HStack(spacing: 3) {
                            Text("#\(tag)")
                            Image(systemName: "xmark.circle.fill")
                                .font(.az(11))
                                .foregroundStyle(.secondary)
                        }
                        .font(.az(12, .bold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(.quaternary, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button { tagDraft = ""; addingTag = true } label: {
                    Image(systemName: "plus")
                        .font(.az(12, .bold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(.quaternary, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 2)
        }
    }

    private func visitTitle(for pin: Pin) -> String {
        if let place = assignedPlace(for: pin), !place.name.isEmpty {
            return place.name
        }
        return pin.displayName
    }

    private func visitDateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.dateFormat = "M/d(E)"
        return formatter.string(from: date)
    }

    private func shareText(_ pin: Pin) -> String {
        var s = pin.displayName
        if let addr = pin.location.formattedAddress { s += "\n\(addr)" }
        return s
    }

    // MARK: - 所属Place

    @ViewBuilder
    private func placeAssignmentSection(_ pin: Pin) -> some View {
        let activePlace = assignedPlace(for: pin)
        VStack(spacing: 8) {
            if let place = activePlace {
                NavigationLink {
                    PlaceView(placeId: place.id)
                } label: {
                    Label(place.name.isEmpty ? "この店のページ" : place.name, systemImage: "mappin.circle.fill")
                        .font(.az(15))
                }
            }

            Button {
                openPlacePicker(for: pin)
            } label: {
                Label(activePlace == nil ? "店を選ぶ" : "店を変更", systemImage: "mappin.and.ellipse")
                    .font(.az(15))
            }
            .buttonStyle(.bordered)
        }
        .padding(.top, 2)
    }

    private func openPlacePicker(for pin: Pin) {
        placePickerMapCandidates = []
        placePickerLoadedPinId = nil
        isLoadingPlacePickerMapCandidates = false
        placeSearchText = ""
        placeSearchResults = []
        isSearchingPlaces = false
        placePickerContext = PlacePickerContext(pinId: pin.id)
    }

    private func placePicker(for pickerContext: PlacePickerContext) -> some View {
        NavigationStack {
            Group {
                if let pickerPin = currentPin(for: pickerContext.pinId) {
                    let choices = placeChoices(for: pickerPin)
                    let mapChoices = mapPlaceChoices()
                    List {
                        Section {
                            Button {
                                choosePlace(pinId: pickerPin.id, placeId: nil)
                            } label: {
                                placeChoiceRow(title: "あとで店を選ぶ",
                                               subtitle: "店に紐づけずに残す",
                                               systemImage: "mappin.slash",
                                               selected: pickerPin.assignedPlaceId == nil)
                            }
                            .buttonStyle(.plain)
                            
                            if pickerPin.assignedPlaceId == nil {
                                Button {
                                    createNewPlace(for: pickerPin)
                                } label: {
                                    placeChoiceRow(title: "ここを新しい店として登録",
                                                   subtitle: "このチェックイン位置から店を作成",
                                                   systemImage: "plus.app",
                                                   selected: false)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Section("店") {
                            if choices.isEmpty && mapChoices.isEmpty && !isLoadingPlacePickerMapCandidates {
                                Text("選べる店がありません")
                                    .font(.az(13))
                                    .foregroundStyle(.secondary)
                            }

                            ForEach(choices) { choice in
                                Button {
                                    choosePlace(pinId: pickerPin.id, placeId: choice.id)
                                } label: {
                                    placeChoiceRow(title: choice.title,
                                                   subtitle: choice.subtitle,
                                                   systemImage: choice.systemImage,
                                                   selected: choice.isCurrent)
                                }
                                .buttonStyle(.plain)
                            }

                            ForEach(mapChoices) { candidate in
                                Button {
                                    chooseMapPlace(pinId: pickerPin.id, candidateId: candidate.id)
                                } label: {
                                    placeChoiceRow(title: candidate.name,
                                                   subtitle: mapPlaceSubtitle(for: candidate),
                                                   systemImage: candidate.category?.symbolName ?? "mappin.circle",
                                                   selected: false)
                                }
                                .buttonStyle(.plain)
                            }

                            if isLoadingPlacePickerMapCandidates {
                                HStack {
                                    ProgressView()
                                    Text("近くを検索中…")
                                        .font(.az(13))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        Section("名前で探す") {
                            HStack {
                                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                                TextField("店名で検索(例: サイゼリヤ)", text: $placeSearchText)
                                    .submitLabel(.search)
                                    .onSubmit { runPlaceSearch(for: pickerPin.id) }
                                if isSearchingPlaces { ProgressView() }
                            }

                            ForEach(placeSearchResults) { candidate in
                                Button {
                                    chooseMapPlace(pinId: pickerPin.id, candidateId: candidate.id)
                                } label: {
                                    placeChoiceRow(title: candidate.name,
                                                   subtitle: mapPlaceSubtitle(for: candidate),
                                                   systemImage: candidate.category?.symbolName ?? "mappin.circle",
                                                   selected: false)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else {
                    ContentUnavailableView("チェックインが見つかりません", systemImage: "mappin.slash")
                }
            }
            .navigationTitle("店を選ぶ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("閉じる") { placePickerContext = nil }
                }
            }
        }
        .task(id: pickerContext.pinId) {
            await refreshPlacePickerMapCandidates(for: pickerContext.pinId)
        }
    }

    private func placeChoiceRow(title: String, subtitle: String, systemImage: String, selected: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.az(16, .semibold))
                .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.az(15))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.az(12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.tint)
            }
        }
        .contentShape(Rectangle())
    }

    /// 「近くのPlace」と見なす半径(メートル)。これより遠い既存Placeは候補に出さない。
    private static let nearbyPlaceRadius: CLLocationDistance = 80

    private func placeChoices(for pin: Pin) -> [PlaceChoice] {
        let currentPlaceId = pin.assignedPlaceId
        return allPlaces
            .filter { place in
                // 近くのPlaceだけ。ただし今の所属先は遠くても残す。
                place.id == currentPlaceId || distance(from: pin, to: place) <= Self.nearbyPlaceRadius
            }
            .map { place in
                let distance = distance(from: pin, to: place)
                return PlaceChoice(id: place.id,
                                   title: place.name.isEmpty ? "(名称未設定の店)" : place.name,
                                   subtitle: placeSubtitle(distance: distance, category: place.category),
                                   systemImage: place.category?.symbolName ?? "mappin.circle",
                                   isCurrent: place.id == currentPlaceId,
                                   distanceMeters: distance,
                                   updatedAt: place.updatedAt)
            }
            .sorted { lhs, rhs in
                guard lhs.id != rhs.id else { return false }

                if lhs.isCurrent != rhs.isCurrent {
                    return lhs.isCurrent
                }

                if lhs.distanceMeters != rhs.distanceMeters {
                    return lhs.distanceMeters < rhs.distanceMeters
                }
                if lhs.updatedAt != rhs.updatedAt {
                    return lhs.updatedAt > rhs.updatedAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    private func mapPlaceChoices() -> [MapPlaceCandidate] {
        return placePickerMapCandidates.filter { candidate in
            PlaceMatching.existingPlace(for: candidate, in: allPlaces) == nil
        }
    }

    private func placeSubtitle(distance: CLLocationDistance, category: PinCategory?) -> String {
        let distanceText: String
        if distance < 1_000 {
            distanceText = "\(Int(distance.rounded()))m"
        } else {
            distanceText = String(format: "%.1fkm", distance / 1_000)
        }
        if let category {
            return "\(distanceText) / \(category.label)"
        }
        return distanceText
    }

    private func mapPlaceSubtitle(for candidate: MapPlaceCandidate) -> String {
        var parts: [String] = [distanceText(candidate.distanceMeters)]
        if let category = candidate.category {
            parts.append(category.label)
        }
        return parts.joined(separator: " / ")
    }

    private func distanceText(_ distance: CLLocationDistance) -> String {
        if distance < 1_000 {
            return "\(Int(distance.rounded()))m"
        }
        return String(format: "%.1fkm", distance / 1_000)
    }

    private func distance(from pin: Pin, to place: Place) -> CLLocationDistance {
        CLLocation(latitude: pin.location.latitude, longitude: pin.location.longitude)
            .distance(from: CLLocation(latitude: place.location.latitude, longitude: place.location.longitude))
    }

    private func choosePlace(pinId: UUID, placeId: UUID?) {
        placePickerContext = nil
        Task { @MainActor in
            assign(pinId: pinId, toPlaceId: placeId)
        }
    }

    private func chooseMapPlace(pinId: UUID, candidateId: String) {
        placePickerContext = nil
        Task { @MainActor in
            assign(pinId: pinId, toMapCandidateId: candidateId)
        }
    }

    private func assign(pinId: UUID, toPlaceId newPlaceId: UUID?) {
        guard let targetPin = fetchPin(id: pinId) else { return }
        targetPin.placeId = newPlaceId
        targetPin.placeDetached = newPlaceId == nil
        targetPin.updatedAt = Date()
        try? context.save()
        self.pin = targetPin
    }

    private func runPlaceSearch(for pinId: UUID) {
        let query = placeSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, let pin = currentPin(for: pinId) else { return }
        let coordinate = CLLocationCoordinate2D(latitude: pin.location.latitude, longitude: pin.location.longitude)
        isSearchingPlaces = true
        Task {
            let results = await MapPlaceLookupService.search(query: query, near: coordinate)
            guard placePickerContext?.pinId == pinId else { return }
            placeSearchResults = results
            isSearchingPlaces = false
        }
    }

    private func assign(pinId: UUID, toMapCandidateId candidateId: String) {
        guard let targetPin = fetchPin(id: pinId),
              let candidate = (placePickerMapCandidates + placeSearchResults).first(where: { $0.id == candidateId }) else { return }
        let placeId = placeId(for: candidate)
        targetPin.placeId = placeId
        targetPin.placeDetached = false
        targetPin.updatedAt = Date()
        try? context.save()
        self.pin = targetPin
    }

    private func createNewPlace(for targetPin: Pin) {
        placePickerContext = nil
        Task { @MainActor in
            let placeName = targetPin.aiTitle ?? targetPin.displayName
            let place = Place(name: placeName, location: targetPin.location, authorId: LocalIdentity.current)
            place.category = targetPin.category
            
            // 代表写真のIDも継承する
            if let cid = targetPin.coverPhotoId {
                place.coverPhotoId = cid
            } else if let photos = targetPin.photos, let first = photos.sorted(by: { $0.order < $1.order }).first {
                place.coverPhotoId = first.id
            }
            
            context.insert(place)
            
            targetPin.placeId = place.id
            targetPin.placeDetached = false
            targetPin.updatedAt = Date()
            
            try? context.save()
            self.pin = targetPin
        }
    }

    private func placeId(for candidate: MapPlaceCandidate) -> UUID {
        if let existing = PlaceMatching.existingPlace(for: candidate, in: allPlaces) {
            return existing.id
        }

        let place = Place(name: candidate.name, location: candidate.location, authorId: LocalIdentity.current)
        place.category = candidate.category
        place.sourceKind = .mapKitConfirmed
        place.mapItemIdentifier = candidate.mapItemIdentifier
        place.pointOfInterestCategory = candidate.pointOfInterestCategory
        place.phoneNumber = candidate.phoneNumber
        place.urlString = candidate.urlString
        context.insert(place)
        return place.id
    }

    private func refreshPlacePickerMapCandidates(for pinId: UUID) async {
        guard placePickerLoadedPinId != pinId else { return }
        guard let pin = currentPin(for: pinId) else {
            placePickerMapCandidates = []
            placePickerLoadedPinId = pinId
            return
        }

        isLoadingPlacePickerMapCandidates = true
        let coordinate = CLLocationCoordinate2D(latitude: pin.location.latitude, longitude: pin.location.longitude)
        let candidates = await MapPlaceLookupService.candidates(near: coordinate, radiusMeters: 30, limit: 25)
        guard placePickerContext?.pinId == pinId else { return }
        placePickerMapCandidates = candidates
        placePickerLoadedPinId = pinId
        isLoadingPlacePickerMapCandidates = false
    }

    private func activePins(in place: Place, excludingPinId pinId: UUID? = nil) -> [Pin] {
        allActivePins.filter { candidate in
            let isExcluded = pinId.map { candidate.id == $0 } ?? false
            return candidate.deletedAt == nil &&
            !isExcluded &&
            candidate.assignedPlaceId == place.id
        }
    }

    private func isSavedInAnyList(_ place: Place) -> Bool {
        collections.contains { collection in
            (collection.places ?? []).contains { $0.id == place.id }
        }
    }

    private func assignedPlace(for pin: Pin) -> Place? {
        guard let placeId = pin.assignedPlaceId else { return nil }
        if let place = allPlaces.first(where: { $0.id == placeId }) {
            return place
        }
        guard let fetched = fetchPlace(id: placeId), fetched.deletedAt == nil else {
            return nil
        }
        return fetched
    }

    private func currentPin(for id: UUID) -> Pin? {
        if pin?.id == id { return pin }
        return fetchPin(id: id)
    }

    private func fetchPin(id: UUID) -> Pin? {
        let descriptor = FetchDescriptor<Pin>(predicate: #Predicate { $0.id == id })
        return try? context.fetch(descriptor).first
    }

    private func fetchPlace(id: UUID) -> Place? {
        let descriptor = FetchDescriptor<Place>(predicate: #Predicate { $0.id == id })
        return try? context.fetch(descriptor).first
    }

    // MARK: - 写真(丸アイコン)

    private func photoIcons(_ units: [MediaUnit], currentCoverId: UUID?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(units) { unit in
                    let isSelected = selectedUnitId == unit.id
                    let isCover = unit.cover?.id == currentCoverId
                    ZStack {
                        if let cover = unit.cover, let img = images[cover.id] {
                            Image(uiImage: img)
                                .interpolation(cover.isDithered ? .none : .high)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Color.gray.opacity(0.2)
                        }
                    }
                    .frame(width: 60, height: 60)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(isSelected ? Color.accentColor : .white, lineWidth: isSelected ? 3 : 1.5))
                    .overlay(alignment: .topTrailing) {
                        if isCover {
                            Image(systemName: "star.fill")
                                .font(.az(10)).foregroundStyle(.yellow)
                                .padding(3).background(.black.opacity(0.4), in: Circle())
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if unit.isPair {
                            Image(systemName: "person.crop.rectangle.badge.plus")
                                .font(.az(9))
                                .padding(3)
                                .background(.black.opacity(0.5), in: Circle())
                                .foregroundStyle(.white)
                        }
                    }
                    .onTapGesture { selectedUnitId = unit.id }
                }
            }
            .padding(.vertical, 4)
        }
    }

    /// 選択中の写真をvisitのメイン写真に設定するボタン。
    @ViewBuilder
    private func coverButton(pin: Pin, units: [MediaUnit], currentCoverId: UUID?) -> some View {
        if let unit = units.first(where: { $0.id == selectedUnitId }) ?? units.first,
           let coverId = unit.cover?.id, coverId != currentCoverId {
            Button {
                pin.coverPhotoId = coverId
                pin.updatedAt = Date()
                try? context.save()
            } label: {
                Label("メイン写真にする", systemImage: "star")
                    .font(.az(15))
            }
        }
    }

    @ViewBuilder
    private func selectedMedia(_ units: [MediaUnit]) -> some View {
        if let unit = units.first(where: { $0.id == selectedUnitId }) ?? units.first {
            if unit.isPair,
               let back = unit.back, let front = unit.front,
               let backImg = images[back.id], let frontImg = images[front.id] {
                DualPhotoView(back: backImg,
                              front: frontImg,
                              backIsDithered: back.isDithered,
                              frontIsDithered: front.isDithered,
                              cornerRadius: 16,
                              fill: false)
                    .frame(height: 360)
                    .frame(maxWidth: .infinity)
            } else if let cover = unit.cover, let img = images[cover.id] {
                Image(uiImage: img)
                    .interpolation(cover.isDithered ? .none : .high)
                    .resizable().scaledToFit()
                    .frame(maxWidth: .infinity)
                    .frame(maxHeight: 360)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            }
        }
    }

    // MARK: - 音声

    private func audioList(_ clips: [AudioClip], coverImage: UIImage?) -> some View {
        VStack(spacing: 14) {
            ForEach(clips) { clip in
                let isPlaying = player.playingFileName == clip.fileName
                HStack(spacing: 14) {
                    VinylRecordView(isPlaying: isPlaying, labelImage: coverImage, size: 88)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(clip.title ?? "audio").font(.az(15, .bold))
                        Text("\(Int(clip.duration))秒").font(.az(12)).foregroundStyle(.secondary)
                        Text(isPlaying ? "再生中…" : "タップで再生")
                            .font(.az(11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
                .onTapGesture { player.toggle(fileName: clip.fileName) }
            }
        }
    }

    private func videoList(_ clips: [VideoClip]) -> some View {
        VStack(spacing: 12) {
            ForEach(clips) { clip in
                if let url = MediaStore.url(for: clip.fileName) {
                    VideoPlayer(player: AVPlayer(url: url))
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(alignment: .bottomTrailing) {
                            Text("\(max(1, Int(clip.duration.rounded())))秒")
                                .font(.az(11, .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(.black.opacity(0.55), in: Capsule())
                                .padding(8)
                        }
                }
            }
        }
    }

    // MARK: - 小物

    private func tagChips(_ tags: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tags, id: \.self) { tag in
                    Text("#\(tag)")
                        .font(.az(12))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.quaternary, in: Capsule())
                }
            }
        }
    }

    private func companionChips(_ names: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(names, id: \.self) { name in
                    Label(name, systemImage: "person.fill")
                        .font(.az(12))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.quaternary, in: Capsule())
                }
            }
        }
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.az(15, .bold)).foregroundStyle(.secondary)
            content()
        }
    }

    // MARK: - データ

    /// レコード中央ラベル用の代表写真。
    private func coverImage(for pin: Pin, units: [MediaUnit]) -> UIImage? {
        coverPhoto(for: pin, units: units).flatMap { images[$0.id] }
    }

    private func coverPhoto(for pin: Pin, units: [MediaUnit]) -> Photo? {
        if let cid = pin.coverPhotoId,
           let photo = units.flatMap(\.photos).first(where: { $0.id == cid }) {
            return photo
        }
        return units.first?.cover
    }

    private func mediaUnits(for pin: Pin) -> [MediaUnit] {
        let photos = (pin.photos ?? []).sorted { $0.order < $1.order }
        var result: [MediaUnit] = []
        var seen: Set<UUID> = []
        for photo in photos {
            if let pid = photo.pairId {
                if seen.contains(pid) { continue }
                seen.insert(pid)
                result.append(MediaUnit(id: pid, photos: photos.filter { $0.pairId == pid }))
            } else {
                result.append(MediaUnit(id: photo.id, photos: [photo]))
            }
        }
        return result
    }

    private func load() async {
        let descriptor = FetchDescriptor<Pin>(predicate: #Predicate { $0.id == pinId })
        guard let found = try? context.fetch(descriptor).first else { return }
        pin = found
        var loaded: [UUID: UIImage] = [:]
        for photo in (found.photos ?? []) {
            if let data = MediaStore.load(photo.fileName), let img = UIImage(data: data) {
                loaded[photo.id] = img
            }
        }
        images = loaded
        if selectedUnitId == nil {
            selectedUnitId = mediaUnits(for: found).first?.id
        }
        // 未完了(住所未取得・AI未ラベル)なら開いたときに補完する
        Task { await enrichIfNeeded(found) }
    }

    /// 住所・AIラベルが未取得なら再取得して埋める。
    private func enrichIfNeeded(_ pin: Pin) async {
        if pin.location.geocodeStatus != .resolved {
            let filled = await GeocodingService.filledLocation(from: pin.location)
            pin.location = filled
            pin.updatedAt = Date()
            try? context.save()
        }
        if pin.category == nil || titleNeedsWork(pin) {
            let imageDataList = aiImageDataList(for: pin)
            if let s = try? await LabelerFactory.make().suggestLabels(imageDataList: imageDataList, comment: pin.comment) {
                pin.category = s.category
                pin.categorySource = .ai
                pin.tags = TagMerge.merge(pin.tags, s.tags)   // 人物名などを保持
                if let title = s.title { pin.aiTitle = title }   // クリーンなタイトルで上書き
                if let fm = s.flowerMeaning { pin.flowerMeaning = fm }
                pin.updatedAt = Date()
                try? context.save()
            }
        }
    }

    /// タイトル変更時など、AIにタグ・カテゴリ・花言葉を付け直してもらう。
    private func relabel(_ pin: Pin) async {
        let imageDataList = aiImageDataList(for: pin)
        let relabelContext = pin.aiTitle ?? pin.comment
        if let s = try? await LabelerFactory.make().suggestLabels(imageDataList: imageDataList, comment: relabelContext) {
            pin.category = s.category
            pin.categorySource = .ai
            pin.tags = TagMerge.merge(pin.tags, s.tags)
            if let fm = s.flowerMeaning { pin.flowerMeaning = fm }
            pin.updatedAt = Date()
            try? context.save()
        }
    }

    private func aiImageDataList(for pin: Pin) -> [Data] {
        var photos = (pin.photos ?? []).sorted { $0.order < $1.order }
        if let coverPhotoId = pin.coverPhotoId,
           let coverIndex = photos.firstIndex(where: { $0.id == coverPhotoId }) {
            let coverPhoto = photos.remove(at: coverIndex)
            photos.insert(coverPhoto, at: 0)
        }

        return photos.compactMap { photo in
            if let data = MediaStore.load(photo.fileName) { return data }
            return images[photo.id]?.jpegData(compressionQuality: 0.8)
        }
    }

    /// タイトルが空 or 壊れている(内部トークン混入・長すぎ)なら作り直す。
    private func titleNeedsWork(_ pin: Pin) -> Bool {
        let t = pin.aiTitle ?? ""
        if t.isEmpty || t.count > 25 { return true }
        let bad = ["model_response", "<<", "|>", "{", "}", "」", "統計"]
        return bad.contains { t.contains($0) }
    }
}
