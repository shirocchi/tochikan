import Foundation

// MARK: - 画面ナビゲーションの語彙(型安全)
//
// 構成: マップ中心 + カレンダー + ノート。
//   - 地図は収集、カレンダーは日付軸の振り返り、ノートはテーマ別の書き留め。
//   - 記録・詳細・編集は当面マップ上にシートで出す。

/// 最上位タブ。
/// `.capture` は画面を持たないアクション専用タブ。選択させず、押下時に
/// 地図へ戻して記録フォームを開く(RootTabView で選択をインターセプト)。
enum AppTab: String, Hashable, CaseIterable {
    case map
    case calendar
    case notes
    case capture

    var title: String {
        switch self {
        case .map: "地図"
        case .calendar: "カレンダー"
        case .notes: "リスト"
        case .capture: "記録"
        }
    }

    var systemImage: String {
        switch self {
        case .map: "map"
        case .calendar: "calendar"
        case .notes: "list.bullet.rectangle"
        case .capture: "plus"
        }
    }
}

/// マップから出すモーダル(マップ中心なのでここが主役)。
enum AppSheet: Identifiable, Hashable {
    case pinDetail(pinId: UUID)   // ボトムシート詳細(下スクロールで詳細情報)
    case place(placeId: UUID)     // 場所のページ(Place単位)

    var id: String {
        switch self {
        case .pinDetail(let pinId): return "detail-\(pinId)"
        case .place(let placeId):   return "place-\(placeId)"
        }
    }
}

/// 記録フォームのモード。new/edit で同じ画面を使い回す。
/// (将来、体験を分けたくなったら別画面に割れるよう enum で分離しておく)
enum PinFormMode: Identifiable, Hashable {
    case new(latitude: Double, longitude: Double)  // 新規。位置を渡す
    case edit(pinId: UUID)                          // 編集

    var id: String {
        switch self {
        case .new(let lat, let lon): return "new-\(lat)-\(lon)"
        case .edit(let pinId):       return "edit-\(pinId)"
        }
    }
}

/// NavigationStack の push 遷移先(将来フルスクリーン遷移が要るとき用に確保)。
/// MVP では詳細をシートで出すため未使用。
enum Route: Hashable {
    // case pinDetailFullScreen(pinId: UUID)
}
