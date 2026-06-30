import AppIntents

/// ロック画面のコントロール / カメラコントロールから、端末を解除せずに
/// チェックイン用カメラ(LockedCameraCapture 拡張)を起動するためのインテント。
///
/// CameraCaptureIntent をコントロールのアクションに使うと、システムが
/// 対応する LockedCameraCapture 拡張をロック画面上で起動する。
/// このインテント型は アプリ本体・ウィジェット拡張・キャプチャ拡張の 3 ターゲットに含める。
struct TochikanCaptureIntent: CameraCaptureIntent {
    static let title: LocalizedStringResource = "土地勘にチェックイン"

    func perform() async throws -> some IntentResult {
        .result()
    }
}
