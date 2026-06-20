import Foundation

// MARK: - 画面ナビゲーションの語彙(型安全)
//
// 構成: マップ中心 + 将来タブ。
//   - 今は地図が常にメイン。記録・詳細・編集はマップ上にシートで出す。
//   - 共有/ノート/カレンダーが育ったらタブを有効化する。

/// 最上位タブ。MVP では .map のみ稼働。
/// 将来 .notes(まとめ/traveler's note)・.calendar・.profile を有効化する。
enum AppTab: String, Hashable, CaseIterable {
    case map
    // 将来:
    // case notes      // テーマ別まとめ・traveler's note
    // case calendar   // 日付軸の振り返り
    // case profile    // 自分・設定
}

/// マップから出すモーダル(マップ中心なのでここが主役)。
enum AppSheet: Identifiable, Hashable {
    case pinDetail(pinId: UUID)   // ボトムシート詳細(下スクロールで詳細情報)
    case place(placeId: UUID)     // 場所のページ(Place単位)
    case pinForm(PinFormMode)     // 記録/編集(共有画面)

    var id: String {
        switch self {
        case .pinDetail(let pinId): return "detail-\(pinId)"
        case .place(let placeId):   return "place-\(placeId)"
        case .pinForm(let mode):    return "form-\(mode.id)"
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
