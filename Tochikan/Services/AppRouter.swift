import Observation
import Foundation

/// ディープリンク等からの画面遷移要求を中継する。
@MainActor
@Observable
final class AppRouter {
    /// Live Activity / ウィジェットから「撮る」が押されたら true(フィルムfinderを開いて開始)。
    var captureRequested = false

    /// Place 詳細など、対象の店が確定している状態でチェックインを始める場合の候補。
    var checkInPlaceId: UUID?

    /// LINE / AirDrop / Files などで受け取った Tochikan リストファイル。
    var pendingListImportURL: URL?

    /// アプリ全体で表示する軽い結果メッセージ。
    var message: String?
}
