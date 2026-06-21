import SwiftUI
import CoreText
#if canImport(UIKit)
import UIKit
#endif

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
    /// アプリ共通フォントの PostScript 名。
    static let name = "851H-kktt"

    /// 起動時に同梱フォントを登録する。
    static func register() {
        for name in ["AzeretMono-Regular", "AzeretMono-Medium", "AzeretMono-Bold", "851H-kktt_004"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    /// ナビゲーションバーのタイトルは SwiftUI の `.environment(\.font)` を無視して
    /// システムフォントで描画するため、UIKit の appearance で共通フォントに揃える。
    /// (タブバーのラベルは iOS 26 の純正タブが appearance を無視するためアイコンのみで対応)
    static func configureUIKitAppearance() {
        #if canImport(UIKit)
        guard let title = UIFont(name: name, size: 17),
              let largeTitle = UIFont(name: name, size: 32) else { return }

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithDefaultBackground()
        navAppearance.titleTextAttributes = [.font: title]
        navAppearance.largeTitleTextAttributes = [.font: largeTitle]
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
        UINavigationBar.appearance().compactAppearance = navAppearance
        #endif
    }
}
