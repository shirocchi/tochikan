import WidgetKit
import SwiftUI
import AppIntents

/// コントロールセンター / ロック画面 / カメラコントロールに並ぶ「記録」ボタン。
/// タップすると TochikanCaptureIntent 経由で LockedCameraCapture 拡張が起動し、
/// 端末を解除せずにその場で写真を撮れる。
struct CaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.tochikan.app.capture") {
            ControlWidgetButton(action: TochikanCaptureIntent()) {
                Label("記録", systemImage: "camera.fill")
            }
        }
        .displayName("土地勘に記録")
        .description("ロックを開かずにその場で記録します")
    }
}
