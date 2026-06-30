import Foundation
import SwiftData

/// ピンに添付する短い動画。
///
/// 写真や音声と同じく、実体は Application Support/Media に置き、
/// SwiftData には相対ファイル名とメタ情報だけを保存する。
@Model
final class VideoClip {
    var id: UUID = UUID()
    var createdAt: Date = Date()

    var fileName: String = ""
    var duration: Double = 0
    var width: Int = 0
    var height: Int = 0
    var order: Int = 0

    var pin: Pin?

    init(fileName: String, duration: Double = 0, width: Int = 0, height: Int = 0, order: Int = 0) {
        self.id = UUID()
        self.createdAt = Date()
        self.fileName = fileName
        self.duration = duration
        self.width = width
        self.height = height
        self.order = order
    }
}
