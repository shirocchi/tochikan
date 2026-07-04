import CoreLocation
import MapKit
import PhotosUI
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private func progressSummary(for list: PublishedList, run: ListRun?) -> (checked: Int, total: Int) {
    let total = list.activeSpots.count
    guard let run else { return (0, total) }
    let activeIds = Set(list.activeSpots.map(\.id))
    return (run.checkedInSpotIds.intersection(activeIds).count, total)
}

struct PublishedListLibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<PublishedList> { $0.deletedAt == nil },
           sort: \PublishedList.updatedAt, order: .reverse)
    private var lists: [PublishedList]
    @Query(filter: #Predicate<SavedPublishedList> { $0.deletedAt == nil },
           sort: \SavedPublishedList.updatedAt, order: .reverse)
    private var savedLists: [SavedPublishedList]
    @Query(filter: #Predicate<ListRun> { $0.deletedAt == nil },
           sort: \ListRun.updatedAt, order: .reverse)
    private var runs: [ListRun]
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil },
           sort: \Pin.createdAt, order: .reverse)
    private var pins: [Pin]
    @State private var listDestination: ListDestination?
    @State private var runDestination: RunDestination?
    @State private var showImporter = false
    @State private var importMessage: String?
    @Namespace private var coverTransitionNamespace

    private struct ListDestination: Hashable, Identifiable {
        let id: UUID
    }

    private struct RunDestination: Hashable, Identifiable {
        let id: UUID
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if !addedLists.isEmpty {
                    listShelf(title: "行きたい", subtitle: "次に行く場所のリスト") {
                        ForEach(addedLists) { list in
                            coverButton(for: list)
                        }
                    }
                }

                if !completedLists.isEmpty {
                    listShelf(title: "完了", subtitle: "行った場所として残ったリスト") {
                        ForEach(completedLists) { list in
                            coverButton(for: list)
                        }
                    }
                }

                if !discoverTemplates.isEmpty || !discoverLists.isEmpty {
                    listShelf(title: "見つける", subtitle: "まだ追加していないリスト") {
                        ForEach(CommunityListTemplate.samples) { template in
                            let existing = existingList(for: template)
                            let state = existing.map(userState(for:)) ?? .notAdded
                            if state == .notAdded {
                                Button {
                                    open(template)
                                } label: {
                                    ListCoverCard(
                                        emoji: template.emoji,
                                        title: template.title,
                                        subtitle: template.theme,
                                        colorHex: template.colorHex,
                                        state: .notAdded,
                                        checkedCount: 0,
                                        totalCount: template.spots.count,
                                        footer: template.creatorDisplayName
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        ForEach(discoverLists) { list in
                            coverButton(for: list)
                        }
                    }
                }

                if addedLists.isEmpty && completedLists.isEmpty && discoverTemplates.isEmpty && discoverLists.isEmpty {
                    ContentUnavailableView("リストがありません", systemImage: "square.grid.2x2")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 80)
                }
            }
            .padding(.vertical, 18)
        }
        .background(Color(.systemBackground))
        .navigationTitle("リスト")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 14) {
                    Button {
                        showImporter = true
                    } label: {
                        Image(systemName: "tray.and.arrow.down")
                    }
                    .accessibilityLabel("リストを読み込む")
                }
            }
        }
        .navigationDestination(item: $listDestination) { destination in
            PublishedListDetailView(listId: destination.id)
                .navigationTransition(.zoom(sourceID: destination.id, in: coverTransitionNamespace))
        }
        .navigationDestination(item: $runDestination) { destination in
            PublishedListRunView(runId: destination.id)
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.tochikanList, .json]) { result in
            importList(result)
        }
        .alert(importMessage ?? "", isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
            Button("OK") {}
        }
    }

    private var localLists: [PublishedList] {
        lists.filter { list in
            guard let externalSourceId = list.externalSourceId else { return true }
            return !CommunityListTemplate.samples.contains { $0.id == externalSourceId }
        }
    }

    private var addedLists: [PublishedList] {
        lists.filter { userState(for: $0) == .added }
    }

    private var completedLists: [PublishedList] {
        lists.filter { userState(for: $0) == .completed }
    }

    private var discoverLists: [PublishedList] {
        localLists.filter { userState(for: $0) == .notAdded }
    }

    private var discoverTemplates: [CommunityListTemplate] {
        CommunityListTemplate.samples.filter { template in
            let existing = existingList(for: template)
            return existing.map(userState(for:)) ?? .notAdded == .notAdded
        }
    }

    @ViewBuilder
    private func listShelf<Content: View>(
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.az(30, .bold))
                    Image(systemName: "chevron.right")
                        .font(.az(19, .bold))
                        .foregroundStyle(.secondary)
                }
                Text(subtitle)
                    .font(.az(15, .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 18) {
                    content()
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
            }
        }
    }

    private func coverButton(for list: PublishedList) -> some View {
        let membership = list.membership(savedLists: savedLists, runs: runs)
        let progress = progressSummary(for: list, run: membership.run)
        return Button {
            listDestination = ListDestination(id: list.id)
        } label: {
            ListCoverCard(
                emoji: list.emoji,
                title: list.title,
                subtitle: list.theme.isEmpty ? list.summary : list.theme,
                colorHex: list.colorHex,
                state: membership.state,
                checkedCount: progress.checked,
                totalCount: progress.total,
                footer: displayCreatorName(for: list)
            )
            .matchedTransitionSource(id: list.id, in: coverTransitionNamespace)
        }
        .buttonStyle(.plain)
    }

    private func userState(for list: PublishedList) -> PublishedListUserState {
        list.membership(savedLists: savedLists, runs: runs).state
    }

    private func existingList(for template: CommunityListTemplate) -> PublishedList? {
        lists.first { $0.externalSourceId == template.id }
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
        listDestination = ListDestination(id: list.id)
    }

    private func displayCreatorName(for list: PublishedList) -> String {
        if !list.creatorDisplayName.isEmpty { return list.creatorDisplayName }
        return list.sourceCollectionId == nil ? "Tochikanユーザー" : "自分"
    }

    private func addAndOpen(_ list: PublishedList) {
        let run = PublishedListMembershipStore.ensureAdded(
            list: list,
            savedLists: savedLists,
            runs: runs,
            pins: pins,
            context: context
        )
        runDestination = RunDestination(id: run.id)
    }

    private func openAdded(_ list: PublishedList) {
        let membership = list.membership(savedLists: savedLists, runs: runs)
        if let run = membership.run {
            if run.completedAt == nil {
                run.archivedAt = nil
                run.isMapVisible = true
                run.updatedAt = Date()
                try? context.save()
            }
            runDestination = RunDestination(id: run.id)
        } else {
            addAndOpen(list)
        }
    }

    private func importList(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let summary = try DataPortability.import(from: url, context: context)
            importMessage = summary.message
        } catch {
            importMessage = "リストを読み込めませんでした"
        }
    }
}

private struct ListCoverCard: View {
    let emoji: String
    let title: String
    let subtitle: String
    let colorHex: String
    let state: PublishedListUserState
    let checkedCount: Int
    let totalCount: Int
    let footer: String

    private var color: Color {
        Color(hex: colorHex)
    }

    private var progressText: String {
        totalCount == 0 ? "0か所" : "\(checkedCount)/\(totalCount)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    Text(emoji)
                        .font(.az(30))
                    Spacer()
                    if state != .notAdded {
                        Image(systemName: state.systemImage)
                            .font(.az(13, .bold))
                            .foregroundStyle(state == .completed ? Color.green : color)
                    }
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
                    Text(state == .notAdded ? "\(totalCount)か所" : state.label)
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
        .accessibilityLabel("\(title)、\(state.label)、\(progressText)")
    }
}

private struct ListDetailCoverCard: View {
    let emoji: String
    let title: String
    let subtitle: String
    let colorHex: String
    let state: PublishedListUserState
    let checkedCount: Int
    let totalCount: Int

    private var color: Color {
        Color(hex: colorHex)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                Text(emoji)
                    .font(.az(44))
                Spacer()
                Label(state.label, systemImage: state.systemImage)
                    .font(.az(11, .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(.black.opacity(0.24), in: Capsule())
            }

            Spacer()

            VStack(alignment: .leading, spacing: 9) {
                Text(title)
                    .font(.az(28, .bold))
                    .foregroundStyle(.white)
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)

                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.az(14, .bold))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(3)
                }
            }

            Spacer(minLength: 6)

            HStack {
                Text(totalCount == 0 ? "0か所" : "\(checkedCount)/\(totalCount)")
                Spacer()
                Text("\(totalCount)か所")
            }
            .font(.az(13, .bold))
            .foregroundStyle(.white.opacity(0.70))
        }
        .padding(20)
        .frame(width: 232, height: 318)
        .background(
            LinearGradient(
                colors: [
                    color.opacity(0.96),
                    color.opacity(0.72),
                    Color.black.opacity(0.68)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(alignment: .trailing) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(.white.opacity(0.18))
                .frame(width: 5)
                .padding(.vertical, 10)
                .padding(.trailing, 8)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(.white.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.42), radius: 24, x: 0, y: 18)
    }
}

private struct PublishedSpotCard: View {
    @Environment(\.colorScheme) private var colorScheme

    let spot: PublishedSpot
    let checkIn: SpotCheckIn?
    let colorHex: String

    private var category: PinCategory {
        spot.category ?? .other
    }

    private var checkedIn: Bool {
        checkIn != nil
    }

    private var isDark: Bool {
        colorScheme == .dark
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: checkedIn ? "checkmark.circle.fill" : category.symbolName)
                    .font(.az(18, .bold))
                    .foregroundStyle(checkedIn ? Color.green : Color(hex: colorHex))
                    .frame(width: 36, height: 36)
                    .background((checkedIn ? Color.green : Color(hex: colorHex)).opacity(isDark ? 0.26 : 0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Spacer()

                Text(checkedIn ? "行った" : "行きたい")
                    .font(.az(11, .bold))
                    .foregroundStyle(isDark ? Color.white : (checkedIn ? Color.green : Color(hex: colorHex)))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background((checkedIn ? Color.green : Color(hex: colorHex)).opacity(isDark ? 0.28 : 0.12), in: Capsule())
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(spot.name)
                    .font(.az(18, .bold))
                    .foregroundStyle(isDark ? .white : .primary)
                    .lineLimit(2)

                if !spot.publicNote.isEmpty {
                    Text(spot.publicNote)
                        .font(.az(12, .bold))
                        .foregroundStyle(isDark ? .white.opacity(0.66) : .secondary)
                        .lineLimit(3)
                } else if let address = spot.location.formattedAddress {
                    Text(address)
                        .font(.az(12, .bold))
                        .foregroundStyle(isDark ? .white.opacity(0.66) : .secondary)
                        .lineLimit(2)
                }
            }

            Spacer()

            HStack {
                if let checkIn {
                    Text(checkIn.checkedInAt.formatted(date: .abbreviated, time: .shortened))
                } else {
                    Text("タップしてカードを開く")
                }
                Spacer()
                Image(systemName: "chevron.right")
            }
            .font(.az(11, .bold))
            .foregroundStyle(isDark ? Color.white.opacity(0.44) : Color.secondary.opacity(0.58))
        }
        .padding(14)
        .frame(width: 248, height: 176)
        .background(isDark ? Color.white.opacity(0.10) : Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(isDark ? Color.white.opacity(0.14) : Color(hex: colorHex).opacity(0.16), lineWidth: 1)
        )
    }
}

struct PublishedListDetailView: View {
    let listId: UUID

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var lists: [PublishedList]
    @Query(filter: #Predicate<PublishedList> { $0.deletedAt == nil },
           sort: \PublishedList.updatedAt, order: .reverse)
    private var allLists: [PublishedList]
    @Query(filter: #Predicate<ListRun> { $0.deletedAt == nil },
           sort: \ListRun.updatedAt, order: .reverse)
    private var runs: [ListRun]
    @Query(filter: #Predicate<SavedPublishedList> { $0.deletedAt == nil },
           sort: \SavedPublishedList.updatedAt, order: .reverse)
    private var savedLists: [SavedPublishedList]
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil },
           sort: \Pin.createdAt, order: .reverse)
    private var pins: [Pin]

    @State private var runDestination: RunDestination?
    @State private var listDestination: ListDestination?
    @State private var reviewRating = 0
    @State private var reviewComment = ""
    @State private var shareFile: ShareFile?
    @State private var shareMessage: String?
    @State private var isPublishingPublic = false

    private struct RunDestination: Hashable, Identifiable {
        let id: UUID
    }

    private struct ListDestination: Hashable, Identifiable {
        let id: UUID
    }

    private struct ShareFile: Identifiable {
        let url: URL
        var id: URL { url }
    }

    init(listId: UUID) {
        self.listId = listId
        let targetId = listId
        _lists = Query(filter: #Predicate<PublishedList> { $0.id == targetId && $0.deletedAt == nil })
    }

    var body: some View {
        Group {
            if let list = lists.first {
                ZStack(alignment: .top) {
                    detailBackdrop(list)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 28) {
                            detailHero(list)
                            spotCardsSection(list)
                            descriptionPanel(list)
                            reviewPanel(list)
                            relatedListsSection(list)
                        }
                        .padding(.bottom, 34)
                    }

                    floatingButtons(list)
                        .padding(.horizontal, 18)
                        .padding(.top, 8)
                }
                .background(Color(.systemBackground))
                .navigationTitle("")
                .navigationBarTitleDisplayMode(.inline)
                .navigationBarBackButtonHidden(true)
                .toolbar(.hidden, for: .navigationBar)
            } else {
                ContentUnavailableView("リストが見つかりません", systemImage: "list.bullet.rectangle")
            }
        }
        .navigationDestination(item: $runDestination) { destination in
            PublishedListRunView(runId: destination.id)
        }
        .navigationDestination(item: $listDestination) { destination in
            PublishedListDetailView(listId: destination.id)
        }
        .sheet(item: $shareFile) { file in
            ActivityView(items: [file.url])
        }
        .alert(shareMessage ?? "", isPresented: Binding(get: { shareMessage != nil }, set: { if !$0 { shareMessage = nil } })) {
            Button("OK") {}
        }
        .onAppear { loadReviewState() }
    }

    private func detailBackdrop(_ list: PublishedList) -> some View {
        let membership = list.membership(savedLists: savedLists, runs: runs)
        let progress = progressSummary(for: list, run: membership.run)
        let color = Color(hex: list.colorHex)

        return VStack(spacing: 0) {
            ZStack {
                color.opacity(0.62)

                ListDetailCoverCard(
                    emoji: list.emoji,
                    title: list.title,
                    subtitle: list.theme.isEmpty ? list.summary : list.theme,
                    colorHex: list.colorHex,
                    state: membership.state,
                    checkedCount: progress.checked,
                    totalCount: progress.total
                )
                .scaleEffect(1.85)
                .rotationEffect(.degrees(-5))
                .blur(radius: 28)
                .opacity(0.56)

                LinearGradient(
                    colors: [
                        Color(.systemBackground).opacity(0.08),
                        color.opacity(0.28),
                        Color(.systemBackground).opacity(0.98)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(height: 520)
            .ignoresSafeArea(edges: .top)

            Spacer()
        }
    }

    private func floatingButtons(_ list: PublishedList) -> some View {
        let state = userState(for: list)

        return HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.az(19, .bold))
                    .foregroundStyle(.primary)
                    .frame(width: 48, height: 48)
            }
            .bookGlassBackground(cornerRadius: 24)
            .accessibilityLabel("閉じる")

            Spacer()

            HStack(spacing: 10) {
                Button {
                    openOrAdd(list)
                } label: {
                    Image(systemName: "plus")
                        .font(.az(21, .bold))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 48)
                }
                .accessibilityLabel(primaryActionTitle(for: state))

                Menu {
                    Button {
                        share(list)
                    } label: {
                        Label("リストを共有", systemImage: "square.and.arrow.up")
                    }

                    if list.sourceCollectionId != nil {
                        Button {
                            publishPublic(list)
                        } label: {
                            Label(publicPublishTitle(for: list), systemImage: "globe")
                        }
                        .disabled(!CloudKitPublicListPublisher.iCloudAvailable || isPublishingPublic)
                    }

                    if state != .notAdded {
                        Button(role: .destructive) {
                            removeFromMyLists(list)
                        } label: {
                            Label("マイリストから外す", systemImage: "minus.circle")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.az(20, .bold))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 48)
                }
                .accessibilityLabel("その他")
            }
            .padding(.horizontal, 8)
            .bookGlassBackground(cornerRadius: 24)
        }
    }

    private func detailHero(_ list: PublishedList) -> some View {
        let membership = list.membership(savedLists: savedLists, runs: runs)
        let progress = progressSummary(for: list, run: membership.run)

        return VStack(spacing: 20) {
            ListDetailCoverCard(
                emoji: list.emoji,
                title: list.title,
                subtitle: list.theme.isEmpty ? list.summary : list.theme,
                colorHex: list.colorHex,
                state: membership.state,
                checkedCount: progress.checked,
                totalCount: progress.total
            )
            .padding(.top, 54)

            VStack(spacing: 8) {
                Text(list.title)
                    .font(.az(32, .bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity)

                Text(displayCreatorName(for: list))
                    .font(.az(18, .bold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Label(progress.total == 0 ? "0/0" : "\(progress.checked)/\(progress.total)", systemImage: "checkmark.circle.fill")
                    Text("・")
                    Label("\(list.activeSpots.count)か所", systemImage: "mappin")
                }
                .font(.az(13, .bold))
                .foregroundStyle(.secondary)
            }

            listInfoCard(list, state: membership.state, progress: progress)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
    }

    private func spotCardsSection(_ list: PublishedList) -> some View {
        let run = list.membership(savedLists: savedLists, runs: runs).run

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("スポット")
                    .font(.az(30, .bold))
                Text("このリストに入っている場所")
                    .font(.az(14, .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(list.activeSpots) { spot in
                        Button {
                            openOrAdd(list)
                        } label: {
                            PublishedSpotCard(
                                spot: spot,
                                checkIn: run?.checkIn(for: spot),
                                colorHex: list.colorHex
                            )
                        }
                        .buttonStyle(.plain)
                        .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                            content
                                .scaleEffect(phase.isIdentity ? 1 : 0.96)
                                .opacity(phase.isIdentity ? 1 : 0.82)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
            }
        }
    }

    private func listInfoCard(
        _ list: PublishedList,
        state: PublishedListUserState,
        progress: (checked: Int, total: Int)
    ) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text("List")
                            .font(.az(24, .bold))
                        Image(systemName: "info.circle")
                            .font(.az(16, .bold))
                            .foregroundStyle(.secondary)
                    }
                    Text(metadataText(for: list))
                        .font(.az(14, .bold))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Label(state.label, systemImage: state.systemImage)
                    .font(.az(12, .bold))
                    .foregroundStyle(state == .completed ? Color.green : Color(hex: list.colorHex))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(Color(hex: list.colorHex).opacity(0.12), in: Capsule())
            }

            HStack(spacing: 12) {
                Button {
                    share(list)
                } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .font(.az(16, .bold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    openOrAdd(list)
                } label: {
                    Text(primaryActionTitle(for: state))
                        .font(.az(17, .bold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .bookGlassBackground(cornerRadius: 22)
        .overlay(alignment: .bottomLeading) {
            GeometryReader { proxy in
                let ratio = progress.total == 0 ? 0 : CGFloat(progress.checked) / CGFloat(progress.total)
                Capsule()
                    .fill(Color(hex: list.colorHex).opacity(0.36))
                    .frame(width: max(42, proxy.size.width * ratio), height: 4)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .frame(height: 4)
            .padding(.horizontal, 18)
            .padding(.bottom, 8)
        }
    }

    private func descriptionPanel(_ list: PublishedList) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("このリストについて")
                .font(.az(24, .bold))
            Text(list.summary.isEmpty ? "街で見つけたい場所をまとめたリストです。気になる場所を開いて、歩きながらチェックインできます。" : list.summary)
                .font(.az(15))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if !list.theme.isEmpty {
                Text(list.theme)
                    .font(.az(13, .bold))
                    .foregroundStyle(Color(hex: list.colorHex))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(hex: list.colorHex).opacity(0.12), in: Capsule())
            }
        }
        .padding(18)
        .bookGlassBackground(cornerRadius: 20)
        .padding(.horizontal, 20)
    }

    private func reviewPanel(_ list: PublishedList) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("評価メモ")
                    .font(.az(24, .bold))
                Spacer()
                if let average = list.averageRating {
                    Label(String(format: "%.1f", average), systemImage: "star.fill")
                        .font(.az(14, .bold))
                        .foregroundStyle(.yellow)
                }
            }

            if list.averageRating == nil {
                Text("まだ評価はありません")
                    .font(.az(13))
                    .foregroundStyle(.secondary)
            }

            HStack {
                ForEach(1...5, id: \.self) { value in
                    Button {
                        reviewRating = value
                        saveReview(for: list)
                    } label: {
                        Image(systemName: value <= reviewRating ? "star.fill" : "star")
                            .foregroundStyle(value <= reviewRating ? .yellow : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            TextField("ひとこと評価", text: $reviewComment, axis: .vertical)
                .lineLimit(2...4)
                .font(.az(14))
                .padding(12)
                .background(Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .onSubmit { saveReview(for: list) }

            Button("評価を保存") {
                saveReview(for: list)
            }
            .disabled(reviewRating == 0)
        }
        .padding(18)
        .bookGlassBackground(cornerRadius: 20)
        .padding(.horizontal, 20)
    }

    private func relatedListsSection(_ list: PublishedList) -> some View {
        let lists = relatedLists(for: list)

        return Group {
            if !lists.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("似ているリスト")
                            .font(.az(26, .bold))
                        Text("近いテーマの棚")
                            .font(.az(14, .bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 20)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 18) {
                            ForEach(lists) { related in
                                let membership = related.membership(savedLists: savedLists, runs: runs)
                                let progress = progressSummary(for: related, run: membership.run)
                                Button {
                                    listDestination = ListDestination(id: related.id)
                                } label: {
                                    ListCoverCard(
                                        emoji: related.emoji,
                                        title: related.title,
                                        subtitle: related.theme.isEmpty ? related.summary : related.theme,
                                        colorHex: related.colorHex,
                                        state: membership.state,
                                        checkedCount: progress.checked,
                                        totalCount: progress.total,
                                        footer: displayCreatorName(for: related)
                                    )
                                }
                                .buttonStyle(.plain)
                                .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                    content
                                        .scaleEffect(phase.isIdentity ? 1 : 0.95)
                                        .opacity(phase.isIdentity ? 1 : 0.76)
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 4)
                    }
                }
            }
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
        runDestination = RunDestination(id: run.id)
    }

    private func userState(for list: PublishedList) -> PublishedListUserState {
        list.membership(savedLists: savedLists, runs: runs).state
    }

    private func primaryActionTitle(for state: PublishedListUserState) -> String {
        switch state {
        case .notAdded: "マイリストに追加"
        case .added: "マイリストを開く"
        case .completed: "完了リストを開く"
        }
    }

    private func displayCreatorName(for list: PublishedList) -> String {
        if !list.creatorDisplayName.isEmpty { return list.creatorDisplayName }
        return list.sourceCollectionId == nil ? "Tochikanユーザー" : "自分"
    }

    private func metadataText(for list: PublishedList) -> String {
        let date = list.publishedAt ?? list.createdAt
        let dateText = date.formatted(.dateTime.year().month(.abbreviated))
        return "Japanese • \(dateText) • \(list.activeSpots.count) Places"
    }

    private func relatedLists(for list: PublishedList) -> [PublishedList] {
        Array(
            allLists
                .filter { candidate in
                    candidate.id != list.id
                    && (candidate.theme == list.theme || candidate.isOfficial == list.isOfficial || candidate.activeSpots.count == list.activeSpots.count)
                }
                .prefix(8)
        )
    }

    private func removeFromMyLists(_ list: PublishedList) {
        PublishedListMembershipStore.remove(
            list: list,
            savedLists: savedLists,
            runs: runs,
            context: context
        )
    }

    private func share(_ list: PublishedList) {
        do {
            shareFile = ShareFile(url: try DataPortability.exportPublishedList(list))
        } catch {
            shareMessage = "リストを共有できませんでした"
        }
    }

    private func publicPublishTitle(for list: PublishedList) -> String {
        list.publicVersionNumber == 0 ? "公開する" : "再公開 v\(list.publicVersionNumber + 1)"
    }

    private func publishPublic(_ list: PublishedList) {
        guard !isPublishingPublic else { return }
        isPublishingPublic = true
        Task {
            do {
                let result = try await CloudKitPublicListPublisher.publish(list, context: context)
                shareMessage = result.message
            } catch {
                shareMessage = "公開できませんでした: \(error.localizedDescription)"
            }
            isPublishingPublic = false
        }
    }

    private func loadReviewState() {
        guard let list = lists.first,
              let review = list.activeReviews.first(where: { $0.authorId == LocalIdentity.current }) else {
            reviewRating = 0
            reviewComment = ""
            return
        }
        reviewRating = review.rating
        reviewComment = review.comment
    }

    private func saveReview(for list: PublishedList) {
        guard reviewRating > 0 else { return }
        let trimmed = reviewComment.trimmingCharacters(in: .whitespacesAndNewlines)
        if let review = list.activeReviews.first(where: { $0.authorId == LocalIdentity.current }) {
            review.rating = reviewRating
            review.comment = trimmed
            review.updatedAt = Date()
        } else {
            let review = PublishedListReview(list: list, authorId: LocalIdentity.current, rating: reviewRating, comment: trimmed)
            context.insert(review)
        }
        list.updatedAt = Date()
        try? context.save()
    }
}

struct ListRunLibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<ListRun> { $0.deletedAt == nil },
           sort: \ListRun.updatedAt, order: .reverse)
    private var runs: [ListRun]

    var body: some View {
        List {
            if !addedRuns.isEmpty {
                Section("行きたい") {
                    ForEach(addedRuns) { run in
                        runNavigationLink(run)
                            .swipeActions {
                                Button(role: .destructive) {
                                    remove(run)
                                } label: {
                                    Label("外す", systemImage: "minus.circle")
                                }
                            }
                    }
                }
            }

            if !completedRuns.isEmpty {
                Section("完了") {
                    ForEach(completedRuns) { run in
                        runNavigationLink(run)
                    }
                }
            }
        }
        .navigationTitle("マイリスト")
        .overlay {
            if runs.isEmpty {
                ContentUnavailableView("追加したリストがありません", systemImage: "checkmark.circle")
            }
        }
    }

    private var addedRuns: [ListRun] {
        runs.filter { $0.completedAt == nil }
    }

    private var completedRuns: [ListRun] {
        runs.filter { $0.completedAt != nil }
    }

    private func runNavigationLink(_ run: ListRun) -> some View {
        NavigationLink {
            PublishedListRunView(runId: run.id)
        } label: {
            ListRunRow(run: run, progressText: progressText(run))
        }
    }

    private func progressText(_ run: ListRun) -> String {
        let total = run.list?.activeSpots.count ?? 0
        let checked = run.activeCheckIns.count
        if run.completedAt != nil { return "完了 \(checked)/\(total)" }
        return "行きたい \(checked)/\(total)"
    }

    private func remove(_ run: ListRun) {
        run.deletedAt = Date()
        run.isMapVisible = false
        run.updatedAt = Date()
        try? context.save()
    }
}

private struct ListRunRow: View {
    let run: ListRun
    let progressText: String

    var body: some View {
        HStack(spacing: 12) {
            Text(run.list?.emoji ?? "🗺")
                .font(.az(24))
                .frame(width: 34, height: 34)
                .background(Color(hex: run.list?.colorHex ?? "#007AFF").opacity(0.16), in: Circle())

            VStack(alignment: .leading, spacing: 4) {
                Text(run.titleSnapshot)
                    .font(.az(15, .bold))
                HStack(spacing: 8) {
                    Text(progressText)
                }
                .font(.az(12))
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct PublishedListRunView: View {
    let runId: UUID

    @Environment(\.modelContext) private var context
    @Environment(LocationManager.self) private var locationManager

    @Query private var runs: [ListRun]
    @Query(filter: #Predicate<ListRun> { $0.deletedAt == nil },
           sort: \ListRun.mapAddedAt, order: .forward)
    private var allRuns: [ListRun]
    @Query(filter: #Predicate<SavedPublishedList> { $0.deletedAt == nil },
           sort: \SavedPublishedList.updatedAt, order: .reverse)
    private var savedLists: [SavedPublishedList]
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil },
           sort: \Pin.createdAt, order: .reverse)
    private var pins: [Pin]
    @State private var camera: MapCameraPosition = .automatic
    @State private var selectedSpotId: UUID?
    @State private var route: MKRoute?
    @State private var routeMessage: String?
    @State private var routeMode: RouteMode = .walking
    @State private var cameraTarget: CameraTarget?
    @State private var photoLibraryTarget: CameraTarget?
    @State private var showingPhotoPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var errorMessage: String?

    private struct CameraTarget: Identifiable {
        let spotId: UUID
        var id: UUID { spotId }
    }

    private enum RouteMode: String, CaseIterable, Identifiable {
        case walking
        case driving
        case transit

        var id: String { rawValue }

        var title: String {
            switch self {
            case .walking: "徒歩"
            case .driving: "車"
            case .transit: "交通"
            }
        }

        var systemImage: String {
            switch self {
            case .walking: "figure.walk"
            case .driving: "car.fill"
            case .transit: "tram.fill"
            }
        }

        var transportType: MKDirectionsTransportType {
            switch self {
            case .walking: .walking
            case .driving: .automobile
            case .transit: .transit
            }
        }

        var launchOption: String {
            switch self {
            case .walking: MKLaunchOptionsDirectionsModeWalking
            case .driving: MKLaunchOptionsDirectionsModeDriving
            case .transit: MKLaunchOptionsDirectionsModeTransit
            }
        }
    }

    init(runId: UUID) {
        self.runId = runId
        let targetId = runId
        _runs = Query(filter: #Predicate<ListRun> { $0.id == targetId && $0.deletedAt == nil })
    }

    var body: some View {
        Group {
            if let run = runs.first, let list = run.list {
                List {
                    mapSection(run: run, list: list)
                    progressSection(run: run, list: list)
                    spotsSection(run: run, list: list)
                }
                .navigationTitle(run.titleSnapshot)
                .toolbar {
                    if run.completedAt == nil {
                        ToolbarItem(placement: .topBarTrailing) {
                            runMenu(run)
                        }
                    }
                }
                .onAppear {
                    ExistingVisitStamping.backfill(run: run, list: list, pins: pins, context: context)
                    try? context.save()
                    centerCamera(on: list.activeSpots)
                }
            } else {
                ContentUnavailableView("マイリストが見つかりません", systemImage: "checkmark.circle")
            }
        }
        .fullScreenCover(item: $cameraTarget) { target in
            CameraPicker { image in
                completeCheckIn(image: image, spotId: target.spotId)
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showingPhotoPicker, selection: $selectedPhotoItem, matching: .images)
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item, let target = photoLibraryTarget else { return }
            Task { await completeCheckInFromLibrary(item: item, spotId: target.spotId) }
        }
        .alert(errorMessage ?? "", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") {}
        }
    }

    private func mapSection(run: ListRun, list: PublishedList) -> some View {
        Section {
            Map(position: $camera) {
                UserAnnotation()
                if let route {
                    MapPolyline(route.polyline)
                        .stroke(.tint, lineWidth: 5)
                }
                ForEach(list.activeSpots) { spot in
                    Annotation(spot.name, coordinate: spot.location.coordinate) {
                        Button {
                            selectSpot(spot)
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(run.isCheckedIn(spot) ? Color.green : Color.accentColor)
                                    .frame(width: selectedSpotId == spot.id ? 38 : 32,
                                           height: selectedSpotId == spot.id ? 38 : 32)
                                    .shadow(radius: 2)
                                Image(systemName: run.isCheckedIn(spot) ? "checkmark" : "mappin")
                                    .font(.az(14, .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .listRowInsets(EdgeInsets())

            if let routeMessage {
                Text(routeMessage)
                    .font(.az(12))
                    .foregroundStyle(.secondary)
            }

            Picker("移動手段", selection: $routeMode) {
                ForEach(RouteMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.systemImage).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: routeMode) { _, _ in
                guard let spot = selectedSpot(in: list) else { return }
                Task { await buildRoute(to: spot) }
            }

            if let spot = selectedSpot(in: list) {
                Button {
                    openInAppleMaps(spot)
                } label: {
                    Label("Apple Mapsで案内", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func progressSection(run: ListRun, list: PublishedList) -> some View {
        Section {
            let total = max(list.activeSpots.count, 1)
            let checked = run.checkedInSpotIds.intersection(Set(list.activeSpots.map(\.id))).count
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("\(checked)/\(list.activeSpots.count)")
                        .font(.az(22, .bold))
                    Spacer()
                    if run.completedAt != nil {
                        Label("完了", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                    } else {
                        Label("行きたい", systemImage: "mappin.and.ellipse")
                            .foregroundStyle(.tint)
                    }
                }
                ProgressView(value: Double(checked), total: Double(total))
                if let spot = nextCheckInSpot(run: run, list: list) {
                    Button {
                        beginPhotoCheckIn(for: spot)
                    } label: {
                        Label(quickCheckInTitle(for: spot), systemImage: "camera.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!CameraPicker.isAvailable)
                }
            }
        }
    }

    private func runMenu(_ run: ListRun) -> some View {
        Menu {
            if run.completedAt == nil {
                if let list = run.list {
                    Button(role: .destructive) {
                        PublishedListMembershipStore.remove(
                            list: list,
                            savedLists: savedLists,
                            runs: allRuns,
                            context: context
                        )
                    } label: {
                        Label("マイリストから外す", systemImage: "minus.circle")
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
    }

    private func spotsSection(run: ListRun, list: PublishedList) -> some View {
        Section("スタンプ") {
            ForEach(list.activeSpots) { spot in
                let checkedIn = run.isCheckedIn(spot)
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        selectSpot(spot)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: checkedIn ? "checkmark.seal.fill" : "seal")
                                .font(.az(22, .bold))
                                .foregroundStyle(checkedIn ? .green : .secondary)
                                .frame(width: 34)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(spot.name)
                                    .font(.az(15, .bold))
                                    .foregroundStyle(.primary)
                                if let checkIn = run.checkIn(for: spot) {
                                    Text(checkIn.checkedInAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.az(11))
                                        .foregroundStyle(.secondary)
                                } else if let address = spot.location.formattedAddress {
                                    Text(address)
                                        .font(.az(12))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.az(11, .bold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)

                    HStack(spacing: 8) {
                        Button {
                            beginPhotoCheckIn(for: spot)
                        } label: {
                            Label(checkedIn ? "もう一度撮る" : "撮る", systemImage: "camera.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!CameraPicker.isAvailable)

                        Button {
                            beginLibraryCheckIn(for: spot)
                        } label: {
                            Label("選ぶ", systemImage: "photo.on.rectangle")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func nextCheckInSpot(run: ListRun, list: PublishedList) -> PublishedSpot? {
        let unchecked = list.activeSpots.filter { !run.isCheckedIn($0) }
        guard !unchecked.isEmpty else { return nil }
        guard let current = locationManager.currentLocation else { return unchecked.first }

        return unchecked.min { lhs, rhs in
            current.distance(from: CLLocation(latitude: lhs.location.latitude, longitude: lhs.location.longitude)) <
                current.distance(from: CLLocation(latitude: rhs.location.latitude, longitude: rhs.location.longitude))
        }
    }

    private func quickCheckInTitle(for spot: PublishedSpot) -> String {
        guard let current = locationManager.currentLocation else {
            return "\(spot.name) を撮る"
        }

        let distance = current.distance(from: CLLocation(latitude: spot.location.latitude,
                                                        longitude: spot.location.longitude))
        if distance < 1000 {
            return "近くの未訪問を撮る ・ \(Int(distance.rounded()))m"
        }
        return "近くの未訪問を撮る ・ \(String(format: "%.1f", distance / 1000))km"
    }

    @MainActor
    private func selectSpot(_ spot: PublishedSpot) {
        selectedSpotId = spot.id
        routeMessage = "ルートを計算中"
        Task { await buildRoute(to: spot) }
    }

    @MainActor
    private func buildRoute(to spot: PublishedSpot) async {
        guard let current = locationManager.currentLocation?.coordinate else {
            route = nil
            routeMessage = "現在地が取れたらルートを表示します"
            return
        }

        let request = MKDirections.Request()
        request.source = MKMapItem(
            location: CLLocation(latitude: current.latitude, longitude: current.longitude),
            address: nil
        )
        request.destination = MKMapItem(
            location: CLLocation(latitude: spot.location.latitude, longitude: spot.location.longitude),
            address: nil
        )
        request.transportType = routeMode.transportType

        do {
            let response = try await MKDirections(request: request).calculate()
            route = response.routes.first
            if let route {
                routeMessage = "\(Int(route.distance.rounded()))m ・ 約\(Int((route.expectedTravelTime / 60).rounded()))分"
                camera = .rect(route.polyline.boundingMapRect)
            } else {
                routeMessage = "ルートが見つかりませんでした"
            }
        } catch {
            route = nil
            routeMessage = "ルートを取得できませんでした"
        }
    }

    private func selectedSpot(in list: PublishedList) -> PublishedSpot? {
        guard let selectedSpotId else { return nil }
        return list.activeSpots.first { $0.id == selectedSpotId }
    }

    private func openInAppleMaps(_ spot: PublishedSpot) {
        let placemark = MKPlacemark(coordinate: spot.location.coordinate)
        let item = MKMapItem(placemark: placemark)
        item.name = spot.name
        item.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: routeMode.launchOption
        ])
    }

    @MainActor
    private func beginPhotoCheckIn(for spot: PublishedSpot) {
        guard CameraPicker.isAvailable else {
            errorMessage = "この端末ではカメラを使えません"
            return
        }
        cameraTarget = CameraTarget(spotId: spot.id)
    }

    @MainActor
    private func beginLibraryCheckIn(for spot: PublishedSpot) {
        photoLibraryTarget = CameraTarget(spotId: spot.id)
        selectedPhotoItem = nil
        showingPhotoPicker = true
    }

    @MainActor
    private func completeCheckInFromLibrary(item: PhotosPickerItem, spotId: UUID) async {
        defer {
            selectedPhotoItem = nil
            photoLibraryTarget = nil
        }

        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else {
            errorMessage = "写真を読み込めませんでした"
            return
        }
        let (coordinate, date) = ImageMetadata.read(from: data)
        let normalizedImage = ImageProcessing.croppedToAspectFill(image, aspectRatio: VisitPhotoLayout.photoAspectRatio)
        completeCheckIn(image: normalizedImage,
                        sourceData: data,
                        exifCoordinate: coordinate,
                        exifDate: date,
                        spotId: spotId)
    }

    @MainActor
    private func completeCheckIn(image: UIImage,
                                 sourceData: Data? = nil,
                                 exifCoordinate: CLLocationCoordinate2D? = nil,
                                 exifDate: Date? = nil,
                                 spotId: UUID) {
        guard let run = runs.first,
              let list = run.list,
              let spot = list.activeSpots.first(where: { $0.id == spotId }) else {
            errorMessage = "チェックインを保存できませんでした"
            return
        }

        let coordinate = locationManager.currentLocation?.coordinate ?? spot.location.coordinate
        let normalizedImage = ImageProcessing.croppedToAspectFill(image, aspectRatio: VisitPhotoLayout.photoAspectRatio)
        guard let (data, size) = ImageMetadata.jpeg(
            fromImage: normalizedImage,
            preservingMetadataFrom: sourceData,
            coordinate: exifCoordinate ?? coordinate,
            date: exifDate ?? Date(),
            quality: 0.9
        ),
              let fileName = try? MediaStore.save(data, ext: "jpg") else {
            errorMessage = "チェックインを保存できませんでした"
            return
        }

        var location = PlaceLocation(coordinate: coordinate)
        location.name = spot.name
        location.formattedAddress = spot.location.formattedAddress
        location.adminArea = spot.location.adminArea
        location.locality = spot.location.locality
        location.subLocality = spot.location.subLocality
        location.geocodeStatus = spot.location.geocodeStatus

        let pin = Pin(location: location, authorId: LocalIdentity.current, comment: "")
        pin.kind = PinKind.visited
        pin.category = spot.category
        pin.visibility = Visibility.private

        let photo = Photo(fileName: fileName, width: Int(size.width), height: Int(size.height), order: 0)
        photo.pin = pin
        pin.photos = [photo]
        pin.coverPhotoId = photo.id

        context.insert(pin)
        context.insert(photo)

        applyCheckIn(pin: pin, selectedSpot: spot, fallbackRun: run)
        try? context.save()
    }

    @MainActor
    private func applyCheckIn(pin: Pin, selectedSpot: PublishedSpot, fallbackRun: ListRun) {
        let candidateRuns = allRuns.filter { run in
            run.id == fallbackRun.id || run.isActiveExecution
        }
        let targetRuns = candidateRuns.isEmpty ? [fallbackRun] : candidateRuns

        for targetRun in targetRuns {
            guard let targetList = targetRun.list else { continue }
            let matchedSpots = targetList.activeSpots.filter { PublishedSpotIdentity.matches($0, selectedSpot) }
            guard !matchedSpots.isEmpty else { continue }

            var checkedSpotIds = targetRun.checkedInSpotIds
            for matchedSpot in matchedSpots {
                if let existing = targetRun.checkIn(for: matchedSpot) {
                    existing.localPinId = pin.id
                    existing.pin = pin
                    existing.checkedInAt = Date()
                    existing.updatedAt = Date()
                } else {
                    let checkIn = SpotCheckIn(run: targetRun, spot: matchedSpot, pin: pin, authorId: LocalIdentity.current)
                    context.insert(checkIn)
                }
                checkedSpotIds.insert(matchedSpot.id)
            }

            if Set(targetList.activeSpots.map(\.id)).isSubset(of: checkedSpotIds) {
                targetRun.completedAt = Date()
            }
            targetRun.updatedAt = Date()
            targetList.updatedAt = Date()
        }
    }

    @MainActor
    private func centerCamera(on spots: [PublishedSpot]) {
        guard let first = spots.first else { return }
        var minLat = first.location.latitude
        var maxLat = first.location.latitude
        var minLon = first.location.longitude
        var maxLon = first.location.longitude
        for spot in spots {
            minLat = min(minLat, spot.location.latitude)
            maxLat = max(maxLat, spot.location.latitude)
            minLon = min(minLon, spot.location.longitude)
            maxLon = max(maxLon, spot.location.longitude)
        }
        camera = .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2,
                                           longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(latitudeDelta: max((maxLat - minLat) * 1.5, 0.01),
                                   longitudeDelta: max((maxLon - minLon) * 1.5, 0.01))
        ))
    }
}

struct AccountView: View {
    @Environment(\.modelContext) private var context

    @Query(filter: #Predicate<Place> { $0.deletedAt == nil })
    private var places: [Place]
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil })
    private var pins: [Pin]
    @Query(filter: #Predicate<UserCollection> { $0.deletedAt == nil })
    private var collections: [UserCollection]
    @Query(filter: #Predicate<PublishedList> { $0.deletedAt == nil })
    private var publishedLists: [PublishedList]

    @AppStorage("tochikan.iCloudBackupEnabled") private var iCloudBackupEnabled = false
    @AppStorage("tochikan.iCloudSyncEnabled") private var legacyICloudSyncEnabled = false
    @State private var mediaSummary = MediaStore.Summary()
    @State private var iCloudAccountAvailability: CloudKitAccountAvailability = .couldNotDetermine
    @State private var didLoadICloudAccount = false
    @State private var isWorking = false
    @State private var message: String?

    var body: some View {
        Form {
            Section("iCloudバックアップ") {
                Toggle("iCloudにバックアップ", isOn: iCloudBackupBinding)
                    .disabled(!iCloudAvailable || isWorking)
                LabeledContent("状態", value: iCloudStatusTitle)
                Text(iCloudStatusMessage)
                    .font(.az(12))
                    .foregroundStyle(.secondary)
                LabeledContent("バックアップ対象", value: formattedMegabytes(localBackupBytes))
                Button {
                    saveICloudBackup()
                } label: {
                    Label("今すぐ保存", systemImage: "icloud.and.arrow.up")
                }
                .disabled(!iCloudAvailable || isWorking)
            }

            Section("公開リスト") {
                LabeledContent("合計", value: formattedMegabytes(publicListBytes))
                if publicVersionedLists.isEmpty {
                    Text("なし")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(publicVersionedLists, id: \.id) { list in
                        LabeledContent(list.title, value: "v\(list.publicVersionNumber) / \(formattedMegabytes(estimatedPublicListBytes(list)))")
                            .lineLimit(1)
                    }
                }
            }
        }
        .navigationTitle("データ管理")
        .task {
            migrateLegacyICloudBackupSetting()
            refreshSummaries()
            await refreshICloudAccountAvailability()
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") {}
        }
    }

    private var iCloudAvailable: Bool {
        didLoadICloudAccount && iCloudAccountAvailability.isAvailable
    }

    private var iCloudBackupBinding: Binding<Bool> {
        Binding(
            get: { iCloudAvailable && iCloudBackupEnabled },
            set: { newValue in
                guard iCloudAvailable else {
                    iCloudBackupEnabled = false
                    return
                }
                iCloudBackupEnabled = newValue
                if newValue {
                    saveICloudBackup()
                }
            }
        )
    }

    private var localBackupBytes: Int64 {
        let modelBytes = Int64(max(1, pins.count + places.count + collections.count + publishedLists.count) * 1024)
        return mediaSummary.totalBytes + modelBytes
    }

    private var publicVersionedLists: [PublishedList] {
        publishedLists
            .filter { $0.publicVersionNumber > 0 }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    private var publicListBytes: Int64 {
        publicVersionedLists.reduce(0) { $0 + estimatedPublicListBytes($1) }
    }

    private func refreshSummaries() {
        mediaSummary = MediaStore.summary()
    }

    private func migrateLegacyICloudBackupSetting() {
        guard legacyICloudSyncEnabled else { return }
        if !iCloudBackupEnabled {
            iCloudBackupEnabled = true
        }
        legacyICloudSyncEnabled = false
    }

    private func refreshICloudAccountAvailability() async {
        iCloudAccountAvailability = await CloudKitBackupService.accountAvailability()
        didLoadICloudAccount = true
        if !iCloudAccountAvailability.isAvailable {
            iCloudBackupEnabled = false
        }
    }

    private func saveICloudBackup() {
        isWorking = true
        Task {
            do {
                _ = try await CloudKitBackupService.saveBackup(context: context)
                refreshSummaries()
            } catch {
                iCloudBackupEnabled = false
                message = error.localizedDescription
            }
            isWorking = false
        }
    }

    private var iCloudStatusTitle: String {
        guard didLoadICloudAccount else { return "確認中" }
        switch iCloudAccountAvailability {
        case .available:
            return "利用できます"
        case .noAccount:
            return "未サインイン"
        case .restricted:
            return "制限中"
        case .temporarilyUnavailable:
            return "一時的に利用できません"
        case .couldNotDetermine:
            return "確認できません"
        }
    }

    private var iCloudStatusMessage: String {
        guard didLoadICloudAccount else {
            return "このiPhoneのiCloud状態を確認しています。"
        }
        switch iCloudAccountAvailability {
        case .available:
            return "アプリ内ログインは不要です。このiPhoneでサインイン中のiCloudに保存します。"
        case .noAccount:
            return "設定アプリでApple Accountにサインインすると使えます。"
        case .restricted:
            return "スクリーンタイムや管理プロファイルによりiCloudが制限されています。"
        case .temporarilyUnavailable:
            return "iCloudが一時的に利用できません。少し時間を置いてからもう一度試してください。"
        case .couldNotDetermine:
            return "通信状態やiCloud設定を確認してから、もう一度開いてください。"
        }
    }

    private func estimatedPublicListBytes(_ list: PublishedList) -> Int64 {
        var bytes = list.title.utf8.count
        bytes += list.summary.utf8.count
        bytes += list.theme.utf8.count
        bytes += list.emoji.utf8.count
        bytes += list.colorHex.utf8.count
        bytes += list.creatorDisplayName.utf8.count
        bytes += list.creatorHandle.utf8.count
        for spot in list.activeSpots {
            bytes += spot.name.utf8.count
            bytes += spot.publicNote.utf8.count
            bytes += (spot.category?.rawValue.utf8.count ?? 0)
            bytes += (spot.mapItemIdentifier?.utf8.count ?? 0)
            bytes += (spot.pointOfInterestCategory?.utf8.count ?? 0)
            bytes += 96
        }
        return Int64(max(bytes, 1))
    }

    private func formattedMegabytes(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0 MB" }
        let megabytes = Double(bytes) / 1_048_576
        if megabytes < 0.01 {
            return "0.01 MB"
        }
        return String(format: "%.2f MB", megabytes)
    }
}
