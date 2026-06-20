import SwiftUI
import CoreText

/// アプリ共通フォント = Azeret Mono(同梱・OFL)。
extension Font {
    static func az(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .bold, .heavy, .black, .semibold: name = "AzeretMono-Bold"
        case .medium:                           name = "AzeretMono-Medium"
        default:                                name = "AzeretMono-Regular"
        }
        return .custom(name, size: size)
    }
}

enum AppFont {
    /// 起動時に同梱フォントを登録する。
    static func register() {
        for name in ["AzeretMono-Regular", "AzeretMono-Medium", "AzeretMono-Bold"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}
