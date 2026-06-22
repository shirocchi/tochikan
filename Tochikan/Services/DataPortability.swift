import Foundation
import SwiftData

/// 全データ(ピン・場所・写真・音声)の書き出し / 読み込み。
@MainActor
enum DataPortability {

    /// すべてを 1 つの JSON ファイルに書き出して、その URL を返す。
    static func export(context: ModelContext) throws -> URL {
        let places = try context.fetch(FetchDescriptor<Place>(predicate: #Predicate { $0.deletedAt == nil }))
        let pins = try context.fetch(FetchDescriptor<Pin>(predicate: #Predicate { $0.deletedAt == nil }))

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
                kind: pin.kind.rawValue, category: pin.category?.rawValue, tags: pin.tags,
                aiTitle: pin.aiTitle, flowerMeaning: pin.flowerMeaning,
                perspective: pin.perspective.rawValue, visibility: pin.visibility.rawValue,
                isFavorite: pin.isFavorite, coverPhotoId: pin.coverPhotoId,
                photos: (pin.photos ?? []).sorted { $0.order < $1.order }.compactMap { photoDTO($0) },
                audioClips: (pin.audioClips ?? []).sorted { $0.order < $1.order }.compactMap { audioDTO($0) }
            )
        }

        let bundle = ExportBundle(places: placeDTOs, pins: pinDTOs)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(bundle)

        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tochikan-export-\(stamp).json")
        try data.write(to: url)
        return url
    }

    /// JSON を読み込んで取り込む。既存 ID は重複追加しない。追加した件数を返す。
    static func `import`(from url: URL, context: ModelContext) throws -> Int {
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let bundle = try decoder.decode(ExportBundle.self, from: data)

        let existingPinIds = Set(try context.fetch(FetchDescriptor<Pin>()).map { $0.id })
        let existingPlaceIds = Set(try context.fetch(FetchDescriptor<Place>()).map { $0.id })

        for p in bundle.places where !existingPlaceIds.contains(p.id) {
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
        }

        var added = 0
        for pd in bundle.pins where !existingPinIds.contains(pd.id) {
            let pin = Pin(location: pd.location, authorId: pd.authorId, comment: pd.comment)
            pin.id = pd.id
            pin.createdAt = pd.createdAt
            pin.updatedAt = pd.updatedAt
            pin.kind = PinKind(rawValue: pd.kind) ?? .memo
            pin.category = pd.category.flatMap(PinCategory.init(rawValue:))
            pin.tags = pd.tags
            pin.aiTitle = pd.aiTitle
            pin.flowerMeaning = pd.flowerMeaning
            pin.perspective = Perspective(rawValue: pd.perspective) ?? .local
            pin.visibility = Visibility(rawValue: pd.visibility) ?? .private
            pin.isFavorite = pd.isFavorite
            pin.coverPhotoId = pd.coverPhotoId
            if let pid = pd.placeId {
                pin.placeId = pid
                pin.placeDetached = false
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

            context.insert(pin)
            added += 1
        }
        return added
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

    private static func inferredSource(for place: Place) -> String {
        let hasMapKitIdentity = !(place.mapItemIdentifier ?? "").isEmpty ||
        !(place.pointOfInterestCategory ?? "").isEmpty
        return hasMapKitIdentity ? PlaceSource.mapKitConfirmed.rawValue : PlaceSource.manual.rawValue
    }
}
