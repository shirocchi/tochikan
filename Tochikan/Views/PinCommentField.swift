import SwiftUI
import SwiftData

/// タイムラインと写真詳細ページで共通して使われるコメント入力欄
struct PinCommentField: View {
    let pinId: PersistentIdentifier
    let initialText: String
    
    @Environment(\.modelContext) private var context
    @State private var draftText: String = ""
    @State private var lastSavedText: String = ""
    @FocusState private var isFocused: Bool

    init(pin: Pin) {
        self.pinId = pin.persistentModelID
        self.initialText = pin.comment
    }

    var body: some View {
        TextField("コメントを追加...", text: $draftText, axis: .vertical)
            .font(.az(13))
            .foregroundStyle(.secondary)
            .lineLimit(1...5)
            .padding(10)
            .background(Color.accentColor.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            .focused($isFocused)
            .onAppear {
                draftText = initialText
                lastSavedText = initialText
            }
            .onChange(of: isFocused) { _, newValue in
                // フォーカスが外れたタイミングで保存する
                if !newValue {
                    if draftText != lastSavedText {
                        lastSavedText = draftText
                        saveComment(draftText)
                    }
                }
            }
            .onChange(of: initialText) { _, newValue in
                // 外部から変更があった場合は同期する
                if !isFocused && draftText != newValue {
                    draftText = newValue
                    lastSavedText = newValue
                }
            }
            .onDisappear {
                // 画面を離れるときにも保存する
                if draftText != lastSavedText {
                    saveComment(draftText)
                }
            }
    }
    
    private func saveComment(_ newText: String) {
        let id = pinId
        let container = context.container
        Task { @MainActor in
            let mainContext = container.mainContext
            if let pin = mainContext.model(for: id) as? Pin {
                pin.comment = newText
                pin.updatedAt = Date()
                try? mainContext.save()
            }
        }
    }
}
