import CloudKit
import Foundation
import SwiftData

enum CloudKitPublicListPublisher {
    private static let listRecordType = "TochikanPublicList"
    private static let listVersionRecordType = "TochikanPublicListVersion"
    private static let schemaVersion = 1

    static var iCloudAvailable: Bool {
        TochikanCloudKit.iCloudAvailable
    }

    struct PublishResult {
        var versionNumber: Int
        var versionRecordName: String

        var message: String {
            "公開しました: v\(versionNumber)"
        }
    }

    @MainActor
    static func publish(_ list: PublishedList, context: ModelContext) async throws -> PublishResult {
        let database = TochikanCloudKit.container.publicCloudDatabase
        let now = Date()
        let listRecordName = list.publicRecordName ?? "public-list-\(list.id.uuidString)"
        let nextVersion = max(list.publicVersionNumber + 1, 1)
        let versionRecordName = "\(listRecordName)-v\(nextVersion)-\(Int(now.timeIntervalSince1970))"

        let versionRecord = CKRecord(
            recordType: listVersionRecordType,
            recordID: CKRecord.ID(recordName: versionRecordName)
        )
        fillVersionRecord(versionRecord, from: list, versionNumber: nextVersion, publishedAt: now)
        _ = try await database.save(versionRecord)

        let listRecord = try await TochikanCloudKit.recordOrNew(
            in: database,
            recordType: listRecordType,
            recordName: listRecordName
        )
        fillListRecord(
            listRecord,
            from: list,
            currentVersionRecordName: versionRecordName,
            versionNumber: nextVersion,
            publishedAt: now
        )
        _ = try await database.save(listRecord)

        list.publicRecordName = listRecordName
        list.currentPublicVersionRecordName = versionRecordName
        list.publicVersionNumber = nextVersion
        list.state = .published
        list.publishedAt = now
        list.updatedAt = now
        try context.save()

        return PublishResult(
            versionNumber: nextVersion,
            versionRecordName: versionRecordName
        )
    }

    private static func fillListRecord(
        _ record: CKRecord,
        from list: PublishedList,
        currentVersionRecordName: String,
        versionNumber: Int,
        publishedAt: Date
    ) {
        record["schemaVersion"] = NSNumber(value: schemaVersion)
        record["listId"] = list.id.uuidString
        record["authorId"] = list.authorId.uuidString
        record["title"] = list.title
        record["summary"] = list.summary
        record["theme"] = list.theme
        record["emoji"] = list.emoji
        record["colorHex"] = list.colorHex
        record["creatorDisplayName"] = list.creatorDisplayName
        record["creatorHandle"] = list.creatorHandle
        record["creatorAvatarEmoji"] = list.creatorAvatarEmoji
        record["isOfficial"] = NSNumber(value: list.isOfficial)
        record["spotCount"] = NSNumber(value: list.activeSpots.count)
        record["currentVersionNumber"] = NSNumber(value: versionNumber)
        record["currentVersionRecordName"] = currentVersionRecordName
        record["publishedAt"] = publishedAt
        record["updatedAt"] = Date()
    }

    private static func fillVersionRecord(
        _ record: CKRecord,
        from list: PublishedList,
        versionNumber: Int,
        publishedAt: Date
    ) {
        record["schemaVersion"] = NSNumber(value: schemaVersion)
        record["listId"] = list.id.uuidString
        record["authorId"] = list.authorId.uuidString
        record["versionNumber"] = NSNumber(value: versionNumber)
        record["publishedAt"] = publishedAt
        record["title"] = list.title
        record["summary"] = list.summary
        record["theme"] = list.theme
        record["emoji"] = list.emoji
        record["colorHex"] = list.colorHex
        record["creatorDisplayName"] = list.creatorDisplayName
        record["creatorHandle"] = list.creatorHandle
        record["creatorAvatarEmoji"] = list.creatorAvatarEmoji
        record["isOfficial"] = NSNumber(value: list.isOfficial)
        record["spotsJSON"] = publicSpotsJSONString(for: list)
    }

    private static func publicSpotsJSONString(for list: PublishedList) -> String {
        let spots = list.activeSpots.map { spot in
            PublicSpotSnapshot(
                id: spot.id,
                name: spot.name,
                publicNote: spot.publicNote,
                latitude: spot.location.latitude,
                longitude: spot.location.longitude,
                category: spot.category?.rawValue,
                mapItemIdentifier: spot.mapItemIdentifier,
                pointOfInterestCategory: spot.pointOfInterestCategory
            )
        }
        guard let data = try? JSONEncoder().encode(spots),
              let json = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return json
    }
}

private struct PublicSpotSnapshot: Codable {
    var id: UUID
    var name: String
    var publicNote: String
    var latitude: Double
    var longitude: Double
    var category: String?
    var mapItemIdentifier: String?
    var pointOfInterestCategory: String?
}
