import SwiftUI

/// 撮影時に「アイコン(丸)になる範囲」を軽く薄く示すガイド円。
/// 詳細画面で写真は丸アイコンになるため、構図合わせの目安に。
struct IconCropGuide: View {
    var body: some View {
        Circle()
            .stroke(Color.white.opacity(0.35), lineWidth: 1.5)
            .padding(24)
            .allowsHitTesting(false)
    }
}
