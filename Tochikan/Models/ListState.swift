import Foundation

enum PublishedListUserState: String, Codable, CaseIterable {
    case notAdded
    case added
    case completed

    var label: String {
        switch self {
        case .notAdded: "未追加"
        case .added: "追加済み"
        case .completed: "完了"
        }
    }

    var systemImage: String {
        switch self {
        case .notAdded: "plus"
        case .added: "checkmark.circle.fill"
        case .completed: "checkmark.seal.fill"
        }
    }

    var primaryActionTitle: String {
        switch self {
        case .notAdded: "追加"
        case .added: "開く"
        case .completed: "開く"
        }
    }
}

struct PublishedListMembership {
    let state: PublishedListUserState
    let saved: SavedPublishedList?
    let run: ListRun?

    var isAdded: Bool {
        state != .notAdded
    }
}

extension PublishedList {
    func membership(savedLists: [SavedPublishedList], runs: [ListRun]) -> PublishedListMembership {
        let saved = savedLists.first { $0.deletedAt == nil && $0.listId == id }
        let matchingRuns = runs
            .filter { $0.deletedAt == nil && $0.listId == id }
            .sorted { $0.updatedAt > $1.updatedAt }
        let preferredRun = matchingRuns.first { $0.completedAt == nil } ?? matchingRuns.first

        if let preferredRun, preferredRun.completedAt != nil {
            return PublishedListMembership(state: .completed, saved: saved, run: preferredRun)
        }
        if saved != nil || preferredRun != nil {
            return PublishedListMembership(state: .added, saved: saved, run: preferredRun)
        }
        return PublishedListMembership(state: .notAdded, saved: nil, run: nil)
    }
}

enum PinVisitState: String, Codable {
    case wishlist
    case visited

    var label: String {
        switch self {
        case .wishlist: "行きたい"
        case .visited: "行った"
        }
    }
}

extension Pin {
    var hasVisitMedia: Bool {
        photos?.isEmpty == false || videoClips?.isEmpty == false
    }

    var isVisitEvidence: Bool {
        guard deletedAt == nil else { return false }
        return kind == .visited || hasVisitMedia
    }

    var visitState: PinVisitState {
        isVisitEvidence ? .visited : .wishlist
    }
}
