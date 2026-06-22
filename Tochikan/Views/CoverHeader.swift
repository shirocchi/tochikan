import SwiftUI

/// 上部中央に常時表示する代表アイコン(丸)。詳細・Place共通。
struct CoverHeader: View {
    let image: UIImage?
    let category: PinCategory
    var size: CGFloat = 84
    var isDithered = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .interpolation(isDithered ? .none : .high)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: category.symbolName)
                    .font(.az(28)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(category.tint)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(.white, lineWidth: 3))
        .shadow(radius: 3)
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
        .padding(.bottom, 6)
    }
}
