import Foundation
import os
#if canImport(UIKit)
import UIKit
#endif
#if canImport(FoundationModels)
import FoundationModels
#endif

// オンデバイス Foundation Models によるラベリング(無料・オフライン・プライベート)。
//
// 現状: コメント文ベースの推論(iOS 26+)。
// 次ステップ(記録フォーム): iOS 27 の画像入力 API で写真も渡す。
//   写真は @available(iOS 27) で分岐し、プロンプトに画像添付して精度を上げる。

#if canImport(FoundationModels)

/// 出力を許可カテゴリに制約するための Generable enum(PinCategory と同じ語彙)。
@available(iOS 26.0, *)
@Generable
enum GeneratedCategory: String {
    case food, shop, scenery, nature, culture, facility, street, person, other
}

/// AI に型で埋めてもらう構造化出力。
@available(iOS 26.0, *)
@Generable
struct GeneratedLabel {
    @Guide(description: "写真やメモから判断した、最も近い場所カテゴリ")
    var category: GeneratedCategory

    @Guide(description: "雰囲気や特徴を表す短い日本語タグ。最大5個。", .count(0...5))
    var tags: [String]

    @Guide(description: "その場所を表す8〜15文字程度の短い日本語の名詞句。説明文・記号・引用符・余計な語は含めない。")
    var title: String

    @Guide(description: "写真が花の場合のみ、その花の花言葉を15文字程度で。花でなければ空文字。")
    var flowerLanguage: String
}

@available(iOS 26.0, *)
struct FoundationModelsLabeler: LabelSuggesting {
    func suggestLabels(imageData: Data?, comment: String) async throws -> AILabelSuggestion {
        let logger = Logger(subsystem: "com.tochikan.app", category: "AI")
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            logger.log("FoundationModels: available")
        case .unavailable(let reason):
            // 非対応端末・Apple Intelligence未有効・モデル未DL等。安全側(種類不明)で返す。
            logger.log("FoundationModels: UNAVAILABLE reason=\(String(describing: reason), privacy: .public)")
            return AILabelSuggestion(category: .other, tags: [], title: nil)
        }

        let instructions = Instructions("""
        あなたは街歩きアプリのアシスタントです。ユーザーが街で気づいた場所のメモから、\
        場所のカテゴリ・特徴を表す短いタグ・短いタイトルを推定します。日本語で簡潔に答えてください。
        """)
        let session = LanguageModelSession(instructions: instructions)

        let userPrompt = comment.isEmpty
            ? "この場所について、写真があれば写真から、無ければ一般的な街歩きの記録として推定してください。"
            : "次のメモと(あれば)写真から推定してください。メモ: \(comment)"

        let response: LanguageModelSession.Response<GeneratedLabel>
        // iOS 27: 写真をプロンプトに添付して精度を上げる(画像入力)。
        if #available(iOS 27.0, *), let imageData, let cgImage = Self.cgImage(from: imageData) {
            response = try await session.respond(generating: GeneratedLabel.self) {
                userPrompt
                Attachment(cgImage)
            }
        } else {
            // 画像が無い / 非対応はメモのみで推論。
            response = try await session.respond(to: userPrompt, generating: GeneratedLabel.self)
        }

        let g = response.content
        let flower = g.flowerLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
        return AILabelSuggestion(
            category: PinCategory(rawValue: g.category.rawValue) ?? .other,
            tags: g.tags.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "#＃ ")) }.filter { !$0.isEmpty },
            title: Self.cleanTitle(g.title),
            flowerMeaning: flower.isEmpty ? nil : flower
        )
    }

    /// モデルが title に紛れ込ませる内部トークンや説明文を取り除く。
    private static func cleanTitle(_ raw: String) -> String? {
        var t = raw
        // 変な区切り・特殊トークンが出たらそこで切る
        let cutters = ["<<", "|", "{", "}", "」", "「", "『", "』", "\n", "。", "統計", "model_response"]
        for c in cutters {
            if let r = t.range(of: c) { t = String(t[..<r.lowerBound]) }
        }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count > 20 { t = String(t.prefix(20)) }
        return t.isEmpty ? nil : t
    }

    #if canImport(UIKit)
    private static func cgImage(from data: Data) -> CGImage? {
        UIImage(data: data)?.cgImage
    }
    #else
    private static func cgImage(from data: Data) -> CGImage? { nil }
    #endif
}

#endif

/// AI(オンデバイスモデル)の現在の状態を文字列で返す(診断用)。
enum AIStatus {
    static func describe() -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return "利用可能"
            case .unavailable(let reason):
                return "利用不可: \(String(describing: reason))"
            }
        }
        #endif
        return "非対応(SDK)"
    }
}

/// 実行環境に応じて使うラベラーを選ぶ。
enum LabelerFactory {
    static func make() -> LabelSuggesting {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return FoundationModelsLabeler()
        }
        #endif
        return StubLabeler()
    }
}
