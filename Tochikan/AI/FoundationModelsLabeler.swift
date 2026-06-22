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
    case animalService
    case airport
    case airportTerminal
    case amusementPark
    case aquarium
    case atm
    case automotiveDealership
    case automotiveRepair
    case bakery
    case bank
    case baseball
    case basketball
    case beach
    case beauty
    case bowling
    case brewery
    case cafe
    case campground
    case carRental
    case castle
    case commercialVehicleDealership
    case conventionCenter
    case distillery
    case evCharger
    case fairground
    case fireStation
    case fishing
    case fitnessCenter
    case foodMarket
    case fortress
    case gasStation
    case golf
    case goKart
    case hiking
    case hospital
    case hotel
    case informationBooth
    case kayaking
    case landmark
    case laundry
    case library
    case mailbox
    case marina
    case miniGolf
    case motorbikeDealership
    case movieTheater
    case museum
    case musicVenue
    case nationalMonument
    case nationalPark
    case nightlife
    case park
    case parking
    case pharmacy
    case picnicArea
    case planetarium
    case police
    case postOffice
    case publicTransport
    case rangerStation
    case restArea
    case restaurant
    case restroom
    case rockClimbing
    case rvPark
    case scenicView
    case school
    case skatePark
    case skating
    case skiing
    case soccer
    case spa
    case stadium
    case store
    case surfing
    case swimming
    case tennis
    case theater
    case ticketOffice
    case university
    case visitorCenter
    case winery
    case volleyball
    case zoo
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
    func suggestLabels(imageDataList: [Data], comment: String) async throws -> AILabelSuggestion {
        let logger = Logger(subsystem: "com.tochikan.app", category: "AI")
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            logger.log("FoundationModels: available")
        case .unavailable(let reason):
            // 非対応端末・Apple Intelligence未有効・モデル未DL等。安全側(種類不明)で返す。
            logger.log("FoundationModels: UNAVAILABLE reason=\(String(describing: reason), privacy: .public)")
            return AILabelSuggestion(category: .other, tags: [], title: nil, flowerMeaning: nil)
        }

        let instructions = Instructions("""
        あなたは街歩きアプリのアシスタントです。ユーザーが街で気づいた場所のメモと、\
        追加された写真全体から、場所のカテゴリ・特徴を表す短いタグ・短いタイトルを推定します。\
        複数写真がある場合は1枚だけに引っ張られず、全体の共通点・流れ・主役を見てください。\
        ASCII・ドット・フィルム調などの見た目はアプリ内の撮影表現です。\
        それ自体を「デジタルアート」「ASCIIアート」などの主題として扱わず、元の被写体や場所を推定してください。\
        タグは検索やまとめに使う事実だけにしてください。感想・比喩・その人の感性はタグにせず、タイトルにも盛り込みすぎないでください。\
        メモに「確定した場所」「MapKitカテゴリ」「住所」が含まれる場合、それはユーザーが選んだ事実として優先してください。\
        日本語で簡潔に答えてください。
        """)
        let session = LanguageModelSession(instructions: instructions)

        let imageCount = imageDataList.count
        let userPrompt = comment.isEmpty
            ? "この場所について、追加された写真\(imageCount)枚の全体から推定してください。"
            : "次のメモと、追加された写真\(imageCount)枚の全体から推定してください。メモ: \(comment)"

        let response: LanguageModelSession.Response<GeneratedLabel>
        // iOS 27: 写真をプロンプトに添付して精度を上げる(画像入力)。
        if #available(iOS 27.0, *) {
            let imagePrompts = imageDataList.enumerated().compactMap { index, data -> Prompt? in
                guard let cgImage = Self.cgImage(from: data) else { return nil }
                return Prompt {
                    "写真\(index + 1)"
                    Attachment(cgImage).label("photo_\(index + 1)")
                }
            }
            response = try await session.respond(generating: GeneratedLabel.self) {
                userPrompt
                imagePrompts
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
        guard let image = UIImage(data: data) else { return nil }
        return ImageProcessing.downscaled(image, maxDimension: 1024).cgImage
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
