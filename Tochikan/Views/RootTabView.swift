import SwiftUI
import SwiftData

/// アプリ全体の入口。Map は収集、Calendar は日付、Notes はテーマで記憶を開く。
struct RootTabView: View {
    @Environment(AppRouter.self) private var router
    @State private var selectedTab: AppTab = .map

    var body: some View {
        TabView(selection: $selectedTab) {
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
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory {
            CaptureAccessoryButton {
                selectedTab = .map
                router.captureRequested = true
            }
        }
        .onChange(of: router.captureRequested) { _, requested in
            if requested { selectedTab = .map }
        }
    }

    /// 下部は純正 TabView のまま、表示はアイコンだけにする。
    private func tabIcon(_ tab: AppTab) -> some View {
        Image(systemName: tab.systemImage)
            .accessibilityLabel(tab.title)
    }
}

private struct CaptureAccessoryButton: View {
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    let action: () -> Void

    private var isInline: Bool {
        placement == .inline
    }

    var body: some View {
        Button(action: action) {
            if isInline {
                Image(systemName: "plus")
                    .font(.az(17, .bold))
            } else {
                Label("記録", systemImage: "plus")
                    .font(.az(13, .bold))
            }
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.regular)
        .accessibilityLabel("記録")
    }
}

private struct CalendarHomeView: View {
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil },
           sort: \Pin.createdAt, order: .reverse)
    private var pins: [Pin]

    var body: some View {
        List {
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
