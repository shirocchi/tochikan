import SwiftUI
import SwiftData

@main
struct TochikanApp: App {
    /// SwiftData コンテナ。ローカル保存(MVP は完全にユーザー管理 / 端末内)。
    /// 将来 CloudKit 同期を入れるときは ModelConfiguration に
    /// `cloudKitDatabase:` を足すだけ(モデルは CloudKit 互換済み)。
    let container: ModelContainer = {
        let schema = Schema([Walk.self, Place.self, Pin.self, Photo.self, AudioClip.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("ModelContainer の作成に失敗: \(error)")
        }
    }()

    @State private var router = AppRouter()
    @State private var walk = WalkSession()
    @State private var locationManager = LocationManager()

    init() {
        AppFont.register()
        AppFont.configureUIKitAppearance()   // ナビ/タブのタイトルも共通フォントに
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
                    }
                }
        }
        .modelContainer(container)
    }
}
