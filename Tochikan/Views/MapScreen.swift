import SwiftUI
import SwiftData
import MapKit

/// メイン画面。画面いっぱいの地図。
///   - Place(まとめた場所)単位で表示。未所属ピンは個別表示。
///   - マーカーは「代表写真の丸アイコン+ピン型の枠」。タップで Place ページ / ピン詳細。
///   - 右下に「+」「現在地」「地図種類」。上部にはボタンを置かない。
struct MapScreen: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil },
           sort: \Pin.createdAt, order: .reverse)
    private var pins: [Pin]
    @Query(filter: #Predicate<Place> { $0.deletedAt == nil })
    private var places: [Place]

    @Environment(WalkSession.self) private var walk
    @Environment(AppRouter.self) private var router

    @State private var locationManager = LocationManager()
    @State private var camera: MapCameraPosition = .automatic
    @State private var walkBaseline = 0
    @State private var activeSheet: AppSheet?
    @State private var hasCenteredOnUser = false
    @State private var visibleCenter: CLLocationCoordinate2D?
    @State private var formMode: PinFormMode?
    @State private var formStartsFinderOpen = false
    @State private var coverImages: [UUID: UIImage] = [:]   // pin.id -> cover
    @State private var placeCovers: [UUID: UIImage] = [:]   // place.id -> cover
    @State private var mapStyleIndex = 0
    @State private var showMapSettings = false
    @AppStorage("poiMode") private var poiMode = "custom"
    @AppStorage("poiCustomCSV") private var poiCustomCSV = "MKPOICategoryPublicTransport,MKPOICategoryPark"
    @AppStorage("mapTraffic") private var mapTraffic = false
    @AppStorage("mapMuted") private var mapMuted = true
    @State private var exportURL: URL?
    @State private var showShare = false
    @State private var showImporter = false
    @State private var portMessage: String?

    private static let fallbackCenter = CLLocationCoordinate2D(latitude: 35.681236, longitude: 139.767125)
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

                // Place 単位(まとめた場所)
                ForEach(activePlaces) { place in
                    Annotation(place.name, coordinate: place.location.coordinate) {
                        PinMarker(image: placeCover(place), category: place.category ?? .other,
                                  badge: activePins(in: place).count)
                            .padding(12)
                            .contentShape(Rectangle())
                            .onTapGesture { activeSheet = .place(placeId: place.id) }
                    }
                    .annotationTitles(.hidden)
                }

                // 未所属ピン
                ForEach(loosePins) { pin in
                    Annotation(pin.displayName, coordinate: pin.location.coordinate) {
                        PinMarker(image: coverImages[pin.id], category: pin.category ?? .other, badge: 0)
                            .padding(12)
                            .contentShape(Rectangle())
                            .onTapGesture { activeSheet = .pinDetail(pinId: pin.id) }
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(currentMapStyle)
            .mapControls { MapCompass() }       // コンパスは地図上に表示
            .ignoresSafeArea()
            .overlay(alignment: .bottomTrailing) { controls }
        }
        .fullScreenCover(item: $formMode) { mode in
            PinFormView(mode: mode, startsFinderOpen: formStartsFinderOpen) {
                dismissForm()
            }
        }
        .onAppear {
            locationManager.requestAuthorizationAndStart()
            softDeleteEmptyPlaces()
            handleCaptureRequestIfNeeded()
        }
        .onChange(of: locationManager.currentLocation) { _, newValue in
            centerOnUserIfNeeded(newValue)
        }
        .onMapCameraChange(frequency: .continuous) { ctx in
            visibleCenter = ctx.region.center
        }
        .task(id: pins.count) { await loadCovers() }
        .onChange(of: pins.count) { _, count in
            if walk.isActive { walk.setCount(count - walkBaseline) }
        }
        .onChange(of: router.captureRequested) { _, requested in
            if requested { handleCaptureRequestIfNeeded() }
        }
        .onChange(of: activeSheet) { _, new in
            // シート(詳細/Place)で代表写真を変えた可能性 → 閉じたら読み直す
            if new == nil { Task { await loadCovers() } }
        }
        .sheet(item: $activeSheet) { sheet in sheetContent(for: sheet) }
        .sheet(isPresented: $showMapSettings) { MapSettingsView() }
        .sheet(isPresented: $showShare) {
            if let exportURL { ActivityView(items: [exportURL]) }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            handleImport(result)
        }
        .alert(portMessage ?? "", isPresented: Binding(get: { portMessage != nil }, set: { if !$0 { portMessage = nil } })) {
            Button("OK") {}
        }
    }

    // MARK: - コントロール(右下に集約)

    private var controls: some View {
        VStack(spacing: 14) {
            // 街歩きモード(Live Activity 開始/終了)
            Button {
                if walk.isActive {
                    walk.end()
                } else {
                    walkBaseline = pins.count
                    walk.start()
                }
            } label: {
                Image(systemName: walk.isActive ? "figure.walk.motion" : "figure.walk")
                    .font(.az(17, .semibold))
                    .foregroundStyle(walk.isActive ? .white : .primary)
                    .frame(width: 44, height: 44)
                    .background(walk.isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.regularMaterial), in: Circle())
                    .shadow(radius: 2)
            }
            Menu {
                Button { exportData() } label: { Label("データを書き出す", systemImage: "square.and.arrow.up") }
                Button { showImporter = true } label: { Label("データを読み込む", systemImage: "square.and.arrow.down") }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.az(17, .semibold)).foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .background(.regularMaterial, in: Circle()).shadow(radius: 2)
            }
            Menu {
                Picker("地図", selection: $mapStyleIndex) {
                    ForEach(Self.styles.indices, id: \.self) { i in
                        Label(Self.styles[i].0, systemImage: Self.styles[i].2).tag(i)
                    }
                }
                Button { showMapSettings = true } label: {
                    Label("地図の詳細設定…", systemImage: "slider.horizontal.3")
                }
            } label: {
                Image(systemName: "map")
                    .font(.az(17, .semibold)).foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .background(.regularMaterial, in: Circle()).shadow(radius: 2)
            }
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
    }

    private func circleButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.az(17, .semibold)).foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(.regularMaterial, in: Circle())
                .shadow(radius: 2)
        }
    }

    private func handleCaptureRequestIfNeeded() {
        guard router.captureRequested else { return }
        formStartsFinderOpen = true
        formMode = .new(latitude: currentCoordinate.latitude,
                        longitude: currentCoordinate.longitude)
        router.captureRequested = false
    }

    @ViewBuilder
    private func sheetContent(for sheet: AppSheet) -> some View {
        switch sheet {
        case .pinDetail(let pinId): NavigationStack { PinDetailView(pinId: pinId) }
        case .place(let placeId):   NavigationStack { PlaceView(placeId: placeId) }
        }
    }

    // MARK: - データ書き出し/読み込み

    private func exportData() {
        do {
            exportURL = try DataPortability.export(context: context)
            showShare = true
        } catch {
            portMessage = "書き出しに失敗しました"
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let n = try DataPortability.import(from: url, context: context)
            portMessage = "\(n)件のピンを読み込みました"
        } catch {
            portMessage = "読み込みに失敗しました"
        }
    }

    // MARK: - ロジック

    private var currentCoordinate: CLLocationCoordinate2D {
        locationManager.currentLocation?.coordinate ?? visibleCenter ?? Self.fallbackCenter
    }

    private var activePlaces: [Place] {
        places.filter { !activePins(in: $0).isEmpty }
    }

    private func activePins(in place: Place) -> [Pin] {
        pins.filter { $0.assignedPlaceId == place.id && $0.deletedAt == nil }
    }

    private func dismissForm() {
        formMode = nil
        formStartsFinderOpen = false
        softDeleteEmptyPlaces()
        Task { await loadCovers() }
    }

    private func softDeleteEmptyPlaces() {
        let now = Date()
        var changed = false
        for place in places where activePins(in: place).isEmpty {
            place.deletedAt = now
            place.updatedAt = now
            changed = true
        }
        if changed {
            try? context.save()
        }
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

/// 地図上のマーカー:代表写真(無ければカテゴリ色)を丸く、その下にピン型の三角。
private struct PinMarker: View {
    let image: UIImage?
    let category: PinCategory
    var badge: Int = 0

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Group {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        Image(systemName: category.symbolName)
                            .font(.az(18, .bold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(category.tint)
                    }
                }
                .frame(width: 46, height: 46)
                .clipShape(Circle())
                .overlay(Circle().stroke(.white, lineWidth: 3))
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
            PinPointer()
                .fill(.white)
                .frame(width: 16, height: 9)
                .shadow(radius: 1)
        }
        // 三角の先端が座標に来るよう少し上げる
        .offset(y: -27)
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
