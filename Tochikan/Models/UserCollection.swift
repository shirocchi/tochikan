import Foundation
import SwiftData

/// ユーザーが作成した「まとめリスト（コレクション）」。
/// 例えば「食べログ高評価のお店」や「お気に入りカフェ」などを自由に作成し、複数の `Place` をまとめられる。
@Model
final class UserCollection {
    var id: UUID = UUID()
    var authorId: UUID = UUID()
    
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?
    
    var name: String = ""
    var summary: String? // コレクションの説明など
    var systemIconName: String = "list.bullet" // UI上のアイコン（現在は絵文字に統一）
    var colorHex: String = "#007AFF" // UI上のカラー (デフォルト: 青)
    
    // マガジン（公式リスト）用プロパティ
    var isMagazine: Bool = false
    var magazineId: String?
    var magazineCoverImage: String?
    
    // コレクションに含まれる場所のリスト。Place側からは collections で逆参照可能。
    @Relationship(deleteRule: .nullify, inverse: \Place.collections)
    var places: [Place]? = []
    
    init(name: String, authorId: UUID) {
        self.id = UUID()
        self.authorId = authorId
        self.createdAt = Date()
        self.updatedAt = Date()
        self.name = name
    }
}
