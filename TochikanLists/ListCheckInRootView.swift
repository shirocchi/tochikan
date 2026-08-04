import CoreLocation
import SwiftData
import SwiftUI
import UIKit

enum ListCheckInTab: String, Hashable, CaseIterable {
    case home
    case active
    case map
    case history
    case capture

    var title: String {
        switch self {
        case .home: "リスト"
        case .active: "マイ"
        case .map: "地図"
        case .history: "履歴"
        case .capture: "撮る"
        }
    }

    var systemImage: String {
        switch self {
        case .home: "sparkles"
        case .active: "checkmark.circle"
        case .map: "map"
        case .history: "checkmark.seal"
        case .capture: "camera.fill"
        }
    }
}

struct ListCheckInRootView: View {
    @Environment(AppRouter.self) private var router
    @Environment(LocationManager.self) private var locationManager
    @Environment(WalkSession.self) private var walkSession
    @Environment(\.modelContext) private var context

    @State private var selectedTab: ListCheckInTab = .home
    @State private var tabBeforeCapture: ListCheckInTab = .home
    @State private var formMode: PinFormMode?
    @State private var preferredCheckInPlaceId: UUID?
    @State private var formStartsFinderOpen = true

    private static let fallbackCenter = CLLocationCoordinate2D(latitude: 35.681236, longitude: 139.767125)

    var body: some View {
        ZStack {
            tabLayer(.home) {
                NavigationStack {
                    ListCheckInHomeView(
                        selectedTab: homeSelectedTab,
                        onPhotoCheckIn: { beginPhotoCheckIn(startsFinderOpen: true) }
                    )
                    .withAppNavigationDestinations()
                }
            }

            tabLayer(.active) {
                NavigationStack {
                    ListRunLibraryView()
                        .withAppNavigationDestinations()
                }
            }

            tabLayer(.map) {
                NavigationStack {
                    MapScreen()
                        .navigationTitle("地図")
                        .navigationBarTitleDisplayMode(.inline)
                        .withAppNavigationDestinations()
                }
            }

            tabLayer(.history) {
                NavigationStack {
                    ListCheckInHistoryView()
                        .withAppNavigationDestinations()
                }
            }
        }
        .overlay(alignment: .bottom) {
            FloatingNavigationControls(items: listNavigationItems,
                                       selected: selectedTab,
                                       action: ListCheckInTab.capture) { tab in
                selectTab(tab)
            }
        }
        .fullScreenCover(item: $formMode) { mode in
            PinFormView(mode: mode,
                        startsFinderOpen: formStartsFinderOpen,
                        preferredPlaceId: preferredCheckInPlaceId) {
                dismissPhotoCheckIn()
            }
        }
        .onAppear {
            locationManager.requestAuthorizationAndStart()
            walkSession.adoptRunningActivityIfNeeded()
            if let command = router.command {
                handleAppCommand(command)
                router.command = nil
            }
        }
        .onChange(of: router.command) { _, command in
            guard let command else { return }
            handleAppCommand(command)
            router.command = nil
        }
        .alert(router.message ?? "", isPresented: Binding(get: { router.message != nil },
                                                          set: { if !$0 { router.message = nil } })) {
            Button("OK") {}
        }
        .clipped()
    }

    @ViewBuilder
    private func tabLayer<Content: View>(_ tab: ListCheckInTab, @ViewBuilder content: @escaping () -> Content) -> some View {
        GeometryReader { geometry in
            content()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .offset(x: tabOffset(for: tab, width: geometry.size.width))
        }
        .allowsHitTesting(selectedTab == tab)
        .accessibilityHidden(selectedTab != tab)
        .zIndex(selectedTab == tab ? 1 : 0)
    }

    private var homeSelectedTab: Binding<ListCheckInTab> {
        Binding(
            get: { selectedTab },
            set: { selectTab($0) }
        )
    }

    private var listNavigationItems: [BottomNavigationItem<ListCheckInTab>] {
        [
            BottomNavigationItem(id: .home, title: ListCheckInTab.home.title, systemImage: ListCheckInTab.home.systemImage),
            BottomNavigationItem(id: .active, title: ListCheckInTab.active.title, systemImage: ListCheckInTab.active.systemImage),
            BottomNavigationItem(id: .capture, title: ListCheckInTab.capture.title, systemImage: ListCheckInTab.capture.systemImage, isAction: true),
            BottomNavigationItem(id: .map, title: ListCheckInTab.map.title, systemImage: ListCheckInTab.map.systemImage),
            BottomNavigationItem(id: .history, title: ListCheckInTab.history.title, systemImage: ListCheckInTab.history.systemImage)
        ]
    }

    private func selectTab(_ tab: ListCheckInTab) {
        guard tab == .capture else {
            showTab(tab)
            return
        }

        tabBeforeCapture = selectedTab
        preferredCheckInPlaceId = nil
        beginPhotoCheckIn(startsFinderOpen: true)
    }

    private func showTab(_ tab: ListCheckInTab) {
        guard tab != .capture else { return }
        guard selectedTab != tab else { return }
        withAnimation(.spring(duration: 0.32, bounce: 0.10)) {
            selectedTab = tab
        }
    }

    private func tabOffset(for tab: ListCheckInTab, width: CGFloat) -> CGFloat {
        CGFloat(tabIndex(tab) - tabIndex(selectedTab)) * width
    }

    private func tabIndex(_ tab: ListCheckInTab) -> Int {
        Self.pageTabs.firstIndex(of: tab) ?? 0
    }

    private static let pageTabs: [ListCheckInTab] = [.home, .active, .map, .history]

    private var currentCoordinate: CLLocationCoordinate2D {
        locationManager.currentLocation?.coordinate ?? Self.fallbackCenter
    }

    private func handleAppCommand(_ command: AppCommand) {
        switch command {
        case .capture(let request):
            preferredCheckInPlaceId = request.preferredPlaceId
            tabBeforeCapture = .home
            beginPhotoCheckIn(startsFinderOpen: request.startsFinderOpen)
        case .importList(let request):
            importSharedList(from: request.url)
        }
    }

    private func beginPhotoCheckIn(startsFinderOpen: Bool) {
        formStartsFinderOpen = startsFinderOpen
        formMode = .new(latitude: currentCoordinate.latitude, longitude: currentCoordinate.longitude)
    }

    private func dismissPhotoCheckIn() {
        formMode = nil
        preferredCheckInPlaceId = nil
        showTab(tabBeforeCapture)
    }

    private func importSharedList(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let summary = try DataPortability.import(from: url, context: context)
            showTab(.home)
            router.message = summary.message
        } catch {
            showTab(.home)
            router.message = "リストを読み込めませんでした"
        }
    }
}

private struct ListCheckInHomeView: View {
    @Binding var selectedTab: ListCheckInTab
    let onPhotoCheckIn: () -> Void

    @Query(filter: #Predicate<PublishedList> { $0.deletedAt == nil },
           sort: \PublishedList.updatedAt, order: .reverse)
    private var lists: [PublishedList]
    @Query(filter: #Predicate<ListRun> { $0.deletedAt == nil },
           sort: \ListRun.updatedAt, order: .reverse)
    private var runs: [ListRun]
    @Query(filter: #Predicate<SavedPublishedList> { $0.deletedAt == nil },
           sort: \SavedPublishedList.updatedAt, order: .reverse)
    private var savedLists: [SavedPublishedList]
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil },
           sort: \Pin.createdAt, order: .reverse)
    private var pins: [Pin]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header

                if !activeRuns.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        sectionTitle("マイリスト")
                        VStack(spacing: 10) {
                            ForEach(activeRuns.prefix(3)) { run in
                                NavigationLink(value: Route.listRun(run.id)) {
                                    ActiveRunCard(run: run)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    sectionTitle("次のアクション")
                    VStack(spacing: 10) {
                        NavigationLink(destination: PublishedListLibraryView()) {
                            HomeActionRow(title: "リストを探す",
                                          subtitle: "公式・共有リストをマイリストに追加する",
                                          systemImage: "sparkles",
                                          color: Color(hex: "#2F80ED"))
                        }
                        .buttonStyle(.plain)

                        Button {
                            selectedTab = .active
                        } label: {
                            HomeActionRow(title: "マイリストを見る",
                                          subtitle: myListCount == 0 ? "追加したリストはありません" : "\(myListCount)件追加済み",
                                          systemImage: "checkmark.circle",
                                          color: Color(hex: "#34A853"))
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            CollectionListView()
                                .navigationTitle("作る")
                        } label: {
                            HomeActionRow(title: "自分のリストを作る",
                                          subtitle: "行った場所・行きたい場所をテーマ化する",
                                          systemImage: "square.and.pencil",
                                          color: Color(hex: "#F59E0B"))
                        }
                        .buttonStyle(.plain)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    sectionTitle("おすすめ")
                    LazyVStack(spacing: 10) {
                        ForEach(CommunityListTemplate.samples.prefix(3)) { template in
                            NavigationLink {
                                PublishedListLibraryView()
                            } label: {
                                FeaturedTemplateRow(template: template)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Tochikan Lists")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("リストから街へ")
                        .font(.az(26, .bold))
                    Text("行きたい場所を地図に落として、行ったらチェックインする。")
                        .font(.az(13))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "camera.fill")
                    .font(.az(26, .bold))
                    .foregroundStyle(Color(hex: "#2F80ED"))
            }

            Button(action: onPhotoCheckIn) {
                Label("写真でチェックイン", systemImage: "camera.fill")
                    .font(.az(16, .bold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            HStack(spacing: 10) {
                StatPill(value: "\(myListCount)", label: "マイ")
                StatPill(value: "\(completedRuns.count)", label: "完了")
                StatPill(value: "\(pins.count)", label: "チェックイン")
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var activeRuns: [ListRun] {
        runs.filter(\.isActiveExecution)
    }

    private var completedRuns: [ListRun] {
        runs.filter { $0.completedAt != nil }
    }

    private var myListCount: Int {
        var ids = Set(savedLists.compactMap(\.listId))
        ids.formUnion(runs.compactMap(\.listId))
        return ids.count
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.az(17, .bold))
    }
}

private struct ActiveRunCard: View {
    let run: ListRun

    private var list: PublishedList? {
        run.list
    }

    private var checkedCount: Int {
        guard let list else { return run.activeCheckIns.count }
        return run.checkedInSpotIds.intersection(Set(list.activeSpots.map(\.id))).count
    }

    private var totalCount: Int {
        list?.activeSpots.count ?? 0
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(list?.emoji ?? "🗺")
                .font(.system(size: 28))
                .frame(width: 48, height: 48)
                .background(Color(hex: list?.colorHex ?? "#2F80ED").opacity(0.16),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                Text(run.titleSnapshot)
                    .font(.az(15, .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                ProgressView(value: Double(checkedCount), total: Double(max(totalCount, 1)))
                Text("\(checkedCount)/\(totalCount) チェックイン")
                    .font(.az(11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.az(11, .bold))
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct HomeActionRow: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let color: Color

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.az(17, .bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.az(15, .bold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.az(12))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.az(11, .bold))
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct FeaturedTemplateRow: View {
    let template: CommunityListTemplate

    var body: some View {
        HStack(spacing: 12) {
            Text(template.emoji)
                .font(.system(size: 26))
                .frame(width: 46, height: 46)
                .background(Color(hex: template.colorHex).opacity(0.16),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(template.title)
                    .font(.az(14, .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(template.theme)
                    .font(.az(11))
                    .foregroundStyle(Color(hex: template.colorHex))
                    .lineLimit(1)
                Text("\(template.spots.count)か所")
                    .font(.az(11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.az(11, .bold))
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct StatPill: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.az(16, .bold))
            Text(label)
                .font(.az(10))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct ListCheckInHistoryView: View {
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil },
           sort: \Pin.createdAt, order: .reverse)
    private var pins: [Pin]

    var body: some View {
        List {
            ForEach(pins) { pin in
                NavigationLink(value: Route.pinDetail(pin.id)) {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.az(18, .bold))
                            .foregroundStyle(.green)
                            .frame(width: 34, height: 34)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(pin.displayName)
                                .font(.az(15, .bold))
                                .lineLimit(1)
                            Text(pin.createdAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.az(11))
                                .foregroundStyle(.secondary)
                            if !pin.comment.isEmpty {
                                Text(pin.comment)
                                    .font(.az(12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("履歴")
        .overlay {
            if pins.isEmpty {
                ContentUnavailableView("まだチェックインがありません", systemImage: "checkmark.seal")
            }
        }
    }
}
