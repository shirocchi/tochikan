import SwiftUI
import CoreText

/// アプリ共通フォント。
extension Font {
    static func az(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom("851H-kktt", size: size)
    }

    static func kakutto(_ size: CGFloat) -> Font {
        .custom("851H-kktt", size: size)
    }
}

enum AppFont {
    /// 起動時に同梱フォントを登録する。
    static func register() {
        for name in ["AzeretMono-Regular", "AzeretMono-Medium", "AzeretMono-Bold", "851H-kktt_004"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}
