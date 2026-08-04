import SwiftUI
import SwiftData
import MapKit
import Foundation
import UniformTypeIdentifiers

/// メイン画面。画面いっぱいの地図。
///   - Place(まとめた場所)単位で表示。未所属ピンは個別表示。
///   - マーカーは「代表写真の丸アイコン+ピン型の枠」。タップで Place ページ / ピン詳細。
///   - 右下に「+」「現在地」「地図種類」。上部にはボタンを置かない。
struct MapScreen: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil },
           sort: \Pin.createdAt, order: .reverse)
    private var pins: [Pin]
    @Query(filter: #Predicate<Place> { $0.deletedAt == nil })
    private var places: [Place]
    @Query(filter: #Predicate<UserCollection> { $0.deletedAt == nil })
    private var userCollections: [UserCollection]
    @Query(filter: #Predicate<ListRun> { $0.deletedAt == nil },
           sort: \ListRun.mapAddedAt, order: .forward)
    private var listRuns: [ListRun]
    @Query(filter: #Predicate<SavedPublishedList> { $0.deletedAt == nil },
           sort: \SavedPublishedList.updatedAt, order: .reverse)
    private var savedLists: [SavedPublishedList]
    @Query(filter: #Predicate<PublishedList> { $0.deletedAt == nil },
           sort: \PublishedList.updatedAt, order: .reverse)
    private var publishedLists: [PublishedList]

    @Environment(WalkSession.self) private var walk
    @Environment(LocationManager.self) private var locationManager

    @State private var camera: MapCameraPosition = .automatic
    @State private var cameraDistance: Double = 1000 // デフォルト1km程度
    @State private var walkBaseline = 0
    @State private var activeSheet: AppSheet?
    @State private var sheetRouter = RouterPath()
    @State private var hasCenteredOnUser = false
    @State private var showingPlaceSheet = false
    @State private var searchResults: [MapPlaceCandidate] = []
    @State private var isSearchActive = false
    @State private var selectedSearchCandidate: MapPlaceCandidate?
    @State private var visibleMapCenter: CLLocationCoordinate2D?
    @State private var coverImages: [UUID: UIImage] = [:]   // pin.id -> cover
    @State private var placeCovers: [UUID: UIImage] = [:]   // place.id -> cover
    @State private var mapStyleIndex = 0
    @State private var utilitySheet: MapUtilitySheet?
    @AppStorage("poiMode") private var poiMode = "custom"
    @AppStorage("poiCustomCSV") private var poiCustomCSV = "MKPOICategoryPublicTransport,MKPOICategoryPark"
    @AppStorage("mapTraffic") private var mapTraffic = false
    @AppStorage("mapMuted") private var mapMuted = true
    @AppStorage("mapShowExecutionSpots") private var mapShowExecutionSpots = true
    @State private var showImporter = false
    @State private var portMessage: String?

    private enum MapUtilitySheet: Identifiable {
        case settings
        case share(URL)

        var id: String {
            switch self {
            case .settings: "settings"
            case .share(let url): "share-\(url.absoluteString)"
            }
        }
    }

    private static let styles: [(String, MapStyle, String)] = [
        // Apple の店POIを隠し、地図を控えめ(muted)にして情報量を軽くする
        ("標準", .standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll), "map"),
        ("航空写真", .imagery(elevation: .realistic), "globe.americas.fill"),
        ("ハイブリッド", .hybrid(elevation: .realistic, pointsOfInterest: .excludingAll), "map.fill")
    ]

    /// POI(Appleの施設ラベル)の表示。設定画面の値を反映。
    private var pointsOfInterest: PointOfInterestCategories {
        switch poiMode {
        case "all": return .all
        case "none": return .excludingAll
        default:
            let cats = MapPOICatalog.categories(from: poiCustomCSV)
            return cats.isEmpty ? .excludingAll : .including(cats)
        }
    }

    /// 選択中の地図スタイル(POI・交通量・mutedを反映)。
    private var currentMapStyle: MapStyle {
        switch mapStyleIndex {
        case 1: return .imagery(elevation: .realistic)
        case 2: return .hybrid(elevation: .realistic, pointsOfInterest: pointsOfInterest, showsTraffic: mapTraffic)
        default: return .standard(elevation: .realistic,
                                  emphasis: mapMuted ? .muted : .automatic,
                                  pointsOfInterest: pointsOfInterest,
                                  showsTraffic: mapTraffic)
        }
    }

    /// 未所属ピン(Place に属さないピン)。
    private var loosePins: [Pin] {
        pins.filter { pin in
            guard let placeId = pin.assignedPlaceId else { return true }
            return !places.contains { $0.id == placeId }
        }
    }

    var body: some View {
        ZStack {
            Map(position: $camera) {
                UserAnnotation()
                
                if !isSearchActive {
                    executionSpotAnnotations
                    placeAnnotations
                    loosePinAnnotations
                }
                searchResultAnnotations
            }
            .mapStyle(currentMapStyle)
            .mapControls { MapCompass() }       // コンパスは地図上に表示
            .ignoresSafeArea()
            .overlay(alignment: .top) {
                MapSearchOverlay(
                    searchResults: $searchResults,
                    isSearchActive: $isSearchActive,
                    selectedSearchCandidate: $selectedSearchCandidate,
                    mapCenter: visibleMapCenter,
                    camera: $camera
                )
            }
            .overlay(alignment: .bottomTrailing) { controls }
        }
        .onMapCameraChange(frequency: .continuous) { ctx in
            visibleMapCenter = ctx.camera.centerCoordinate
            cameraDistance = ctx.camera.distance
        }
        .onChange(of: locationManager.currentLocation) { _, newValue in
            centerOnUserIfNeeded(newValue)
        }
        .onAppear { reconcileSavedListsForMap() }
        .onChange(of: savedLists.count) { _, _ in
            reconcileSavedListsForMap()
        }
        .task(id: pins.count) { await loadCovers() }
        .onChange(of: pins.count) { _, count in
            if walk.isActive { walk.setCount(count - walkBaseline) }
        }
        .onChange(of: activeSheet) { _, new in
            // シート(詳細/Place)で代表写真を変えた可能性 → 閉じたら読み直す
            if new == nil {
                sheetRouter.reset()
                Task { await loadCovers() }
            }
        }
        .onChange(of: router.command) { _, command in
            if case .capture = command {
                activeSheet = nil
            }
        }
        .sheet(item: $activeSheet) { sheet in sheetContent(for: sheet) }
        .sheet(item: $utilitySheet) { sheet in
            switch sheet {
            case .settings:
                MapSettingsView()
            case .share(let url):
                ActivityView(items: [url])
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.tochikanList, .json]) { result in
            handleImport(result)
        }
        .alert(portMessage ?? "", isPresented: Binding(get: { portMessage != nil }, set: { if !$0 { portMessage = nil } })) {
            Button("OK") {}
        }
    }

    // MARK: - マップコンテンツ

    @MapContentBuilder
    private var executionSpotAnnotations: some MapContent {
        ForEach(executionSpotGroups) { group in
            Annotation(group.name, coordinate: group.coordinate) {
                ExecutionSpotMarker(emoji: group.emoji,
                                    colorHex: group.colorHex,
                                    badge: group.listCount,
                                    cameraDistance: cameraDistance)
                    .padding(12)
                    .contentShape(Rectangle())
                    .onTapGesture { openSheet(.executionList(runId: group.primaryRunId)) }
            }
            .annotationTitles(.hidden)
        }
    }

    @MapContentBuilder
    private var placeAnnotations: some MapContent {
        ForEach(activePlaces) { place in
            Annotation(place.name, coordinate: place.location.coordinate) {
                PinMarker(image: placeCover(place),
                          category: place.category ?? .other,
                          badge: activePins(in: place).count,
                          borderColorHex: place.collections?.first?.colorHex,
                          listIconName: place.collections?.first?.systemIconName,
                          cameraDistance: cameraDistance)
                    .padding(12)
                    .contentShape(Rectangle())
                    .onTapGesture { openSheet(.place(placeId: place.id)) }
            }
            .annotationTitles(.hidden)
        }
    }

    @MapContentBuilder
    private var loosePinAnnotations: some MapContent {
        ForEach(loosePins) { pin in
            Annotation(pin.displayName, coordinate: pin.location.coordinate) {
                PinMarker(image: coverImages[pin.id], category: pin.category ?? .other, badge: 0, cameraDistance: cameraDistance)
                    .padding(12)
                    .contentShape(Rectangle())
                    .onTapGesture { openSheet(.pinDetail(pinId: pin.id)) }
            }
            .annotationTitles(.hidden)
        }
    }

    @MapContentBuilder
    private var searchResultAnnotations: some MapContent {
        ForEach(searchResults, id: \.id) { candidate in
            Annotation(candidate.name, coordinate: candidate.coordinate) {
                Image(systemName: "mappin.circle.fill")
                    .font(.az(30))
                    .foregroundStyle(.red)
                    .background(Circle().fill(.white).padding(4))
                    .onTapGesture {
                        TochikanHaptics.selection()
                        selectedSearchCandidate = candidate
                    }
            }
            .annotationTitles(.visible)
        }
    }

    // MARK: - コントロール(右下に集約)

    private var controls: some View {
        VStack(spacing: 14) {
            // 街歩きモード(Live Activity の開始/終了。セッションは日付で自動管理)
            Button {
                TochikanHaptics.selection()
                if walk.isActive {
                    walk.end()
                } else {
                    walkBaseline = pins.count
                    walk.start()
                }
            } label: {
                mapControlIcon(systemName: walk.isActive ? "figure.walk.motion" : "figure.walk",
                               isActive: walk.isActive)
            }
            .buttonStyle(TochikanPressButtonStyle(scale: 0.92))
            Menu {
                Button { exportData() } label: { Label("データを書き出す", systemImage: "square.and.arrow.up") }
                Button { showImporter = true } label: { Label("データを読み込む", systemImage: "square.and.arrow.down") }
            } label: {
                mapControlIcon(systemName: "ellipsis")
            }
            .buttonStyle(TochikanPressButtonStyle(scale: 0.92))
            Menu {
                Picker("地図", selection: $mapStyleIndex) {
                    ForEach(Self.styles.indices, id: \.self) { i in
                        Label(Self.styles[i].0, systemImage: Self.styles[i].2).tag(i)
                    }
                }
                Button { utilitySheet = .settings } label: {
                    Label("地図の詳細設定…", systemImage: "slider.horizontal.3")
                }
            } label: {
                mapControlIcon(systemName: "map")
            }
            .buttonStyle(TochikanPressButtonStyle(scale: 0.92))
            circleButton(systemName: "location.fill") {
                if let loc = locationManager.currentLocation {
                    camera = .region(MKCoordinateRegion(
                        center: loc.coordinate,
                        span: MKCoordinateSpan(latitudeDelta: 0.005, longitudeDelta: 0.005)))
                }
            }
        }
        .padding(.trailing, 20)
        .padding(.bottom, 84)
        .onChange(of: mapStyleIndex) { _, _ in
            TochikanHaptics.selection()
        }
    }

    private func circleButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button {
            TochikanHaptics.selection()
            action()
        } label: {
            mapControlIcon(systemName: systemName)
        }
        .buttonStyle(TochikanPressButtonStyle(scale: 0.92))
    }

    private func mapControlIcon(systemName: String, isActive: Bool = false) -> some View {
        Image(systemName: systemName)
            .font(.az(TochikanDesign.FontSize.mapControlIcon, .semibold))
            .foregroundStyle(isActive ? Color.accentColor : Color.primary)
            .frame(width: 46, height: 46)
            .background(.ultraThinMaterial, in: Circle())
            .overlay {
                Circle()
                    .stroke(.white.opacity(0.58), lineWidth: 1)
            }
            .tochikanShadow(TochikanDesign.Shadow.small)
            .contentShape(Circle())
    }

    private func openSheet(_ sheet: AppSheet) {
        TochikanHaptics.selection()
        sheetRouter.reset()
        activeSheet = sheet
    }

    @ViewBuilder
    private func sheetContent(for sheet: AppSheet) -> some View {
        switch sheet {
        case .pinDetail(let pinId):
            sheetNavigationStack {
                PinDetailView(pinId: pinId)
            }
        case .place(let placeId):
            sheetNavigationStack {
                PlaceView(placeId: placeId)
            }
        case .executionList(let runId):
            sheetNavigationStack {
                PublishedListRunView(runId: runId)
            }
        }
    }

    private func sheetNavigationStack<Content: View>(
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        NavigationStack(path: Binding(get: { sheetRouter.path }, set: { sheetRouter.path = $0 })) {
            content()
                .withAppNavigationDestinations()
        }
        .environment(sheetRouter)
    }

    // MARK: - データ書き出し/読み込み

    private func exportData() {
        do {
            utilitySheet = .share(try DataPortability.export(context: context))
        } catch {
            portMessage = "書き出しに失敗しました"
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let summary = try DataPortability.import(from: url, context: context)
            portMessage = summary.message
        } catch {
            portMessage = "読み込みに失敗しました"
        }
    }

    // MARK: - ロジック

    private var executionSpotGroups: [ExecutionSpotGroup] {
        guard mapShowExecutionSpots else { return [] }

        var groups: [ExecutionSpotAccumulator] = []
        let activeRuns = listRuns.filter(\.isVisibleOnMap)

        for run in activeRuns {
            guard let list = run.list else { continue }
            for spot in list.activeSpots where !run.isCheckedIn(spot) {
                guard PublishedSpotIdentity.matchingVisitPin(for: spot, pins: pins) == nil else { continue }
                let item = ExecutionSpotItem(run: run, list: list, spot: spot)
                if let index = groups.firstIndex(where: { PublishedSpotIdentity.matches($0.primary.spot, spot) }) {
                    groups[index].items.append(item)
                } else {
                    groups.append(ExecutionSpotAccumulator(primary: item, items: [item]))
                }
            }
        }

        return groups.map { group in
            let first = group.items.min {
                if $0.run.mapAddedAt == $1.run.mapAddedAt {
                    return $0.list.title.localizedStandardCompare($1.list.title) == .orderedAscending
                }
                return $0.run.mapAddedAt < $1.run.mapAddedAt
            } ?? group.primary
            let listCount = Set(group.items.map { $0.list.id }).count
            return ExecutionSpotGroup(
                id: PublishedSpotIdentity.key(for: group.primary.spot),
                name: group.primary.spot.name,
                coordinate: group.primary.spot.location.coordinate,
                emoji: first.list.emoji,
                colorHex: first.list.colorHex,
                listCount: listCount,
                primaryRunId: first.run.id,
                mapAddedAt: first.run.mapAddedAt
            )
        }
        .sorted {
            if $0.mapAddedAt == $1.mapAddedAt {
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            return $0.mapAddedAt < $1.mapAddedAt
        }
    }

    private func reconcileSavedListsForMap() {
        for saved in savedLists {
            guard let listId = saved.listId,
                  let list = publishedLists.first(where: { $0.id == listId }),
                  list.membership(savedLists: savedLists, runs: listRuns).run == nil else { continue }
            PublishedListMembershipStore.ensureAdded(
                list: list,
                savedLists: savedLists,
                runs: listRuns,
                pins: pins,
                context: context
            )
        }
    }

    private var activePlaces: [Place] {
        // SwiftDataの逆引きリレーション（place.collections）が不安定なため、
        // UserCollection側から持っているPlaceのIDをすべて収集する。
        let placesInCollections = Set(userCollections.compactMap { $0.places }.flatMap { $0 }.map { $0.id })
        
        return places.filter { place in 
            !activePins(in: place).isEmpty || placesInCollections.contains(place.id)
        }
    }

    private func activePins(in place: Place) -> [Pin] {
        pins.filter { $0.assignedPlaceId == place.id && $0.deletedAt == nil }
    }

    private func centerOnUserIfNeeded(_ location: CLLocation?) {
        guard !hasCenteredOnUser, let location else { return }
        camera = .region(MKCoordinateRegion(
            center: location.coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.005, longitudeDelta: 0.005)))
        hasCenteredOnUser = true
    }

    // Place の代表写真(手動指定 place.coverPhotoId 優先、無ければ最新ピンの代表)。
    private func placeCover(_ place: Place) -> UIImage? {
        placeCovers[place.id]
    }

    private func coverPhoto(of pin: Pin) -> Photo? {
        let photos = pin.photos ?? []
        if let cid = pin.coverPhotoId, let p = photos.first(where: { $0.id == cid }) { return p }
        return photos.sorted { $0.order < $1.order }.first
    }

    private func loadCovers() async {
        for pin in pins where coverImages[pin.id] == nil {
            if let photo = coverPhoto(of: pin),
               let data = MediaStore.load(photo.fileName),
               let img = UIImage(data: data) {
                coverImages[pin.id] = img
            }
        }
        // Place の代表写真(手動指定優先)。変更を反映するため毎回上書き。
        for place in places {
            guard let cid = coverPhotoId(for: place),
                  let photo = placePhoto(in: place, id: cid),
                  let data = MediaStore.load(photo.fileName),
                  let img = UIImage(data: data) else {
                placeCovers.removeValue(forKey: place.id)
                continue
            }
            placeCovers[place.id] = img
        }
    }

    private func coverPhotoId(for place: Place) -> UUID? {
        let placePins = activePins(in: place).sorted { $0.createdAt > $1.createdAt }
        if let manual = place.coverPhotoId,
           placePins.contains(where: { pin in (pin.photos ?? []).contains { $0.id == manual } }) {
            return manual
        }

        for pin in placePins {
            if let cover = pin.coverPhotoId { return cover }
            if let first = (pin.photos ?? []).sorted(by: { $0.order < $1.order }).first {
                return first.id
            }
        }
        return nil
    }

    private func placePhoto(in place: Place, id: UUID) -> Photo? {
        for pin in activePins(in: place) {
            if let p = (pin.photos ?? []).first(where: { $0.id == id }) { return p }
        }
        return nil
    }
}

private struct ExecutionSpotItem {
    let run: ListRun
    let list: PublishedList
    let spot: PublishedSpot
}

private struct ExecutionSpotAccumulator {
    let primary: ExecutionSpotItem
    var items: [ExecutionSpotItem]
}

private struct ExecutionSpotGroup: Identifiable {
    let id: String
    let name: String
    let coordinate: CLLocationCoordinate2D
    let emoji: String
    let colorHex: String
    let listCount: Int
    let primaryRunId: UUID
    let mapAddedAt: Date
}

/// マイリスト由来の未訪問スポット。写真付きの訪問ピンとは区別して、リストの絵文字で表示する。
private struct ExecutionSpotMarker: View {
    let emoji: String
    let colorHex: String
    var badge: Int
    var cameraDistance: Double

    private var scale: Double {
        if cameraDistance < 2000 {
            return 1.0
        } else if cameraDistance > 15000 {
            return 0.34
        } else {
            let ratio = (cameraDistance - 2000) / 13000
            return 1.0 - (0.66 * ratio)
        }
    }

    var body: some View {
        let accent = Color(hex: colorHex)
        let isDot = scale <= 0.42

        VStack(spacing: 0) {
            ZStack {
                if isDot {
                    Circle()
                        .fill(accent)
                        .frame(width: 24, height: 24)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .shadow(radius: 1)
                } else {
                    Text(emoji)
                        .font(.az(29))
                        .frame(width: 54, height: 54)
                        .background(accent.opacity(0.18), in: Circle())
                        .overlay(Circle().stroke(accent, lineWidth: 3))
                        .overlay(Circle().stroke(.white, lineWidth: 1))
                        .shadow(radius: 2)
                        .overlay(alignment: .topTrailing) {
                            if badge > 1 {
                                Text("\(badge)")
                                    .font(.az(11, .bold))
                                    .foregroundStyle(.white)
                                    .padding(5)
                                    .background(.red, in: Circle())
                                    .overlay(Circle().stroke(.white, lineWidth: 1.5))
                                    .offset(x: 4, y: -4)
                            }
                        }
                }
            }
            if !isDot {
                PinPointer()
                    .fill(accent)
                    .frame(width: 18, height: 10)
                    .shadow(radius: 1)
            }
        }
        .scaleEffect(scale)
        .offset(y: isDot ? 0 : -31 * scale)
        .animation(.interactiveSpring(response: 0.3, dampingFraction: 0.7), value: isDot)
        .animation(.interactiveSpring(response: 0.3, dampingFraction: 0.7), value: scale)
    }
}

/// 地図上のマーカー:代表写真(無ければカテゴリ色)を丸く、その下にピン型の三角。
private struct PinMarker: View {
    let image: UIImage?
    let category: PinCategory
    var badge: Int = 0
    var borderColorHex: String? = nil
    var listIconName: String? = nil
    var cameraDistance: Double = 1000

    private var scale: Double {
        // 距離が2000m以内なら1.0(等倍)、15000m以上なら0.3、その間は線形補間
        if cameraDistance < 2000 {
            return 1.0
        } else if cameraDistance > 15000 {
            return 0.3
        } else {
            let ratio = (cameraDistance - 2000) / 13000
            return 1.0 - (0.7 * ratio)
        }
    }

    var body: some View {
        let borderColor = borderColorHex.flatMap { Color(hex: $0) } ?? .white
        let isDot = scale <= 0.4

        VStack(spacing: 0) {
            ZStack {
                if isDot {
                    // 点としての表示
                    Circle()
                        .fill(category.tint)
                        .frame(width: 26, height: 26) // 20から少し大きく
                        .overlay(Circle().stroke(borderColor, lineWidth: 2))
                        .shadow(radius: 1)
                } else {
                    // 通常のアイコン表示
                    Group {
                        if let image {
                            Image(uiImage: image).resizable().scaledToFill()
                        } else if let listIconName {
                            if UIImage(systemName: listIconName) != nil {
                                Image(systemName: listIconName)
                                    .font(.az(18, .bold)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(borderColorHex.flatMap { Color(hex: $0) } ?? category.tint)
                            } else {
                                Text(listIconName)
                                    .font(.az(32)) // 24から少し大きく
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(borderColorHex.flatMap { Color(hex: $0) } ?? category.tint)
                            }
                        } else {
                            Image(systemName: category.symbolName)
                                .font(.az(18, .bold)).foregroundStyle(.white)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(category.tint)
                        }
                    }
                    .frame(width: 56, height: 56) // 46から少し大きく
                    .clipShape(Circle())
                    .overlay(Circle().stroke(borderColor, lineWidth: 3))
                    .shadow(radius: 2)
                    .overlay(alignment: .topTrailing) {
                        if badge > 1 {
                            Text("\(badge)")
                                .font(.az(11, .bold)).foregroundStyle(.white)
                                .padding(5).background(.red, in: Circle())
                                .overlay(Circle().stroke(.white, lineWidth: 1.5))
                                .offset(x: 4, y: -4)
                        }
                    }
                }
            }
            if !isDot {
                PinPointer()
                    .fill(.white)
                    .frame(width: 20, height: 11) // 16x9から少し大きく
                    .shadow(radius: 1)
            }
        }
        .scaleEffect(scale)
        // 三角の先端が座標に来るよう少し上げる（等倍時は -32、点の場合は -10 など調整）
        .offset(y: isDot ? 0 : -32 * scale)
        .animation(.interactiveSpring(response: 0.3, dampingFraction: 0.7), value: isDot)
        .animation(.interactiveSpring(response: 0.3, dampingFraction: 0.7), value: scale)
    }
}

/// 下向きの三角(ピンの先端)。
private struct PinPointer: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
