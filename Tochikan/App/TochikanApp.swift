import SwiftUI
import SwiftData

@main
struct TochikanApp: App {
    let container: ModelContainer = TochikanModelContainer.makeLocalContainer()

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
