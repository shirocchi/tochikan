import Foundation
import SwiftData

enum CloudKitSyncSettings {
    static let isEnabledKey = "tochikan.iCloudSyncEnabled"
    static let legacyBackupEnabledKey = "tochikan.iCloudBackupEnabled"
    static let lastSyncAtKey = "tochikan.iCloudLastSyncAt"

    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: isEnabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: isEnabledKey) }
    }

    static var lastSyncAt: Date? {
        get {
            let timestamp = UserDefaults.standard.double(forKey: lastSyncAtKey)
            guard timestamp > 0 else { return nil }
            return Date(timeIntervalSince1970: timestamp)
        }
        set {
            UserDefaults.standard.set(newValue?.timeIntervalSince1970 ?? 0, forKey: lastSyncAtKey)
        }
    }

    static func migrateLegacyBackupSetting() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: legacyBackupEnabledKey) != nil else { return }
        if defaults.object(forKey: isEnabledKey) == nil {
            defaults.set(defaults.bool(forKey: legacyBackupEnabledKey), forKey: isEnabledKey)
        }
        defaults.removeObject(forKey: legacyBackupEnabledKey)
    }
}

@MainActor
enum CloudKitSyncService {
    enum Trigger {
        case appLaunch
        case localSave
        case manual
        case background
    }

    struct SyncResult {
        var backup: CloudKitBackupService.BackupResult
        var trigger: Trigger

        var message: String {
            "iCloudに同期しました: メディア\(backup.mediaAssetsSaved)件 / 失敗\(backup.mediaAssetsFailed)件"
        }
    }

    private static var isSyncing = false
    private static var pendingContext: ModelContext?

    static func syncNow(context: ModelContext, trigger: Trigger) async throws -> SyncResult {
        try await requireAvailableAccount()
        let backup = try await CloudKitBackupService.saveBackup(context: context)
        CloudKitSyncSettings.lastSyncAt = Date()
        return SyncResult(backup: backup, trigger: trigger)
    }

    static func syncIfEnabled(context: ModelContext, trigger: Trigger) async {
        CloudKitSyncSettings.migrateLegacyBackupSetting()
        guard CloudKitSyncSettings.isEnabled else { return }
        do {
            _ = try await syncNow(context: context, trigger: trigger)
        } catch {
            // 自動同期では画面を邪魔しない。明示操作時だけAccountViewで短く伝える。
        }
    }

    static func scheduleAfterLocalSave(context: ModelContext) {
        CloudKitSyncSettings.migrateLegacyBackupSetting()
        guard CloudKitSyncSettings.isEnabled else { return }
        pendingContext = context
        guard !isSyncing else { return }

        isSyncing = true
        Task { @MainActor in
            defer {
                isSyncing = false
                pendingContext = nil
            }
            try? await Task.sleep(for: .seconds(1))
            guard let context = pendingContext else { return }
            await syncIfEnabled(context: context, trigger: .localSave)
        }
    }

    static func restoreLatest(context: ModelContext) async throws -> CloudKitBackupService.RestoreResult {
        try await requireAvailableAccount()
        let result = try await CloudKitBackupService.restoreLatestBackup(context: context)
        CloudKitSyncSettings.lastSyncAt = Date()
        return result
    }

    static func deletePrivateData() async throws -> CloudKitBackupService.DeleteResult {
        try await requireAvailableAccount()
        let result = try await CloudKitBackupService.deletePrivateData()
        CloudKitSyncSettings.isEnabled = false
        CloudKitSyncSettings.lastSyncAt = nil
        return result
    }

    private static func requireAvailableAccount() async throws {
        let availability = await CloudKitBackupService.accountAvailability()
        guard availability.isAvailable else {
            throw CloudKitSyncError.unavailable(availability)
        }
    }
}

enum CloudKitSyncError: LocalizedError {
    case unavailable(CloudKitAccountAvailability)

    var errorDescription: String? {
        switch self {
        case .unavailable(.noAccount):
            "このiPhoneでiCloudにサインインすると使えます"
        case .unavailable(.restricted):
            "iCloudが制限されています"
        case .unavailable(.temporarilyUnavailable):
            "iCloudが一時的に利用できません"
        case .unavailable:
            "iCloudの状態を確認できません"
        }
    }
}
