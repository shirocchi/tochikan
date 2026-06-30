import SwiftUI
import SwiftData

@main
struct TochikanApp: App {
    private static let cloudKitContainerIdentifier = "iCloud.com.yutashirotani.tochikan"

    /// SwiftData コンテナ。CloudKit Private DB を使い、失敗時はローカル保存へフォールバックする。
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
        AppFont.configureUIKitAppearance()   // ナビ/タブのタイトルも標準フォントに
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(\.font, .az(16))   // 全体の既定フォント
                .environment(router)
                .environment(walk)
                .environment(locationManager)
                .onOpenURL { url in
                    if url.scheme == AppDeepLink.scheme, url.host == "capture" {
                        router.captureRequested = true
                    } else if TochikanListFile.canOpen(url) {
                        router.pendingListImportURL = url
                    }
                }
        }
        .modelContainer(container)
    }
}
