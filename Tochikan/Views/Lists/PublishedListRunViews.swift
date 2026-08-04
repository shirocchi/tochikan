import CoreLocation
import MapKit
import PhotosUI
import SwiftData
import SwiftUI
import UIKit

struct ListRunLibraryView: View {
    @Environment(\.modelContext) private var context
    @Environment(RouterPath.self) private var routerPath: RouterPath?
    @Query(filter: #Predicate<ListRun> { $0.deletedAt == nil },
           sort: \ListRun.updatedAt, order: .reverse)
    private var runs: [ListRun]

    var body: some View {
        List {
            if !addedRuns.isEmpty {
                Section("行きたい") {
                    ForEach(addedRuns) { run in
                        runButton(run)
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
                        runButton(run)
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

    private func runButton(_ run: ListRun) -> some View {
        Button {
            TochikanHaptics.selection()
            routerPath?.navigate(to: .listRun(run.id))
        } label: {
            ListRunRow(run: run, progressText: progressText(run))
        }
        .buttonStyle(TochikanPressButtonStyle(scale: 0.985, opacity: 0.96))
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
        CloudKitSyncService.scheduleAfterLocalSave(context: context)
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
                    CloudKitSyncService.scheduleAfterLocalSave(context: context)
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
                            Image(systemName: "circle.fill")
                                .font(.az(10, .bold))
                                .foregroundStyle(checkedIn ? Color.green.opacity(0.55) : Color.secondary.opacity(0.34))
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
        CloudKitSyncService.scheduleAfterLocalSave(context: context)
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
