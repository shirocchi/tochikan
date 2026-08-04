import SwiftUI
import SwiftData
import MapKit
import CoreLocation

/// その日のセッション(=1日)のページ。Place の上のまとめ階層。
/// セッションはモデルを持たず、ピンを「記録日(createdAt)が同じ日」で導出してまとめる。
struct DayDetailView: View {
    let date: Date   // その日の startOfDay

    @Environment(RouterPath.self) private var routerPath: RouterPath?
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil }) private var allPins: [Pin]
    @State private var photoImages: [UUID: UIImage] = [:]
    
    @Query private var diaries: [DailyDiary]
    @State private var diaryText: String = ""

    init(date: Date) {
        self.date = date
        let targetDate = date
        _diaries = Query(filter: #Predicate<DailyDiary> { $0.date == targetDate && $0.deletedAt == nil })
    }

    var body: some View {
        List {
            headerSection
            placesSection
            timelineSection
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if dayPins.isEmpty {
                ContentUnavailableView("この日の記録がありません", systemImage: "calendar.badge.minus")
            }
        }
        .task { await loadPhotos() }
        .onAppear {
            if let diary = diaries.first {
                diaryText = diary.text
            }
        }
        .onChange(of: diaryText) { _, newValue in
            syncDiary()
        }
        .withGlobalKeyboardToolbar()
    }

    // MARK: - 導出データ

    private var dayPins: [Pin] {
        let calendar = Calendar.current
        return allPins
            .filter { calendar.isDate($0.createdAt, inSameDayAs: date) }
            .sorted { $0.createdAt < $1.createdAt }
    }

    private var visitedPlaces: [Place] {
        var seen = Set<UUID>()
        var result: [Place] = []
        for pin in dayPins {
            guard let place = pin.place, place.deletedAt == nil else { continue }
            if seen.insert(place.id).inserted { result.append(place) }
        }
        return result
    }

    private var title: String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ja_JP")
        df.dateFormat = "M月d日(E)"
        return df.string(from: date)
    }

    // MARK: - ヘッダー(地図 + 件数)

    @ViewBuilder
    private var headerSection: some View {
        let pins = dayPins
        Section {
            if let region = boundingRegion(for: pins) {
                Map(initialPosition: .region(region)) {
                    ForEach(pins) { pin in
                        Annotation(pin.displayName, coordinate: pin.location.coordinate) {
                            Button {
                                TochikanHaptics.selection()
                                routerPath?.navigate(to: .pinDetail(pin.id))
                            } label: {
                                iconCircle(photoId: coverPhotoId(of: pin), fallback: pin.category ?? .other, size: 32)
                                    .overlay(Circle().stroke(Color.white, lineWidth: 2))
                                    .shadow(radius: 2)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(height: 240)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .listRowInsets(EdgeInsets())
            }
            Label("\(pins.count) 件のチェックイン ・ \(visitedPlaces.count) 店",
                  systemImage: "mappin.and.ellipse")
                .font(.az(13)).foregroundStyle(.secondary)
        }
    }

    // MARK: - 訪問した店

    @ViewBuilder
    private var placesSection: some View {
        let places = visitedPlaces
        if !places.isEmpty {
            Section("訪問した店") {
                ForEach(places) { place in
                    Button {
                        TochikanHaptics.selection()
                        routerPath?.navigate(to: .place(place.id))
                    } label: {
                        HStack(spacing: 12) {
                            iconCircle(photoId: placeCoverId(place), fallback: place.category ?? .other, size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.name.isEmpty ? "(名称未設定の店)" : place.name)
                                    .font(.az(15, .bold))
                                if let area = place.location.subLocality {
                                    Text(area).font(.az(12)).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .buttonStyle(TochikanPressButtonStyle(scale: 0.985, opacity: 0.96))
                }
            }
        }
    }

    // MARK: - タイムライン

    private var timelineSection: some View {
        Section("タイムライン") {
            let pins = dayPins
            ForEach(pins) { pin in
                timelineRow(pin: pin)
            }
            .onDelete { offsets in deletePins(at: offsets) }
            
            diaryTimelineRow
        }
    }

    private func deletePins(at offsets: IndexSet) {
        let pins = dayPins
        let now = Date()
        for i in offsets where pins.indices.contains(i) {
            pins[i].deletedAt = now
            pins[i].updatedAt = now
        }
        try? context.save()
    }

    private func timelineRow(pin: Pin) -> some View {
        HStack(alignment: .top, spacing: 12) {
            // 左列: 時間
            Text(pin.createdAt.formatted(date: .omitted, time: .shortened))
                .font(.az(14, .bold))
                .foregroundStyle(.tint)
                .frame(width: 50, height: 36, alignment: .trailing)
            
            // 中列: アイコンと縦線
            VStack(spacing: 0) {
                iconCircle(photoId: coverPhotoId(of: pin), fallback: pin.category ?? .other, size: 36)
                    .overlay(Circle().stroke(Color(uiColor: .systemGroupedBackground), lineWidth: 4))
                    .zIndex(1)
                
                Rectangle()
                    .fill(Color.accentColor.opacity(0.3))
                    .frame(width: 2)
            }
            .frame(width: 36)
            
            // 右列: コンテンツ
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    TochikanHaptics.selection()
                    routerPath?.navigate(to: .pinDetail(pin.id))
                } label: {
                    HStack {
                        Text(pin.displayName)
                            .font(.az(15, .bold))
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(TochikanPressButtonStyle(scale: 0.985, opacity: 0.96))
                
                PinCommentField(pin: pin)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    
                    // 左向きの吹き出しの三角形
                    Rectangle()
                        .fill(Color(uiColor: .secondarySystemGroupedBackground))
                        .frame(width: 14, height: 14)
                        .rotationEffect(.degrees(45))
                        .offset(x: -4, y: 11)
                }
            }
            .padding(.bottom, 24)
        }
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var diaryTimelineRow: some View {
        HStack(alignment: .top, spacing: 12) {
            // 左列: 日記アイコン
            Image(systemName: "book.pages")
                .font(.az(16, .bold))
                .foregroundStyle(.tint)
                .frame(width: 50, height: 36, alignment: .trailing)
            
            // 中列: ノード (縦線はここで終了)
            VStack(spacing: 0) {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 14, height: 14)
                    .background(Circle().fill(Color(uiColor: .systemGroupedBackground)).frame(width: 22, height: 22))
                    .frame(width: 36, height: 36)
            }
            .frame(width: 36)
            
            // 右列: 入力欄
            TextField("この日の思い出を書き留める...", text: $diaryText, axis: .vertical)
                .font(.az(14))
                .lineLimit(4...10)
                .padding(14)
                .background(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.accentColor.opacity(0.1))
                    
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.1))
                        .frame(width: 14, height: 14)
                        .rotationEffect(.degrees(45))
                        .offset(x: -4, y: 11)
                }
                .padding(.bottom, 24)
        }
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 24, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func syncDiary() {
        if let diary = diaries.first {
            if diary.text != diaryText {
                diary.text = diaryText
                diary.updatedAt = Date()
            }
        } else if !diaryText.isEmpty {
            let newDiary = DailyDiary(date: date, text: diaryText)
            context.insert(newDiary)
            try? context.save()
        }
    }

    // MARK: - 小物

    @ViewBuilder
    private func iconCircle(photoId: UUID?, fallback: PinCategory? = nil, size: CGFloat = 60) -> some View {
        if let photoId, let img = photoImages[photoId] {
            Image(uiImage: img).resizable().scaledToFill()
                .frame(width: size, height: size).clipShape(Circle())
        } else if let fallback {
            Image(systemName: fallback.symbolName).foregroundStyle(.white)
                .font(.az(size * 0.45))
                .frame(width: size, height: size).background(fallback.tint, in: Circle())
        } else {
            Color.gray.opacity(0.2).frame(width: size, height: size).clipShape(Circle())
        }
    }

    private func coverPhotoId(of pin: Pin) -> UUID? {
        if let cid = pin.coverPhotoId { return cid }
        return (pin.photos ?? []).sorted { $0.order < $1.order }.first?.id
    }

    private func placeCoverId(_ place: Place) -> UUID? {
        if let manual = place.coverPhotoId { return manual }
        let pins = (place.pins ?? []).filter { $0.deletedAt == nil }.sorted { $0.createdAt > $1.createdAt }
        for pin in pins {
            if let cid = coverPhotoId(of: pin) { return cid }
        }
        return nil
    }

    private func boundingRegion(for pins: [Pin]) -> MKCoordinateRegion? {
        let coords = pins.map(\.location.coordinate)
        guard let first = coords.first else { return nil }
        var minLat = first.latitude, maxLat = first.latitude
        var minLon = first.longitude, maxLon = first.longitude
        for c in coords {
            minLat = min(minLat, c.latitude); maxLat = max(maxLat, c.latitude)
            minLon = min(minLon, c.longitude); maxLon = max(maxLon, c.longitude)
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2,
                                            longitude: (minLon + maxLon) / 2)
        let span = MKCoordinateSpan(latitudeDelta: max((maxLat - minLat) * 1.4, 0.003),
                                    longitudeDelta: max((maxLon - minLon) * 1.4, 0.003))
        return MKCoordinateRegion(center: center, span: span)
    }

    private func loadPhotos() async {
        var ids: [UUID] = []
        for pin in dayPins { if let cid = coverPhotoId(of: pin) { ids.append(cid) } }
        for place in visitedPlaces { if let cid = placeCoverId(place) { ids.append(cid) } }
        for pin in dayPins {
            for photo in (pin.photos ?? []) where ids.contains(photo.id) && photoImages[photo.id] == nil {
                if let data = MediaStore.load(photo.fileName), let img = UIImage(data: data) {
                    photoImages[photo.id] = img
                }
            }
        }
    }
}
