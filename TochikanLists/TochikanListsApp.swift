import SwiftData
import SwiftUI

@main
struct TochikanListsApp: App {
    let container: ModelContainer = TochikanModelContainer.makeLocalContainer()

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
                        router.requestListImport(from: url)
                    }
                }
        }
        .modelContainer(container)
    }
}
