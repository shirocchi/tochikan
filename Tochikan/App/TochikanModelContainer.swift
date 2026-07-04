import SwiftData

enum TochikanModelContainer {
    static let schema = Schema([
        Place.self,
        Pin.self,
        Photo.self,
        AudioClip.self,
        VideoClip.self,
        UserCollection.self,
        DailyDiary.self,
        PublishedList.self,
        PublishedSpot.self,
        SavedPublishedList.self,
        ListRun.self,
        SpotCheckIn.self,
        PublishedListReview.self
    ])

    /// SwiftData is the local source of truth. CloudKit backup and publishing are
    /// explicit service actions, so normal use stays local.
    static func makeLocalContainer() -> ModelContainer {
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("ModelContainer の作成に失敗: \(error)")
        }
    }
}
