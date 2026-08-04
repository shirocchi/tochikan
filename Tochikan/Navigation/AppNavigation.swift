import Foundation
import Observation
import SwiftUI

// MARK: - 画面ナビゲーションの語彙(型安全)
//
// 構成: 地図 + リスト + チェックイン + visit + マイページ。
//   - 地図は保存済み Place の俯瞰、リストは行きたい店の整理。
//   - チェックインはどのタブからでも即起動する中央アクション。
//   - visit は Visit(Pin) の logs/calendar 振り返り。

/// 最上位タブ。
/// `.capture` は画面を持たないアクション専用タブ。
/// RootTabView で選択をインターセプトし、チェックインフォームを開く。
enum AppTab: String, Hashable, CaseIterable {
    case map
    case lists
    case capture
    case records
    case profile

    var title: String {
        switch self {
        case .map: "地図"
        case .lists: "リスト"
        case .capture: "チェックイン"
        case .records: "visit"
        case .profile: "マイ"
        }
    }

    var systemImage: String {
        switch self {
        case .map: "map"
        case .lists: "list.bullet.rectangle"
        case .capture: "plus"
        case .records: "clock.arrow.circlepath"
        case .profile: "person.crop.circle"
        }
    }

    static let pageTabs: [AppTab] = [.map, .lists, .records, .profile]
}

/// マップから出すモーダル(マップ中心なのでここが主役)。
enum AppSheet: Identifiable, Hashable {
    case pinDetail(pinId: UUID)   // ボトムシート詳細(下スクロールで詳細情報)
    case place(placeId: UUID)     // 場所のページ(Place単位)
    case executionList(runId: UUID)

    var id: String {
        switch self {
        case .pinDetail(let pinId): return "detail-\(pinId)"
        case .place(let placeId):   return "place-\(placeId)"
        case .executionList(let runId): return "execution-list-\(runId)"
        }
    }
}

/// チェックインフォームのモード。new/edit で同じ画面を使い回す。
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
enum Route: Hashable {
    case pinDetail(UUID)
    case place(UUID)
    case dayDetail(Date)
    case account
    case collectionDetail(UUID)
    case publishedListDetail(UUID)
    case listRun(UUID)
}

/// どのタブからでも開ける撮影プレゼンテーション。
struct CaptureRequest: Identifiable, Equatable {
    let id: UUID
    var preferredPlaceId: UUID?
    var returnTab: AppTab?
    var startsFinderOpen: Bool

    init(
        id: UUID = UUID(),
        preferredPlaceId: UUID? = nil,
        returnTab: AppTab? = nil,
        startsFinderOpen: Bool = true
    ) {
        self.id = id
        self.preferredPlaceId = preferredPlaceId
        self.returnTab = returnTab
        self.startsFinderOpen = startsFinderOpen
    }
}

struct CapturePresentation: Identifiable, Equatable {
    let id: UUID
    var mode: PinFormMode
    var preferredPlaceId: UUID?
    var returnTab: AppTab
    var startsFinderOpen: Bool

    init(
        id: UUID = UUID(),
        mode: PinFormMode,
        preferredPlaceId: UUID?,
        returnTab: AppTab,
        startsFinderOpen: Bool
    ) {
        self.id = id
        self.mode = mode
        self.preferredPlaceId = preferredPlaceId
        self.returnTab = returnTab
        self.startsFinderOpen = startsFinderOpen
    }
}

struct ListImportRequest: Identifiable, Equatable {
    let id: UUID
    let url: URL

    init(id: UUID = UUID(), url: URL) {
        self.id = id
        self.url = url
    }
}

enum AppCommand: Identifiable, Equatable {
    case capture(CaptureRequest)
    case importList(ListImportRequest)

    var id: UUID {
        switch self {
        case .capture(let request): request.id
        case .importList(let request): request.id
        }
    }
}

@MainActor
@Observable
final class RouterPath {
    var path: [Route] = []
    var mapSheet: AppSheet?

    func navigate(to route: Route) {
        path.append(route)
    }

    func reset() {
        path = []
        mapSheet = nil
    }
}

@MainActor
final class TabRouter {
    private var routers: [AppTab: RouterPath] = [:]

    func router(for tab: AppTab) -> RouterPath {
        if let router = routers[tab] {
            return router
        }
        let router = RouterPath()
        routers[tab] = router
        return router
    }

    func binding(for tab: AppTab) -> Binding<[Route]> {
        let router = router(for: tab)
        return Binding(
            get: { router.path },
            set: { router.path = $0 }
        )
    }
}
