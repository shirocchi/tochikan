import Foundation
import SwiftData

/// ピンに添付する音声(環境音など。例: 蝉の音、波の音、街の喧騒)。
///
/// 写真(Photo)とは別エンティティ。長さを持ち、トリミング/代表写真の概念は無い。
/// 音声本体は DB に入れず、アプリのファイル領域に保存して `fileName` で参照する。
@Model
final class AudioClip {
    var id: UUID = UUID()
    var createdAt: Date = Date()

    var fileName: String = ""            // アプリのファイル領域内の相対パス
    var duration: Double = 0             // 秒
    var order: Int = 0                   // 1ピン内の表示順
    var title: String?                   // 任意の見出し(例: 「夕方の蝉」)

    var pin: Pin?                        // inverse(Pin.audioClips)

    init(fileName: String, duration: Double = 0, order: Int = 0) {
        self.id = UUID()
        self.createdAt = Date()
        self.fileName = fileName
        self.duration = duration
        self.order = order
    }
}
