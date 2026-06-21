import Foundation

/// AI ラベリングの結果(カテゴリ + タグ + タイトル)。
///
/// 将来 iOS 27 の Foundation Models に載せるときは、これを `@Generable` にして
/// `@Guide(...)` を付け、オンデバイスモデルに型で埋めてもらう(パース不要)。
///   例:
///     @Generable
///     struct AILabelSuggestion {
///         @Guide(description: "写真とコメントから最も近い場所カテゴリを1つ")
///         let category: PinCategory
///         @Guide(description: "雰囲気や特徴を表す短いタグを最大5個")
///         let tags: [String]
///         @Guide(description: "10文字程度の短いタイトル")
///         let title: String
///     }
struct AILabelSuggestion {
    var category: PinCategory
    var tags: [String]
    var title: String?
    var flowerMeaning: String?
}

/// ラベリングの抽象化。実装を差し替えられるようにしておく。
///
///   - 今(Xcode 26.5 / iOS 26 SDK):`StubLabeler`(ビルドを通すための仮実装)
///   - Xcode 27 beta 導入後:`FoundationModelsLabeler`(オンデバイス・無料・オフライン)
///   - 非対応端末:Vision framework の基礎分類、または手入力
///   - 将来の記事化など重い生成:Claude API 等(Language Model protocol で差し替え)
protocol LabelSuggesting {
    /// 追加された写真データ全体とコメントからラベルを提案する。
    func suggestLabels(imageDataList: [Data], comment: String) async throws -> AILabelSuggestion
}

/// 仮実装。AI 未接続でもアプリが動くようにするためのもの。
/// 常に「種類不明」寄りの安全な値を返す。
struct StubLabeler: LabelSuggesting {
    func suggestLabels(imageDataList: [Data], comment: String) async throws -> AILabelSuggestion {
        AILabelSuggestion(category: .other, tags: [], title: nil, flowerMeaning: nil)
    }
}
