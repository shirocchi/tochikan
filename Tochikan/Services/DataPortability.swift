import Foundation
import SwiftData

/// 全データ(ピン・場所・写真・音声・リスト・日記・公開用リスト)の書き出し / 読み込み。
@MainActor
enum DataPortability {
    struct ImportSummary {
        var places = 0
        var pins = 0
        var collections = 0
        var diaries = 0
        var publishedLists = 0
        var savedPublishedLists = 0
        var listRuns = 0
        var publishedListReviews = 0

        var total: Int {
            places + pins + collections + diaries + publishedLists + savedPublishedLists + listRuns + publishedListReviews
        }

        var message: String {
            guard total > 0 else { return "新しく読み込むデータはありませんでした" }
            var parts: [String] = []
            if pins > 0 { parts.append("ピン\(pins)件") }
            if places > 0 { parts.append("場所\(places)件") }
            if publishedLists > 0 { parts.append("リスト\(publishedLists)件") }
            if collections > 0 { parts.append("自作リスト\(collections)件") }
            if listRuns > 0 { parts.append("マイリスト進捗\(listRuns)件") }
            if savedPublishedLists > 0 { parts.append("マイリスト\(savedPublishedLists)件") }
            if diaries > 0 { parts.append("日記\(diaries)件") }
            if publishedListReviews > 0 { parts.append("評価\(publishedListReviews)件") }
            return "\(parts.joined(separator: "、"))を読み込みました"
        }
    }

    /// すべてを 1 つの JSON ファイルに書き出して、その URL を返す。
    static func export(context: ModelContext) throws -> URL {
        let places = try context.fetch(FetchDescriptor<Place>(predicate: #Predicate { $0.deletedAt == nil }))
        let pins = try context.fetch(FetchDescriptor<Pin>(predicate: #Predicate { $0.deletedAt == nil }))
        let collections = try context.fetch(FetchDescriptor<UserCollection>(predicate: #Predicate { $0.deletedAt == nil }))
        let diaries = try context.fetch(FetchDescriptor<DailyDiary>(predicate: #Predicate { $0.deletedAt == nil }))
        let publishedLists = try context.fetch(FetchDescriptor<PublishedList>(predicate: #Predicate { $0.deletedAt == nil }))
        let savedPublishedLists = try context.fetch(FetchDescriptor<SavedPublishedList>(predicate: #Predicate { $0.deletedAt == nil }))
        let listRuns = try context.fetch(FetchDescriptor<ListRun>(predicate: #Predicate { $0.deletedAt == nil }))
        let publishedListReviews = try context.fetch(FetchDescriptor<PublishedListReview>(predicate: #Predicate { $0.deletedAt == nil }))

        let placeDTOs = places.map { p in
            PlaceDTO(id: p.id, authorId: p.authorId, createdAt: p.createdAt, updatedAt: p.updatedAt,
                     name: p.name, location: p.location, category: p.category?.rawValue, coverPhotoId: p.coverPhotoId,
                     source: inferredSource(for: p), mapItemIdentifier: p.mapItemIdentifier,
                     pointOfInterestCategory: p.pointOfInterestCategory, phoneNumber: p.phoneNumber,
                     urlString: p.urlString)
        }
        let pinDTOs = pins.map { pin in
            PinDTO(
                id: pin.id, authorId: pin.authorId, createdAt: pin.createdAt, updatedAt: pin.updatedAt,
                placeId: pin.assignedPlaceId, location: pin.location, comment: pin.comment,
                companions: pin.companions,
                kind: pin.kind.rawValue, category: pin.category?.rawValue, tags: pin.tags,
                aiTitle: pin.aiTitle, flowerMeaning: pin.flowerMeaning,
                perspective: pin.perspective.rawValue, visibility: pin.visibility.rawValue,
                isFavorite: pin.isFavorite, coverPhotoId: pin.coverPhotoId,
                photos: (pin.photos ?? []).sorted { $0.order < $1.order }.compactMap { photoDTO($0) },
                audioClips: (pin.audioClips ?? []).sorted { $0.order < $1.order }.compactMap { audioDTO($0) },
                videoClips: (pin.videoClips ?? []).sorted { $0.order < $1.order }.compactMap { videoDTO($0) }
            )
        }
        let activePlaceIds = Set(placeDTOs.map { $0.id })
        let collectionDTOs = collections.map { collection in
            UserCollectionDTO(
                id: collection.id,
                authorId: collection.authorId,
                createdAt: collection.createdAt,
                updatedAt: collection.updatedAt,
                name: collection.name,
                summary: collection.summary,
                systemIconName: collection.systemIconName,
                colorHex: collection.colorHex,
                isMagazine: collection.isMagazine,
                magazineId: collection.magazineId,
                magazineCoverImage: collection.magazineCoverImage,
                placeIds: (collection.places ?? [])
                    .filter { $0.deletedAt == nil && activePlaceIds.contains($0.id) }
                    .map { $0.id }
            )
        }
        let diaryDTOs = diaries.map { diary in
            DailyDiaryDTO(
                id: diary.id,
                date: diary.date,
                text: diary.text,
                createdAt: diary.createdAt,
                updatedAt: diary.updatedAt
            )
        }
        let publishedListDTOs = publishedLists.map { publishedListDTO($0, includePrivateSource: true) }
        let listRunDTOs = listRuns.map { run in
            ListRunDTO(
                id: run.id,
                authorId: run.authorId,
                createdAt: run.createdAt,
                updatedAt: run.updatedAt,
                listId: run.listId,
                titleSnapshot: run.titleSnapshot,
                startedAt: run.startedAt,
                completedAt: run.completedAt,
                isMapVisible: run.isMapVisible,
                archivedAt: run.archivedAt,
                mapAddedAt: run.mapAddedAt,
                checkIns: run.activeCheckIns.map { checkIn in
                    SpotCheckInDTO(
                        id: checkIn.id,
                        authorId: checkIn.authorId,
                        createdAt: checkIn.createdAt,
                        updatedAt: checkIn.updatedAt,
                        runId: run.id,
                        spotId: checkIn.spotId,
                        localPinId: checkIn.localPinId,
                        checkedInAt: checkIn.checkedInAt
                    )
                }
            )
        }
        let savedListDTOs = savedPublishedLists.map { saved in
            SavedPublishedListDTO(
                id: saved.id,
                authorId: saved.authorId,
                createdAt: saved.createdAt,
                updatedAt: saved.updatedAt,
                listId: saved.listId,
                titleSnapshot: saved.titleSnapshot,
                summarySnapshot: saved.summarySnapshot,
                emojiSnapshot: saved.emojiSnapshot,
                colorHexSnapshot: saved.colorHexSnapshot
            )
        }
        let reviewDTOs = publishedListReviews.map { review in
            PublishedListReviewDTO(
                id: review.id,
                authorId: review.authorId,
                createdAt: review.createdAt,
                updatedAt: review.updatedAt,
                listId: review.listId,
                rating: review.rating,
                comment: review.comment
            )
        }

        let bundle = ExportBundle(
            places: placeDTOs,
            pins: pinDTOs,
            collections: collectionDTOs,
            diaries: diaryDTOs,
            publishedLists: publishedListDTOs,
            savedPublishedLists: savedListDTOs,
            listRuns: listRunDTOs,
            publishedListReviews: reviewDTOs
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(bundle)

        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tochikan-export-\(stamp).json")
        try data.write(to: url)
        return url
    }

    /// 共有用に、選択した公開リストだけを書き出す。個人のピン/写真/チェックイン履歴は含めない。
    static func exportPublishedList(_ list: PublishedList) throws -> URL {
        let bundle = ExportBundle(
            places: [],
            pins: [],
            publishedLists: [publishedListDTO(list, includePrivateSource: false)]
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(bundle)

        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let title = safeFileName(list.title)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-_."))
        let prefix = title.isEmpty ? "tochikan-list" : title
        let fileName = "\(prefix)-\(stamp).\(TochikanListFile.fileExtension)"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try data.write(to: url)
        return url
    }

    /// JSON を読み込んで取り込む。既存 ID は重複追加しない。追加した件数を返す。
    static func `import`(from url: URL, context: ModelContext) throws -> ImportSummary {
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let bundle = try decoder.decode(ExportBundle.self, from: data)
        var summary = ImportSummary()

        var placeById: [UUID: Place] = [:]
        for place in try context.fetch(FetchDescriptor<Place>()) {
            placeById[place.id] = place
        }
        var pinById: [UUID: Pin] = [:]
        for pin in try context.fetch(FetchDescriptor<Pin>()) {
            pinById[pin.id] = pin
        }
        let existingCollections = try context.fetch(FetchDescriptor<UserCollection>())
        let existingCollectionIds = Set(existingCollections.map { $0.id })
        let existingDownloadedPublishedListIds = Set(
            existingCollections.compactMap { collection -> UUID? in
                guard let magazineId = collection.magazineId,
                      magazineId.hasPrefix(downloadedListCollectionPrefix) else { return nil }
                return UUID(uuidString: String(magazineId.dropFirst(downloadedListCollectionPrefix.count)))
            }
        )
        let existingDiaryIds = Set(try context.fetch(FetchDescriptor<DailyDiary>()).map { $0.id })
        let existingPublishedListIds = Set(try context.fetch(FetchDescriptor<PublishedList>()).map { $0.id })
        let existingSavedPublishedListIds = Set(try context.fetch(FetchDescriptor<SavedPublishedList>()).map { $0.id })
        let existingRunIds = Set(try context.fetch(FetchDescriptor<ListRun>()).map { $0.id })
        let existingReviewIds = Set(try context.fetch(FetchDescriptor<PublishedListReview>()).map { $0.id })

        for p in bundle.places where placeById[p.id] == nil {
            let place = Place(name: p.name, location: p.location, authorId: p.authorId)
            place.id = p.id
            place.createdAt = p.createdAt
            place.updatedAt = p.updatedAt
            place.category = p.category.flatMap(PinCategory.init(rawValue:))
            place.coverPhotoId = p.coverPhotoId
            place.source = p.source.flatMap { PlaceSource(rawValue: $0)?.rawValue } ?? PlaceSource.manual.rawValue
            place.mapItemIdentifier = p.mapItemIdentifier
            place.pointOfInterestCategory = p.pointOfInterestCategory
            place.phoneNumber = p.phoneNumber
            place.urlString = p.urlString
            context.insert(place)
            placeById[place.id] = place
            summary.places += 1
        }

        for pd in bundle.pins where pinById[pd.id] == nil {
            let pin = Pin(location: pd.location, authorId: pd.authorId, comment: pd.comment)
            pin.id = pd.id
            pin.createdAt = pd.createdAt
            pin.updatedAt = pd.updatedAt
            pin.kind = PinKind(rawValue: pd.kind) ?? .memo
            pin.category = pd.category.flatMap(PinCategory.init(rawValue:))
            pin.tags = pd.tags
            pin.companions = pd.companions ?? pd.tags
            pin.aiTitle = pd.aiTitle
            pin.flowerMeaning = pd.flowerMeaning
            pin.perspective = Perspective(rawValue: pd.perspective) ?? .local
            pin.visibility = Visibility(rawValue: pd.visibility) ?? .private
            pin.isFavorite = pd.isFavorite
            pin.coverPhotoId = pd.coverPhotoId
            if let pid = pd.placeId {
                pin.placeId = pid
                pin.placeDetached = false
                pin.place = placeById[pid]
            } else {
                pin.placeDetached = true
            }

            for ph in pd.photos {
                if let imgData = Data(base64Encoded: ph.dataBase64),
                   let fileName = try? MediaStore.save(imgData, ext: "jpg") {
                    let photo = Photo(fileName: fileName, width: ph.width, height: ph.height, order: ph.order)
                    photo.id = ph.id
                    photo.captureStyle = PhotoCaptureStyle(rawValue: ph.captureStyle) ?? .single
                    photo.pairId = ph.pairId
                    photo.isDithered = ph.isDithered ?? false
                    photo.pin = pin
                    context.insert(photo)
                }
            }
            for a in pd.audioClips {
                if let audioData = Data(base64Encoded: a.dataBase64),
                   let fileName = try? MediaStore.save(audioData, ext: "m4a") {
                    let clip = AudioClip(fileName: fileName, duration: a.duration, order: a.order)
                    clip.id = a.id
                    clip.title = a.title
                    clip.pin = pin
                    context.insert(clip)
                }
            }
            for v in pd.videoClips ?? [] {
                if let videoData = Data(base64Encoded: v.dataBase64),
                   let fileName = try? MediaStore.save(videoData, ext: "mov") {
                    let clip = VideoClip(fileName: fileName,
                                         duration: v.duration,
                                         width: v.width,
                                         height: v.height,
                                         order: v.order)
                    clip.id = v.id
                    clip.pin = pin
                    context.insert(clip)
                }
            }

            context.insert(pin)
            pinById[pin.id] = pin
            summary.pins += 1
        }

        for cd in bundle.collections where !existingCollectionIds.contains(cd.id) {
            let collection = UserCollection(name: cd.name, authorId: cd.authorId)
            collection.id = cd.id
            collection.createdAt = cd.createdAt
            collection.updatedAt = cd.updatedAt
            collection.summary = cd.summary
            collection.systemIconName = cd.systemIconName
            collection.colorHex = cd.colorHex
            collection.isMagazine = cd.isMagazine
            collection.magazineId = cd.magazineId
            collection.magazineCoverImage = cd.magazineCoverImage
            collection.places = cd.placeIds.compactMap { placeById[$0] }
            context.insert(collection)
            summary.collections += 1
        }

        for dd in bundle.diaries where !existingDiaryIds.contains(dd.id) {
            let diary = DailyDiary(date: dd.date, text: dd.text)
            diary.id = dd.id
            diary.createdAt = dd.createdAt
            diary.updatedAt = dd.updatedAt
            context.insert(diary)
            summary.diaries += 1
        }

        let shouldImportSharedPublishedListsAsUserLists =
            !bundle.publishedLists.isEmpty &&
            bundle.places.isEmpty &&
            bundle.pins.isEmpty &&
            bundle.collections.isEmpty &&
            bundle.savedPublishedLists.isEmpty &&
            bundle.listRuns.isEmpty

        if shouldImportSharedPublishedListsAsUserLists {
            for dto in bundle.publishedLists where !existingDownloadedPublishedListIds.contains(dto.id) {
                let collection = UserCollection(name: dto.title, authorId: LocalIdentity.current)
                collection.summary = dto.theme.isEmpty ? dto.summary : dto.theme
                collection.systemIconName = dto.emoji
                collection.colorHex = dto.colorHex
                collection.magazineId = downloadedListCollectionPrefix + dto.id.uuidString
                collection.createdAt = Date()
                collection.updatedAt = Date()
                collection.places = dto.spots.map { spotDTO in
                    let place = Place(name: spotDTO.name, location: spotDTO.location, authorId: LocalIdentity.current)
                    place.id = spotDTO.sourcePlaceId ?? UUID()
                    place.createdAt = Date()
                    place.updatedAt = Date()
                    place.category = spotDTO.category.flatMap(PinCategory.init(rawValue:))
                    place.mapItemIdentifier = spotDTO.mapItemIdentifier
                    place.pointOfInterestCategory = spotDTO.pointOfInterestCategory
                    place.source = PlaceSource.manual.rawValue
                    context.insert(place)
                    return place
                }
                context.insert(collection)
                summary.collections += 1
            }

            try context.save()
            return summary
        }

        var publishedListById: [UUID: PublishedList] = [:]
        var publishedSpotById: [UUID: PublishedSpot] = [:]
        for list in try context.fetch(FetchDescriptor<PublishedList>()) {
            publishedListById[list.id] = list
            for spot in list.spots ?? [] {
                publishedSpotById[spot.id] = spot
            }
        }

        for dto in bundle.publishedLists where !existingPublishedListIds.contains(dto.id) {
            let list = PublishedList(title: dto.title, authorId: dto.authorId)
            list.id = dto.id
            list.createdAt = dto.createdAt
            list.updatedAt = dto.updatedAt
            list.summary = dto.summary
            list.theme = dto.theme
            list.emoji = dto.emoji
            list.colorHex = dto.colorHex
            list.sourceCollectionId = dto.sourceCollectionId
            list.externalSourceId = dto.externalSourceId
            list.creatorDisplayName = dto.creatorDisplayName ?? ""
            list.creatorHandle = dto.creatorHandle ?? ""
            list.creatorAvatarEmoji = dto.creatorAvatarEmoji ?? "👤"
            list.isOfficial = dto.isOfficial ?? false
            list.publicationState = dto.publicationState
            list.publishedAt = dto.publishedAt
            list.publicRecordName = dto.publicRecordName
            list.currentPublicVersionRecordName = dto.currentPublicVersionRecordName
            list.publicVersionNumber = dto.publicVersionNumber ?? 0
            context.insert(list)
            publishedListById[list.id] = list
            summary.publishedLists += 1

            for spotDTO in dto.spots {
                let spot = PublishedSpot(name: spotDTO.name, location: spotDTO.location, authorId: spotDTO.authorId)
                spot.id = spotDTO.id
                spot.createdAt = spotDTO.createdAt
                spot.updatedAt = spotDTO.updatedAt
                spot.sourcePlaceId = spotDTO.sourcePlaceId
                spot.publicNote = spotDTO.publicNote
                spot.category = spotDTO.category.flatMap(PinCategory.init(rawValue:))
                spot.mapItemIdentifier = spotDTO.mapItemIdentifier
                spot.pointOfInterestCategory = spotDTO.pointOfInterestCategory
                spot.listId = dto.id
                spot.list = list
                context.insert(spot)
                publishedSpotById[spot.id] = spot
            }
        }

        for dto in bundle.savedPublishedLists where !existingSavedPublishedListIds.contains(dto.id) {
            guard let listId = dto.listId, let list = publishedListById[listId] else { continue }
            let saved = SavedPublishedList(list: list, authorId: dto.authorId)
            saved.id = dto.id
            saved.createdAt = dto.createdAt
            saved.updatedAt = dto.updatedAt
            saved.listId = dto.listId
            saved.titleSnapshot = dto.titleSnapshot
            saved.summarySnapshot = dto.summarySnapshot
            saved.emojiSnapshot = dto.emojiSnapshot
            saved.colorHexSnapshot = dto.colorHexSnapshot
            context.insert(saved)
            summary.savedPublishedLists += 1
        }

        for dto in bundle.listRuns where !existingRunIds.contains(dto.id) {
            guard let listId = dto.listId, let list = publishedListById[listId] else { continue }
            let run = ListRun(list: list, authorId: dto.authorId)
            run.id = dto.id
            run.createdAt = dto.createdAt
            run.updatedAt = dto.updatedAt
            run.startedAt = dto.startedAt
            run.completedAt = dto.completedAt
            run.isMapVisible = dto.isMapVisible ?? true
            run.archivedAt = dto.archivedAt
            run.mapAddedAt = dto.mapAddedAt ?? dto.startedAt
            run.titleSnapshot = dto.titleSnapshot
            context.insert(run)
            summary.listRuns += 1

            for checkInDTO in dto.checkIns {
                guard let spot = publishedSpotById[checkInDTO.spotId],
                      let pinId = checkInDTO.localPinId,
                      let pin = pinById[pinId] else { continue }
                let checkIn = SpotCheckIn(run: run, spot: spot, pin: pin, authorId: checkInDTO.authorId)
                checkIn.id = checkInDTO.id
                checkIn.createdAt = checkInDTO.createdAt
                checkIn.updatedAt = checkInDTO.updatedAt
                checkIn.checkedInAt = checkInDTO.checkedInAt
                context.insert(checkIn)
            }
        }

        for dto in bundle.publishedListReviews where !existingReviewIds.contains(dto.id) {
            guard let listId = dto.listId, let list = publishedListById[listId] else { continue }
            let review = PublishedListReview(list: list, authorId: dto.authorId, rating: dto.rating, comment: dto.comment)
            review.id = dto.id
            review.createdAt = dto.createdAt
            review.updatedAt = dto.updatedAt
            context.insert(review)
            summary.publishedListReviews += 1
        }

        try context.save()
        return summary
    }

    // MARK: - DTO 変換

    private static func photoDTO(_ p: Photo) -> PhotoDTO? {
        guard let data = MediaStore.load(p.fileName) else { return nil }
        return PhotoDTO(id: p.id, captureStyle: p.captureStyle.rawValue, pairId: p.pairId,
                        isDithered: p.isDithered,
                        order: p.order, width: p.width, height: p.height,
                        dataBase64: data.base64EncodedString())
    }

    private static func audioDTO(_ a: AudioClip) -> AudioDTO? {
        guard let data = MediaStore.load(a.fileName) else { return nil }
        return AudioDTO(id: a.id, order: a.order, duration: a.duration, title: a.title,
                        dataBase64: data.base64EncodedString())
    }

    private static func videoDTO(_ v: VideoClip) -> VideoDTO? {
        guard let data = MediaStore.load(v.fileName) else { return nil }
        return VideoDTO(id: v.id, order: v.order, duration: v.duration,
                        width: v.width, height: v.height,
                        dataBase64: data.base64EncodedString())
    }

    private static func inferredSource(for place: Place) -> String {
        let hasMapKitIdentity = !(place.mapItemIdentifier ?? "").isEmpty ||
        !(place.pointOfInterestCategory ?? "").isEmpty
        return hasMapKitIdentity ? PlaceSource.mapKitConfirmed.rawValue : PlaceSource.manual.rawValue
    }

    private static func publishedListDTO(_ list: PublishedList, includePrivateSource: Bool) -> PublishedListDTO {
        PublishedListDTO(
            id: list.id,
            authorId: list.authorId,
            createdAt: list.createdAt,
            updatedAt: list.updatedAt,
            title: list.title,
            summary: list.summary,
            theme: list.theme,
            emoji: list.emoji,
            colorHex: list.colorHex,
            sourceCollectionId: includePrivateSource ? list.sourceCollectionId : nil,
            externalSourceId: list.externalSourceId,
            creatorDisplayName: list.creatorDisplayName,
            creatorHandle: list.creatorHandle,
            creatorAvatarEmoji: list.creatorAvatarEmoji,
            isOfficial: list.isOfficial,
            publicationState: ListPublicationState.published.rawValue,
            publishedAt: list.publishedAt ?? Date(),
            publicRecordName: includePrivateSource ? list.publicRecordName : nil,
            currentPublicVersionRecordName: list.currentPublicVersionRecordName,
            publicVersionNumber: list.publicVersionNumber,
            spots: list.activeSpots.map { spot in
                PublishedSpotDTO(
                    id: spot.id,
                    authorId: spot.authorId,
                    createdAt: spot.createdAt,
                    updatedAt: spot.updatedAt,
                    sourcePlaceId: includePrivateSource ? spot.sourcePlaceId : nil,
                    name: spot.name,
                    publicNote: spot.publicNote,
                    location: spot.location,
                    category: spot.category?.rawValue,
                    mapItemIdentifier: spot.mapItemIdentifier,
                    pointOfInterestCategory: spot.pointOfInterestCategory,
                    listId: list.id
                )
            }
        )
    }

    private static func safeFileName(_ rawValue: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        return rawValue
            .unicodeScalars
            .map { allowed.contains($0) ? Character($0).description : "-" }
            .joined()
    }

    private static let downloadedListCollectionPrefix = "downloaded-list-"
}
