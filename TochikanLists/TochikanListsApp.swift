import SwiftData
import SwiftUI

@main
struct TochikanListsApp: App {
    private static let cloudKitContainerIdentifier = "iCloud.com.yutashirotani.tochikan.lists"

    let container: ModelContainer = {
        let schema = Schema([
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

        let cloudConfig = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .private(Self.cloudKitContainerIdentifier)
        )
        do {
            return try ModelContainer(for: schema, configurations: [cloudConfig])
        } catch {
            let localConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
            do {
                return try ModelContainer(for: schema, configurations: [localConfig])
            } catch {
                fatalError("ModelContainer の作成に失敗: \(error)")
            }
        }
    }()

    @State private var router = AppRouter()
    @State private var walk = WalkSession()
    @State private var locationManager = LocationManager()

    init() {
        AppFont.register()
        AppFont.configureUIKitAppearance()
    }

    var body: some Scene {
        WindowGroup {
            ListCheckInRootView()
                .environment(\.font, .az(16))
                .environment(router)
                .environment(walk)
                .environment(locationManager)
                .onOpenURL { url in
                    if TochikanListFile.canOpen(url) {
                        router.pendingListImportURL = url
                    }
                }
        }
        .modelContainer(container)
    }
}
