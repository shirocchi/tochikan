import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// アプリ共通フォント。
/// iOS 標準のフォントカスケードに任せ、日本語はヒラギノ角ゴシック系、
/// 英数字は San Francisco で描画されるようにする。
extension Font {
    static func az(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    static func kakutto(_ size: CGFloat) -> Font {
        .system(size: size, weight: .regular, design: .default)
    }
}

enum AppFont {
    /// 以前のカスタムフォント登録呼び出しとの互換用。標準フォントでは登録不要。
    static func register() {}

    /// ナビゲーションバーのタイトルは SwiftUI の `.environment(\.font)` を無視して
    /// システムフォントで描画するため、UIKit の appearance も標準フォントへ明示的に揃える。
    /// (タブバーのラベルは iOS 26 の純正タブが appearance を無視するためアイコンのみで対応)
    @MainActor
    static func configureUIKitAppearance() {
        #if canImport(UIKit)
        let title = UIFont.systemFont(ofSize: 17, weight: .semibold)
        let largeTitle = UIFont.systemFont(ofSize: 32, weight: .bold)
        let body = UIFont.systemFont(ofSize: 16, weight: .regular)
        let button = UIFont.systemFont(ofSize: 16, weight: .semibold)

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithDefaultBackground()
        navAppearance.titleTextAttributes = [.font: title]
        navAppearance.largeTitleTextAttributes = [.font: largeTitle]
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
        UINavigationBar.appearance().compactAppearance = navAppearance

        UIBarButtonItem.appearance().setTitleTextAttributes([.font: button], for: .normal)
        UIBarButtonItem.appearance().setTitleTextAttributes([.font: button], for: .highlighted)
        UIBarButtonItem.appearance().setTitleTextAttributes([.font: button], for: .disabled)

        let tab = UIFont.systemFont(ofSize: 11, weight: .semibold)
        UITabBarItem.appearance().setTitleTextAttributes([.font: tab], for: .normal)
        UITabBarItem.appearance().setTitleTextAttributes([.font: tab], for: .selected)
        UISegmentedControl.appearance().setTitleTextAttributes([.font: button], for: .normal)
        UISegmentedControl.appearance().setTitleTextAttributes([.font: button], for: .selected)
        UITextField.appearance().font = body
        UITextView.appearance().font = body
        #endif
    }

    #if canImport(UIKit)
    static func uiFont(ofSize size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        UIFont.systemFont(ofSize: size, weight: weight)
    }
    #endif
}
