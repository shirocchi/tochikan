import AVFoundation
import SwiftUI

/// プレビュー(layoutSubviews でレイヤーサイズ追従)。
struct InstantPreview: UIViewRepresentable {
    let layer: AVCaptureVideoPreviewLayer

    func makeUIView(context: Context) -> PreviewUIView {
        PreviewUIView(layer: layer)
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {}

    final class PreviewUIView: UIView {
        let previewLayer: AVCaptureVideoPreviewLayer

        init(layer: AVCaptureVideoPreviewLayer) {
            self.previewLayer = layer
            super.init(frame: .zero)
            previewLayer.videoGravity = .resizeAspectFill
            self.layer.addSublayer(previewLayer)
        }

        required init?(coder: NSCoder) {
            fatalError()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            // 暗黙アニメを無効化してframeを即時反映 → SwiftUIの展開アニメに完全一致
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            previewLayer.frame = bounds
            CATransaction.commit()
        }
    }
}
