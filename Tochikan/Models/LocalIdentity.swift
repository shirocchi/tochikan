import Foundation

/// 匿名ローカルアイデンティティ(anonymous-first)。
///
/// MVP ではログイン UI を持たず、初回起動時に端末内で UUID を1個生成して保持するだけ。
/// 全ピンの `authorId` にこれを入れる。
///
/// 将来アカウントを作ったとき、この匿名 ID を本アカウントに紐付け(claim)すれば、
/// MVP 時代のピンがそのまま自分の資産になる。
/// 段階移行:匿名ローカル ID → CloudKit userID → 名前付きアカウント。
enum LocalIdentity {
    private static let key = "tochikan.localUserId"

    /// 端末固有の匿名ユーザー ID。初回アクセス時に生成・保存される。
    static var current: UUID {
        if let stored = UserDefaults.standard.string(forKey: key),
           let uuid = UUID(uuidString: stored) {
            return uuid
        }
        let new = UUID()
        UserDefaults.standard.set(new.uuidString, forKey: key)
        return new
    }
}
