import CloudKit
import Foundation
import SwiftData

enum CloudKitBackupService {
    private static let snapshotRecordType = "TochikanPrivateSnapshot"
    private static let mediaRecordType = "TochikanPrivateMediaAsset"
    private static let latestSnapshotRecordName = "private-latest"
    private static let schemaVersion = 1

    static var iCloudAvailable: Bool {
        TochikanCloudKit.iCloudAvailable
    }

    static func accountAvailability() async -> CloudKitAccountAvailability {
        await TochikanCloudKit.accountAvailability()
    }

    struct BackupResult {
        var mediaAssetsSaved = 0
        var mediaAssetsFailed = 0

        var message: String {
            "iCloudバックアップに保存しました: メディア\(mediaAssetsSaved)件 / 失敗\(mediaAssetsFailed)件"
        }
    }

    struct RestoreResult {
        var importSummary: DataPortability.ImportSummary

        var message: String {
            "iCloudバックアップから取り込みました: \(importSummary.message)"
        }
    }

    @MainActor
    static func saveBackup(context: ModelContext) async throws -> BackupResult {
        let exportURL = try DataPortability.export(context: context)
        defer { try? FileManager.default.removeItem(at: exportURL) }

        let database = TochikanCloudKit.container.privateCloudDatabase
        let snapshotRecord = try await TochikanCloudKit.recordOrNew(
            in: database,
            recordType: snapshotRecordType,
            recordName: latestSnapshotRecordName
        )
        snapshotRecord["schemaVersion"] = NSNumber(value: schemaVersion)
        snapshotRecord["updatedAt"] = Date()
        snapshotRecord["source"] = "local-swiftdata"
        snapshotRecord["exportArchive"] = CKAsset(fileURL: exportURL)
        _ = try await database.save(snapshotRecord)

        let mediaResult = await saveMediaAssets(database: database)
        return BackupResult(
            mediaAssetsSaved: mediaResult.saved,
            mediaAssetsFailed: mediaResult.failed
        )
    }

    @MainActor
    static func restoreLatestBackup(context: ModelContext) async throws -> RestoreResult {
        let recordID = CKRecord.ID(recordName: latestSnapshotRecordName)
        let record = try await TochikanCloudKit.container.privateCloudDatabase.record(for: recordID)
        guard let asset = record["exportArchive"] as? CKAsset,
              let assetURL = asset.fileURL else {
            throw CloudKitBackupError.missingSnapshotAsset
        }

        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("tochikan-private-restore-\(UUID().uuidString).json")
        try FileManager.default.copyItem(at: assetURL, to: temporaryURL)
        defer { try? FileManager.default.removeItem(at: temporaryURL) }

        let summary = try DataPortability.import(from: temporaryURL, context: context)
        return RestoreResult(importSummary: summary)
    }

    private static func saveMediaAssets(database: CKDatabase) async -> (saved: Int, failed: Int) {
        guard let files = mediaFiles() else { return (0, 0) }
        var saved = 0
        var failed = 0

        for file in files {
            do {
                let recordName = "private-media-\(safeRecordName(file.lastPathComponent))"
                let record = try await TochikanCloudKit.recordOrNew(
                    in: database,
                    recordType: mediaRecordType,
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

    private static func safeRecordName(_ rawValue: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        return rawValue.unicodeScalars
            .map { allowed.contains($0) ? String($0) : "_" }
            .joined()
    }
}

private enum CloudKitBackupError: LocalizedError {
    case missingSnapshotAsset

    var errorDescription: String? {
        switch self {
        case .missingSnapshotAsset:
            "Private DBのバックアップファイルを読み込めません"
        }
    }
}
