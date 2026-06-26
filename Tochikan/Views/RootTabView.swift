import SwiftUI
import SwiftData
import CoreLocation
import UIKit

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
                ListsHomeView()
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
        .onAppear {
            locationManager.requestAuthorizationAndStart()
            walkSession.adoptRunningActivityIfNeeded()   // 前回終了し損ねた Live Activity を回収
        }
        .task {
            // ロック画面で撮った写真を取り込み、以後も購読し続ける
            await LockedCaptureIngest.run(
                context: context,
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
    @State private var dayCovers: [Date: UIImage] = [:]

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
    private let weekdaySymbols = ["日", "月", "火", "水", "木", "金", "土"]

    var body: some View {
        Group {
            if pins.isEmpty {
                ContentUnavailableView("まだ記録がありません", systemImage: "calendar.badge.plus")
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
        .navigationTitle("カレンダー")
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
                .font(.az(18, .bold))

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
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(.white.opacity(0.85), lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            }
            Text("\(calendar.component(.day, from: day))")
                .font(.az(14, hasPins ? .bold : .regular))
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

    /// 最古の記録月 → 今月 までの各月初日(昇順)。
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
            // 写真を持っているピンを探し、その写真を表示する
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
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil },
           sort: \Pin.updatedAt, order: .reverse)
    private var pins: [Pin]

    var body: some View {
        List {
            Section {
                NavigationLink(destination: CollectionListView()) {
                    themeRow(title: "自分のリスト", subtitle: "作成したお気に入りやまとめ", systemImage: "list.bullet.rectangle")
                }
            } header: {
                Text("あなたのリスト")
            }
            
            Section {
                NavigationLink(destination: MagazineListView()) {
                    themeRow(title: "人気リスト", subtitle: "おすすめの特集や公式リストを探す", systemImage: "star.fill")
                }
            } header: {
                Text("みつける")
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
        .navigationTitle("リスト")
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
