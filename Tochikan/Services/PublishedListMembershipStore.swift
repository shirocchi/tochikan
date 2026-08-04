import Foundation
import SwiftData

@MainActor
enum ExistingVisitStamping {
    @discardableResult
    static func backfill(run: ListRun, list: PublishedList, pins: [Pin], context: ModelContext) -> Int {
        let activeSpots = list.activeSpots
        guard !activeSpots.isEmpty else { return 0 }

        var checkedSpotIds = run.checkedInSpotIds
        var addedCount = 0

        for spot in activeSpots where !checkedSpotIds.contains(spot.id) {
            guard let pin = PublishedSpotIdentity.matchingVisitPin(for: spot, pins: pins) else { continue }
            let checkIn = SpotCheckIn(run: run, spot: spot, pin: pin, authorId: LocalIdentity.current)
            checkIn.createdAt = pin.createdAt
            checkIn.checkedInAt = pin.createdAt
            checkIn.updatedAt = Date()
            context.insert(checkIn)
            checkedSpotIds.insert(spot.id)
            addedCount += 1
        }

        guard addedCount > 0 else { return 0 }
        if Set(activeSpots.map(\.id)).isSubset(of: checkedSpotIds) {
            run.completedAt = Date()
        }
        run.updatedAt = Date()
        list.updatedAt = Date()
        return addedCount
    }
}

@MainActor
enum PublishedListMembershipStore {
    @discardableResult
    static func ensureAdded(
        list: PublishedList,
        savedLists: [SavedPublishedList],
        runs: [ListRun],
        pins: [Pin],
        context: ModelContext
    ) -> ListRun {
        let now = Date()

        if savedLists.first(where: { $0.deletedAt == nil && $0.listId == list.id }) == nil {
            context.insert(SavedPublishedList(list: list, authorId: LocalIdentity.current))
        }

        if let activeRun = runs.first(where: { $0.deletedAt == nil && $0.listId == list.id && $0.completedAt == nil }) {
            activeRun.archivedAt = nil
            activeRun.isMapVisible = true
            activeRun.updatedAt = now
            ExistingVisitStamping.backfill(run: activeRun, list: list, pins: pins, context: context)
            list.updatedAt = now
            try? context.save()
            CloudKitSyncService.scheduleAfterLocalSave(context: context)
            return activeRun
        }

        if let completedRun = runs.first(where: { $0.deletedAt == nil && $0.listId == list.id && $0.completedAt != nil }) {
            list.updatedAt = now
            try? context.save()
            CloudKitSyncService.scheduleAfterLocalSave(context: context)
            return completedRun
        }

        let run = ListRun(list: list, authorId: LocalIdentity.current)
        context.insert(run)
        ExistingVisitStamping.backfill(run: run, list: list, pins: pins, context: context)
        list.updatedAt = now
        try? context.save()
        CloudKitSyncService.scheduleAfterLocalSave(context: context)
        return run
    }

    static func remove(
        list: PublishedList,
        savedLists: [SavedPublishedList],
        runs: [ListRun],
        context: ModelContext
    ) {
        let now = Date()
        for saved in savedLists where saved.deletedAt == nil && saved.listId == list.id {
            saved.deletedAt = now
            saved.updatedAt = now
        }
        for run in runs where run.deletedAt == nil && run.listId == list.id {
            run.deletedAt = now
            run.archivedAt = now
            run.isMapVisible = false
            run.updatedAt = now
        }
        list.updatedAt = now
        try? context.save()
        CloudKitSyncService.scheduleAfterLocalSave(context: context)
    }
}
