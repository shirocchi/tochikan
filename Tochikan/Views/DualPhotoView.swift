import SwiftUI

/// BeReal 風の合成表示。大きい方+小窓。タップで前後(大小)を入れ替える。
/// 親から与えられたサイズに収まり、小窓はその比率で拡縮する(どの表示でも崩れない)。
struct DualPhotoView: View {
    let back: UIImage
    let front: UIImage
    var backIsDithered = false
    var frontIsDithered = false
    var cornerRadius: CGFloat = 12
    /// true=枠を埋める(サムネ向き)、false=写真全体を見せる(詳細向き)。
    var fill: Bool = true

    @State private var backIsLarge = true

    var body: some View {
        GeometryReader { geo in
            let large = backIsLarge ? back : front
            let small = backIsLarge ? front : back
            let largeIsDithered = backIsLarge ? backIsDithered : frontIsDithered
            let smallIsDithered = backIsLarge ? frontIsDithered : backIsDithered
            let insetW = min(geo.size.width, geo.size.height) * 0.30
            let insetH = insetW * 1.3

            Image(uiImage: large)
                .interpolation(largeIsDithered ? .none : .high)
                .resizable()
                .aspectRatio(contentMode: fill ? .fill : .fit)
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                .overlay(alignment: .topLeading) {
                    Image(uiImage: small)
                        .interpolation(smallIsDithered ? .none : .high)
                        .resizable()
                        .scaledToFill()
                        .frame(width: insetW, height: insetH)
                        .clipShape(RoundedRectangle(cornerRadius: cornerRadius * 0.6))
                        .overlay(RoundedRectangle(cornerRadius: cornerRadius * 0.6).stroke(.white, lineWidth: 1.5))
                        .padding(6)
                        .onTapGesture { withAnimation(.snappy) { backIsLarge.toggle() } }
                }
        }
    }
}
