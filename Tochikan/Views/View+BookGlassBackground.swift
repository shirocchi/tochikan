import SwiftUI

extension View {
    @ViewBuilder
    func bookGlassBackground(cornerRadius: CGFloat = 24) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26.0, *) {
            self
                .background(Color(.systemBackground).opacity(0.16), in: shape)
                .glassEffect(.regular, in: shape)
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
        }
    }
}
