import SwiftUI
import SwiftData
import CoreLocation
import UIKit

/// アプリ全体の入口。maplist の MVP に合わせ、
/// 地図 / リスト / チェックイン / visit / マイページを下部ナビの主導線にする。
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
    // チェックインフォームは下ナビの中央アクションから即提示し、タブ遷移を介さない。
    @State private var formMode: PinFormMode?
    @State private var preferredCheckInPlaceId: UUID?
    @State private var formStartsFinderOpen = false

    /// 現在地が取れないときの中心(東京駅)。
    private static let fallbackCenter = CLLocationCoordinate2D(latitude: 35.681236, longitude: 139.767125)

    var body: some View {
        ZStack {
            tabLayer(.map) {
                MapScreen()
            }

            tabLayer(.lists) {
                NavigationStack {
                    ListBooksHomeView()
                }
            }

            tabLayer(.records) {
                NavigationStack {
                    RecordsHomeView()
                }
            }

            tabLayer(.profile) {
                NavigationStack {
                    ProfileHomeView()
                }
            }
        }
        .overlay(alignment: .bottom) {
            FloatingNavigationControls(items: rootNavigationItems,
                                       selected: selectedTab,
                                       action: AppTab.capture) { tab in
                selectTab(tab)
            }
        }
        .fullScreenCover(item: $formMode) { mode in
            PinFormView(mode: mode,
                        startsFinderOpen: formStartsFinderOpen) {
                dismissForm()
            }
        }
        .onAppear {
            locationManager.requestAuthorizationAndStart()
            walkSession.adoptRunningActivityIfNeeded()   // 前回終了し損ねた Live Activity を回収
            if let url = router.pendingListImportURL {
                importSharedList(from: url)
            }
        }
        .task {
            if await StartupDataReset.runIfRequested(context: context) {
                return
            }
            // ロック画面で撮った写真を取り込み、以後も購読し続ける
            await LockedCaptureIngest.run(
                context: context,
                fallback: { locationManager.currentLocation?.coordinate ?? Self.fallbackCenter }
            )
        }
        .onChange(of: router.captureRequested) { _, requested in
            if requested { handleCaptureRequest() }
        }
        .onChange(of: router.pendingListImportURL) { _, url in
            guard let url else { return }
            importSharedList(from: url)
        }
        .alert(router.message ?? "", isPresented: Binding(get: { router.message != nil }, set: { if !$0 { router.message = nil } })) {
            Button("OK") {}
        }
        .clipped()
    }

    @ViewBuilder
    private func tabLayer<Content: View>(_ tab: AppTab, @ViewBuilder content: @escaping () -> Content) -> some View {
        GeometryReader { geometry in
            content()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .offset(x: tabOffset(for: tab, width: geometry.size.width))
        }
        .allowsHitTesting(selectedTab == tab)
        .accessibilityHidden(selectedTab != tab)
        .zIndex(selectedTab == tab ? 1 : 0)
    }

    private var rootNavigationItems: [BottomNavigationItem<AppTab>] {
        [
            BottomNavigationItem(id: .map, title: AppTab.map.title, systemImage: AppTab.map.systemImage),
            BottomNavigationItem(id: .lists, title: AppTab.lists.title, systemImage: AppTab.lists.systemImage),
            BottomNavigationItem(id: .capture, title: AppTab.capture.title, systemImage: AppTab.capture.systemImage, isAction: true),
            BottomNavigationItem(id: .records, title: AppTab.records.title, systemImage: AppTab.records.systemImage),
            BottomNavigationItem(id: .profile, title: AppTab.profile.title, systemImage: AppTab.profile.systemImage)
        ]
    }

    private func selectTab(_ tab: AppTab) {
        guard tab == .capture else {
            showTab(tab)
            return
        }

        tabBeforeCapture = selectedTab
        preferredCheckInPlaceId = nil
        formStartsFinderOpen = true
        formMode = .new(latitude: currentCoordinate.latitude,
                        longitude: currentCoordinate.longitude)
    }

    private func showTab(_ tab: AppTab) {
        guard tab != .capture else { return }
        guard selectedTab != tab else { return }
        withAnimation(.spring(duration: 0.32, bounce: 0.10)) {
            selectedTab = tab
        }
    }

    private func tabOffset(for tab: AppTab, width: CGFloat) -> CGFloat {
        CGFloat(tabIndex(tab) - tabIndex(selectedTab)) * width
    }

    private func tabIndex(_ tab: AppTab) -> Int {
        Self.pageTabs.firstIndex(of: tab) ?? 0
    }

    private static let pageTabs: [AppTab] = [.map, .lists, .records, .profile]

    /// Live Activity / ウィジェットの「撮る」: finder を開いて開始。閉じたら地図へ。
    private func handleCaptureRequest() {
        guard router.captureRequested else { return }
        preferredCheckInPlaceId = router.checkInPlaceId
        tabBeforeCapture = .map
        formStartsFinderOpen = true
        formMode = .new(latitude: currentCoordinate.latitude,
                        longitude: currentCoordinate.longitude)
        router.checkInPlaceId = nil
        router.captureRequested = false
    }

    private func importSharedList(from url: URL) {
        defer { router.pendingListImportURL = nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let summary = try DataPortability.import(from: url, context: context)
            showTab(.lists)
            router.message = summary.message
        } catch {
            showTab(.lists)
            router.message = "リストを読み込めませんでした"
        }
    }

    private func dismissForm() {
        formMode = nil
        preferredCheckInPlaceId = nil
        formStartsFinderOpen = false
        showTab(tabBeforeCapture)          // 元いたタブへ戻す
        softDeleteEmptyPlaces()
    }

    /// visitを持たなくなった Place をソフト削除(チェックインキャンセル等の後始末)。
    private func softDeleteEmptyPlaces() {
        let now = Date()
        var changed = false
        for place in places where place.deletedAt == nil
            && !pins.contains(where: { $0.assignedPlaceId == place.id })
            && (place.collections ?? []).filter({ $0.deletedAt == nil }).isEmpty {
            place.deletedAt = now
            place.updatedAt = now
            changed = true
        }
        if changed { try? context.save() }
    }

    private var currentCoordinate: CLLocationCoordinate2D {
        locationManager.currentLocation?.coordinate ?? Self.fallbackCenter
    }
}

private struct RecordsHomeView: View {
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil },
           sort: \Pin.createdAt, order: .reverse)
    private var pins: [Pin]
    @State private var mode: RecordsHomeMode = .timeline
    @State private var coverImages: [UUID: UIImage] = [:]

    private let calendar = Calendar.current

    var body: some View {
        VStack(spacing: 0) {
            TochikanPageHeader(title: "visit", subtitle: "写真と場所の記録")

            if pins.isEmpty {
                ContentUnavailableView("まだvisitがありません", systemImage: "camera.badge.clock")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    Picker("表示", selection: $mode) {
                        ForEach(RecordsHomeMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                    switch mode {
                    case .timeline:
                        timelineList
                    case .calendar:
                        CalendarHomeView()
                    }
                }
            }
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: pins.map(\.id)) { await loadCovers() }
        .onChange(of: pins) { _, _ in
            Task { await loadCovers() }
        }
    }

    private var timelineList: some View {
        List {
            ForEach(daySections) { section in
                Section(dayTitle(section.date)) {
                    ForEach(section.pins) { pin in
                        NavigationLink {
                            PinDetailView(pinId: pin.id)
                        } label: {
                            recordRow(pin)
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 12, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color(.systemBackground))
    }

    private func recordRow(_ pin: Pin) -> some View {
        VisitPhotoCard(
            title: placeTitle(for: pin),
            caption: pin.comment,
            timestamp: pin.createdAt.formatted(date: .omitted, time: .shortened),
            dateText: shortDateText(pin.createdAt),
            locationText: pin.location.formattedAddress,
            categoryText: (pin.category ?? .other).label,
            categorySystemImage: (pin.category ?? .other).symbolName,
            tags: reactionTags(for: pin)
        ) {
            recordCardMedia(pin)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func recordCardMedia(_ pin: Pin) -> some View {
        if let photo = coverPhoto(of: pin), let image = coverImages[photo.id] {
            Image(uiImage: image)
                .interpolation(photo.isDithered ? .none : .high)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                Color(.secondarySystemBackground)
                Image(systemName: pin.category?.symbolName ?? "camera.fill")
                    .font(.az(TochikanDesign.FontSize.sectionTitle, .bold))
                    .foregroundStyle(pin.category?.tint ?? Color.accentColor)
            }
        }
    }

    @ViewBuilder
    private func recordThumbnail(_ pin: Pin) -> some View {
        if let photo = coverPhoto(of: pin), let image = coverImages[photo.id] {
            Image(uiImage: image)
                .interpolation(photo.isDithered ? .none : .high)
                .resizable()
                .scaledToFill()
                .frame(width: 58, height: 58)
                .clipShape(RoundedRectangle(cornerRadius: TochikanDesign.Radius.card, style: .continuous))
        } else {
            Image(systemName: pin.category?.symbolName ?? "camera.fill")
                .font(.az(TochikanDesign.FontSize.cardTitle, .bold))
                .foregroundStyle(.white)
                .frame(width: 58, height: 58)
                .background(pin.category?.tint ?? Color.accentColor, in: RoundedRectangle(cornerRadius: TochikanDesign.Radius.card, style: .continuous))
        }
    }

    private var daySections: [RecordDaySection] {
        let grouped = Dictionary(grouping: pins) { pin in
            calendar.startOfDay(for: pin.createdAt)
        }
        return grouped.keys.sorted(by: >).map { date in
            RecordDaySection(date: date, pins: (grouped[date] ?? []).sorted { $0.createdAt > $1.createdAt })
        }
    }

    private func dayTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.dateFormat = "M月d日(E)"
        return formatter.string(from: date)
    }

    private func shortDateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.dateFormat = "M/d"
        return formatter.string(from: date)
    }

    private func placeTitle(for pin: Pin) -> String {
        if let place = pin.place, place.deletedAt == nil, !place.name.isEmpty {
            return place.name
        }
        return pin.displayName
    }

    private func reactionTags(for pin: Pin) -> [String] {
        Array(pin.tags.prefix(3))
    }

    private func coverPhotoId(of pin: Pin) -> UUID? {
        coverPhoto(of: pin)?.id
    }

    private func coverPhoto(of pin: Pin) -> Photo? {
        let photos = (pin.photos ?? []).sorted { $0.order < $1.order }
        if let cid = pin.coverPhotoId,
           let photo = photos.first(where: { $0.id == cid }) {
            return photo
        }
        return photos.first
    }

    @MainActor
    private func loadCovers() async {
        for pin in pins {
            guard let photo = coverPhoto(of: pin),
                  coverImages[photo.id] == nil,
                  let data = MediaStore.load(photo.fileName),
                  let image = UIImage(data: data) else { continue }
            coverImages[photo.id] = image
        }
    }
}

private enum RecordsHomeMode: String, CaseIterable, Identifiable {
    case timeline
    case calendar

    var id: Self { self }

    var title: String {
        switch self {
        case .timeline: "logs"
        case .calendar: "calendar"
        }
    }
}

private struct RecordDaySection: Identifiable {
    let date: Date
    let pins: [Pin]

    var id: Date { date }
}

private struct CalendarHomeView: View {
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil },
           sort: \Pin.createdAt, order: .reverse)
    private var pins: [Pin]
    @State private var dayCovers: [Date: UIImage] = [:]

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
    private let weekdaySymbols = ["日", "月", "火", "水", "木", "金", "土"]

    var body: some View {
        Group {
            if pins.isEmpty {
                ContentUnavailableView("まだvisitがありません", systemImage: "calendar.badge.plus")
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 28) {
                            ForEach(months, id: \.self) { month in
                                monthSection(month).id(month)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 16)
                    }
                    .onAppear { proxy.scrollTo(currentMonth, anchor: .bottom) }
                }
            }
        }
        .onAppear {
            Task { await loadCovers() }
        }
        .onChange(of: pins) { _, _ in
            Task { await loadCovers() }
        }
    }

    // MARK: - 月セクション

    private func monthSection(_ month: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(monthTitle(month))
                .font(.az(TochikanDesign.FontSize.cardTitle, .bold))

            HStack(spacing: 6) {
                ForEach(weekdaySymbols, id: \.self) { s in
                    Text(s)
                        .font(.az(11, .bold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(0..<leadingBlanks(month), id: \.self) { _ in
                    Color.clear.frame(height: 60)
                }
                ForEach(daysInMonth(month), id: \.self) { day in
                    dayCell(day)
                }
            }
        }
    }

    @ViewBuilder
    private func dayCell(_ day: Date) -> some View {
        if pinsByDay[day] != nil {
            NavigationLink {
                DayDetailView(date: day)
            } label: {
                dayCellContent(day, hasPins: true)
            }
            .buttonStyle(.plain)
        } else {
            dayCellContent(day, hasPins: false)
        }
    }

    private func dayCellContent(_ day: Date, hasPins: Bool) -> some View {
        let image = dayCovers[day]
        return ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 46, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: TochikanDesign.Radius.card, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: TochikanDesign.Radius.card, style: .continuous).stroke(.white.opacity(0.85), lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            }
            Text("\(calendar.component(.day, from: day))")
                .font(.az(TochikanDesign.FontSize.body, hasPins ? .bold : .regular))
                .foregroundStyle(image != nil ? Color.white : (hasPins ? Color.primary : Color.secondary))
                .shadow(color: image != nil ? .black.opacity(0.6) : .clear, radius: 2)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 60)
    }

    // MARK: - 日付計算

    private var pinsByDay: [Date: [Pin]] {
        Dictionary(grouping: pins) { calendar.startOfDay(for: $0.createdAt) }
    }

    private var currentMonth: Date { startOfMonth(Date()) }

    /// 最古のvisit月 → 今月 までの各月初日(昇順)。
    private var months: [Date] {
        let earliest = pins.map(\.createdAt).min().map(startOfMonth) ?? currentMonth
        var result: [Date] = []
        var m = earliest
        while m <= currentMonth {
            result.append(m)
            guard let next = calendar.date(byAdding: .month, value: 1, to: m) else { break }
            m = next
        }
        return result
    }

    private func startOfMonth(_ date: Date) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }

    private func daysInMonth(_ month: Date) -> [Date] {
        guard let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        return range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: month) }
    }

    private func leadingBlanks(_ month: Date) -> Int {
        let weekday = calendar.component(.weekday, from: month)   // 1=日
        return weekday - 1
    }

    private func monthTitle(_ month: Date) -> String {
        let c = calendar.dateComponents([.year, .month], from: month)
        return "\(c.month ?? 0)月 \(c.year ?? 0)"
    }

    // MARK: - その日の代表写真

    private func loadCovers() async {
        for (day, dayPins) in pinsByDay where dayCovers[day] == nil {
            // 写真を持っているvisitを探し、その写真を表示する
            guard let pinWithPhoto = dayPins.first(where: { ($0.photos ?? []).isEmpty == false }),
                  let cid = coverPhotoId(of: pinWithPhoto),
                  let photo = (pinWithPhoto.photos ?? []).first(where: { $0.id == cid }),
                  let data = MediaStore.load(photo.fileName),
                  let img = UIImage(data: data) else { continue }
            
            dayCovers[day] = img
        }
    }

    private func coverPhotoId(of pin: Pin) -> UUID? {
        if let cid = pin.coverPhotoId { return cid }
        return (pin.photos ?? []).sorted { $0.order < $1.order }.first?.id
    }
}

private struct ListsHomeView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<UserCollection> { $0.deletedAt == nil },
           sort: \UserCollection.updatedAt, order: .reverse)
    private var collections: [UserCollection]
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil },
           sort: \Pin.createdAt, order: .reverse)
    private var pins: [Pin]
    @Query(filter: #Predicate<SavedPublishedList> { $0.deletedAt == nil },
           sort: \SavedPublishedList.updatedAt, order: .reverse)
    private var savedLists: [SavedPublishedList]
    @Query(filter: #Predicate<ListRun> { $0.deletedAt == nil },
           sort: \ListRun.updatedAt, order: .reverse)
    private var runs: [ListRun]
    @Query(filter: #Predicate<PublishedList> { $0.deletedAt == nil },
           sort: \PublishedList.updatedAt, order: .reverse)
    private var publishedLists: [PublishedList]
    @State private var listDestination: PublishedListDestination?
    @State private var runDestination: RunDestination?
    @State private var collectionDestination: CollectionDestination?
    @State private var presentedSheet: ListHomeSheet?
    @State private var heroConfig = PublishedListHeroEffectConfig()
    @State private var heroShelfItems: [ListHeroShelfItem] = []
    @State private var shareFile: ShareFile?
    @State private var shareMessage: String?
    @Namespace private var coverTransitionNamespace
    @Namespace private var scrollHeroNamespace

    private struct PublishedListDestination: Hashable, Identifiable {
        let id: UUID
    }

    private struct RunDestination: Hashable, Identifiable {
        let id: UUID
    }

    private struct ShareFile: Identifiable {
        let url: URL
        var id: URL { url }
    }

    private struct CollectionDestination: Hashable, Identifiable {
        let collection: UserCollection

        var id: UUID {
            collection.id
        }

        static func == (lhs: CollectionDestination, rhs: CollectionDestination) -> Bool {
            lhs.id == rhs.id
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(id)
        }
    }

    private enum ListHomeSheet: Identifiable {
        case createCollection

        var id: String {
            switch self {
            case .createCollection:
                return "createCollection"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                if !addedLists.isEmpty {
                    listHeroShelf(
                        title: "行きたい",
                        subtitle: "次に行く場所のリスト",
                        shelfID: "added",
                        items: addedListItems
                    )
                }

                if !completedLists.isEmpty {
                    listHeroShelf(
                        title: "完了",
                        subtitle: "行った場所として残ったリスト",
                        shelfID: "completed",
                        items: completedListItems
                    )
                }

                if !collections.isEmpty {
                    listHeroShelf(
                        title: "自分のリスト",
                        subtitle: "自分でまとめた場所",
                        shelfID: "collections",
                        items: collectionListItems
                    )
                }

                if !discoverLists.isEmpty {
                    listHeroShelf(
                        title: "見つける",
                        subtitle: "まだ追加していないリスト",
                        shelfID: "discover",
                        items: discoverListItems
                    )
                }

                if addedLists.isEmpty && completedLists.isEmpty && collections.isEmpty && discoverLists.isEmpty {
                    ContentUnavailableView("リストがありません", systemImage: "square.grid.2x2")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 80)
                }
            }
            .padding(.vertical, 22)
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        .navigationTitle("リスト")
        .task {
            ensureCommunityTemplatesMaterialized()
        }
        .navigationDestination(item: $listDestination) { destination in
            PublishedListDetailView(listId: destination.id)
                .navigationTransition(.zoom(sourceID: destination.id, in: coverTransitionNamespace))
        }
        .navigationDestination(item: $runDestination) { destination in
            PublishedListRunView(runId: destination.id)
        }
        .navigationDestination(item: $collectionDestination) { destination in
            CollectionDetailView(collection: destination.collection)
        }
        .sheet(item: $presentedSheet) { sheet in
            switch sheet {
            case .createCollection:
                CreateCollectionSheet { collection in
                    collectionDestination = CollectionDestination(collection: collection)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 14) {
                    NavigationLink(destination: PublishedListLibraryView()) {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel("リストを探す")

                    Button {
                        presentedSheet = .createCollection
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("リストを作成")
                }
            }
        }
        .overlay {
            PublishedListDetailHeroScrollView(
                config: $heroConfig,
                namespace: scrollHeroNamespace,
                data: heroShelfItems,
                id: \.id
            ) { item, progress in
                ListHeroDetailPage(
                    item: item,
                    progress: progress,
                    namespace: scrollHeroNamespace,
                    onClose: closeHero,
                    onPrimary: { open(item) },
                    onShare: { share(item) },
                    onRemove: { removeFromMyLists(item) },
                    onOpenFullDetail: { openFullDetail(item) }
                )
            }
            .safeAreaPadding(.horizontal, 18)
        }
        .sheet(item: $shareFile) { file in
            ActivityView(items: [file.url])
        }
        .alert(shareMessage ?? "", isPresented: Binding(get: { shareMessage != nil }, set: { if !$0 { shareMessage = nil } })) {
            Button("OK") {}
        }
    }

    private var addedLists: [PublishedList] {
        publishedLists.filter { userState(for: $0) == .added }
    }

    private var completedLists: [PublishedList] {
        publishedLists.filter { userState(for: $0) == .completed }
    }

    private var discoverLists: [PublishedList] {
        publishedLists.filter { userState(for: $0) == .notAdded }
    }

    private var addedListItems: [ListHeroShelfItem] {
        addedLists.map(publishedItem)
    }

    private var completedListItems: [ListHeroShelfItem] {
        completedLists.map(publishedItem)
    }

    private var discoverListItems: [ListHeroShelfItem] {
        discoverLists.map(publishedItem)
    }

    private var collectionListItems: [ListHeroShelfItem] {
        collections.map(collectionItem)
    }

    private var discoverTemplates: [CommunityListTemplate] {
        CommunityListTemplate.samples.filter { template in
            existingList(for: template).map(userState(for:)) ?? .notAdded == .notAdded
        }
    }

    private func userState(for list: PublishedList) -> PublishedListUserState {
        list.membership(savedLists: savedLists, runs: runs).state
    }

    private func isCommunityTemplateList(_ list: PublishedList) -> Bool {
        guard let externalSourceId = list.externalSourceId else { return false }
        return CommunityListTemplate.samples.contains { $0.id == externalSourceId }
    }

    private func existingList(for template: CommunityListTemplate) -> PublishedList? {
        publishedLists.first { $0.externalSourceId == template.id }
    }

    @discardableResult
    private func materialize(_ template: CommunityListTemplate) -> PublishedList {
        if let existing = existingList(for: template) {
            return existing
        }

        let list = PublishedList(title: template.title, authorId: LocalIdentity.current)
        list.externalSourceId = template.id
        list.summary = template.summary
        list.theme = template.theme
        list.emoji = template.emoji
        list.colorHex = template.colorHex
        list.creatorDisplayName = template.creatorDisplayName
        list.creatorHandle = template.creatorHandle
        list.creatorAvatarEmoji = template.creatorAvatarEmoji
        list.isOfficial = template.isOfficial
        list.state = .published
        list.publishedAt = Date()
        context.insert(list)

        for spotTemplate in template.spots {
            var location = PlaceLocation(latitude: spotTemplate.latitude, longitude: spotTemplate.longitude)
            location.name = spotTemplate.name
            location.formattedAddress = spotTemplate.address
            let spot = PublishedSpot(name: spotTemplate.name, location: location, authorId: LocalIdentity.current)
            spot.publicNote = spotTemplate.note
            spot.category = spotTemplate.category
            spot.listId = list.id
            spot.list = list
            context.insert(spot)
        }

        try? context.save()
        return list
    }

    private func open(_ template: CommunityListTemplate) {
        let list = materialize(template)
        listDestination = PublishedListDestination(id: list.id)
    }

    private func ensureCommunityTemplatesMaterialized() {
        for template in CommunityListTemplate.samples where existingList(for: template) == nil {
            materialize(template)
        }
    }

    private func openHero(_ item: ListHeroShelfItem, in items: [ListHeroShelfItem], shelfID: String) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else {
            openFullDetail(item)
            return
        }

        heroShelfItems = items
        withAnimation(.interpolatingSpring(duration: 0.3)) {
            heroConfig.activeShelfID = shelfID
            heroConfig.sourceIndex = index
            heroConfig.dismissIndex = nil
            heroConfig.expandDetailView = true
        }
    }

    private func closeHero() {
        withAnimation(.interpolatingSpring(duration: 0.3)) {
            heroConfig.expandDetailView = false
        }
    }

    private func open(_ item: ListHeroShelfItem) {
        switch item.source {
        case .published(let list):
            openOrAdd(list)
        case .collection(let collection):
            closeHero()
            collectionDestination = CollectionDestination(collection: collection)
        }
    }

    private func openOrAdd(_ list: PublishedList) {
        let run = PublishedListMembershipStore.ensureAdded(
            list: list,
            savedLists: savedLists,
            runs: runs,
            pins: pins,
            context: context
        )
        closeHero()
        runDestination = RunDestination(id: run.id)
    }

    private func openFullDetail(_ item: ListHeroShelfItem) {
        closeHero()
        switch item.source {
        case .published(let list):
            listDestination = PublishedListDestination(id: list.id)
        case .collection(let collection):
            collectionDestination = CollectionDestination(collection: collection)
        }
    }

    private func removeFromMyLists(_ item: ListHeroShelfItem) {
        if case .published(let list) = item.source {
            PublishedListMembershipStore.remove(
                list: list,
                savedLists: savedLists,
                runs: runs,
                context: context
            )
            closeHero()
        }
    }

    private func share(_ item: ListHeroShelfItem) {
        switch item.source {
        case .published(let list):
            do {
                shareFile = ShareFile(url: try DataPortability.exportPublishedList(list))
            } catch {
                shareMessage = "リストを共有できませんでした"
            }
        case .collection:
            shareMessage = "自分のリスト共有は後で調整します"
        }
    }

    @ViewBuilder
    private func homeShelf<Content: View>(
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            shelfHeader(title: title, subtitle: subtitle)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 16) {
                    content()
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
            }
        }
    }

    private func listHeroShelf(
        title: String,
        subtitle: String,
        shelfID: String,
        items: [ListHeroShelfItem]
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            shelfHeader(title: title, subtitle: subtitle)

            PublishedListSourceHeroScrollView(
                config: $heroConfig,
                shelfID: shelfID,
                namespace: scrollHeroNamespace,
                cardWidth: 184,
                data: items,
                id: \.id
            ) { item in
                heroCover(item, in: items, shelfID: shelfID)
            }
            .frame(height: 334)
            .scrollIndicators(.hidden)
        }
    }

    private func shelfHeader(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.az(34, .bold))
                    .foregroundStyle(.primary)
                Image(systemName: "chevron.right")
                    .font(.az(27, .bold))
                    .foregroundStyle(.secondary.opacity(0.46))
            }

            Text(subtitle)
                .font(.az(16, .bold))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(.horizontal, 20)
    }

    private func heroCover(_ item: ListHeroShelfItem, in items: [ListHeroShelfItem], shelfID: String) -> some View {
        return BooksShelfListCoverCard(
            emoji: item.emoji,
            title: item.title,
            subtitle: item.subtitle,
            colorHex: item.colorHex,
            stateText: item.stateText,
            progressText: item.progressText,
            footer: item.footer
        )
        .matchedGeometryEffect(id: "cover-\(item.id)", in: scrollHeroNamespace)
        .onTapGesture {
            openHero(item, in: items, shelfID: shelfID)
        }
    }

    private func publishedListCover(_ list: PublishedList) -> some View {
        let membership = list.membership(savedLists: savedLists, runs: runs)
        let total = list.activeSpots.count
        let checked = membership.run.map { run in
            run.checkedInSpotIds.intersection(Set(list.activeSpots.map(\.id))).count
        } ?? 0

        return Button {
            listDestination = PublishedListDestination(id: list.id)
        } label: {
            BooksShelfListCoverCard(
                emoji: list.emoji,
                title: list.title,
                subtitle: list.theme.isEmpty ? list.summary : list.theme,
                colorHex: list.colorHex,
                stateText: membership.state.label,
                progressText: total == 0 ? "0か所" : "\(checked)/\(total)",
                footer: displayCreatorName(for: list)
            )
            .matchedTransitionSource(id: list.id, in: coverTransitionNamespace)
        }
        .buttonStyle(.plain)
    }

    private func publishedItem(_ list: PublishedList) -> ListHeroShelfItem {
        let membership = list.membership(savedLists: savedLists, runs: runs)
        let progress = progressSummaryForHome(list: list, run: membership.run)
        let checkedIds = membership.run?.checkedInSpotIds ?? []
        let spots = list.activeSpots.map { spot in
            ListHeroSpotSummary(
                id: spot.id,
                name: spot.name,
                note: spot.publicNote.isEmpty ? (spot.location.formattedAddress ?? "") : spot.publicNote,
                category: spot.category,
                checkedIn: checkedIds.contains(spot.id)
            )
        }
        let date = list.publishedAt ?? list.createdAt
        let dateText = date.formatted(.dateTime.year().month(.abbreviated))

        return ListHeroShelfItem(
            id: list.id,
            source: .published(list),
            title: list.title,
            subtitle: list.theme.isEmpty ? list.summary : list.theme,
            colorHex: list.colorHex,
            emoji: list.emoji,
            stateText: membership.state.label,
            stateSystemImage: membership.state.systemImage,
            progressText: progress.total == 0 ? "0か所" : "\(progress.checked)/\(progress.total)",
            footer: displayCreatorName(for: list),
            metadataText: "Japanese • \(dateText) • \(list.activeSpots.count) Places",
            checkedCount: progress.checked,
            totalCount: progress.total,
            spots: spots
        )
    }

    private func collectionItem(_ collection: UserCollection) -> ListHeroShelfItem {
        let places = activePlaces(in: collection)
        let spots = places.map { place in
            let checked = pins.contains { $0.assignedPlaceId == place.id && $0.isVisitEvidence }
            return ListHeroSpotSummary(
                id: place.id,
                name: place.name,
                note: place.location.formattedAddress ?? place.category?.label ?? "",
                category: place.category,
                checkedIn: checked
            )
        }
        let visitedCount = spots.filter(\.checkedIn).count
        let subtitle = collection.summary ?? "自分でまとめた場所"
        let dateText = collection.updatedAt.formatted(.dateTime.year().month(.abbreviated))

        return ListHeroShelfItem(
            id: collection.id,
            source: .collection(collection),
            title: collection.name,
            subtitle: subtitle,
            colorHex: collection.colorHex,
            emoji: collection.systemIconName,
            stateText: "自分",
            stateSystemImage: "checkmark",
            progressText: places.isEmpty ? "0か所" : "\(visitedCount)/\(places.count)",
            footer: "自作リスト",
            metadataText: "Private • \(dateText) • \(places.count) Places",
            checkedCount: visitedCount,
            totalCount: places.count,
            spots: spots
        )
    }

    private func progressSummaryForHome(list: PublishedList, run: ListRun?) -> (checked: Int, total: Int) {
        let total = list.activeSpots.count
        guard let run else { return (0, total) }
        let activeIds = Set(list.activeSpots.map(\.id))
        return (run.checkedInSpotIds.intersection(activeIds).count, total)
    }

    private func collectionCover(_ collection: UserCollection) -> some View {
        let places = activePlaces(in: collection)
        let visitedCount = places.filter { place in
            pins.contains { $0.assignedPlaceId == place.id && $0.isVisitEvidence }
        }.count

        return BooksShelfListCoverCard(
            emoji: collection.systemIconName,
            title: collection.name,
            subtitle: collection.summary ?? "",
            colorHex: collection.colorHex,
            stateText: "自分",
            progressText: places.isEmpty ? "0か所" : "\(visitedCount)/\(places.count)",
            footer: "自作リスト"
        )
    }

    private func displayCreatorName(for list: PublishedList) -> String {
        if !list.creatorDisplayName.isEmpty { return list.creatorDisplayName }
        return list.sourceCollectionId == nil ? "maplist" : "自分"
    }

    private func activePlaces(in collection: UserCollection) -> [Place] {
        (collection.places ?? []).filter { $0.deletedAt == nil }
    }

}

private struct CreateCollectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var name = ""
    @State private var summary = ""
    @State private var selectedColor = Color.blue
    @State private var selectedEmoji = "📌"

    let onCreated: (UserCollection) -> Void

    private let commonEmojis = ["📌", "📍", "⭐", "❤️", "🍔", "☕", "🍺", "🍰", "🍜", "🍣", "🎒", "📚", "💻", "🎬", "🎵", "🚗", "✈️", "🏖", "♨️", "🛍", "✨", "💡"]

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("リスト") {
                    TextField("例: 今度行きたい喫茶店", text: $name)
                        .font(.az(16, .bold))
                    TextField("メモ（任意）", text: $summary, axis: .vertical)
                        .lineLimit(2...4)
                }

                Section("見た目") {
                    ColorPicker("色", selection: $selectedColor)

                    HStack {
                        Text("絵文字")
                        Spacer()
                        TextField("絵文字", text: $selectedEmoji)
                            .onChange(of: selectedEmoji) { _, newValue in
                                if newValue.count > 1 {
                                    selectedEmoji = String(newValue.suffix(1))
                                }
                            }
                            .multilineTextAlignment(.trailing)
                            .font(.az(22))
                            .frame(width: 52)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(commonEmojis, id: \.self) { emoji in
                                Button {
                                    selectedEmoji = emoji
                                } label: {
                                    Text(emoji)
                                        .font(.az(22))
                                        .frame(width: 38, height: 38)
                                        .background(
                                            Circle()
                                                .fill(selectedEmoji == emoji ? selectedColor.opacity(0.18) : Color(.secondarySystemBackground))
                                        )
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(emoji) を選択")
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .navigationTitle("新しいリスト")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("作成") {
                        createCollection()
                    }
                    .disabled(trimmedName.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func createCollection() {
        guard !trimmedName.isEmpty else { return }

        let collection = UserCollection(name: trimmedName, authorId: LocalIdentity.current)
        let trimmedSummary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        collection.summary = trimmedSummary.isEmpty ? nil : trimmedSummary
        collection.systemIconName = selectedEmoji.isEmpty ? "📌" : selectedEmoji
        if let hex = selectedColor.toHex() {
            collection.colorHex = hex
        }
        collection.updatedAt = Date()

        context.insert(collection)
        try? context.save()
        dismiss()
        onCreated(collection)
    }
}

private struct BooksShelfListCoverCard: View {
    let emoji: String
    let title: String
    let subtitle: String
    let colorHex: String
    let stateText: String
    let progressText: String
    let footer: String

    private var color: Color {
        Color(hex: colorHex)
    }

    private let coverWidth: CGFloat = 184
    private let coverHeight: CGFloat = 258

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                Color.white

                LinearGradient(
                    colors: [.clear, .black.opacity(0.12), .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 12)
                .frame(maxWidth: .infinity, alignment: .trailing)

                Rectangle()
                    .fill(color.opacity(0.08))
                    .frame(width: 5)
                    .frame(maxWidth: .infinity, alignment: .trailing)

                VStack(alignment: .leading, spacing: 7) {
                    Text(title)
                        .font(.az(20, .bold))
                        .foregroundStyle(.black)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)

                    Text(footer.isEmpty ? stateText : footer)
                        .font(.az(12, .bold))
                        .foregroundStyle(.black.opacity(0.76))
                        .lineLimit(1)

                    Spacer()

                    ZStack {
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(color.opacity(0.94))
                        coverMark
                            .font(.az(34, .black))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 96, height: 96)
                    .frame(maxWidth: .infinity)

                    Spacer()

                    VStack(spacing: 3) {
                        Text("TOCHIKAN LIST")
                        Text(progressText)
                    }
                    .font(.az(9, .bold))
                    .foregroundStyle(.black.opacity(0.66))
                    .frame(maxWidth: .infinity)
                }
                .padding(.top, 18)
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
            .frame(width: coverWidth, height: coverHeight)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(.black.opacity(0.04), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.18), radius: 14, x: 0, y: 10)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.az(14, .bold))
                    .lineLimit(2)
                    .foregroundStyle(.primary)
                if !footer.isEmpty {
                    Text(footer)
                        .font(.az(11))
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: coverWidth, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title)、\(stateText)、\(progressText)")
    }

    @ViewBuilder
    private var coverIcon: some View {
        if UIImage(systemName: emoji) != nil {
            Image(systemName: emoji)
                .font(.az(30, .bold))
                .foregroundStyle(.white)
        } else {
            Text(emoji)
                .font(.az(30))
        }
    }

    @ViewBuilder
    private var coverMark: some View {
        if UIImage(systemName: emoji) != nil {
            Image(systemName: emoji)
                .foregroundStyle(.white)
        } else {
            Text(emoji)
        }
    }
}

private struct HomeListCoverCard: View {
    let emoji: String
    let title: String
    let subtitle: String
    let colorHex: String
    let stateText: String
    let progressText: String
    let footer: String

    private var color: Color {
        Color(hex: colorHex)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    coverIcon
                    Spacer()
                    Text(stateText)
                        .font(.az(10, .bold))
                        .foregroundStyle(color)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(Color(.systemBackground).opacity(0.72), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                Spacer(minLength: 10)

                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.az(17, .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.az(11, .bold))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 4)

                HStack {
                    Text(progressText)
                    Spacer()
                    Text(stateText)
                }
                .font(.az(11, .bold))
                .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(width: 156, height: 214)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(color.opacity(0.28))
                    .frame(width: 4)
                    .padding(.vertical, 7)
                    .padding(.trailing, 6)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(color.opacity(0.22), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.10), radius: 10, x: 0, y: 6)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.az(13, .bold))
                    .lineLimit(2)
                    .foregroundStyle(.primary)
                if !footer.isEmpty {
                    Text(footer)
                        .font(.az(11))
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 156, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title)、\(stateText)、\(progressText)")
    }

    @ViewBuilder
    private var coverIcon: some View {
        if UIImage(systemName: emoji) != nil {
            Image(systemName: emoji)
                .font(.az(30, .bold))
                .foregroundStyle(color)
        } else {
            Text(emoji)
                .font(.az(30))
        }
    }
}

private struct ListHubTile: View {
    let title: String
    let subtitle: String
    let count: Int
    let systemImage: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: systemImage)
                    .font(.az(18, .bold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Spacer()
                Text("\(count)")
                    .font(.az(13, .bold))
                    .foregroundStyle(color)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(color.opacity(0.12), in: Capsule())
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.az(20, .bold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.az(12))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(minHeight: 34, alignment: .topLeading)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct ProfileHomeView: View {
    @Query(filter: #Predicate<Place> { $0.deletedAt == nil })
    private var places: [Place]
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil },
           sort: \Pin.createdAt, order: .reverse)
    private var pins: [Pin]
    @Query(filter: #Predicate<UserCollection> { $0.deletedAt == nil },
           sort: \UserCollection.updatedAt, order: .reverse)
    private var collections: [UserCollection]

    var body: some View {
        VStack(spacing: 0) {
            TochikanPageHeader(title: "マイ", subtitle: "自分の記録と設定")

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    profileIdentityCard

                    VStack(alignment: .leading, spacing: 10) {
                        TochikanSectionHeader("サマリー")
                        LazyVGrid(columns: summaryColumns, spacing: 10) {
                            ProfileSummaryCard(title: "保存した店", value: "\(places.count)", systemImage: "mappin.and.ellipse")
                            ProfileSummaryCard(title: "チェックイン", value: "\(pins.count)", systemImage: "camera.fill")
                            ProfileSummaryCard(title: "訪問済み", value: "\(visitedPlaceCount)", systemImage: "checkmark.circle.fill")
                            ProfileSummaryCard(title: "リスト", value: "\(collections.count)", systemImage: "list.bullet.rectangle")
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        TochikanSectionHeader("設定")
                        VStack(spacing: 0) {
                            NavigationLink(destination: AccountView()) {
                                ProfileSettingsRow(title: "データ管理",
                                                   subtitle: "iCloudバックアップと公開リスト",
                                                   systemImage: "externaldrive.connected.to.line.below")
                            }
                            .buttonStyle(.plain)

                            Divider()
                                .padding(.leading, 54)

                            ProfileSettingsRow(title: "写真・動画",
                                               subtitle: "端末内に保存",
                                               systemImage: "photo.stack")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: TochikanDesign.Radius.card, style: .continuous))
                        .tochikanShadow(TochikanDesign.Shadow.small)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 120)
            }
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private var summaryColumns: [GridItem] {
        [
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10)
        ]
    }

    private var profileIdentityCard: some View {
        HStack(spacing: 14) {
            Text("🍽")
                .font(.az(TochikanDesign.FontSize.sectionTitle))
                .frame(width: 56, height: 56)
                .background(Color.accentColor.opacity(0.12), in: Circle())

            VStack(alignment: .leading, spacing: 4) {
                Text("自分のmaplist")
                    .font(.az(TochikanDesign.FontSize.cardTitle, .bold))
                    .foregroundStyle(.primary)
                Text(shortLocalId)
                    .font(.az(TochikanDesign.FontSize.meta, .semibold))
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(16)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: TochikanDesign.Radius.card, style: .continuous))
        .tochikanShadow(TochikanDesign.Shadow.small)
    }

    private var visitedPlaceCount: Int {
        Set(pins.compactMap(\.assignedPlaceId)).count
    }

    private var shortLocalId: String {
        "Local ID " + String(LocalIdentity.current.uuidString.prefix(8))
    }
}

private struct TochikanSectionHeader: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.az(TochikanDesign.FontSize.sectionTitle, .bold))
            .foregroundStyle(.primary)
    }
}

private struct ProfileSummaryCard: View {
    let title: String
    let value: String
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: systemImage)
                .font(.az(TochikanDesign.FontSize.headerIcon, .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 34, height: 34, alignment: .leading)

            VStack(alignment: .leading, spacing: 4) {
                Text(value)
                    .font(.az(TochikanDesign.FontSize.sectionTitle, .bold))
                    .foregroundStyle(.primary)
                    .monospacedDigit()
                Text(title)
                    .font(.az(TochikanDesign.FontSize.meta, .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: TochikanDesign.Radius.card, style: .continuous))
        .tochikanShadow(TochikanDesign.Shadow.small)
    }
}

private struct ProfileSettingsRow: View {
    let title: String
    let subtitle: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.az(TochikanDesign.FontSize.cardTitle, .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 42, height: 42)
                .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: TochikanDesign.Radius.card, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.az(TochikanDesign.FontSize.cardTitle, .bold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.az(TochikanDesign.FontSize.meta, .semibold))
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
