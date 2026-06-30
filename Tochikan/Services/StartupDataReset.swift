import Foundation
import SwiftData

@MainActor
enum StartupDataReset {
    static let argument = "--tochikan-reset-all-data"

    static func runIfRequested(context: ModelContext) async -> Bool {
        guard ProcessInfo.processInfo.arguments.contains(argument) else {
            return false
        }

        for attempt in 1...20 {
            let count = deleteAll(context: context)
            MediaStore.deleteAll()
            print("Tochikan reset attempt \(attempt): deleted \(count) SwiftData objects")
            try? await Task.sleep(for: .seconds(2))
        }
        return true
    }

    @discardableResult
    static func deleteAll(context: ModelContext) -> Int {
        var count = 0
        count += delete(SpotCheckIn.self, context: context)
        count += delete(PublishedListReview.self, context: context)
        count += delete(SavedPublishedList.self, context: context)
        count += delete(ListRun.self, context: context)
        count += delete(PublishedSpot.self, context: context)
        count += delete(PublishedList.self, context: context)
        count += delete(UserCollection.self, context: context)
        count += delete(Photo.self, context: context)
        count += delete(AudioClip.self, context: context)
        count += delete(VideoClip.self, context: context)
        count += delete(Pin.self, context: context)
        count += delete(Place.self, context: context)
        count += delete(DailyDiary.self, context: context)
        count += delete(UserAccount.self, context: context)
        try? context.save()
        return count
    }

    private static func delete<T: PersistentModel>(_ type: T.Type, context: ModelContext) -> Int {
        let descriptor = FetchDescriptor<T>()
        guard let objects = try? context.fetch(descriptor) else { return 0 }
        for object in objects {
            context.delete(object)
        }
        return objects.count
    }
}
