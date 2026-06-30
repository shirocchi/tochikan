import WidgetKit
import SwiftUI
import AppIntents

/// コントロールセンター / ロック画面 / カメラコントロールに並ぶ「チェックイン」ボタン。
/// タップすると TochikanCaptureIntent 経由で LockedCameraCapture 拡張が起動し、
/// 端末を解除せずにその場で写真を撮れる。
struct CaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.tochikan.app.capture") {
            ControlWidgetButton(action: TochikanCaptureIntent()) {
                Label("チェックイン", systemImage: "camera.fill")
            }
        }
        .displayName("土地勘にチェックイン")
        .description("ロックを開かずにその場でチェックインします")
    }
}
