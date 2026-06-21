import SwiftUI
import SwiftData

/// ピン詳細(ボトムシート)。
///   - 上部: 写真を丸アイコン風に並べる(タップで主表示を切替)
///   - 主表示: 選択中メディア。BeReal ペアは DualPhotoView(タップで前後入替)
///   - 下スクロール: テーマ・タグ・コメント・環境音・住所・日付
@MainActor
struct PinDetailView: View {
    let pinId: UUID

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var pin: Pin?
    @State private var images: [UUID: UIImage] = [:]
    @State private var selectedUnitId: UUID?
    @State private var player = AudioPlayer()
    @State private var confirmDelete = false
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

    var body: some View {
        Group {
            if let pin {
                content(for: pin)
            } else {
                ContentUnavailableView("ピンが見つかりません", systemImage: "mappin.slash")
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
        .confirmationDialog("このピンを削除しますか?", isPresented: $confirmDelete, titleVisibility: .visible) {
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
                Task { await relabel(pin) }   // 名前に合わせてタグ等をAIが更新
            }
            Button("キャンセル", role: .cancel) {}
        }
        .alert("タグを追加", isPresented: $addingTag) {
            TextField("タグ", text: $tagDraft)
            Button("追加") {
                guard let pin else { return }
                let t = tagDraft.trimmingCharacters(in: CharacterSet(charactersIn: "#＃ \n"))
                if !t.isEmpty { pin.tags = TagMerge.merge(pin.tags, [t]); pin.updatedAt = Date() }
            }
            Button("キャンセル", role: .cancel) {}
        }
        .alert(saveResult ?? "", isPresented: Binding(get: { saveResult != nil }, set: { if !$0 { saveResult = nil } })) {
            Button("OK") {}
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await load() }
        .onDisappear { player.stop() }
    }

    private func saveToCameraRoll(_ pin: Pin) async {
        let datas = (pin.photos ?? []).sorted { $0.order < $1.order }.compactMap { MediaStore.load($0.fileName) }
        switch await PhotoExporter.saveToLibrary(datas) {
        case .saved:  saveResult = "カメラロールに保存しました"
        case .denied: saveResult = "写真の追加が許可されていません(設定で許可してください)"
        case .failed: saveResult = "保存に失敗しました"
        }
    }

    private func deletePin() {
        guard let pin else { return }
        let now = Date()
        let place = pin.place
        pin.deletedAt = now
        pin.updatedAt = now
        if let place,
           (place.pins ?? []).allSatisfy({ $0.id == pin.id || $0.deletedAt != nil }) {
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
        let coverImg = coverImage(for: pin, units: units)
        let currentCoverId = pin.coverPhotoId ?? units.first?.cover?.id
        return ScrollView {
            VStack(spacing: 16) {
                // ── エディトリアルなヘッダー(中央寄せ)
                CoverHeader(image: coverImg, category: pin.category ?? .other, size: 120)

                // カテゴリ(タップで変更)
                Menu {
                    ForEach(PinCategory.allCases, id: \.self) { c in
                        Button {
                            pin.category = c
                            pin.categorySource = .userEdited
                            pin.updatedAt = Date()
                        } label: { Label(c.label, systemImage: c.symbolName) }
                    }
                } label: {
                    Text((pin.category ?? .other).label)
                        .font(.az(12, .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(.black, in: Capsule())
                }

                if !pin.comment.isEmpty {
                    Text(pin.comment)
                        .font(.az(15)).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                // タイトル(タップで編集)
                Button {
                    titleDraft = pin.aiTitle ?? ""
                    editingTitle = true
                } label: {
                    Text(pin.displayName)
                        .font(.az(28, .bold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                }
                .buttonStyle(.plain)

                // タグ(タップで削除・＋で追加)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(pin.tags, id: \.self) { tag in
                            Button { pin.tags.removeAll { $0 == tag }; pin.updatedAt = Date() } label: {
                                HStack(spacing: 3) {
                                    Text("#\(tag)")
                                    Image(systemName: "xmark.circle.fill").font(.az(11)).foregroundStyle(.secondary)
                                }
                                .font(.az(12))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(.quaternary, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        Button { tagDraft = ""; addingTag = true } label: {
                            Image(systemName: "plus")
                                .font(.az(12))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(.quaternary, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 2)
                }

                if let meaning = pin.flowerMeaning, !meaning.isEmpty {
                    Label(meaning, systemImage: "leaf")
                        .font(.az(15))
                        .foregroundStyle(.green)
                        .multilineTextAlignment(.center)
                }

                if let place = pin.place {
                    NavigationLink {
                        PlaceView(placeId: place.id)
                    } label: {
                        Label(place.name.isEmpty ? "この場所のページ" : place.name, systemImage: "mappin.circle.fill")
                            .font(.az(15))
                    }
                    .padding(.top, 2)
                }

                // ── 写真ギャラリー
                if !units.isEmpty {
                    if units.count > 1 { photoIcons(units, currentCoverId: currentCoverId) }
                    selectedMedia(units)
                    coverButton(pin: pin, units: units, currentCoverId: currentCoverId)
                }

                // ── 環境音
                if let clips = pin.audioClips, !clips.isEmpty {
                    section("環境音") { audioList(clips.sorted { $0.order < $1.order }, coverImage: coverImg) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                // ── メタ情報
                VStack(spacing: 6) {
                    Label(pin.location.formattedAddress ?? "住所取得中…", systemImage: "mappin.and.ellipse")
                        .font(.az(13)).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Text("記録日: \(pin.createdAt.formatted(date: .abbreviated, time: .shortened))")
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
                    Text("このピンを削除").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(.red)
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal)
            .padding(.top, 4)
            .padding(.bottom, 28)
        }
    }

    private func shareText(_ pin: Pin) -> String {
        var s = pin.displayName
        if let addr = pin.location.formattedAddress { s += "\n\(addr)" }
        return s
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
                            Image(uiImage: img).resizable().scaledToFill()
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

    /// 選択中の写真をピンのアイコン(代表写真)に設定するボタン。
    @ViewBuilder
    private func coverButton(pin: Pin, units: [MediaUnit], currentCoverId: UUID?) -> some View {
        if let unit = units.first(where: { $0.id == selectedUnitId }) ?? units.first,
           let coverId = unit.cover?.id, coverId != currentCoverId {
            Button {
                pin.coverPhotoId = coverId
                pin.updatedAt = Date()
            } label: {
                Label("この写真をアイコンにする", systemImage: "star")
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
                DualPhotoView(back: backImg, front: frontImg, cornerRadius: 16, fill: false)
                    .frame(height: 360)
                    .frame(maxWidth: .infinity)
            } else if let cover = unit.cover, let img = images[cover.id] {
                Image(uiImage: img)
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
                        Text(clip.title ?? "環境音").font(.az(15, .bold))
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
        if let cid = pin.coverPhotoId, let img = images[cid] { return img }
        if let cover = units.first?.cover { return images[cover.id] }
        return nil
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
            }
        }
    }

    /// タイトル変更時など、AIにタグ・カテゴリ・花言葉を付け直してもらう。
    private func relabel(_ pin: Pin) async {
        let imageDataList = aiImageDataList(for: pin)
        let context = pin.aiTitle ?? pin.comment
        if let s = try? await LabelerFactory.make().suggestLabels(imageDataList: imageDataList, comment: context) {
            pin.category = s.category
            pin.categorySource = .ai
            pin.tags = TagMerge.merge(pin.tags, s.tags)
            if let fm = s.flowerMeaning { pin.flowerMeaning = fm }
            pin.updatedAt = Date()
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
