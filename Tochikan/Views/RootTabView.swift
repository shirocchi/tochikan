import SwiftUI
import SwiftData
import CoreLocation

/// アプリ全体の入口。Map は収集、Calendar は日付、Notes はテーマで記憶を開く。
struct RootTabView: View {
    @Environment(AppRouter.self) private var router
    @Environment(LocationManager.self) private var locationManager
    @Environment(WalkSession.self) private var walkSession
    @Environment(\.modelContext) private var context
    @Query private var places: [Place]
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil }) private var pins: [Pin]

    @State private var selectedTab: AppTab = .map
    /// 「＋」を押す直前に居たタブ。フォームを閉じたらここへ戻す。
    @State private var tabBeforeCapture: AppTab = .map
    // 記録フォームは TabView 直下で持つ。「＋」押下で即提示し、
    // タブ遷移を介さない(=昔のフローティング＋と同じ即応性)。
    @State private var formMode: PinFormMode?
    @State private var formStartsFinderOpen = false

    /// 現在地が取れないときの中心(東京駅)。
    private static let fallbackCenter = CLLocationCoordinate2D(latitude: 35.681236, longitude: 139.767125)

    var body: some View {
        TabView(selection: tabSelection) {
            MapScreen()
                .tabItem { tabIcon(.map) }
                .tag(AppTab.map)

            NavigationStack {
                CalendarHomeView()
            }
            .tabItem { tabIcon(.calendar) }
            .tag(AppTab.calendar)

            NavigationStack {
                NotesHomeView()
            }
            .tabItem { tabIcon(.notes) }
            .tag(AppTab.notes)

            // 「＋」タブ。中身は出さず(下のフォームが即座に全画面で覆う)、
            // 閉じると tabBeforeCapture へ戻すので、空ページは見えない。
            Color.clear
                .tabItem { tabIcon(.capture) }
                .tag(AppTab.capture)
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .fullScreenCover(item: $formMode) { mode in
            PinFormView(mode: mode, startsFinderOpen: formStartsFinderOpen) {
                dismissForm()
            }
        }
        .onAppear { locationManager.requestAuthorizationAndStart() }
        .task {
            // ロック画面で撮った写真を取り込み、以後も購読し続ける
            await LockedCaptureIngest.run(
                context: context,
                walk: walkSession,
                fallback: { locationManager.currentLocation?.coordinate ?? Self.fallbackCenter }
            )
        }
        .onChange(of: router.captureRequested) { _, requested in
            if requested { handleCaptureRequest() }
        }
    }

    /// 「＋」が選ばれたら、その瞬間に記録フォームを全画面で被せる。
    /// 選択自体は許可する(ネイティブタブバーと戦わない=ちらつかない)が、
    /// フォームが即座に覆うので「＋の空ページ」は見えない。
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { selectedTab },
            set: { newValue in
                guard newValue == .capture else {
                    selectedTab = newValue
                    return
                }
                tabBeforeCapture = selectedTab          // 戻り先を記憶
                selectedTab = .capture
                formStartsFinderOpen = false
                formMode = .new(latitude: currentCoordinate.latitude,
                                longitude: currentCoordinate.longitude)
            }
        )
    }

    /// Live Activity / ウィジェットの「撮る」: finder を開いて開始。閉じたら地図へ。
    private func handleCaptureRequest() {
        guard router.captureRequested else { return }
        tabBeforeCapture = .map
        selectedTab = .capture
        formStartsFinderOpen = true
        formMode = .new(latitude: currentCoordinate.latitude,
                        longitude: currentCoordinate.longitude)
        router.captureRequested = false
    }

    private func dismissForm() {
        formMode = nil
        formStartsFinderOpen = false
        selectedTab = tabBeforeCapture          // 元いたタブへ戻す
        softDeleteEmptyPlaces()
    }

    /// ピンを持たなくなった Place をソフト削除(記録キャンセル等の後始末)。
    private func softDeleteEmptyPlaces() {
        let now = Date()
        var changed = false
        for place in places where place.deletedAt == nil
            && !pins.contains(where: { $0.assignedPlaceId == place.id }) {
            place.deletedAt = now
            place.updatedAt = now
            changed = true
        }
        if changed { try? context.save() }
    }

    private var currentCoordinate: CLLocationCoordinate2D {
        locationManager.currentLocation?.coordinate ?? Self.fallbackCenter
    }

    /// 下部は純正 TabView のまま、表示はアイコンだけにする。
    private func tabIcon(_ tab: AppTab) -> some View {
        Image(systemName: tab.systemImage)
            .accessibilityLabel(tab.title)
    }
}

private struct CalendarHomeView: View {
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil },
           sort: \Pin.createdAt, order: .reverse)
    private var pins: [Pin]
    @Query(filter: #Predicate<Walk> { $0.deletedAt == nil },
           sort: \Walk.startedAt, order: .reverse)
    private var walks: [Walk]

    var body: some View {
        List {
            if !visibleWalks.isEmpty {
                Section {
                    ForEach(visibleWalks) { walk in
                        NavigationLink {
                            WalkDetailView(walkId: walk.id)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "figure.walk")
                                    .font(.az(18, .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 52, height: 52)
                                    .background(.tint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(walk.displayTitle).font(.az(16, .bold))
                                    Text("\(walk.activePins.count)件 ・ \(walk.visitedPlaces.count)か所")
                                        .font(.az(12)).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } header: {
                    Text("街歩き")
                }
            }

            Section {
                ForEach(daySummaries) { day in
                    HStack(spacing: 12) {
                        VStack(spacing: 2) {
                            Text(day.day)
                                .font(.az(24, .bold))
                            Text(day.month)
                                .font(.az(10, .bold))
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 52, height: 52)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        VStack(alignment: .leading, spacing: 3) {
                            Text(day.title)
                                .font(.az(16, .bold))
                            Text("\(day.count)件の記録")
                                .font(.az(12))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("日付で振り返る")
            }
        }
        .navigationTitle("カレンダー")
        .overlay {
            if pins.isEmpty {
                ContentUnavailableView("まだ記録がありません", systemImage: "calendar.badge.plus")
            }
        }
    }

    /// 記録が1件以上ある街歩きだけ表示(空セッションは隠す)。
    private var visibleWalks: [Walk] {
        walks.filter { !$0.activePins.isEmpty }
    }

    private var daySummaries: [DaySummary] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: pins) { pin in
            calendar.startOfDay(for: pin.createdAt)
        }
        return grouped
            .map { day, pins in DaySummary(date: day, pins: pins) }
            .sorted { $0.date > $1.date }
    }

    private struct DaySummary: Identifiable {
        let date: Date
        let count: Int
        let title: String

        var id: Date { date }
        var day: String { String(Calendar.current.component(.day, from: date)) }
        var month: String { "\(Calendar.current.component(.month, from: date))月" }

        init(date: Date, pins: [Pin]) {
            self.date = date
            self.count = pins.count
            self.title = pins.first?.displayName ?? "街歩きログ"
        }
    }
}

private struct NotesHomeView: View {
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil },
           sort: \Pin.updatedAt, order: .reverse)
    private var pins: [Pin]

    var body: some View {
        List {
            Section {
                themeRow(title: "今日のこと", subtitle: "日付ごとの記録から書き留める", systemImage: "sun.max")
                themeRow(title: "また行きたい", subtitle: "お気に入りや気になる場所を束ねる", systemImage: "heart")
                themeRow(title: "音の記憶", subtitle: "環境音つきの記録から文章にする", systemImage: "waveform")
            } header: {
                Text("テーマ")
            }

            if !recentPins.isEmpty {
                Section("最近の素材") {
                    ForEach(recentPins) { pin in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(pin.displayName)
                                .font(.az(15, .bold))
                            if !pin.comment.isEmpty {
                                Text(pin.comment)
                                    .font(.az(12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .navigationTitle("ノート")
        .overlay {
            if pins.isEmpty {
                ContentUnavailableView("書き留める素材がありません", systemImage: "book.pages")
            }
        }
    }

    private var recentPins: [Pin] {
        Array(pins.prefix(5))
    }

    private func themeRow(title: String, subtitle: String, systemImage: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.az(15, .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(.tint, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.az(15, .bold))
                Text(subtitle)
                    .font(.az(12))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
