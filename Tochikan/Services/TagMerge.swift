import Foundation

/// タグの統合(既存を保持しつつ新規を重複なく追加)。
/// 人物名(ユーザー入力)を AI タグで上書きしないために使う。
enum TagMerge {
    static func merge(_ existing: [String], _ new: [String]) -> [String] {
        var result = existing
        for t in new where !result.contains(t) { result.append(t) }
        return result
    }
}
