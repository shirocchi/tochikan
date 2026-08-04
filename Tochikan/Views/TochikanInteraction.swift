import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

enum TochikanHaptics {
    @MainActor
    static func selection() {
        #if canImport(UIKit)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }

    @MainActor
    static func light() {
        impact(.light)
    }

    @MainActor
    static func medium() {
        impact(.medium)
    }

    @MainActor
    static func success() {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }

    @MainActor
    static func warning() {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        #endif
    }

    @MainActor
    private static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: style).impactOccurred()
        #endif
    }
}

struct TochikanPressButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.965
    var opacity: Double = 0.88

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? opacity : 1)
            .animation(configuration.isPressed ? TochikanDesign.Motion.press : TochikanDesign.Motion.settle,
                       value: configuration.isPressed)
    }
}

extension View {
    func tochikanRichCard(cornerRadius: CGFloat = TochikanDesign.Radius.card) -> some View {
        self
            .background(Color(.systemBackground),
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(.black.opacity(0.06), lineWidth: 1)
            }
            .tochikanShadow(TochikanDesign.Shadow.richCard)
    }

    func tochikanScrollLift(axis: Axis = .vertical) -> some View {
        scrollTransition(.interactive, axis: axis) { content, phase in
            content
                .scaleEffect(phase.isIdentity ? 1 : 0.965)
                .opacity(phase.isIdentity ? 1 : 0.82)
                .blur(radius: phase.isIdentity ? 0 : 0.35)
        }
    }
}
