import SwiftData
import SwiftUI

struct ListBooksHomeView: View {
    @Environment(\.modelContext) private var context

    @Query(filter: #Predicate<UserCollection> { $0.deletedAt == nil },
           sort: \UserCollection.updatedAt, order: .reverse)
    private var collections: [UserCollection]
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil },
           sort: \Pin.createdAt, order: .reverse)
    private var pins: [Pin]
    @Query(filter: #Predicate<PublishedList> { $0.deletedAt == nil },
           sort: \PublishedList.updatedAt, order: .reverse)
    private var publishedLists: [PublishedList]
    @Query(filter: #Predicate<SavedPublishedList> { $0.deletedAt == nil },
           sort: \SavedPublishedList.updatedAt, order: .reverse)
    private var savedLists: [SavedPublishedList]
    @Query(filter: #Predicate<ListRun> { $0.deletedAt == nil },
           sort: \ListRun.updatedAt, order: .reverse)
    private var runs: [ListRun]

    @State private var config = ListBooksHeroConfig()
    @State private var presentedSheet: ListBooksSheet?
    @State private var creationMessage: String?

    var body: some View {
        ZStack {
            Color(.systemBackground)
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 34) {
                    header

                    if userListItems.isEmpty && libraryItems.isEmpty && exploreItems.isEmpty {
                        emptyState
                    } else {
                        if !userListItems.isEmpty {
                            shelf(
                                title: "自分のリスト",
                                subtitle: "テーマごとに育てている場所",
                                items: userListItems
                            )
                        }

                        if !libraryItems.isEmpty {
                            shelf(
                                title: "Library",
                                subtitle: "publish / download したスナップショット",
                                items: libraryItems
                            )
                        }

                        if !exploreItems.isEmpty {
                            shelf(
                                title: "Explore",
                                subtitle: "あとで公開リストとして扱う場所",
                                items: exploreItems
                            )
                        }
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 110)
            }
            .scrollIndicators(.hidden)
            .allowsHitTesting(config.selectedItem == nil)

            if config.selectedItem != nil {
                ListBooksDetailOverlay(
                    config: $config
                )
            }
        }
        .coordinateSpace(name: ListBooksHeroMetrics.coordinateSpaceName)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            ensureCommunityTemplatesMaterialized()
            migrateDownloadedListsToUserLists()
        }
        .sheet(item: $presentedSheet) { sheet in
            switch sheet {
            case .createUserList:
                ListBooksCreateUserListSheet { collection in
                    creationMessage = "\(collection.name) を作成しました"
                }
            }
        }
        .alert(creationMessage ?? "", isPresented: Binding(get: { creationMessage != nil }, set: { if !$0 { creationMessage = nil } })) {
            Button("OK") {}
        }
    }

    private var header: some View {
        TochikanPageHeader(title: "リスト", subtitle: "自分のテーマと公開スナップショット") {
            TochikanPageHeaderActionGroup {
                Image(systemName: "magnifyingglass")
                    .font(.az(TochikanDesign.FontSize.headerIcon, .semibold))
                    .accessibilityLabel("探す")

                Button {
                    presentedSheet = .createUserList
                } label: {
                    Image(systemName: "plus")
                        .font(.az(TochikanDesign.FontSize.actionIcon, .semibold))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("リストを作成")
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.grid.2x2")
                .font(.az(TochikanDesign.FontSize.sectionTitle, .semibold))
                .foregroundStyle(.secondary)

            Text("まだリストがありません")
                .font(.az(TochikanDesign.FontSize.cardTitle, .bold))

            Button {
                presentedSheet = .createUserList
            } label: {
                Text("最初のリストを作る")
                    .font(.az(TochikanDesign.FontSize.body, .bold))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 90)
    }

    private func shelf(title: String, subtitle: String, items: [ListBooksItem]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.az(TochikanDesign.FontSize.sectionTitle, .bold))
                    .foregroundStyle(.primary)

                Text(subtitle)
                    .font(.az(TochikanDesign.FontSize.pageSubtitle, .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 18) {
                    ForEach(items) { item in
                        ListBooksShelfCard(
                            item: item,
                            allItems: items,
                            config: $config
                        )
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 6)
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    private var userListItems: [ListBooksItem] {
        collections.map(userListItem)
    }

    private var libraryItems: [ListBooksItem] {
        publishedLists
            .filter { list in
                let membership = list.membership(savedLists: savedLists, runs: runs)
                return membership.state != .notAdded || list.sourceCollectionId != nil
            }
            .map { publishedItem($0, shelfKind: .library) }
    }

    private var exploreItems: [ListBooksItem] {
        publishedLists
            .filter { $0.membership(savedLists: savedLists, runs: runs).state == .notAdded && $0.sourceCollectionId == nil }
            .map { publishedItem($0, shelfKind: .explore) }
    }

    private func userListItem(_ collection: UserCollection) -> ListBooksItem {
        let places = activePlaces(in: collection)
        let spotItems = places.map { place in
            let visitPin = latestVisitPin(for: place.id)
            return ListBooksSpotItem(
                id: place.id.uuidString,
                name: place.name.isEmpty ? "名称未設定" : place.name,
                note: place.location.formattedAddress ?? place.category?.label ?? "",
                isDone: visitPin != nil,
                photoFileName: photoFileName(from: visitPin)
            )
        }
        let completed = spotItems.filter(\.isDone).count
        let updated = collection.updatedAt.formatted(.dateTime.year().month(.abbreviated))

        return ListBooksItem(
            id: "user-\(collection.id.uuidString)",
            title: collection.name,
            author: LocalUserDisplayName.current,
            category: "UserList",
            subtitle: collection.summary ?? "自分でまとめた場所",
            metadata: "Private • \(updated) • \(places.count) Places",
            progressText: places.isEmpty ? "0%" : "\(Int((Double(completed) / Double(places.count)) * 100))%",
            primaryText: "\(completed)/\(places.count)",
            colorHex: collection.colorHex,
            emoji: collection.systemIconName,
            coverPhotoFileName: firstPhotoFileName(in: places),
            kind: .userList,
            spots: spotItems
        )
    }

    private func publishedItem(_ list: PublishedList, shelfKind: ListBooksKind) -> ListBooksItem {
        let membership = list.membership(savedLists: savedLists, runs: runs)
        let run = membership.run
        let activeSpots = list.activeSpots
        let checkedIds = run?.checkedInSpotIds ?? []
        let spotItems = activeSpots.map { spot in
            let checkIn = run?.checkIn(for: spot)
            return ListBooksSpotItem(
                id: spot.id.uuidString,
                name: spot.name,
                note: spot.publicNote.isEmpty ? (spot.location.formattedAddress ?? "") : spot.publicNote,
                isDone: checkedIds.contains(spot.id),
                photoFileName: photoFileName(from: checkIn?.pin)
            )
        }
        let checked = spotItems.filter(\.isDone).count
        let date = (list.publishedAt ?? list.createdAt).formatted(.dateTime.year().month(.abbreviated))
        let creator = displayCreatorName(for: list)

        return ListBooksItem(
            id: "published-\(list.id.uuidString)",
            title: list.title,
            author: creator,
            category: shelfKind == .library ? "Snapshot" : "Explore",
            subtitle: list.theme.isEmpty ? list.summary : list.theme,
            metadata: "Japanese • \(date) • \(activeSpots.count) Places",
            progressText: activeSpots.isEmpty ? "0%" : "\(Int((Double(checked) / Double(activeSpots.count)) * 100))%",
            primaryText: "\(checked)/\(activeSpots.count)",
            colorHex: list.colorHex,
            emoji: list.emoji,
            coverPhotoFileName: spotItems.first(where: { $0.photoFileName != nil })?.photoFileName,
            kind: shelfKind,
            spots: spotItems
        )
    }

    private func ensureCommunityTemplatesMaterialized() {
        for template in CommunityListTemplate.samples where existingList(for: template) == nil {
            materialize(template)
        }
    }

    private func migrateDownloadedListsToUserLists() {
        let existingDownloadIds = Set(
            collections.compactMap { collection -> UUID? in
                guard let magazineId = collection.magazineId,
                      magazineId.hasPrefix(Self.downloadedListPrefix) else { return nil }
                return UUID(uuidString: String(magazineId.dropFirst(Self.downloadedListPrefix.count)))
            }
        )

        var changed = false
        let now = Date()
        for saved in savedLists where saved.deletedAt == nil {
            guard let listId = saved.listId,
                  !existingDownloadIds.contains(listId),
                  let list = publishedLists.first(where: { $0.id == listId }) else { continue }
            createUserList(from: list, trackingId: listId)
            saved.deletedAt = now
            saved.updatedAt = now
            changed = true
        }

        if changed {
            try? context.save()
        }
    }

    private func createUserList(from list: PublishedList, trackingId: UUID) {
        let collection = UserCollection(name: list.title, authorId: LocalIdentity.current)
        collection.summary = list.theme.isEmpty ? list.summary : list.theme
        collection.systemIconName = list.emoji
        collection.colorHex = list.colorHex
        collection.magazineId = Self.downloadedListPrefix + trackingId.uuidString
        collection.updatedAt = Date()
        collection.places = list.activeSpots.map { spot in
            let place = Place(name: spot.name, location: spot.location, authorId: LocalIdentity.current)
            place.category = spot.category
            place.mapItemIdentifier = spot.mapItemIdentifier
            place.pointOfInterestCategory = spot.pointOfInterestCategory
            place.source = PlaceSource.manual.rawValue
            context.insert(place)
            return place
        }
        context.insert(collection)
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

    private func displayCreatorName(for list: PublishedList) -> String {
        if !list.creatorDisplayName.isEmpty { return list.creatorDisplayName }
        return list.sourceCollectionId == nil ? "maplist" : "自分"
    }

    private static let downloadedListPrefix = "downloaded-list-"

    private func activePlaces(in collection: UserCollection) -> [Place] {
        (collection.places ?? []).filter { $0.deletedAt == nil }
    }

    private func latestVisitPin(for placeId: UUID) -> Pin? {
        pins.first { $0.assignedPlaceId == placeId && $0.isVisitEvidence }
    }

    private func firstPhotoFileName(in places: [Place]) -> String? {
        let placeIds = Set(places.map(\.id))
        return pins
            .filter { pin in
                guard let assignedPlaceId = pin.assignedPlaceId else { return false }
                return placeIds.contains(assignedPlaceId)
            }
            .compactMap(photoFileName(from:))
            .first
    }

    private func photoFileName(from pin: Pin?) -> String? {
        guard let pin else { return nil }
        let photos = (pin.photos ?? []).sorted { $0.order < $1.order }
        if let coverPhotoId = pin.coverPhotoId,
           let cover = photos.first(where: { $0.id == coverPhotoId }) {
            return cover.fileName
        }
        return photos.first?.fileName
    }
}

private struct ListBooksShelfCard: View {
    let item: ListBooksItem
    let allItems: [ListBooksItem]
    @Binding var config: ListBooksHeroConfig

    @State private var coverSize: CGSize = .zero
    @State private var frameRect: CGRect = .zero

    var body: some View {
        Button {
            open()
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                shelfCover
                    .onGeometryChange(for: CGRect.self) {
                        $0.frame(in: .named(ListBooksHeroMetrics.coordinateSpaceName))
                    } action: { newValue in
                        frameRect = newValue
                        coverSize = newValue.size
                        config.sourceFramesByID[item.id] = newValue
                        config.sourceCoverSizesByID[item.id] = newValue.size
                        if config.selectedItem?.id == item.id {
                            config.sourceFrame = newValue
                            config.sourceCoverSize = newValue.size
                        }
                    }
            }
        }
        .buttonStyle(ListBooksShelfPressStyle())
        .contentShape(.rect)
        .onChange(of: config.scrollPosition.viewID(type: String.self)) { _, newValue in
            guard newValue == item.id else { return }
            config.selectedItem = item
            config.sourceFrame = frameRect
            config.sourceCoverSize = coverSize
        }
    }

    @ViewBuilder
    private var shelfCover: some View {
        ListBooksCoverSurface(item: item, size: ListBooksHeroMetrics.shelfCoverSize)
            .opacity(isInOpeningShelf ? 0 : 1)
            .animation(.none, value: config.showDetailView)
            .tochikanScrollLift(axis: .horizontal)
    }

    private var isInOpeningShelf: Bool {
        guard config.selectedItem != nil else { return false }
        return config.detailItems.contains { $0.id == item.id }
    }

    private func open() {
        guard config.selectedItem == nil else { return }
        TochikanHaptics.selection()

        config.scrollPosition = .init(idType: String.self)
        config.sourceFrame = frameRect
        config.sourceCoverSize = coverSize
        config.sourceFramesByID[item.id] = frameRect
        config.sourceCoverSizesByID[item.id] = coverSize
        config.detailItems = allItems
        config.selectedItem = item
        config.activeID = item.id
        config.openProgress = 0
        config.showDetailView = false
        config.scrollPosition.scrollTo(id: item.id)

        withAnimation(TochikanDesign.Motion.cardOpen) {
            config.openProgress = 1
            config.showDetailView = true
        }
    }
}

private struct ListBooksShelfPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(
                configuration.isPressed
                ? .easeOut(duration: 0.06)
                : .spring(response: 0.15, dampingFraction: 0.58, blendDuration: 0.02),
                value: configuration.isPressed
            )
    }
}

private struct ListBooksDetailOverlay: View {
    @Environment(RouterPath.self) private var routerPath: RouterPath?
    @Binding var config: ListBooksHeroConfig
    @State private var isAnyCardScrolled = false
    @State private var activePullDistance: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            let parentPadding: CGFloat = 15
            let overlayItems = config.detailItems.isEmpty ? config.selectedItem.map { [$0] } ?? [] : config.detailItems
            let progress = config.openProgress
            let activeIndex = overlayItems.firstIndex { $0.id == (config.activeID ?? config.selectedItem?.id) } ?? 0
            let pullProgress = min(activePullDistance / 280, 1)
            let dimOpacity = progress * max(0.04, 0.52 - (pullProgress * 0.52))

            Rectangle()
                .fill(.gray.opacity(dimOpacity))
                .ignoresSafeArea()

            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(Array(overlayItems.enumerated()), id: \.element.id) { index, item in
                        ListBooksDetailCard(
                            item: item,
                            parentHorizontalPadding: parentPadding,
                            size: geometry.size,
                            sourceFrame: config.sourceFramesByID[item.id] ?? (item.id == config.selectedItem?.id ? config.sourceFrame : .zero),
                            sourceCoverSize: config.sourceCoverSizesByID[item.id] ?? config.sourceCoverSize,
                            relativePageIndex: index - activeIndex,
                            config: $config,
                            isScrolled: { scrolled in
                                guard config.activeID == item.id || config.selectedItem?.id == item.id else { return }
                                if isAnyCardScrolled != scrolled {
                                    isAnyCardScrolled = scrolled
                                }
                            },
                            pullChanged: { pullDistance in
                                guard config.activeID == item.id || config.selectedItem?.id == item.id else { return }
                                activePullDistance = pullDistance
                            },
                            onClose: { isPullClose in
                                close(keepsPullDistanceDuringAnimation: isPullClose)
                            },
                            onOpenFullPage: {
                                openFullPage(item)
                            }
                        )
                        .frame(width: geometry.size.width - (parentPadding * 2))
                        .id(item.id)
                        .zIndex(config.activeID == item.id ? 1000 : 0)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollClipDisabled(progress >= 0.92)
            .safeAreaPadding(.horizontal, parentPadding)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
            .scrollPosition($config.scrollPosition)
            .scrollDisabled(progress < 0.98 || isAnyCardScrolled)
            .scrollIndicators(.hidden)
        }
        .onChange(of: config.scrollPosition.viewID(type: String.self)) { _, newValue in
            isAnyCardScrolled = false
            activePullDistance = 0
            config.activeID = newValue
            if let newValue, let item = config.detailItems.first(where: { $0.id == newValue }) {
                config.selectedItem = item
            }
        }
        .onChange(of: config.showDetailView) { _, newValue in
            if newValue {
                isAnyCardScrolled = false
                activePullDistance = 0
            }
        }
        .task {
            await Task.yield()
            guard let id = config.selectedItem?.id else { return }
            config.activeID = id
            config.scrollPosition.scrollTo(id: id)
        }
    }

    private func close(keepsPullDistanceDuringAnimation: Bool = false) {
        isAnyCardScrolled = false
        if !keepsPullDistanceDuringAnimation {
            activePullDistance = 0
        }
        TochikanHaptics.light()
        withAnimation(TochikanDesign.Motion.cardOpen, completionCriteria: .removed) {
            config.openProgress = 0
            config.showDetailView = false
        } completion: {
            activePullDistance = 0
            config.reset()
        }
    }

    private func openFullPage(_ item: ListBooksItem) {
        guard let route = route(for: item) else { return }
        isAnyCardScrolled = false
        activePullDistance = 0

        TochikanHaptics.selection()
        withAnimation(.spring(duration: 0.24, bounce: 0.12)) {
            config.openProgress = 0
            config.showDetailView = false
        }

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 240_000_000)
            config.reset()
            routerPath?.navigate(to: route)
        }
    }

    private func route(for item: ListBooksItem) -> Route? {
        switch item.kind {
        case .userList:
            return uuid(from: item.id, prefix: "user-").map(Route.collectionDetail)
        case .library, .explore:
            return uuid(from: item.id, prefix: "published-").map(Route.publishedListDetail)
        }
    }

    private func uuid(from value: String, prefix: String) -> UUID? {
        guard value.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(value.dropFirst(prefix.count)))
    }
}

private struct ListBooksDetailCard: View {
    let item: ListBooksItem
    let parentHorizontalPadding: CGFloat
    let size: CGSize
    let sourceFrame: CGRect
    let sourceCoverSize: CGSize
    let relativePageIndex: Int
    @Binding var config: ListBooksHeroConfig
    let isScrolled: (Bool) -> Void
    let pullChanged: (CGFloat) -> Void
    let onClose: (_ isPullClose: Bool) -> Void
    let onOpenFullPage: () -> Void

    @State private var scrollProperties: ScrollGeometry = .init(
        contentOffset: .zero,
        contentSize: .zero,
        contentInsets: .init(),
        containerSize: .zero
    )
    @State private var scrollPosition = ScrollPosition()
    @State private var isPageScrolled = false
    @State private var isClosingFromPull = false
    @State private var closingPullOffset: CGFloat = 0
    @State private var currentPullDistance: CGFloat = 0

    var body: some View {
        let progress = config.openProgress
        let motionProgress = ListBooksHeroMetrics.travelProgress(progress)
        let revealProgress = ListBooksHeroMetrics.cardRevealProgress(progress)
        let transform = cardTransform(progress: motionProgress)
        let cardPullOffset = isClosingFromPull ? closingPullOffset * progress : 0

        Group {
            if isClosingFromPull {
                cardContent(revealProgress: revealProgress)
            } else {
                ScrollView(.vertical) {
                    cardContent(revealProgress: revealProgress)
                }
                .scrollPosition($scrollPosition)
                .scrollClipDisabled()
                .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }) { _, newValue in
                    scrollProperties = newValue
                    let offsetY = newValue.listBooksOffsetY
                    let rawPullDistance = max(-offsetY, 0)

                    let pageScrolled = offsetY > ListBooksHeroMetrics.horizontalPagingLockOffset
                    if isPageScrolled != pageScrolled {
                        isPageScrolled = pageScrolled
                    }
                    isScrolled(pageScrolled)

                    currentPullDistance = rawPullDistance
                    pullChanged(rawPullDistance)
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(ListBooksDetailScrollEnd())
                .onScrollPhaseChange { oldPhase, newPhase, context in
                    if oldPhase.isListBooksUserInteraction && !newPhase.isListBooksUserInteraction {
                        let releasePullDistance = max(-context.geometry.listBooksOffsetY, 0)
                        settlePullDistance(releasePullDistance)
                    } else if oldPhase != .idle && newPhase == .idle {
                        resetPullTracking()
                    }
                }
            }
        }
        .scaleEffect(x: transform.scaleX, y: transform.scaleY, anchor: .topLeading)
        .offset(x: transform.offset.width, y: transform.offset.height + cardPullOffset)
        .opacity(transform.hasSourceFrame || progress > 0.55 ? 1 : 0)
        .onChange(of: config.showDetailView) { _, newValue in
            if newValue {
                isClosingFromPull = false
                closingPullOffset = 0
                currentPullDistance = 0
                isPageScrolled = false
                isScrolled(false)
            } else {
                pullChanged(0)
            }
        }
    }

    private func cardContent(revealProgress: CGFloat) -> some View {
        ZStack(alignment: .top) {
            cardScene(revealProgress: revealProgress)
                .frame(width: cardSurfaceWidth, alignment: .top)
        }
        .frame(width: baseCardWidth, alignment: .center)
    }

    private func cardScene(revealProgress: CGFloat) -> some View {
        ZStack(alignment: .top) {
            cardShell
                .opacity(ListBooksHeroMetrics.cardShellOpacity(config.openProgress))
                .mask(alignment: .topLeading) {
                    cardRevealMask(revealProgress)
                }

            coverLayer
                .zIndex(10)
        }
    }

    private func shouldCloseByPull(rawPullDistance: CGFloat) -> Bool {
        guard !isClosingFromPull else { return false }
        guard config.showDetailView else { return false }
        guard config.activeID == item.id || config.selectedItem?.id == item.id else { return false }
        return rawPullDistance > 120
    }

    private func closeFromPull(rawPullDistance: CGFloat) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isClosingFromPull = true
            closingPullOffset = rawPullDistance
            currentPullDistance = 0
            pullChanged(rawPullDistance)
        }

        Task { @MainActor in
            await Task.yield()
            onClose(true)
        }
    }

    private func settlePullDistance(_ releasePullDistance: CGFloat) {
        guard !isClosingFromPull else { return }
        guard config.showDetailView else { return }
        guard config.activeID == item.id || config.selectedItem?.id == item.id else { return }

        let pullDistance = max(currentPullDistance, releasePullDistance)
        currentPullDistance = 0

        if shouldCloseByPull(rawPullDistance: pullDistance) {
            closeFromPull(rawPullDistance: pullDistance)
        } else {
            pullChanged(0)
        }
    }

    private func resetPullTracking() {
        guard !isClosingFromPull else { return }
        currentPullDistance = 0
        pullChanged(0)
    }

    private var baseCardWidth: CGFloat {
        size.width - (parentHorizontalPadding * 2)
    }

    private var cardSurfaceWidth: CGFloat {
        ListBooksHeroMetrics.lerp(baseCardWidth, size.width, scrollProperties.listBooksWidthExpansionProgress)
    }

    private func cardTransform(progress: CGFloat) -> (scaleX: CGFloat, scaleY: CGFloat, offset: CGSize, hasSourceFrame: Bool) {
        let coverSize = ListBooksHeroMetrics.detailCoverSize(for: size)
        let cardWidth = size.width - (parentHorizontalPadding * 2)
        let pageStride = cardWidth + 4
        let cardViewportOriginX = parentHorizontalPadding + (CGFloat(relativePageIndex) * pageStride)
        let coverCenterInCard = CGPoint(
            x: cardWidth / 2,
            y: ListBooksHeroMetrics.detailCoverCenterY(for: size)
        )
        let hasSourceFrame = !sourceFrame.isEmpty
        let fallbackFrame = CGRect(
            x: cardViewportOriginX + coverCenterInCard.x - (coverSize.width / 2),
            y: coverCenterInCard.y - (coverSize.height / 2),
            width: coverSize.width,
            height: coverSize.height
        )
        let sourceFrame = hasSourceFrame ? sourceFrame : fallbackFrame
        let sourceCoverSize = hasSourceFrame ? sourceCoverSize : coverSize
        let sourceCenter = CGPoint(
            x: sourceFrame.midX,
            y: sourceFrame.midY
        )
        let sourceScaleX = sourceCoverSize.width / max(coverSize.width, 1)
        let sourceScaleY = sourceCoverSize.height / max(coverSize.height, 1)
        let scaleX = ListBooksHeroMetrics.lerp(sourceScaleX, 1, progress)
        let scaleY = ListBooksHeroMetrics.lerp(sourceScaleY, 1, progress)
        let startOffset = CGSize(
            width: sourceCenter.x - cardViewportOriginX - (coverCenterInCard.x * sourceScaleX),
            height: sourceCenter.y - (coverCenterInCard.y * sourceScaleY)
        )
        let offset = CGSize(
            width: startOffset.width * (1 - progress),
            height: startOffset.height * (1 - progress)
        )

        return (scaleX, scaleY, offset, hasSourceFrame)
    }

    private var cardShell: some View {
        VStack(alignment: .leading, spacing: 0) {
            topCardShell

            detailPage
                .padding(.horizontal, 22)
                .padding(.top, 26)
                .padding(.bottom, 80)
                .frame(maxWidth: .infinity)
                .background(Color(.systemBackground))
        }
    }

    private var topCardShell: some View {
        VStack(spacing: 14) {
            cardControls

            detailCoverPlaceholder

            infoPanel
        }
        .foregroundStyle(.white)
        .padding(15)
        .frame(width: cardSurfaceWidth)
        .frame(height: size.height * 0.88, alignment: .top)
        .background {
            detailTopShape
                .fill(ListBooksPalette.color(for: item).gradient)
                .overlay {
                    detailTopShape
                        .fill(.black.opacity(0.12))
                }
        }
        .clipShape(detailTopShape)
    }

    private var coverLayer: some View {
        VStack(spacing: 14) {
            Color.clear
                .frame(height: ListBooksHeroMetrics.fixedHeaderHeight)

            detailCover

            Spacer(minLength: 0)
        }
        .padding(15)
        .frame(width: cardSurfaceWidth)
        .frame(height: size.height * 0.88, alignment: .top)
    }

    private var cardControls: some View {
        HStack(spacing: 10) {
            Button {
                onClose(false)
            } label: {
                Image(systemName: "xmark")
                    .font(.az(24))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("閉じる")

            Spacer()

            Button {
                onOpenFullPage()
            } label: {
                Image(systemName: "arrow.up.forward.app")
                    .font(.az(22))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("詳細を開く")
        }
        .buttonStyle(.plain)
        .frame(height: ListBooksHeroMetrics.fixedHeaderHeight)
        .offset(y: controlsOffsetY)
        .allowsHitTesting(config.openProgress > 0.96)
    }

    private var pullDownOffset: CGFloat {
        max(-scrollProperties.listBooksOffsetY, 0)
    }

    private var controlsOffsetY: CGFloat {
        max(scrollProperties.listBooksOffsetY - parentHorizontalPadding, 0)
    }

    private func cardRevealMask(_ progress: CGFloat) -> some View {
        let coverSize = ListBooksHeroMetrics.detailCoverSize(for: size)
        let cardWidth = cardSurfaceWidth
        let coverCenterY = ListBooksHeroMetrics.detailCoverCenterY(for: size)
        let fullHeight = max(size.height * 3, 2_400)
        let revealWidth = ListBooksHeroMetrics.lerp(coverSize.width, cardWidth, progress)
        let revealHeight = ListBooksHeroMetrics.lerp(coverSize.height, fullHeight, progress)
        let revealCenterY = ListBooksHeroMetrics.lerp(coverCenterY, fullHeight / 2, progress)
        let cornerRadius = ListBooksHeroMetrics.lerp(4, 28, progress)

        return RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .frame(width: revealWidth, height: revealHeight)
            .offset(
                x: (cardWidth - revealWidth) / 2,
                y: revealCenterY - (revealHeight / 2)
            )
    }

    private var detailTopShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 28,
                               bottomLeadingRadius: 0,
                               bottomTrailingRadius: 0,
                               topTrailingRadius: 28)
    }

    @ViewBuilder
    private var detailCover: some View {
        let coverSize = ListBooksHeroMetrics.detailCoverSize(for: size)

        ListBooksCoverSurface(item: item, size: coverSize)
    }

    @ViewBuilder
    private var detailCoverPlaceholder: some View {
        let coverSize = ListBooksHeroMetrics.detailCoverSize(for: size)

        Color.clear
            .frame(width: coverSize.width, height: coverSize.height)
    }

    private var infoPanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 5) {
                Text(item.kind.title)
                    .font(.az(21, .bold))
                Image(systemName: "info.circle")
                    .font(.az(17, .semibold))
            }

            Text(item.metadata)
                .font(.az(15, .bold))
                .foregroundStyle(.white.opacity(0.78))
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            HStack(spacing: 13) {
                Label(item.progressText, systemImage: "square.grid.3x3.fill")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(.white.opacity(0.16), in: Capsule())

                Text(item.primaryText)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(.white, in: Capsule())
            }
            .font(.az(19, .bold))
            .padding(.top, 4)
        }
        .padding(18)
        .background(.white.opacity(0.18), in: .rect(cornerRadius: 22))
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    private var detailPage: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Progress")
                    .font(.az(TochikanDesign.FontSize.sectionTitle, .bold))

                ListBooksContributionGrid(spots: item.spots)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Places")
                    .font(.az(TochikanDesign.FontSize.sectionTitle, .bold))

                VStack(spacing: 0) {
                    ForEach(item.spots.prefix(8)) { spot in
                        HStack(spacing: 12) {
                            ListBooksContributionCell(spot: spot)
                                .frame(width: 44, height: 44)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(spot.name)
                                    .font(.az(TochikanDesign.FontSize.cardTitle, .bold))
                                    .lineLimit(1)
                                if !spot.note.isEmpty {
                                    Text(spot.note)
                                        .font(.az(TochikanDesign.FontSize.meta, .semibold))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }

                            Spacer()

                            Image(systemName: spot.isDone ? "checkmark.circle.fill" : "circle")
                                .font(.az(TochikanDesign.FontSize.navIcon, .semibold))
                                .foregroundStyle(spot.isDone ? .green : .secondary.opacity(0.38))
                        }
                        .padding(.vertical, 11)

                        if spot.id != item.spots.prefix(8).last?.id {
                            Divider()
                                .padding(.leading, 56)
                        }
                    }
                }
            }
        }
    }
}

private struct ListBooksCoverSurface: View {
    let item: ListBooksItem
    let size: CGSize

    var body: some View {
        ListBooksCoverView(item: item)
            .frame(width: size.width, height: size.height)
            .shadow(color: TochikanDesign.Shadow.richCard.color,
                    radius: TochikanDesign.Shadow.richCard.radius * scale,
                    x: TochikanDesign.Shadow.richCard.x,
                    y: TochikanDesign.Shadow.richCard.y * scale)
    }

    private var scale: CGFloat {
        max(size.width / ListBooksHeroMetrics.shelfCoverSize.width, 0.01)
    }
}

private struct ListBooksCoverView: View {
    let item: ListBooksItem

    var body: some View {
        GeometryReader { geometry in
            let scale = max(geometry.size.width / 166, 0.01)
            let mediaSide = 116 * scale

            ZStack {
                RoundedRectangle(cornerRadius: 3 * scale, style: .continuous)
                    .fill(Color.white)
                    .overlay(alignment: .topTrailing) {
                        Circle()
                            .fill(ListBooksPalette.color(for: item).opacity(0.12))
                            .frame(width: 92 * scale, height: 92 * scale)
                            .offset(x: 34 * scale, y: -38 * scale)
                    }

                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 8 * scale) {
                        VStack(alignment: .leading, spacing: 6 * scale) {
                            Text(item.title)
                                .font(.az(17 * scale, .bold))
                                .foregroundStyle(.black)
                                .lineLimit(2)
                                .minimumScaleFactor(0.66)

                            Text(item.author)
                                .font(.az(10 * scale, .bold))
                                .foregroundStyle(.black.opacity(0.74))
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4 * scale)

                        Text(item.kind.title)
                            .font(.az(7 * scale, .bold))
                            .tracking(0.6 * scale)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 7 * scale)
                            .padding(.vertical, 5 * scale)
                            .background(ListBooksPalette.color(for: item), in: Capsule())
                    }
                    .padding(.top, 16 * scale)
                    .padding(.horizontal, 14 * scale)

                    Spacer(minLength: 12 * scale)

                    ZStack {
                        if let fileName = item.coverPhotoFileName,
                           let data = MediaStore.load(fileName),
                           let image = UIImage(data: data) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: mediaSide, height: mediaSide)
                                .clipped()
                        } else {
                            Rectangle()
                                .fill(ListBooksPalette.color(for: item).opacity(0.84))
                                .frame(width: mediaSide, height: mediaSide)

                            Text(item.emoji)
                                .font(.az(32 * scale, .bold))
                        }
                    }
                    .frame(width: mediaSide, height: mediaSide)
                    .clipShape(.rect(cornerRadius: 1 * scale))
                    .overlay(alignment: .bottom) {
                        LinearGradient(colors: [.clear, .black.opacity(0.16)],
                                       startPoint: .center,
                                       endPoint: .bottom)
                    }
                    .frame(maxWidth: .infinity)

                    Spacer(minLength: 10 * scale)

                    VStack(spacing: 2 * scale) {
                        Text("TOCHIKAN LIST")
                            .font(.az(8 * scale, .semibold))
                            .tracking(1.1 * scale)
                        Text(item.primaryText)
                            .font(.az(9 * scale, .bold))

                        GeometryReader { proxy in
                            Capsule()
                                .fill(Color.black.opacity(0.08))
                                .overlay(alignment: .leading) {
                                    Capsule()
                                        .fill(ListBooksPalette.color(for: item))
                                        .frame(width: proxy.size.width * progressFraction)
                                }
                        }
                        .frame(height: 4 * scale)
                        .padding(.horizontal, 22 * scale)
                        .padding(.top, 4 * scale)
                    }
                    .foregroundStyle(.black.opacity(0.48))
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 13 * scale)
                }
            }
            .clipShape(.rect(cornerRadius: 4 * scale))
            .overlay {
                RoundedRectangle(cornerRadius: 4 * scale)
                    .stroke(.black.opacity(0.06), lineWidth: max(scale, 1))
            }
        }
    }

    private var progressFraction: CGFloat {
        let parts = item.primaryText.split(separator: "/").compactMap { Double($0) }
        guard parts.count == 2, parts[1] > 0 else { return 0 }
        return min(max(CGFloat(parts[0] / parts[1]), 0), 1)
    }
}

private struct ListBooksContributionGrid: View {
    let spots: [ListBooksSpotItem]

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 7), count: 5)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 7) {
            ForEach(spots) { spot in
                ListBooksContributionCell(spot: spot)
                    .aspectRatio(1, contentMode: .fit)
            }
        }
    }
}

private struct ListBooksContributionCell: View {
    let spot: ListBooksSpotItem

    var body: some View {
        ZStack {
            if let fileName = spot.photoFileName,
               let data = MediaStore.load(fileName),
               let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(spot.isDone ? Color.green.opacity(0.36) : Color(.systemGray5))

                Text(String(spot.name.prefix(1)))
                    .font(.az(13, .bold))
                    .foregroundStyle(spot.isDone ? .green.opacity(0.88) : .secondary)
            }
        }
        .clipShape(.rect(cornerRadius: 7))
        .overlay {
            RoundedRectangle(cornerRadius: 7)
                .stroke(.black.opacity(0.05), lineWidth: 1)
        }
    }
}

private struct ListBooksCreateUserListSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var name = ""
    @State private var summary = ""
    @State private var emoji = "📍"
    @State private var emojiSearch = ""
    @State private var color = Color.blue

    let onCreated: (UserCollection) -> Void

    private let emojiOptions: [(emoji: String, keywords: String)] = [
        ("📍", "pin map place location 場所 地図"),
        ("⭐", "star favorite best お気に入り"),
        ("🍔", "burger food hamburger ごはん"),
        ("🍜", "ramen noodle food ラーメン 麺"),
        ("🍣", "sushi food 和食"),
        ("☕", "coffee cafe 喫茶 カフェ"),
        ("🍺", "beer drink bar 酒"),
        ("🍰", "cake sweets dessert 甘い"),
        ("🥐", "bread bakery pastry パン"),
        ("🍛", "curry food カレー"),
        ("🍕", "pizza food"),
        ("🥟", "dumpling gyoza 餃子"),
        ("📚", "book study 本 勉強"),
        ("🎬", "movie cinema 映画"),
        ("🎵", "music live 音楽"),
        ("🎒", "trip walk travel 旅 散歩"),
        ("🛍", "shopping shop 買い物"),
        ("🏫", "school university 大学"),
        ("🏙", "city urban 街 都市"),
        ("🌳", "park green nature 公園"),
        ("♨️", "onsen bath 温泉"),
        ("🚃", "train station 電車 駅"),
        ("🏮", "night izakaya 夜 居酒屋"),
        ("✨", "special sparkle きらきら")
    ]

    private var filteredEmojiOptions: [(emoji: String, keywords: String)] {
        let query = emojiSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return emojiOptions }
        return emojiOptions.filter {
            $0.emoji.contains(query) || $0.keywords.lowercased().contains(query)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("リスト") {
                    TextField("名前", text: $name)
                    TextField("メモ", text: $summary, axis: .vertical)
                        .lineLimit(2...4)
                }

                Section("カバー") {
                    TextField("絵文字を入力・検索", text: $emojiSearch)
                        .textInputAutocapitalization(.never)
                        .onChange(of: emojiSearch) { _, newValue in
                            if let first = newValue.first, String(first).containsEmoji {
                                emoji = String(first)
                            }
                        }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                        ForEach(filteredEmojiOptions, id: \.emoji) { option in
                            Button {
                                emoji = option.emoji
                                emojiSearch = option.emoji
                            } label: {
                                Text(option.emoji)
                                    .font(.az(26))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                                    .background(
                                        emoji == option.emoji
                                        ? Color.accentColor.opacity(0.18)
                                        : Color(.secondarySystemBackground),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    LabeledContent("選択中", value: emoji)

                    ColorPicker("色", selection: $color, supportsOpacity: false)
                }
            }
            .navigationTitle("新しいリスト")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("作成") {
                        create()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func create() {
        let collection = UserCollection(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            authorId: LocalIdentity.current
        )
        let trimmedSummary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        collection.summary = trimmedSummary.isEmpty ? nil : trimmedSummary
        collection.systemIconName = emoji
        collection.colorHex = color.toHex() ?? "#007AFF"
        collection.updatedAt = Date()
        context.insert(collection)
        try? context.save()
        onCreated(collection)
        dismiss()
    }
}

private struct ListBooksDetailScrollEnd: ScrollTargetBehavior {
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        if target.rect.minY < 0 {
            target.rect.origin = .zero
        }
    }
}

private struct ListBooksTransparentBlurView: UIViewRepresentable {
    func makeUIView(context: Context) -> ListBooksCustomBlurView {
        ListBooksCustomBlurView(effect: .init(style: .systemUltraThinMaterial))
    }

    func updateUIView(_ uiView: ListBooksCustomBlurView, context: Context) {}
}

private final class ListBooksCustomBlurView: UIVisualEffectView {
    init(effect: UIBlurEffect) {
        super.init(effect: effect)
        setup()
    }

    private func setup() {
        removeAllFilters()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            DispatchQueue.main.async {
                self.removeAllFilters()
            }
        }
    }

    private func removeAllFilters() {
        if let filterLayer = layer.sublayers?.first {
            filterLayer.filters = []
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private struct ListBooksHeroConfig {
    var scrollPosition: ScrollPosition = .init(idType: String.self)
    var showDetailView = false
    var openProgress: CGFloat = 0
    var selectedItem: ListBooksItem?
    var detailItems: [ListBooksItem] = []
    var sourceFrame: CGRect = .zero
    var sourceCoverSize: CGSize = ListBooksHeroMetrics.shelfCoverSize
    var sourceFramesByID: [String: CGRect] = [:]
    var sourceCoverSizesByID: [String: CGSize] = [:]
    var activeID: String?

    mutating func reset() {
        scrollPosition = .init(idType: String.self)
        showDetailView = false
        openProgress = 0
        selectedItem = nil
        detailItems = []
        sourceFrame = .zero
        sourceCoverSize = ListBooksHeroMetrics.shelfCoverSize
        activeID = nil
    }
}

private enum ListBooksHeroMetrics {
    static let coordinateSpaceName = "ListBooksHeroSpace"
    static let fixedHeaderHeight: CGFloat = 52
    static let horizontalPagingLockOffset: CGFloat = 72
    static let shelfCoverSize = CGSize(width: 166, height: 226)

    static func detailCoverSize(for size: CGSize) -> CGSize {
        let aspect = shelfCoverSize.height / shelfCoverSize.width
        let maxWidth = min(size.width * 0.52, 230)
        let maxHeight = min(size.height * 0.42, 318)
        let width = min(maxWidth, maxHeight / aspect)
        return CGSize(width: width, height: width * aspect)
    }

    static func detailCoverCenterY(for size: CGSize) -> CGFloat {
        let coverSize = detailCoverSize(for: size)
        return 15 + fixedHeaderHeight + 14 + (coverSize.height / 2)
    }

    static func cardShellOpacity(_ progress: CGFloat) -> CGFloat {
        normalized(progress, start: 0, end: 0.12)
    }

    static func cardRevealProgress(_ progress: CGFloat) -> CGFloat {
        normalized(progress, start: 0.04, end: 0.94)
    }

    static func travelProgress(_ progress: CGFloat) -> CGFloat {
        clamp(progress)
    }

    static func overshootScale(_ progress: CGFloat, amount: CGFloat) -> CGFloat {
        let pulse = normalized(progress, start: 0.58, end: 1)
        return 1 + (sin(pulse * CGFloat.pi) * amount)
    }

    static func lerp(_ from: CGFloat, _ to: CGFloat, _ progress: CGFloat) -> CGFloat {
        from + ((to - from) * clamp(progress))
    }

    private static func normalized(_ value: CGFloat, start: CGFloat, end: CGFloat) -> CGFloat {
        guard end > start else { return value >= end ? 1 : 0 }
        return smooth((value - start) / (end - start))
    }

    private static func smooth(_ value: CGFloat) -> CGFloat {
        let value = clamp(value)
        return value * value * (3 - (2 * value))
    }

    private static func easeOutCubic(_ value: CGFloat) -> CGFloat {
        let shifted = 1 - clamp(value)
        return 1 - (shifted * shifted * shifted)
    }

    private static func clamp(_ value: CGFloat) -> CGFloat {
        min(max(value, 0), 1)
    }
}

private enum ListBooksSheet: Identifiable {
    case createUserList

    var id: String {
        switch self {
        case .createUserList: "createUserList"
        }
    }
}

private struct ListBooksItem: Identifiable, Equatable {
    let id: String
    let title: String
    let author: String
    let category: String
    let subtitle: String
    let metadata: String
    let progressText: String
    let primaryText: String
    let colorHex: String
    let emoji: String
    let coverPhotoFileName: String?
    let kind: ListBooksKind
    let spots: [ListBooksSpotItem]
}

private struct ListBooksSpotItem: Identifiable, Equatable {
    let id: String
    let name: String
    let note: String
    let isDone: Bool
    let photoFileName: String?
}

private enum ListBooksKind: Equatable {
    case userList
    case library
    case explore

    var title: String {
        switch self {
        case .userList: "UserList"
        case .library: "Snapshot"
        case .explore: "Explore"
        }
    }
}

private enum ListBooksPalette {
    static func color(for item: ListBooksItem) -> Color {
        let base = Color(hex: item.colorHex)
        switch item.kind {
        case .userList:
            return base
        case .library:
            return base
        case .explore:
            return base
        }
    }
}

private enum LocalUserDisplayName {
    private static let usernameKey = "tochikan.username"

    static var current: String {
        if let stored = UserDefaults.standard.string(forKey: usernameKey),
           !stored.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return stored
        }

        return "自分"
    }
}

private extension String {
    var containsEmoji: Bool {
        unicodeScalars.contains { scalar in
            scalar.properties.isEmojiPresentation || scalar.properties.isEmoji
        }
    }
}

private extension ScrollGeometry {
    var listBooksOffsetY: CGFloat {
        contentOffset.y + contentInsets.top
    }

    var listBooksWidthExpansionProgress: CGFloat {
        let expansionDistance = max(contentInsets.top, 64)
        return max(min(listBooksOffsetY / expansionDistance, 1), 0)
    }
}

private extension ScrollPhase {
    var isListBooksUserInteraction: Bool {
        self == .tracking || self == .interacting
    }
}
