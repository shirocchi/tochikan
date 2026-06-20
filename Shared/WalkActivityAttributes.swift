import ActivityKit
import Foundation

/// 街歩きセッションの Live Activity 用属性(アプリ本体とウィジェット拡張で共有)。
struct WalkActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var startedAt: Date
        var pinCount: Int
    }
    var title: String
}

/// Live Activity からアプリを開くためのディープリンク。
enum AppDeepLink {
    static let scheme = "tochikan"
    static let capture = URL(string: "tochikan://capture")!
}
