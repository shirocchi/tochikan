import Foundation

/// 写真・音声ファイルの保存場所。
///
/// DB(SwiftData)には入れず、アプリの Application Support 配下に実ファイルを置き、
/// Photo.fileName / AudioClip.fileName で相対パス参照する(DB 肥大化・同期コスト回避)。
enum MediaStore {
    struct Summary: Equatable {
        var fileCount: Int = 0
        var totalBytes: Int64 = 0

        var formattedSize: String {
            ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
        }
    }

    private static let folder = "Media"

    /// メディア保存ディレクトリ(無ければ作成)。
    static func directory() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dir = base.appendingPathComponent(folder, isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    /// データを保存し、参照用の相対ファイル名を返す。
    @discardableResult
    static func save(_ data: Data, ext: String) throws -> String {
        let fileName = "\(UUID().uuidString).\(ext)"
        let url = try directory().appendingPathComponent(fileName)
        try data.write(to: url, options: .atomic)
        return fileName
    }

    /// 相対ファイル名から実 URL を得る。
    static func url(for fileName: String) -> URL? {
        guard let dir = try? directory() else { return nil }
        return dir.appendingPathComponent(fileName)
    }

    static func load(_ fileName: String) -> Data? {
        guard let url = url(for: fileName) else { return nil }
        return try? Data(contentsOf: url)
    }

    static func delete(_ fileName: String) {
        guard let url = url(for: fileName) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    static func deleteAll() {
        guard let dir = try? directory(),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        else { return }
        for file in files {
            try? FileManager.default.removeItem(at: file)
        }
    }

    static func summary() -> Summary {
        guard let dir = try? directory(),
              let files = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.fileSizeKey],
                options: [.skipsHiddenFiles]
              )
        else { return Summary() }

        var totalBytes: Int64 = 0
        var fileCount = 0
        for file in files {
            guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true
            else { continue }
            fileCount += 1
            totalBytes += Int64(values.fileSize ?? 0)
        }
        return Summary(fileCount: fileCount, totalBytes: totalBytes)
    }
}
