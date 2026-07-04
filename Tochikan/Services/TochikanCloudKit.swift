import CloudKit
import Foundation

enum CloudKitAccountAvailability: Sendable, Equatable {
    case available
    case noAccount
    case restricted
    case temporarilyUnavailable
    case couldNotDetermine

    var isAvailable: Bool {
        self == .available
    }
}

enum TochikanCloudKit {
    static var containerIdentifier: String {
        if Bundle.main.bundleIdentifier == "com.yutashirotani.tochikan.lists" {
            return "iCloud.com.yutashirotani.tochikan.lists"
        }
        return "iCloud.com.yutashirotani.tochikan"
    }

    static var container: CKContainer {
        CKContainer(identifier: containerIdentifier)
    }

    static var iCloudAvailable: Bool {
        FileManager.default.ubiquityIdentityToken != nil
    }

    static func accountAvailability() async -> CloudKitAccountAvailability {
        await withCheckedContinuation { continuation in
            container.accountStatus { status, _ in
                let availability: CloudKitAccountAvailability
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

    static func recordOrNew(in database: CKDatabase, recordType: String, recordName: String) async throws -> CKRecord {
        let recordID = CKRecord.ID(recordName: recordName)
        do {
            return try await database.record(for: recordID)
        } catch let error as CKError where error.code == .unknownItem {
            return CKRecord(recordType: recordType, recordID: recordID)
        }
    }
}
