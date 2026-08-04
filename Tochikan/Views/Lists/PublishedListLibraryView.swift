import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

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
                    Circle()
                        .fill(Color.accentColor.opacity(0.16))
                        .frame(width: 10, height: 10)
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
        CloudKitSyncService.scheduleAfterLocalSave(context: context)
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
            CloudKitSyncService.scheduleAfterLocalSave(context: context)
            importMessage = summary.message
        } catch {
            importMessage = "リストを読み込めませんでした"
        }
    }
}
