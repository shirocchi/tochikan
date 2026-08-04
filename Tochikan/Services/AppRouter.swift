import Observation
import Foundation

/// ディープリンク等からの画面遷移要求を中継する。
@MainActor
@Observable
final class AppRouter {
    /// Deep Link / 子画面 / ファイル受け取りからRootへ渡す単発イベント。
    var command: AppCommand?

    /// アプリ全体で表示する軽い結果メッセージ。
    var message: String?

    func requestCapture(
        preferredPlaceId: UUID? = nil,
        returnTab: AppTab? = nil,
        startsFinderOpen: Bool = true
    ) {
        command = .capture(
            CaptureRequest(
                preferredPlaceId: preferredPlaceId,
                returnTab: returnTab,
                startsFinderOpen: startsFinderOpen
            )
        )
    }

    func requestListImport(from url: URL) {
        command = .importList(ListImportRequest(url: url))
    }
}
