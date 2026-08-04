import Foundation
import SwiftData
import SwiftUI

struct PublishedListDetailView: View {
    let listId: UUID

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(RouterPath.self) private var routerPath: RouterPath?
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

    @State private var reviewRating = 0
    @State private var reviewComment = ""
    @State private var shareFile: ShareFile?
    @State private var shareMessage: String?
    @State private var isPublishingPublic = false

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
                                    routerPath?.navigate(to: .publishedListDetail(related.id))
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
        routerPath?.navigate(to: .listRun(run.id))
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
        CloudKitSyncService.scheduleAfterLocalSave(context: context)
    }
}
