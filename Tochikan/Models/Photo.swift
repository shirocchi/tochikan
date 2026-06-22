import Foundation
import SwiftData

/// ピンに添付する写真。記録のメイン。
///
/// crop(切り取り)情報を持てるようにしてあるのは、将来「溜まった写真を切り取って
/// 束ね、SNS 投稿や記事(traveler's note)に育てる」ための布石。
///
/// 画像本体は DB に blob で入れず、アプリのファイル領域に保存して `fileName` で参照する
/// (DB 肥大化・CloudKit 同期コストを避ける)。
@Model
final class Photo {
    var id: UUID = UUID()
    var createdAt: Date = Date()

    var fileName: String = ""            // アプリのファイル領域内の相対パス
    var width: Int = 0
    var height: Int = 0

    // 切り取り矩形(正規化座標 0...1)。nil なら未トリミング(全体)。
    var cropX: Double?
    var cropY: Double?
    var cropWidth: Double?
    var cropHeight: Double?

    var order: Int = 0                   // 1ピン内の表示順

    // BeReal 風の前後同時撮影。captureStyle で前面/背面、pairId で同じ撮影の2枚を結ぶ。
    var captureStyle: PhotoCaptureStyle = PhotoCaptureStyle.single
    var pairId: UUID?
    var isDithered: Bool = false

    var pin: Pin?                        // inverse(Pin.photos)

    init(fileName: String, width: Int = 0, height: Int = 0, order: Int = 0) {
        self.id = UUID()
        self.createdAt = Date()
        self.fileName = fileName
        self.width = width
        self.height = height
        self.order = order
    }
}
