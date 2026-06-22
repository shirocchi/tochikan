import ExtensionKit
import Foundation
import LockedCameraCapture
import SwiftUI

/// ロック画面で動く記録用カメラ拡張(iOS 18+)。
/// 撮った写真は session.sessionContentURL に書き出し、解除後にアプリ本体が
/// LockedCameraCaptureManager 経由で取り込んでピン化する。
@main
struct TochikanCaptureExtension: LockedCameraCaptureExtension {
    var body: some LockedCameraCaptureExtensionScene {
        LockedCameraCaptureUIScene { session in
            InstantCaptureScreen(session: session)
        }
    }
}
