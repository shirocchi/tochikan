import SwiftUI

enum TochikanDesign {
    enum Motion {
        static let press = Animation.easeOut(duration: 0.08)
        static let settle = Animation.spring(response: 0.24, dampingFraction: 0.72)
        static let tabSwitch = Animation.spring(duration: 0.32, bounce: 0.10)
        static let cardOpen = Animation.spring(duration: 0.30, bounce: 0.22)
        static let sheetSnap = Animation.spring(response: 0.42, dampingFraction: 0.86)
    }

    enum FontSize {
        static let pageTitle: CGFloat = 34
        static let pageSubtitle: CGFloat = 14
        static let sectionTitle: CGFloat = 30
        static let cardTitle: CGFloat = 17
        static let body: CGFloat = 14
        static let meta: CGFloat = 12
        static let smallMeta: CGFloat = 10
        static let headerIcon: CGFloat = 24
        static let navIcon: CGFloat = 22
        static let actionIcon: CGFloat = 27
        static let mapControlIcon: CGFloat = 17
    }

    enum Radius {
        static let card: CGFloat = 8
        static let photo: CGFloat = 12
        static let panel: CGFloat = 16
        static let detailSheet: CGFloat = 28
        static let navigationSheet: CGFloat = 38
    }

    enum Shadow {
        static let small = TochikanShadow(color: .black.opacity(0.10), radius: 10, x: 0, y: 6)
        static let card = TochikanShadow(color: .black.opacity(0.12), radius: 14, x: 0, y: 8)
        static let richCard = TochikanShadow(color: .black.opacity(0.15), radius: 22, x: 0, y: 14)
        static let floating = TochikanShadow(color: .black.opacity(0.16), radius: 18, x: 0, y: -4)
    }
}

struct TochikanShadow {
    let color: Color
    let radius: CGFloat
    let x: CGFloat
    let y: CGFloat
}

extension View {
    func tochikanShadow(_ shadow: TochikanShadow) -> some View {
        self.shadow(color: shadow.color, radius: shadow.radius, x: shadow.x, y: shadow.y)
    }
}
