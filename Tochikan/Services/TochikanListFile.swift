import Foundation
import UniformTypeIdentifiers

enum TochikanListFile {
    static let typeIdentifier = "com.yutashirotani.tochikan.list"
    static let fileExtension = "tochikanlist"

    static func canOpen(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        let ext = url.pathExtension.lowercased()
        return ext == fileExtension || ext == "json"
    }
}

extension UTType {
    static let tochikanList = UTType(exportedAs: TochikanListFile.typeIdentifier)
}
