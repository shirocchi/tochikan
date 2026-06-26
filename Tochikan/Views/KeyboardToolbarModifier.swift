import SwiftUI

struct KeyboardToolbarModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完了") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
    }
}

extension View {
    /// キーボードに「完了」ボタンを追加し、押すとキーボードを閉じる
    func withGlobalKeyboardToolbar() -> some View {
        self.modifier(KeyboardToolbarModifier())
    }
}
