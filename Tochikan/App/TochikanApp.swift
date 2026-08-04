import SwiftUI
import SwiftData

@main
struct TochikanApp: App {
    let container: ModelContainer = TochikanModelContainer.makeLocalContainer()

    @Environment(\.scenePhase) private var scenePhase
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
                        router.requestCapture(returnTab: .map)
                    } else if TochikanListFile.canOpen(url) {
                        router.requestListImport(from: url)
                    }
                }
                .task {
                    await CloudKitSyncService.syncIfEnabled(
                        context: container.mainContext,
                        trigger: .appLaunch
                    )
                }
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .background else { return }
                    Task { @MainActor in
                        await CloudKitSyncService.syncIfEnabled(
                            context: container.mainContext,
                            trigger: .background
                        )
                    }
                }
        }
        .modelContainer(container)
    }
}
