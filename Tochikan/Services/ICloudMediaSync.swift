import Foundation

enum ICloudMediaSync {
    struct ResultSummary: Equatable {
        var copied: Int = 0
        var skipped: Int = 0
        var failed: Int = 0

        var message: String {
            "コピー\(copied)件 / 既存\(skipped)件 / 失敗\(failed)件"
        }
    }

    enum SyncError: LocalizedError {
        case unavailable

        var errorDescription: String? {
            switch self {
            case .unavailable:
                "iCloud Driveを使用できません"
            }
        }
    }

    private static let containerIdentifier = "iCloud.com.yutashirotani.tochikan"
    private static let mediaFolderName = "Tochikan Media"

    static func mediaFolderURL(create: Bool = true) throws -> URL {
        guard let container = FileManager.default.url(forUbiquityContainerIdentifier: containerIdentifier) else {
            throw SyncError.unavailable
        }

        let documents = container.appendingPathComponent("Documents", isDirectory: true)
        let folder = documents.appendingPathComponent(mediaFolderName, isDirectory: true)
        if create {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        return folder
    }

    static func cloudSummary() -> MediaStore.Summary {
        guard let folder = try? mediaFolderURL(create: false),
              let files = try? FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [.fileSizeKey],
                options: [.skipsHiddenFiles]
              )
        else { return MediaStore.Summary() }

        var summary = MediaStore.Summary()
        for file in files {
            guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true
            else { continue }
            summary.fileCount += 1
            summary.totalBytes += Int64(values.fileSize ?? 0)
        }
        return summary
    }

    static func copyLocalToCloud() throws -> ResultSummary {
        let source = try MediaStore.directory()
        let destination = try mediaFolderURL()
        return copyMissingFiles(from: source, to: destination, replacingChangedFiles: true)
    }

    static func restoreMissingLocalFiles() throws -> ResultSummary {
        let source = try mediaFolderURL(create: false)
        let destination = try MediaStore.directory()
        return copyMissingFiles(from: source, to: destination, replacingChangedFiles: false)
    }

    private static func copyMissingFiles(from source: URL, to destination: URL, replacingChangedFiles: Bool) -> ResultSummary {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: source,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return ResultSummary() }

        var result = ResultSummary()
        for file in files {
            guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true
            else { continue }

            let target = destination.appendingPathComponent(file.lastPathComponent)
            if fm.fileExists(atPath: target.path) {
                if replacingChangedFiles, fileSize(at: file) != fileSize(at: target) {
                    do {
                        try fm.removeItem(at: target)
                        try fm.copyItem(at: file, to: target)
                        result.copied += 1
                    } catch {
                        result.failed += 1
                    }
                } else {
                    result.skipped += 1
                }
                continue
            }

            do {
                try fm.copyItem(at: file, to: target)
                result.copied += 1
            } catch {
                result.failed += 1
            }
        }
        return result
    }

    private static func fileSize(at url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }
}
