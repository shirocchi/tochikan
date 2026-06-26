import Foundation
import SwiftData

/// 1日のまとめ・日記を記録するためのモデル。
///
/// CloudKit 互換ルール:
///   - 全プロパティに初期値 or optional
///   - @Attribute(.unique) は使わない
///   - リレーションは optional + inverse
@Model
final class DailyDiary {
    var id: UUID = UUID()
    
    var date: Date = Date()        // その日の startOfDay
    var text: String = ""          // 日記の本文
    
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?           // ソフト削除
    
    init(date: Date, text: String = "") {
        self.id = UUID()
        self.date = date
        self.text = text
        self.createdAt = Date()
        self.updatedAt = Date()
    }
}
