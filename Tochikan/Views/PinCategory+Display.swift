import SwiftUI

/// カテゴリの表示属性(地図マーカー・ラベル用)。色やアイコンは後で自由に調整可能。
extension PinCategory {
    var symbolName: String {
        switch self {
        case .food:     return "fork.knife"
        case .shop:     return "bag"
        case .scenery:  return "binoculars"
        case .nature:   return "leaf"
        case .culture:  return "building.columns"
        case .facility: return "mappin.and.ellipse"
        case .street:   return "road.lanes"
        case .person:   return "person.fill"
        case .other:    return "mappin"
        }
    }

    var tint: Color {
        switch self {
        case .food:     return .orange
        case .shop:     return .pink
        case .scenery:  return .teal
        case .nature:   return .green
        case .culture:  return .purple
        case .facility: return .blue
        case .street:   return .brown
        case .person:   return .indigo
        case .other:    return .gray
        }
    }

    var label: String {
        switch self {
        case .food:     return "飲食"
        case .shop:     return "買い物"
        case .scenery:  return "景観"
        case .nature:   return "自然"
        case .culture:  return "文化・歴史"
        case .facility: return "施設"
        case .street:   return "通り"
        case .person:   return "人物"
        case .other:    return "その他"
        }
    }
}

extension Pin {
    /// 一覧・地図・詳細で使う表示名。AIタイトル → コメント → 無題 の順。
    var displayName: String {
        if let title = aiTitle, !title.isEmpty { return title }
        return comment.isEmpty ? "(無題)" : comment
    }
}
