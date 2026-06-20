import Foundation

/// 写真・音声ファイルの保存場所。
///
/// DB(SwiftData)には入れず、アプリの Application Support 配下に実ファイルを置き、
/// Photo.fileName / AudioClip.fileName で相対パス参照する(DB 肥大化・同期コスト回避)。
enum MediaStore {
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
}
