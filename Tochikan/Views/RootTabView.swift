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
    @State private var tabRouter = TabRouter()
    @State private var capturePresentation: CapturePresentation?
    @State private var showsRootNavigation = true

    /// 現在地が取れないときの中心(東京駅)。
    private static let fallbackCenter = CLLocationCoordinate2D(latitude: 35.681236, longitude: 139.767125)

    var body: some View {
        ZStack {
            ZStack {
                tabLayer(.map) {
                    tabNavigationStack(.map) {
                        MapScreen()
                    }
                }

                tabLayer(.lists) {
                    tabNavigationStack(.lists) {
                        ListBooksHomeView()
                    }
                }

                tabLayer(.records) {
                    tabNavigationStack(.records) {
                        RecordsHomeView()
                    }
                }

                tabLayer(.profile) {
                    tabNavigationStack(.profile) {
                        ProfileHomeView()
                    }
                }
            }
            .clipped()

            if let presentation = capturePresentation {
                PinFormView(mode: presentation.mode,
                            startsFinderOpen: presentation.startsFinderOpen,
                            preferredPlaceId: presentation.preferredPlaceId) {
                    dismissCapture(presentation)
                }
                .ignoresSafeArea(.container, edges: .all)
                .zIndex(10)
            }
        }
        .overlay(alignment: .bottom) {
            if showsRootNavigation {
                FloatingNavigationControls(items: rootNavigationItems,
                                           selected: selectedTab,
                                           action: AppTab.capture) { tab in
                    selectTab(tab)
                }
                .transition(.opacity)
            }
        }
        .onAppear {
            locationManager.requestAuthorizationAndStart()
            walkSession.adoptRunningActivityIfNeeded()   // 前回終了し損ねた Live Activity を回収
            if let command = router.command {
                handleAppCommand(command)
                router.command = nil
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
        .onChange(of: router.command) { _, command in
            guard let command else { return }
            handleAppCommand(command)
            router.command = nil
        }
        .alert(router.message ?? "", isPresented: Binding(get: { router.message != nil }, set: { if !$0 { router.message = nil } })) {
            Button("OK") {}
        }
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

    private func tabNavigationStack<Content: View>(
        _ tab: AppTab,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        let routerPath = tabRouter.router(for: tab)
        return NavigationStack(path: tabRouter.binding(for: tab)) {
            content()
                .withAppNavigationDestinations()
        }
        .environment(routerPath)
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

        presentCapture(
            CaptureRequest(
                preferredPlaceId: nil,
                returnTab: selectedTab,
                startsFinderOpen: true
            )
        )
    }

    private func showTab(_ tab: AppTab) {
        guard tab != .capture else { return }
        guard selectedTab != tab else { return }
        withAnimation(TochikanDesign.Motion.tabSwitch) {
            selectedTab = tab
        }
    }

    private func tabOffset(for tab: AppTab, width: CGFloat) -> CGFloat {
        CGFloat(tabIndex(tab) - tabIndex(selectedTab)) * width
    }

    private func tabIndex(_ tab: AppTab) -> Int {
        AppTab.pageTabs.firstIndex(of: tab) ?? 0
    }

    private func handleAppCommand(_ command: AppCommand) {
        switch command {
        case .capture(let request):
            presentCapture(request)
        case .importList(let request):
            importSharedList(from: request.url)
        }
    }

    private func presentCapture(_ request: CaptureRequest) {
        TochikanHaptics.medium()
        let coordinate = currentCoordinate
        let returnTab = request.returnTab ?? selectedTab
        capturePresentation = CapturePresentation(
            mode: .new(latitude: coordinate.latitude, longitude: coordinate.longitude),
            preferredPlaceId: request.preferredPlaceId,
            returnTab: returnTab,
            startsFinderOpen: request.startsFinderOpen
        )
        withAnimation(.easeOut(duration: 0.08)) {
            showsRootNavigation = false
        }
    }

    private func importSharedList(from url: URL) {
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

    private func dismissCapture(_ presentation: CapturePresentation?) {
        let returnTab = presentation?.returnTab ?? capturePresentation?.returnTab ?? selectedTab
        restoreTabAfterCapture(returnTab)

        withAnimation(.easeOut(duration: 0.05)) {
            capturePresentation = nil
            showsRootNavigation = true
        }

        softDeleteEmptyPlaces()
    }

    private func restoreTabAfterCapture(_ tab: AppTab) {
        guard tab != .capture else { return }
        guard selectedTab != tab else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            selectedTab = tab
        }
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
    @Environment(RouterPath.self) private var routerPath: RouterPath?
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
                    .onChange(of: mode) { _, _ in
                        TochikanHaptics.selection()
                    }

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
                        Button {
                            TochikanHaptics.selection()
                            routerPath?.navigate(to: .pinDetail(pin.id))
                        } label: {
                            recordRow(pin)
                        }
                        .buttonStyle(TochikanPressButtonStyle(scale: 0.985, opacity: 0.96))
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 12, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .tochikanScrollLift()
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
            tags: reactionTags(for: pin),
            photoCount: (pin.photos ?? []).count,
            isFavorite: pin.isFavorite,
            accentColor: (pin.category ?? .other).tint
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
    @Environment(RouterPath.self) private var routerPath: RouterPath?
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
            Button {
                TochikanHaptics.selection()
                routerPath?.navigate(to: .dayDetail(day))
            } label: {
                dayCellContent(day, hasPins: true)
            }
            .buttonStyle(TochikanPressButtonStyle(scale: 0.92, opacity: 0.90))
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

private struct ProfileHomeView: View {
    @Environment(RouterPath.self) private var routerPath: RouterPath?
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

                    ProfileInsightCard(monthCount: currentMonthVisitCount,
                                       latestVisitText: latestVisitText,
                                       favoriteCount: favoriteVisitCount)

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
                            Button {
                                TochikanHaptics.selection()
                                routerPath?.navigate(to: .account)
                            } label: {
                                ProfileSettingsRow(title: "データ管理",
                                                   subtitle: "iCloud自動同期と公開リスト",
                                                   systemImage: "externaldrive.connected.to.line.below")
                            }
                            .buttonStyle(TochikanPressButtonStyle(scale: 0.985, opacity: 0.96))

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
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.12))
                Circle()
                    .stroke(Color.accentColor.opacity(0.18), lineWidth: 8)
                    .padding(4)
                Text("🍽")
                    .font(.az(TochikanDesign.FontSize.sectionTitle))
            }
            .frame(width: 64, height: 64)

            VStack(alignment: .leading, spacing: 4) {
                Text("自分のmaplist")
                    .font(.az(24, .bold))
                    .foregroundStyle(.primary)
                Text(shortLocalId)
                    .font(.az(TochikanDesign.FontSize.meta, .semibold))
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(18)
        .tochikanRichCard(cornerRadius: 18)
    }

    private var visitedPlaceCount: Int {
        Set(pins.compactMap(\.assignedPlaceId)).count
    }

    private var currentMonthVisitCount: Int {
        let calendar = Calendar.current
        return pins.filter { calendar.isDate($0.createdAt, equalTo: Date(), toGranularity: .month) }.count
    }

    private var favoriteVisitCount: Int {
        pins.filter(\.isFavorite).count
    }

    private var latestVisitText: String {
        guard let latest = pins.first else { return "まだ記録なし" }
        return latest.createdAt.formatted(date: .abbreviated, time: .shortened)
    }

    private var shortLocalId: String {
        "Local ID " + String(LocalIdentity.current.uuidString.prefix(8))
    }
}

private struct ProfileInsightCard: View {
    let monthCount: Int
    let latestVisitText: String
    let favoriteCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("今の土地勘")
                        .font(.az(TochikanDesign.FontSize.cardTitle, .bold))
                    Text("記録が増えるほど、自分だけの街の輪郭が濃くなる")
                        .font(.az(TochikanDesign.FontSize.meta, .semibold))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "sparkles")
                    .font(.az(22, .bold))
                    .foregroundStyle(Color.accentColor)
            }

            HStack(spacing: 10) {
                ProfileInsightPill(title: "今月", value: "\(monthCount)", systemImage: "calendar")
                ProfileInsightPill(title: "最新", value: latestVisitText, systemImage: "clock")
                ProfileInsightPill(title: "好き", value: "\(favoriteCount)", systemImage: "heart.fill")
            }
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemBackground))
                .overlay(alignment: .topTrailing) {
                    Circle()
                        .fill(Color.accentColor.opacity(0.13))
                        .frame(width: 160, height: 160)
                        .offset(x: 44, y: -76)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .tochikanShadow(TochikanDesign.Shadow.small)
    }
}

private struct ProfileInsightPill: View {
    let title: String
    let value: String
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: systemImage)
                .font(.az(14, .bold))
                .foregroundStyle(Color.accentColor)
            Text(value)
                .font(.az(13, .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.68)
            Text(title)
                .font(.az(10, .bold))
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
        .background(Color(.systemBackground).opacity(0.82), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 13, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(value)
                    .font(.az(TochikanDesign.FontSize.sectionTitle, .bold))
                    .foregroundStyle(.primary)
                    .monospacedDigit()
                Text(title)
                    .font(.az(TochikanDesign.FontSize.meta, .semibold))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            Capsule()
                .fill(Color.accentColor.opacity(0.16))
                .frame(height: 5)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
        .tochikanRichCard(cornerRadius: 16)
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
