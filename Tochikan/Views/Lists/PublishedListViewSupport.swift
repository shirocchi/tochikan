import Foundation

func progressSummary(for list: PublishedList, run: ListRun?) -> (checked: Int, total: Int) {
    let total = list.activeSpots.count
    guard let run else { return (0, total) }
    let activeIds = Set(list.activeSpots.map(\.id))
    return (run.checkedInSpotIds.intersection(activeIds).count, total)
}
