import Observation

/// ディープリンク等からの画面遷移要求を中継する。
@MainActor
@Observable
final class AppRouter {
    /// Live Activity / ウィジェットから「撮る」が押されたら true(フィルムfinderを開いて開始)。
    var captureRequested = false
}
