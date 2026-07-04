import CloudKit
import Foundation
import SwiftData

enum CloudKitDataSync {
    enum AccountAvailability: Sendable, Equatable {
        case available
        case noAccount
        case restricted
        case temporarilyUnavailable
        case couldNotDetermine

        var isAvailable: Bool {
            self == .available
        }
    }

    static var containerIdentifier: String {
        if Bundle.main.bundleIdentifier == "com.yutashirotani.tochikan.lists" {
            return "iCloud.com.yutashirotani.tochikan.lists"
        }
        return "iCloud.com.yutashirotani.tochikan"
    }

    private static let privateSnapshotRecordType = "TochikanPrivateSnapshot"
    private static let privateMediaRecordType = "TochikanPrivateMediaAsset"
    private static let publicListRecordType = "TochikanPublicList"
    private static let publicListVersionRecordType = "TochikanPublicListVersion"
    private static let latestPrivateSnapshotRecordName = "private-latest"
    private static let schemaVersion = 1

    static var container: CKContainer {
        CKContainer(identifier: containerIdentifier)
    }

    static var iCloudAvailable: Bool {
        FileManager.default.ubiquityIdentityToken != nil
    }

    static func accountAvailability() async -> AccountAvailability {
        await withCheckedContinuation { continuation in
            container.accountStatus { status, _ in
                let availability: AccountAvailability
                switch status {
                case .available:
                    availability = .available
                case .noAccount:
                    availability = .noAccount
                case .restricted:
                    availability = .restricted
                case .temporarilyUnavailable:
                    availability = .temporarilyUnavailable
                case .couldNotDetermine:
                    availability = .couldNotDetermine
                @unknown default:
                    availability = .couldNotDetermine
                }
                continuation.resume(returning: availability)
            }
        }
    }

    struct PrivateBackupResult {
        var mediaAssetsSaved = 0
        var mediaAssetsFailed = 0

        var message: String {
            "iCloudに保存しました: メディア\(mediaAssetsSaved)件 / 失敗\(mediaAssetsFailed)件"
        }
    }

    struct PrivateRestoreResult {
        var importSummary: DataPortability.ImportSummary

        var message: String {
            "iCloudから取り込みました: \(importSummary.message)"
        }
    }

    struct PublicPublishResult {
        var versionNumber: Int
        var versionRecordName: String

        var message: String {
            "公開しました: v\(versionNumber)"
        }
    }

    @MainActor
    static func savePrivateBackup(context: ModelContext) async throws -> PrivateBackupResult {
        let exportURL = try DataPortability.export(context: context)
        defer { try? FileManager.default.removeItem(at: exportURL) }

        let database = container.privateCloudDatabase
        let snapshotRecord = try await recordOrNew(
            in: database,
            recordType: privateSnapshotRecordType,
            recordName: latestPrivateSnapshotRecordName
        )
        snapshotRecord["schemaVersion"] = NSNumber(value: schemaVersion)
        snapshotRecord["updatedAt"] = Date()
        snapshotRecord["source"] = "local-swiftdata"
        snapshotRecord["exportArchive"] = CKAsset(fileURL: exportURL)
        _ = try await database.save(snapshotRecord)

        let mediaResult = await savePrivateMediaAssets(database: database)
        return PrivateBackupResult(
            mediaAssetsSaved: mediaResult.saved,
            mediaAssetsFailed: mediaResult.failed
        )
    }

    @MainActor
    static func restoreLatestPrivateBackup(context: ModelContext) async throws -> PrivateRestoreResult {
        let recordID = CKRecord.ID(recordName: latestPrivateSnapshotRecordName)
        let record = try await container.privateCloudDatabase.record(for: recordID)
        guard let asset = record["exportArchive"] as? CKAsset,
              let assetURL = asset.fileURL else {
            throw SyncError.missingSnapshotAsset
        }

        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("tochikan-private-restore-\(UUID().uuidString).json")
        try FileManager.default.copyItem(at: assetURL, to: temporaryURL)
        defer { try? FileManager.default.removeItem(at: temporaryURL) }

        let summary = try DataPortability.import(from: temporaryURL, context: context)
        return PrivateRestoreResult(importSummary: summary)
    }

    @MainActor
    static func publishToPublicDB(_ list: PublishedList, context: ModelContext) async throws -> PublicPublishResult {
        let database = container.publicCloudDatabase
        let now = Date()
        let listRecordName = list.publicRecordName ?? "public-list-\(list.id.uuidString)"
        let nextVersion = max(list.publicVersionNumber + 1, 1)
        let versionRecordName = "\(listRecordName)-v\(nextVersion)-\(Int(now.timeIntervalSince1970))"

        let versionRecord = CKRecord(
            recordType: publicListVersionRecordType,
            recordID: CKRecord.ID(recordName: versionRecordName)
        )
        fillVersionRecord(versionRecord, from: list, versionNumber: nextVersion, publishedAt: now)
        _ = try await database.save(versionRecord)

        let listRecord = try await recordOrNew(
            in: database,
            recordType: publicListRecordType,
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

        return PublicPublishResult(
            versionNumber: nextVersion,
            versionRecordName: versionRecordName
        )
    }

    private static func recordOrNew(in database: CKDatabase, recordType: String, recordName: String) async throws -> CKRecord {
        let recordID = CKRecord.ID(recordName: recordName)
        do {
            return try await database.record(for: recordID)
        } catch let error as CKError where error.code == .unknownItem {
            return CKRecord(recordType: recordType, recordID: recordID)
        }
    }

    private static func savePrivateMediaAssets(database: CKDatabase) async -> (saved: Int, failed: Int) {
        guard let files = mediaFiles() else { return (0, 0) }
        var saved = 0
        var failed = 0

        for file in files {
            do {
                let recordName = "private-media-\(safeRecordName(file.lastPathComponent))"
                let record = try await recordOrNew(
                    in: database,
                    recordType: privateMediaRecordType,
                    recordName: recordName
                )
                record["schemaVersion"] = NSNumber(value: schemaVersion)
                record["fileName"] = file.lastPathComponent
                record["updatedAt"] = Date()
                record["asset"] = CKAsset(fileURL: file)
                _ = try await database.save(record)
                saved += 1
            } catch {
                failed += 1
            }
        }

        return (saved, failed)
    }

    private static func mediaFiles() -> [URL]? {
        guard let directory = try? MediaStore.directory() else { return nil }
        return try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )
        .filter { file in
            (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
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

    private static func safeRecordName(_ rawValue: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        return rawValue.unicodeScalars
            .map { allowed.contains($0) ? String($0) : "_" }
            .joined()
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

private enum SyncError: LocalizedError {
    case missingSnapshotAsset

    var errorDescription: String? {
        switch self {
        case .missingSnapshotAsset:
            "Private DBのバックアップファイルを読み込めません"
        }
    }
}
