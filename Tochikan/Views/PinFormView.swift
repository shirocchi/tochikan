import SwiftUI
import SwiftData
import PhotosUI
import CoreLocation
import AVFoundation
import AudioToolbox
import AVKit

private struct ViewfinderAspectPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 1

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// 記録/編集フォーム(new/edit 共有)。
///
/// 入力は最小・任意:写真(カメラ/ライブラリ・複数・代表写真選択)、音声(環境音)、コメント。
/// 保存時にバックグラウンドで AI ラベリング + 逆ジオコーディングを走らせる(街歩きを止めない)。
///
/// 次の小ステップで追加予定: Place 近接まとめ提案 / AI への画像入力(iOS 27)。
@MainActor
struct PinFormView: View {
    let mode: PinFormMode
    private let startsFinderOpen: Bool
    private let onDismiss: (() -> Void)?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(filter: #Predicate<Place> { $0.deletedAt == nil }) private var allPlaces: [Place]
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil }) private var allPins: [Pin]

    /// まとめ先の選択。既定は単独(.none)。
    enum GroupTarget: Equatable { case none, place(UUID), pin(UUID), mapPlace(String) }
    @State private var groupTarget: GroupTarget = .none

    @State private var comment = ""
    @State private var draftPhotos: [DraftPhoto] = []
    @State private var draftAudioClips: [DraftAudioClip] = []
    @State private var coverPhotoId: UUID?

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var recorder = AudioRecorder()
    @State private var hasAudioPermission = false

    @State private var editingPin: Pin?
    @State private var isSaving = false
    @FocusState private var commentFocused: Bool

    @State private var detectedFace = false
    @State private var personNames: [String] = []
    @State private var newPersonName = ""
    @State private var showArtifactList = false
    @State private var mapPlaceCandidates: [MapPlaceCandidate] = []
    @State private var isLoadingMapPlaceCandidates = false
    @State private var didLoadMapPlaceCandidates = false

    // ぴこり風カメラ(島が拡張してファインダーが開く)
    enum CaptureMode: String, CaseIterable, Identifiable {
        case normal = "通常", bereal = "BeReal", video = "動画"
        var id: String { rawValue }
    }
    enum FilmMode: String, CaseIterable, Identifiable {
        case film = "FILM"
        case dot = "DOT"
        case ascii = "ASC"

        var id: String { rawValue }

        var presets: [FilmPreset] {
            switch self {
            case .film:
                return [.standard, .color400, .chrome, .mono]
            case .dot:
                return [.ditherMono, .ditherPostcard, .ditherSepia, .ditherRiso, .ditherMuted, .ditherGame]
            case .ascii:
                return [.ascii]
            }
        }

        func contains(_ preset: FilmPreset) -> Bool {
            presets.contains(preset)
        }
    }
    @State private var finderOpen: Bool
    @State private var captureMode: CaptureMode = .normal
    @State private var camera = InstantCameraSession()
    @State private var cameraAuthorized = false
    @State private var cameraConfigured = false
    @State private var captureFlash = false
    @State private var processingCaptureCount = 0
    @State private var suppressFinderPreview = false
    // ファインダー展開量(0=閉, 1=開)の単一連続値。ドラッグ中は指追従、離したら1回だけアニメ。
    @State private var finderProgress: CGFloat
    @State private var cameraReveal: CGFloat        // カメラ映像の出現(黒パネルと分離)
    @State private var dragBaseProgress: CGFloat = 0
    @State private var isFinderDragging = false
    @State private var filmMode: FilmMode = .film
    @State private var filmPreset: FilmPreset = .standard
    @State private var filmGrainAmount = FilmPreset.defaultGrainAmount
    @State private var asciiFrame = ""
    @State private var ditherPreviewFrame: UIImage?
    @State private var viewfinderAspectRatio: CGFloat = 1
    @Namespace private var recordNamespace

    init(mode: PinFormMode, startsFinderOpen: Bool = false, onDismiss: (() -> Void)? = nil) {
        self.mode = mode
        self.startsFinderOpen = startsFinderOpen
        self.onDismiss = onDismiss
        _finderOpen = State(initialValue: startsFinderOpen)
        _finderProgress = State(initialValue: startsFinderOpen ? 1 : 0)
        _cameraReveal = State(initialValue: startsFinderOpen ? 1 : 0)
    }

    /// メモリ上の下書き写真。BeReal 風はペア(同じ pairId)で2枚持つ。
    struct DraftPhoto: Identifiable {
        let id = UUID()
        let image: UIImage
        var captureStyle: PhotoCaptureStyle = .single
        var pairId: UUID? = nil
        var originalData: Data? = nil                       // ライブラリ写真の元データ(メタ保持用)
        var exifCoordinate: CLLocationCoordinate2D? = nil   // 元写真のGPS
        var exifDate: Date? = nil                           // 元写真の撮影日時
        var isInstantFramed: Bool = false
        var isDithered: Bool = false
    }

    struct DraftAudioClip: Identifiable {
        let id = UUID()
        let fileName: String
        let duration: Double
    }

    private enum DraftArtifact: Identifiable {
        case photo(id: UUID, image: UIImage, isInstantFramed: Bool, isDithered: Bool)
        case dual(id: UUID, back: UIImage, front: UIImage, backIsDithered: Bool, frontIsDithered: Bool)
        case audio(id: String, duration: Double, isRecording: Bool)

        var id: String {
            switch self {
            case .photo(let id, _, _, _): "photo-\(id)"
            case .dual(let id, _, _, _, _): "dual-\(id)"
            case .audio(let id, _, _): "audio-\(id)"
            }
        }

        var title: String {
            switch self {
            case .photo: "写真"
            case .dual: "BeReal"
            case .audio(_, _, let isRecording): isRecording ? "録音中" : "環境音"
            }
        }
    }

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    private var hasRecordableContent: Bool {
        !draftPhotos.isEmpty ||
        !draftAudioClips.isEmpty ||
        !comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isProcessingCapture: Bool {
        processingCaptureCount > 0
    }

    private var draftArtifacts: [DraftArtifact] {
        var result: [DraftArtifact] = photoGroups.compactMap { group in
            if group.count == 2,
               let back = group.first(where: { $0.captureStyle == .dualBack }),
               let front = group.first(where: { $0.captureStyle == .dualFront }) {
                return .dual(id: back.pairId ?? back.id,
                             back: back.image,
                             front: front.image,
                             backIsDithered: back.isDithered,
                             frontIsDithered: front.isDithered)
            }
            if let photo = group.first {
                return .photo(id: photo.id,
                              image: photo.image,
                              isInstantFramed: photo.isInstantFramed,
                              isDithered: photo.isDithered)
            }
            return nil
        }

        for clip in draftAudioClips {
            result.append(.audio(id: clip.fileName, duration: clip.duration, isRecording: false))
        }
        return result
    }

    private var latestPhotoImage: UIImage? {
        draftPhotos.last?.image
    }

    var body: some View {
        GeometryReader { proxy in
            let panelHeight = islandHeight(in: proxy.size, progress: finderProgress)

            ZStack(alignment: .top) {
                Color(.systemBackground)
                    .ignoresSafeArea()
                    .onTapGesture { commentFocused = false }

                artifactStack(size: proxy.size, panelHeight: panelHeight)
                recordingRecord(size: proxy.size, panelHeight: panelHeight)

                cameraPanel(size: proxy.size, safeTop: proxy.safeAreaInsets.top, progress: finderProgress)
                floatingSaveButton(
                    size: proxy.size,
                    panelHeight: panelHeight,
                    safeTop: proxy.safeAreaInsets.top,
                    progress: finderProgress
                )
                VStack { Spacer(); commentSlot }
                VStack(spacing: 10) {
                    Spacer()
                    if !finderOpen {
                        if isProcessingCapture {
                            captureProcessingPill
                        }
                        nearbyGroupingTray
                    }
                    bottomBar
                }

                if captureFlash { Color.white.ignoresSafeArea() }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(finderDragGesture)
        }
        .onPreferenceChange(ViewfinderAspectPreferenceKey.self) { aspectRatio in
            guard aspectRatio.isFinite, aspectRatio > 0.2 else { return }
            viewfinderAspectRatio = aspectRatio
        }
        .task {
            await onAppear()
            Task { await refreshMapPlaceCandidates() }
            cameraAuthorized = await requestCameraPermission()
            if cameraAuthorized { prepareFinderPreview() }   // 事前起動でカメラ映像のラグを減らす
            if startsFinderOpen || finderOpen {
                openFinder()
            }
        }
        .onChange(of: pickerItems) { _, items in
            Task { await loadPickedPhotos(items) }
        }
        .onDisappear { camera.stop() }
        // 物理ボタン: primary=撮影 / secondary=フィルム切替
        .onCameraCaptureEvent(
            isEnabled: true,
            primaryAction: { event in if event.phase == .ended { onShutter() } },
            secondaryAction: { event in if event.phase == .ended { cycleFilmPreset() } }
        )
        .statusBarHidden(finderProgress > 0.05)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("閉じる") { commentFocused = false }
            }
        }
        .sheet(isPresented: $showArtifactList) {
            artifactList
        }
    }

    // MARK: - 制作物スタック

    private func artifactStack(size: CGSize, panelHeight: CGFloat) -> some View {
        let artifacts = draftArtifacts
        let y = artifactCenterY(size: size, panelHeight: panelHeight)

        return ZStack {
            if !artifacts.isEmpty {
                RoundedRectangle(cornerRadius: 999, style: .continuous)
                    .fill(.black.opacity(0.08))
                    .frame(width: min(size.width * 0.48, 188), height: 22)
                    .blur(radius: 10)
                    .offset(y: 92)
            }

            ForEach(Array(artifacts.enumerated()), id: \.element.id) { index, artifact in
                artifactCard(artifact)
                    .frame(width: artifactSize(for: artifact, in: size).width,
                           height: artifactSize(for: artifact, in: size).height)
                    .scaleEffect(stackScale(for: index, total: artifacts.count))
                    .overlay(alignment: .topTrailing) {
                        artifactRemoveButton(artifact)
                            .offset(x: 9, y: -9)
                    }
                    .rotationEffect(.degrees(rotation(for: index, total: artifacts.count)))
                    .offset(stackOffset(for: index, total: artifacts.count))
                    .zIndex(Double(index))
                    .transition(
                        .asymmetric(
                            insertion: .move(edge: .top).combined(with: .scale(scale: 0.92)).combined(with: .opacity),
                            removal: .scale(scale: 0.74).combined(with: .opacity)
                        )
                    )
            }
        }
        .frame(width: size.width, height: 270)
        .position(x: size.width / 2, y: y)
        .contentShape(Rectangle())
        .onLongPressGesture {
            if !artifacts.isEmpty { showArtifactList = true }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.78), value: artifacts.count)
    }

    @ViewBuilder
    private func recordingRecord(size: CGSize, panelHeight: CGFloat) -> some View {
        if recorder.isRecording {
            let recordSize = min(max(size.width * 0.56, 192), 230)
            VinylRecordView(isPlaying: true, labelImage: latestPhotoImage, size: recordSize)
                .matchedGeometryEffect(id: "ambient-record", in: recordNamespace)
                .shadow(color: .black.opacity(0.2), radius: 18, y: 10)
                .transition(
                    .asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal: .scale(scale: 0.34).combined(with: .opacity)
                    )
                )
                .position(
                    x: size.width - recordSize / 2 - 16,
                    y: artifactCenterY(size: size, panelHeight: panelHeight)
                )
                .animation(.spring(response: 0.5, dampingFraction: 0.82), value: recorder.isRecording)
        }
    }

    private func artifactCenterY(size: CGSize, panelHeight: CGFloat) -> CGFloat {
        let top = finderOpen ? panelHeight + 40 : 112
        let bottom = size.height - 245
        return min(max((top + bottom) / 2, top + 96), bottom)
    }

    private func artifactSize(for artifact: DraftArtifact, in size: CGSize) -> CGSize {
        let width = min(size.width * 0.58, 230)
        switch artifact {
        case .audio:
            let side = min(width, 128)
            return CGSize(width: side, height: side)
        case .dual:
            return CGSize(width: width, height: width * 1.14)
        case .photo:
            return CGSize(width: width, height: width * 0.82)
        }
    }

    private func stackDepth(for index: Int, total: Int) -> Int {
        max(0, total - 1 - index)
    }

    private func stackOffset(for index: Int, total: Int) -> CGSize {
        let depth = stackDepth(for: index, total: total)
        let offsets = [
            CGSize(width: 0, height: 0),
            CGSize(width: -22, height: 18),
            CGSize(width: 24, height: 22),
            CGSize(width: -10, height: 36),
            CGSize(width: 32, height: 8),
            CGSize(width: -30, height: 4)
        ]
        return offsets[min(depth, offsets.count - 1)]
    }

    private func stackScale(for index: Int, total: Int) -> CGFloat {
        let depth = stackDepth(for: index, total: total)
        let scales: [CGFloat] = [1, 0.97, 0.95, 0.93, 0.91, 0.9]
        return scales[min(depth, scales.count - 1)]
    }

    private func rotation(for index: Int, total: Int) -> Double {
        let depth = stackDepth(for: index, total: total)
        let rotations: [Double] = [-1.4, -6, 5.5, -2.5, 8, -7]
        return rotations[min(depth, rotations.count - 1)]
    }

    @ViewBuilder
    private func artifactCard(_ artifact: DraftArtifact) -> some View {
        switch artifact {
        case .photo(_, let image, _, let isDithered):
            Image(uiImage: image)
                .interpolation(isDithered ? .none : .high)
                .resizable()
                .scaledToFill()
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "photo.fill")
                        .font(.az(12, .bold))
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(.black.opacity(0.35), in: Circle())
                        .padding(8)
                }
                .shadow(color: .black.opacity(0.16), radius: 14, y: 8)

        case .dual(_, let back, let front, let backIsDithered, let frontIsDithered):
            DualPhotoView(back: back,
                          front: front,
                          backIsDithered: backIsDithered,
                          frontIsDithered: frontIsDithered)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    Text("BeReal")
                        .font(.az(11, .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.42), in: Capsule())
                        .padding(8)
                }
                .shadow(color: .black.opacity(0.16), radius: 14, y: 8)

        case .audio(let id, let duration, let isRecording):
            ZStack {
                VinylRecordView(isPlaying: isRecording, labelImage: latestPhotoImage, size: 112)
                    .matchedGeometryEffect(id: "ambient-record-\(id)", in: recordNamespace)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                Text("\(Int(duration))秒")
                    .font(.az(11, .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.5), in: Capsule())
                    .padding(.bottom, 4)
            }
            .shadow(color: .black.opacity(0.14), radius: 12, y: 8)
        }
    }

    private func artifactRemoveButton(_ artifact: DraftArtifact) -> some View {
        Button {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                removeArtifact(artifact)
            }
        } label: {
            Image(systemName: "xmark")
                .font(.az(11, .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(.black.opacity(0.58), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.85), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("削除")
    }

    private var artifactList: some View {
        NavigationStack {
            List {
                ForEach(draftArtifacts) { artifact in
                    HStack(spacing: 12) {
                        artifactListIcon(artifact)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(artifact.title)
                                .font(.az(17, .semibold))
                            if case .audio(_, let duration, let isRecording) = artifact {
                                Text(isRecording ? "録音中" : "\(Int(duration))秒")
                                    .font(.az(12))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle("制作物")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("閉じる") { showArtifactList = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    @ViewBuilder
    private func artifactListIcon(_ artifact: DraftArtifact) -> some View {
        switch artifact {
        case .photo(_, let image, _, let isDithered):
            Image(uiImage: image)
                .interpolation(isDithered ? .none : .high)
                .resizable()
                .scaledToFill()
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        case .dual(_, let back, _, let backIsDithered, _):
            Image(uiImage: back)
                .interpolation(backIsDithered ? .none : .high)
                .resizable()
                .scaledToFill()
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        case .audio:
            VinylRecordView(isPlaying: recorder.isRecording, labelImage: latestPhotoImage, size: 48)
        }
    }

    private var commentInput: some View {
        TextField("ひとこと(任意)", text: $comment, axis: .vertical)
            .focused($commentFocused)
            .submitLabel(.done)
            .onSubmit { commentFocused = false }
            .lineLimit(1...3)
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 44)
            .padding(.bottom, 118)
    }

    @ViewBuilder
    private var commentSlot: some View {
        if finderOpen {
            VStack(spacing: 8) {
                filmModeControl
                filmSwipeSelector
                filmGrainControl
            }
                .padding(.horizontal, 44)
                .padding(.bottom, 118)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
            commentInput
        }
    }

    private var groupingCandidates: PlaceGrouping.Candidates? {
        guard case .new(let lat, let lon) = mode else { return nil }
        let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        return PlaceGrouping.candidates(near: coord, places: allPlaces, pins: allPins)
    }

    private var visibleMapPlaceCandidates: [MapPlaceCandidate] {
        mapPlaceCandidates.filter { PlaceMatching.existingPlace(for: $0, in: allPlaces) == nil }
    }

    @ViewBuilder
    private var nearbyGroupingTray: some View {
        let cands = groupingCandidates
        let mapCandidates = visibleMapPlaceCandidates
        let hasNearbyCandidates = cands?.isEmpty == false || !mapCandidates.isEmpty
        let shouldShowTray = hasNearbyCandidates || isLoadingMapPlaceCandidates || didLoadMapPlaceCandidates
        if shouldShowTray {
            VStack(alignment: .leading, spacing: 7) {
                Label("近くにまとめる", systemImage: "mappin.and.ellipse")
                    .font(.az(10, .bold))
                    .foregroundStyle(.secondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        groupingChip(title: "単独", selected: groupTarget == .none) {
                            groupTarget = .none
                        }
                        ForEach((cands?.places ?? []).prefix(4)) { place in
                            groupingChip(
                                title: place.name.isEmpty ? "場所" : place.name,
                                selected: groupTarget == .place(place.id)
                            ) {
                                groupTarget = .place(place.id)
                            }
                        }
                        ForEach((cands?.looseNearbyPins ?? []).prefix(4)) { pin in
                            groupingChip(
                                title: pin.displayName,
                                selected: groupTarget == .pin(pin.id)
                            ) {
                                groupTarget = .pin(pin.id)
                            }
                        }
                        ForEach(mapCandidates.prefix(4)) { candidate in
                            groupingChip(
                                title: candidate.chipTitle,
                                selected: groupTarget == .mapPlace(candidate.id)
                            ) {
                                groupTarget = .mapPlace(candidate.id)
                            }
                        }
                        if isLoadingMapPlaceCandidates {
                            groupingStatusChip("周辺POI検索中")
                        } else if !hasNearbyCandidates {
                            groupingStatusChip("周辺POIなし")
                        }
                    }
                    .padding(.horizontal, 2)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 24)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func groupingChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.az(9, .bold))
                }
                Text(title)
                    .font(.az(11, selected ? .bold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .foregroundStyle(selected ? Color.white : Color.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func groupingStatusChip(_ title: String) -> some View {
        Text(title)
            .font(.az(11))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.quaternary, in: Capsule())
    }

    private var captureProcessingPill: some View {
        HStack(spacing: 7) {
            ProgressView()
                .controlSize(.mini)
            Text("現像中")
                .font(.az(11, .bold))
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.regularMaterial, in: Capsule())
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: - 島カメラUI

    private var finderDragGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                if !isFinderDragging {
                    isFinderDragging = true
                    dragBaseProgress = finderProgress
                    prepareFinderPreview()   // ドラッグ開始でカメラ起動
                }
                // 指の移動量に比例(下=開く)。連続値なので滑らか。
                let delta = value.translation.height / 300
                finderProgress = min(max(dragBaseProgress + delta, 0), 1)
                // ドラッグ中は黒パネルが十分開いてから映像を追従させる
                cameraReveal = min(max((finderProgress - 0.6) / 0.3, 0), 1)
            }
            .onEnded { value in
                isFinderDragging = false
                let predicted = value.predictedEndTranslation.height
                let shouldOpen: Bool
                if finderOpen {
                    shouldOpen = !(value.translation.height < -70 || predicted < -120)
                } else {
                    shouldOpen = value.translation.height > 72 || predicted > 130 || finderProgress > 0.5
                }
                setFinder(open: shouldOpen)
            }
    }

    /// 開閉を1回のアニメで確定(チラつき防止のため単一の駆動値を使う)。
    private func setFinder(open: Bool) {
        finderOpen = open
        if open {
            suppressFinderPreview = false
            prepareFinderPreview()
            // 黒パネルはバネで開き、映像は遅延なしで少しだけ柔らかく出す
            withAnimation(.spring(response: 0.27, dampingFraction: 0.8)) {
                finderProgress = 1
            }
            withAnimation(.easeIn(duration: 0.35)) {
                cameraReveal = 1
            }
        } else {
            // AVCaptureVideoPreviewLayer の残像を避けるため、映像を先に消してから黒パネルを畳む。
            withAnimation(.easeOut(duration: 0.12)) {
                cameraReveal = 0
            }
            withAnimation(.easeInOut(duration: 0.4)) {
                finderProgress = 0
            }
            Task {
                try? await Task.sleep(nanoseconds: 380_000_000)
                if !finderOpen { camera.stop() }
            }
        }
    }

    private func panelTopPadding(safeTop: CGFloat, progress: CGFloat) -> CGFloat {
        panelEdgeInset(safeTop: safeTop, progress: progress)
    }

    private func panelEdgeInset(safeTop: CGFloat, progress: CGFloat) -> CGFloat {
        lerp(max(10, safeTop * 0.18), 6, eased(progress))
    }

    private func eased(_ progress: CGFloat) -> CGFloat {
        let p = min(max(progress, 0), 1)
        return p * p * (3 - 2 * p)
    }

    private func lerp(_ start: CGFloat, _ end: CGFloat, _ progress: CGFloat) -> CGFloat {
        start + (end - start) * min(max(progress, 0), 1)
    }

    private func islandHeight(in size: CGSize, progress: CGFloat) -> CGFloat {
        let compact: CGFloat = 38
        let expanded = min(max(size.height * 0.49, 350), 438)
        return lerp(compact, expanded, eased(progress))
    }

    private func islandWidth(in size: CGSize, safeTop: CGFloat, progress: CGFloat) -> CGFloat {
        let edgeInset = panelEdgeInset(safeTop: safeTop, progress: progress)
        return lerp(132, max(size.width - edgeInset * 2, 132), eased(progress))
    }

    private func islandCornerRadius(safeTop: CGFloat, edgeInset: CGFloat, progress: CGFloat) -> CGFloat {
        let displayMatchedRadius = min(max(safeTop - edgeInset, 50), 58)
        return lerp(20, displayMatchedRadius, eased(progress))
    }

    private func cameraScreenCornerRadius(panelRadius: CGFloat, frameInset: CGFloat, progress: CGFloat) -> CGFloat {
        let insetMatchedRadius = max(6, panelRadius - frameInset)
        return lerp(6, insetMatchedRadius, eased(progress))
    }

    private func cameraViewfinderOpacity() -> CGFloat {
        min(max(cameraReveal, 0), 1)
    }

    private func cameraPanel(size: CGSize, safeTop: CGFloat, progress: CGFloat) -> some View {
        let smoothed = eased(progress)
        let height = islandHeight(in: size, progress: progress)
        let topPadding = panelTopPadding(safeTop: safeTop, progress: progress)
        let width = islandWidth(in: size, safeTop: safeTop, progress: progress)
        let cornerRadius = islandCornerRadius(safeTop: safeTop, edgeInset: topPadding, progress: progress)
        let cameraFrameInset: CGFloat = 14
        let cameraCornerRadius = cameraScreenCornerRadius(
            panelRadius: cornerRadius,
            frameInset: cameraFrameInset,
            progress: progress
        )
        let islandPocketHeight: CGFloat = lerp(0, max(44, safeTop - 12), smoothed)
        // cameraReveal は黒パネルとは別に、映像の出入りだけを制御する。
        let viewfinderOpacity = cameraViewfinderOpacity()

        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.black)

            if !suppressFinderPreview, progress > 0.01 {
                // 左右と下の黒フチ幅を揃え、内側角丸は外側角丸の中心に合わせる。
                cameraViewfinder(cornerRadius: cameraCornerRadius)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: cameraCornerRadius, style: .continuous))
                    .padding(.top, islandPocketHeight)
                    .padding(.horizontal, cameraFrameInset)
                    .padding(.bottom, cameraFrameInset)
                    .opacity(viewfinderOpacity)
            }
        }
        .frame(width: width, height: height)
        .padding(.top, topPadding)
        .frame(maxWidth: .infinity)
        .shadow(color: .black.opacity(lerp(0.16, 0.26, smoothed)), radius: lerp(8, 18, smoothed), y: lerp(3, 10, smoothed))
        .ignoresSafeArea(edges: .top)
    }

    private func cameraViewfinder(cornerRadius: CGFloat) -> some View {
        ZStack {
            if cameraAuthorized {
                ZStack {
                    InstantPreview(layer: camera.preview)
                        .modifier(FilmPreviewModifier(preset: filmPreset))
                        .overlay {
                            if filmPreset != .ascii && !filmPreset.isDithered {
                                FilmNoisePreviewOverlay(amount: filmGrainAmount)
                            }
                        }
                        .opacity(filmPreset == .ascii || filmPreset.isDithered ? 0 : 1)

                    if filmPreset == .ascii {
                        AsciiPreviewOverlay(text: asciiFrame)
                    } else if filmPreset.isDithered {
                        DitherPreviewOverlay(image: ditherPreviewFrame)
                    }
                }
                .background(.black)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "camera.fill")
                        .font(.az(22))
                    Text("カメラを許可")
                        .font(.az(12, .medium))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black)
            }

        }
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(.white.opacity(0.14), lineWidth: 1)
        }
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: ViewfinderAspectPreferenceKey.self,
                    value: max(proxy.size.width, 1) / max(proxy.size.height, 1)
                )
            }
        )
    }

    @ViewBuilder
    private func floatingSaveButton(size: CGSize, panelHeight: CGFloat, safeTop: CGFloat, progress: CGFloat) -> some View {
        HStack {
            Spacer()
            if hasRecordableContent && progress > 0.72 {
                saveButton
            }
        }
        .padding(.trailing, 24)
        .padding(.top, panelTopPadding(safeTop: safeTop, progress: progress) + panelHeight + 12)
        .opacity(progress)
        .allowsHitTesting(hasRecordableContent && progress > 0.72)
    }

    private var bottomBar: some View {
        Group {
            if finderOpen {
                HStack(spacing: 10) {
                    backButton
                    captureModePicker
                        .padding(.leading, 8)
                    Spacer(minLength: 8)
                    iconButton(systemName: "arrow.triangle.2.circlepath") { camera.flip() }
                    shutterButton
                }
            } else {
                HStack(spacing: 12) {
                    backButton
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 10, matching: .images) {
                        Image(systemName: "photo.on.rectangle")
                            .font(.az(20)).foregroundStyle(.primary)
                            .frame(width: 44, height: 44).background(.regularMaterial, in: Circle())
                    }
                    Button { toggleRecording() } label: {
                        Image(systemName: recorder.isRecording ? "stop.circle.fill" : "mic")
                            .font(.az(20)).foregroundStyle(recorder.isRecording ? .red : .primary)
                            .frame(width: 44, height: 44).background(.regularMaterial, in: Circle())
                    }
                    .disabled(!hasAudioPermission)
                    Spacer()
                    if hasRecordableContent {
                        saveButton
                    }
                    shutterButton
                }
            }
        }
        .padding(.horizontal, finderOpen ? 18 : 24)
        .padding(.bottom, 24)
        .animation(.spring(response: 0.35, dampingFraction: 0.88), value: finderOpen)
    }

    private var backButton: some View {
        Button { cancel() } label: {
            Image(systemName: "chevron.left")
                .font(.az(20, .semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(.regularMaterial, in: Circle())
        }
        .accessibilityLabel("戻る")
    }

    private var saveButton: some View {
        Button { save() } label: {
            Image(systemName: "checkmark")
                .font(.az(17, .bold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.tint, in: Circle())
        }
        .disabled(isSaving)
        .accessibilityLabel("保存")
    }

    private var captureModePicker: some View {
        HStack(spacing: 4) {
            ForEach(CaptureMode.allCases) { m in
                Button { captureMode = m } label: {
                    Text(m.rawValue)
                        .font(.az(11, captureMode == m ? .bold : .regular))
                        .foregroundStyle(captureMode == m ? Color.primary : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(captureMode == m ? AnyShapeStyle(.background) : AnyShapeStyle(.clear), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(m == .video)
                .opacity(m == .video ? 0.45 : 1)
            }
        }
        .padding(4)
        .background(.regularMaterial, in: Capsule())
    }

    private var filmSwipeSelector: some View {
        TabView(selection: Binding(
            get: { filmPreset },
            set: { selectFilmPreset($0) }
        )) {
            ForEach(filmMode.presets) { preset in
                filmCartridge(for: preset)
                    .tag(preset)
                    .frame(maxWidth: .infinity)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(height: 54)
        .shadow(color: .black.opacity(0.12), radius: 14, y: 7)
    }

    private var filmModeControl: some View {
        HStack(spacing: 4) {
            ForEach(FilmMode.allCases) { mode in
                Button { selectFilmMode(mode) } label: {
                    Text(mode.rawValue)
                        .font(.az(10, filmMode == mode ? .bold : .regular))
                        .foregroundStyle(filmMode == mode ? Color.primary : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            filmMode == mode ? AnyShapeStyle(.background) : AnyShapeStyle(.clear),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.08), radius: 10, y: 5)
    }

    private var filmGrainControl: some View {
        HStack(spacing: 8) {
            Image(systemName: filmPreset.isDithered ? "circle.grid.3x3.fill" : "sparkles")
                .font(.az(11, .bold))
                .frame(width: 18)

            Slider(value: Binding(
                get: { filmGrainAmount },
                set: { setFilmGrainAmount($0) }
            ), in: 0...1)

            Text(String(format: "%02d", Int(filmGrainAmount * 99)))
                .font(.az(9, .bold))
                .monospacedDigit()
                .frame(width: 22, alignment: .trailing)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.08), radius: 10, y: 5)
    }

    private func filmCartridge(for preset: FilmPreset) -> some View {
        let textColor = filmCartridgeTextColor(for: preset)

        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(filmCartridgeColor(for: preset))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(.white.opacity(0.92), lineWidth: 2)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .stroke(.black.opacity(0.28), lineWidth: 1)
                        .padding(3)
                }

            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(.white.opacity(0.9))
                .frame(width: 5)
                .padding(.vertical, 8)
                .padding(.leading, 11)

            VStack(spacing: 3) {
                HStack(spacing: 7) {
                    Text("X-HF")
                        .font(.az(8, .bold))
                        .tracking(0.8)
                    Text(filmCartridgeCode(for: preset))
                        .font(.az(8, .medium))
                    Spacer(minLength: 0)
                    Text(filmCartridgeISO(for: preset))
                        .font(.az(8, .bold))
                    Text(filmCartridgeProcess(for: preset))
                        .font(.az(8, .medium))
                }
                .foregroundStyle(textColor.opacity(0.72))

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: preset.symbolName)
                        .font(.az(12, .bold))
                        .foregroundStyle(textColor.opacity(0.9))

                    Text(preset.label)
                        .font(.az(preset.label.count > 7 ? 14 : 15, .bold))
                        .tracking(0.6)
                        .foregroundStyle(textColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)

                    Spacer(minLength: 0)

                    Text(filmCartridgeSubtitle(for: preset))
                        .font(.az(8, .semibold))
                        .tracking(0.5)
                        .foregroundStyle(textColor.opacity(0.72))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }

                HStack(spacing: 5) {
                    ForEach(Array(filmCartridgeChips(for: preset).enumerated()), id: \.offset) { _, color in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(color)
                            .frame(width: 14, height: 5)
                            .overlay {
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .stroke(textColor.opacity(0.32), lineWidth: 0.5)
                            }
                    }

                    Spacer(minLength: 0)

                    HStack(spacing: 2) {
                        ForEach(0..<12, id: \.self) { i in
                            Rectangle()
                                .fill(textColor.opacity(i.isMultiple(of: 3) ? 0.72 : 0.38))
                                .frame(width: i.isMultiple(of: 4) ? 2 : 1, height: i.isMultiple(of: 3) ? 8 : 5)
                        }
                    }

                    Text("36 EXP")
                        .font(.az(7, .bold))
                        .foregroundStyle(textColor.opacity(0.68))
                }
            }
            .padding(.leading, 28)
            .padding(.trailing, 14)
            .foregroundStyle(textColor)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 52)
        .padding(.horizontal, 2)
    }

    private func filmCartridgeColor(for preset: FilmPreset) -> Color {
        switch preset {
        case .standard:
            return Color(red: 0.18, green: 0.20, blue: 0.22)
        case .color400:
            return Color(red: 0.16, green: 0.93, blue: 0.25)
        case .chrome:
            return Color(red: 0.16, green: 0.24, blue: 0.86)
        case .mono:
            return Color(red: 0.92, green: 0.92, blue: 0.88)
        case .ascii:
            return Color(red: 0.035, green: 0.055, blue: 0.04)
        case .ditherMono:
            return Color(red: 0.86, green: 0.86, blue: 0.84)
        case .ditherPostcard:
            return Color(red: 0.85, green: 0.55, blue: 0.37)
        case .ditherSepia:
            return Color(red: 0.55, green: 0.42, blue: 0.26)
        case .ditherRiso:
            return Color(red: 0.18, green: 0.36, blue: 0.72)
        case .ditherMuted:
            return Color(red: 0.29, green: 0.48, blue: 0.58)
        case .ditherGame:
            return Color(red: 0.18, green: 0.30, blue: 0.12)
        }
    }

    private func filmCartridgeTextColor(for preset: FilmPreset) -> Color {
        switch preset {
        case .mono, .ditherMono:
            return .black.opacity(0.78)
        case .ascii:
            return Color(red: 0.76, green: 1.0, blue: 0.5)
        default:
            return .white
        }
    }

    private func filmCartridgeSubtitle(for preset: FilmPreset) -> String {
        switch preset {
        case .standard:
            return "DAYLIGHT"
        case .color400:
            return "COLOR NEG"
        case .chrome:
            return "SLIDE"
        case .mono:
            return "B&W"
        case .ascii:
            return "TEGAKI"
        case .ditherMono:
            return "1-BIT"
        case .ditherPostcard:
            return "DITHER"
        case .ditherSepia:
            return "DITHER"
        case .ditherRiso:
            return "RISO"
        case .ditherMuted:
            return "DITHER"
        case .ditherGame:
            return "DOT"
        }
    }

    private func filmCartridgeISO(for preset: FilmPreset) -> String {
        switch preset {
        case .standard:
            return "ISO 200"
        case .color400:
            return "ISO 400"
        case .chrome:
            return "ISO 100"
        case .mono:
            return "ISO 400"
        case .ascii:
            return "ISO 851"
        case .ditherMono:
            return "ISO 002"
        case .ditherPostcard:
            return "ISO 064"
        case .ditherSepia:
            return "ISO 064"
        case .ditherRiso:
            return "ISO 002"
        case .ditherMuted:
            return "ISO 064"
        case .ditherGame:
            return "ISO 004"
        }
    }

    private func filmCartridgeProcess(for preset: FilmPreset) -> String {
        switch preset {
        case .chrome:
            return "E-6"
        case .mono:
            return "B&W"
        case .ascii:
            return "TXT"
        case .ditherMono:
            return "1BIT"
        case .ditherGame:
            return "DMG"
        case .ditherPostcard, .ditherSepia, .ditherRiso, .ditherMuted:
            return "DITHER"
        default:
            return "C-41"
        }
    }

    private func filmCartridgeCode(for preset: FilmPreset) -> String {
        switch preset {
        case .standard:
            return "TCN-200"
        case .color400:
            return "RA-400"
        case .chrome:
            return "CR-100"
        case .mono:
            return "MN-400"
        case .ascii:
            return "TK-851"
        case .ditherMono:
            return "DT-1B"
        case .ditherPostcard:
            return "DT-PC"
        case .ditherSepia:
            return "DT-SP"
        case .ditherRiso:
            return "DT-RS"
        case .ditherMuted:
            return "DT-MT"
        case .ditherGame:
            return "DT-GB"
        }
    }

    private func filmCartridgeChips(for preset: FilmPreset) -> [Color] {
        switch preset {
        case .standard:
            return [
                Color(red: 0.92, green: 0.94, blue: 0.96),
                Color(red: 0.46, green: 0.56, blue: 0.62),
                Color(red: 0.18, green: 0.22, blue: 0.26)
            ]
        case .color400:
            return [
                Color(red: 1.0, green: 0.92, blue: 0.18),
                Color(red: 1.0, green: 0.32, blue: 0.18),
                Color(red: 0.13, green: 0.75, blue: 0.26)
            ]
        case .chrome:
            return [
                Color(red: 0.16, green: 0.84, blue: 1.0),
                Color(red: 0.94, green: 0.94, blue: 1.0),
                Color(red: 0.10, green: 0.17, blue: 0.62)
            ]
        case .mono:
            return [
                Color.black.opacity(0.78),
                Color.white.opacity(0.88),
                Color.gray.opacity(0.58)
            ]
        case .ascii:
            return [
                Color(red: 0.76, green: 1.0, blue: 0.5),
                Color(red: 0.98, green: 1.0, blue: 0.82),
                Color(red: 0.04, green: 0.06, blue: 0.04)
            ]
        case .ditherMono:
            return [
                Color(red: 0.96, green: 0.96, blue: 0.96),
                Color(red: 0.55, green: 0.55, blue: 0.55),
                Color(red: 0.06, green: 0.06, blue: 0.06)
            ]
        case .ditherPostcard:
            return [
                Color(red: 0.95, green: 0.91, blue: 0.82),
                Color(red: 0.85, green: 0.55, blue: 0.37),
                Color(red: 0.18, green: 0.16, blue: 0.20)
            ]
        case .ditherSepia:
            return [
                Color(red: 0.96, green: 0.93, blue: 0.85),
                Color(red: 0.55, green: 0.42, blue: 0.26),
                Color(red: 0.14, green: 0.09, blue: 0.07)
            ]
        case .ditherRiso:
            return [
                Color(red: 0.18, green: 0.36, blue: 0.72),
                Color(red: 0.95, green: 0.39, blue: 0.62),
                Color(red: 0.96, green: 0.94, blue: 0.89)
            ]
        case .ditherMuted:
            return [
                Color(red: 0.93, green: 0.91, blue: 0.85),
                Color(red: 0.50, green: 0.69, blue: 0.65),
                Color(red: 0.79, green: 0.64, blue: 0.29)
            ]
        case .ditherGame:
            return [
                Color(red: 0.61, green: 0.74, blue: 0.06),
                Color(red: 0.19, green: 0.38, blue: 0.19),
                Color(red: 0.06, green: 0.22, blue: 0.06)
            ]
        }
    }

    private var shutterButton: some View {
        Button { onShutter() } label: {
            ZStack {
                Circle().stroke(.primary, lineWidth: 4).frame(width: 72, height: 72)
                Circle().fill(.primary).frame(width: 58, height: 58)
            }
        }
    }

    private func iconButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.az(20))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(.regularMaterial, in: Circle())
        }
    }

    private func selectFilmPreset(_ preset: FilmPreset) {
        let changed = preset != filmPreset
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            filmMode = filmMode(for: preset)
            filmPreset = preset
        }
        if preset != .ascii { asciiFrame = "" }
        if changed { ditherPreviewFrame = nil }
        camera.setFilmPreset(preset)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func filmMode(for preset: FilmPreset) -> FilmMode {
        FilmMode.allCases.first(where: { $0.contains(preset) }) ?? .film
    }

    private func selectFilmMode(_ mode: FilmMode) {
        let nextPreset = mode.contains(filmPreset) ? filmPreset : mode.presets[0]
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            filmMode = mode
            filmPreset = nextPreset
        }
        if nextPreset != .ascii { asciiFrame = "" }
        ditherPreviewFrame = nil
        camera.setFilmPreset(nextPreset)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func setFilmGrainAmount(_ amount: Double) {
        let clamped = min(1, max(0, amount))
        filmGrainAmount = clamped
        ditherPreviewFrame = nil
        camera.setFilmGrainAmount(clamped)
    }

    /// secondary の物理入力では、Apple純正Photographic Stylesの代わりに独自フィルムを巡回する。
    private func cycleFilmPreset() {
        let presets = filmMode.presets
        if let i = presets.firstIndex(of: filmPreset) {
            selectFilmPreset(presets[(i + 1) % presets.count])
        } else {
            selectFilmPreset(presets[0])
        }
    }

    private func onShutter() {
        guard finderOpen else { openFinder(); return }
        AudioServicesPlaySystemSound(1108)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.easeOut(duration: 0.08)) { captureFlash = true }
        clearFlashAfterDelay()
        switch captureMode {
        case .normal: captureNormal()
        case .bereal: captureBeReal()
        case .video: break
        }
    }

    private func openFinder() { setFinder(open: true) }
    private func closeFinder() { setFinder(open: false) }

    private func prepareFinderPreview() {
        guard cameraAuthorized else { return }
        camera.onFilmPresetChange = { preset in
            Task { @MainActor in
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                    filmMode = filmMode(for: preset)
                    filmPreset = preset
                }
                if preset != .ascii { asciiFrame = "" }
                ditherPreviewFrame = nil
            }
        }
        camera.onAsciiFrameChange = { frame in
            Task { @MainActor in
                asciiFrame = frame
            }
        }
        camera.onDitherPreviewFrameChange = { image in
            Task { @MainActor in
                ditherPreviewFrame = image
            }
        }
        camera.setFilmGrainAmount(filmGrainAmount)
        camera.setFilmPreset(filmPreset)
        if !cameraConfigured {
            camera.configure()
            cameraConfigured = true
        }
        camera.start()
    }

    private func clearFlashAfterDelay() {
        Task {
            try? await Task.sleep(nanoseconds: 450_000_000)
            if captureFlash {
                withAnimation(.easeIn(duration: 0.15)) { captureFlash = false }
            }
        }
    }

    private func captureNormal() {
        let preset = filmPreset
        let grainAmount = filmGrainAmount
        let aspectRatio = viewfinderCaptureAspectRatio
        camera.capture { image in
            withAnimation(.easeIn(duration: 0.15)) { captureFlash = false }
            guard let image else { return }
            closeFinder()
            appendRenderedPhoto(image, preset: preset, grainAmount: grainAmount, viewfinderAspectRatio: aspectRatio)
        }
    }

    private func captureBeReal() {
        let preset = filmPreset
        let grainAmount = filmGrainAmount
        let aspectRatio = viewfinderCaptureAspectRatio
        camera.capture { back in
            guard let back else { withAnimation { captureFlash = false }; return }
            camera.flip()
            Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                camera.capture { front in
                    withAnimation(.easeIn(duration: 0.15)) { captureFlash = false }
                    closeFinder()
                    if let front {
                        appendRenderedDualPair(back: back, front: front, preset: preset, grainAmount: grainAmount, viewfinderAspectRatio: aspectRatio)
                    }
                    camera.flip()
                }
            }
        }
    }

    private var viewfinderCaptureAspectRatio: CGFloat {
        min(max(viewfinderAspectRatio, 0.35), 2.5)
    }

    private func appendRenderedPhoto(_ image: UIImage, preset: FilmPreset, grainAmount: Double, viewfinderAspectRatio: CGFloat) {
        processingCaptureCount += 1
        DispatchQueue.global(qos: .userInitiated).async {
            let visibleImage = ImageProcessing.croppedToAspectFill(image, aspectRatio: viewfinderAspectRatio)
            let rendered = preset.render(visibleImage, grainAmount: grainAmount)
            Task { @MainActor in
                let draft = DraftPhoto(image: rendered, isDithered: preset.isDithered)
                draftPhotos.append(draft)
                if coverPhotoId == nil { coverPhotoId = draft.id }
                checkFace(draft.image)
                processingCaptureCount = max(0, processingCaptureCount - 1)
            }
        }
    }

    private func appendRenderedDualPair(back: UIImage, front: UIImage, preset: FilmPreset, grainAmount: Double, viewfinderAspectRatio: CGFloat) {
        processingCaptureCount += 1
        DispatchQueue.global(qos: .userInitiated).async {
            let visibleBack = ImageProcessing.croppedToAspectFill(back, aspectRatio: viewfinderAspectRatio)
            let visibleFront = ImageProcessing.croppedToAspectFill(front, aspectRatio: viewfinderAspectRatio)
            let renderedBack = preset.render(visibleBack, grainAmount: grainAmount)
            let renderedFront = preset.render(visibleFront, grainAmount: grainAmount)
            Task { @MainActor in
                appendDualPair(back: renderedBack, front: renderedFront, isDithered: preset.isDithered)
                processingCaptureCount = max(0, processingCaptureCount - 1)
            }
        }
    }

    private func requestCameraPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    private var thumbStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(photoGroups.enumerated()), id: \.offset) { _, group in
                    Group {
                        if group.count == 2,
                           let back = group.first(where: { $0.captureStyle == .dualBack }),
                           let front = group.first(where: { $0.captureStyle == .dualFront }) {
                            DualPhotoView(back: back.image,
                                          front: front.image,
                                          backIsDithered: back.isDithered,
                                          frontIsDithered: front.isDithered)
                                .frame(width: 90, height: 110)
                        } else if let photo = group.first {
                            Image(uiImage: photo.image)
                                .interpolation(photo.isDithered ? .none : .high)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 90, height: 110)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        Button { removeGroup(group) } label: {
                            Image(systemName: "xmark.circle.fill").font(.az(20))
                                .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.5))
                        }.padding(4)
                    }
                }
            }
        }
    }

    // MARK: - 写真

    /// 表示単位:単独写真は1枚、BeReal ペアは2枚をまとめる。
    private var photoGroups: [[DraftPhoto]] {
        var result: [[DraftPhoto]] = []
        var seen: Set<UUID> = []
        for photo in draftPhotos {
            if let pid = photo.pairId {
                if seen.contains(pid) { continue }
                seen.insert(pid)
                result.append(draftPhotos.filter { $0.pairId == pid })
            } else {
                result.append([photo])
            }
        }
        return result
    }

    /// BeReal 風ペアを追加。背面を代表写真の既定にする。
    private func appendDualPair(back: UIImage, front: UIImage, isDithered: Bool = false) {
        let pairId = UUID()
        let backDraft = DraftPhoto(image: back, captureStyle: .dualBack, pairId: pairId, isDithered: isDithered)
        let frontDraft = DraftPhoto(image: front, captureStyle: .dualFront, pairId: pairId, isDithered: isDithered)
        draftPhotos.append(backDraft)
        draftPhotos.append(frontDraft)
        if coverPhotoId == nil { coverPhotoId = backDraft.id }
        checkFace(back)
        checkFace(front)
    }

    /// 撮り直し:そのグループ(単独/ペア)を下書きから削除。
    private func removeGroup(_ group: [PinFormView.DraftPhoto]) {
        let ids = Set(group.map { $0.id })
        draftPhotos.removeAll { ids.contains($0.id) }
        if let cover = coverPhotoId, ids.contains(cover) {
            coverPhotoId = draftPhotos.first?.id
        }
    }

    private func removeArtifact(_ artifact: DraftArtifact) {
        switch artifact {
        case .photo(let id, _, _, _):
            draftPhotos.removeAll { $0.id == id }
            if coverPhotoId == id { coverPhotoId = draftPhotos.first?.id }
        case .dual(let id, _, _, _, _):
            let removedIds = Set(draftPhotos.filter { $0.pairId == id }.map(\.id))
            draftPhotos.removeAll { $0.pairId == id }
            if let cover = coverPhotoId, removedIds.contains(cover) {
                coverPhotoId = draftPhotos.first?.id
            }
        case .audio(let id, _, _):
            draftAudioClips.removeAll { $0.fileName == id }
            MediaStore.delete(id)
        }
    }

    private func loadPickedPhotos(_ items: [PhotosPickerItem]) async {
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                let (coord, date) = ImageMetadata.read(from: data)
                let draft = DraftPhoto(image: image, originalData: data, exifCoordinate: coord, exifDate: date)
                draftPhotos.append(draft)
                if coverPhotoId == nil { coverPhotoId = draft.id }
                checkFace(image)
            }
        }
        pickerItems = []
    }

    /// 写真に顔があれば人物入力欄を出す。
    private func checkFace(_ image: UIImage) {
        guard !detectedFace else { return }
        Task { if await FaceDetection.containsFace(image) { detectedFace = true } }
    }

    private func addPersonName() {
        let name = newPersonName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !personNames.contains(name) else { return }
        personNames.append(name)
        newPersonName = ""
    }

    // MARK: - 音声

    private func toggleRecording() {
        withAnimation(.spring(response: 0.48, dampingFraction: 0.82)) {
            if recorder.isRecording {
                recorder.stop()
                if let clip = recorder.consumeRecording() {
                    draftAudioClips.append(DraftAudioClip(fileName: clip.fileName, duration: clip.duration))
                }
            } else {
                recorder.start()
            }
        }
    }

    // MARK: - 写っている人物

    @ViewBuilder
    private var personSection: some View {
        if detectedFace {
            Section {
                if !personNames.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(personNames, id: \.self) { name in
                                HStack(spacing: 4) {
                                    Text(name)
                                    Button { personNames.removeAll { $0 == name } } label: {
                                        Image(systemName: "xmark.circle.fill")
                                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                                }
                                .font(.az(12))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(.quaternary, in: Capsule())
                            }
                        }
                    }
                }
                HStack {
                    TextField("写っている人の名前", text: $newPersonName)
                        .onSubmit { addPersonName() }
                    Button("追加") { addPersonName() }
                        .disabled(newPersonName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Label("写っている人物", systemImage: "person.crop.circle")
            } footer: {
                Text("名前はタグに追加されます")
            }
        }
    }

    // MARK: - 近くの場所(まとめ)

    @ViewBuilder
    private var groupingSection: some View {
        if case .new(let lat, let lon) = mode {
            let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            let cands = PlaceGrouping.candidates(near: coord, places: allPlaces, pins: allPins)
            if !cands.isEmpty {
                Section {
                    groupRow(title: "単独で記録", subtitle: nil, selected: groupTarget == .none) {
                        groupTarget = .none
                    }
                    ForEach(cands.places) { place in
                        groupRow(title: place.name.isEmpty ? "(名称未設定の場所)" : place.name,
                                 subtitle: "この場所に追加",
                                 selected: groupTarget == .place(place.id)) {
                            groupTarget = .place(place.id)
                        }
                    }
                    ForEach(cands.looseNearbyPins) { p in
                        groupRow(title: p.displayName,
                                 subtitle: "このピンとまとめて新しい場所に",
                                 selected: groupTarget == .pin(p.id)) {
                            groupTarget = .pin(p.id)
                        }
                    }
                } header: {
                    Text("近くの場所(50m)")
                } footer: {
                    Text("同じお店・場所ならまとめられます")
                }
            }
        }
    }

    private func groupRow(title: String, subtitle: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    if let subtitle { Text(subtitle).font(.az(12)).foregroundStyle(.secondary) }
                }
                Spacer()
                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint) }
            }
        }
        .buttonStyle(.plain)
    }

    /// まとめ先を pin に適用。
    private func applyGrouping(to pin: Pin) {
        switch groupTarget {
        case .none:
            pin.rememberPlace(nil)
            break
        case .place(let id):
            if let place = allPlaces.first(where: { $0.id == id }) {
                pin.rememberPlace(place)
                pin.place = place
                place.deletedAt = nil
                place.updatedAt = Date()
            }
        case .pin(let id):
            if let other = allPins.first(where: { $0.id == id }) {
                let place = Place(name: newPlaceName(from: other), location: other.location, authorId: LocalIdentity.current)
                place.sourceKind = .nearbyPin
                context.insert(place)
                other.rememberPlace(place)
                other.place = place
                other.updatedAt = Date()
                pin.rememberPlace(place)
                pin.place = place
                place.updatedAt = Date()
            }
        case .mapPlace(let id):
            if let candidate = mapPlaceCandidates.first(where: { $0.id == id }) {
                if let place = PlaceMatching.existingPlace(for: candidate, in: allPlaces) {
                    pin.rememberPlace(place)
                    pin.place = place
                    place.deletedAt = nil
                    place.updatedAt = Date()
                    return
                }

                let place = Place(name: candidate.name, location: candidate.location, authorId: LocalIdentity.current)
                place.category = candidate.category
                place.sourceKind = .mapKitConfirmed
                place.mapItemIdentifier = candidate.mapItemIdentifier
                place.pointOfInterestCategory = candidate.pointOfInterestCategory
                place.phoneNumber = candidate.phoneNumber
                place.urlString = candidate.urlString
                context.insert(place)
                pin.rememberPlace(place)
                pin.place = place
            }
        }
    }

    private func newPlaceName(from pin: Pin) -> String {
        if let sub = pin.location.subLocality, !sub.isEmpty { return sub }
        let name = pin.displayName
        return name == "(無題)" ? "新しいスポット" : name
    }

    private func refreshMapPlaceCandidates() async {
        guard case .new(let lat, let lon) = mode else { return }
        isLoadingMapPlaceCandidates = true
        defer {
            isLoadingMapPlaceCandidates = false
            didLoadMapPlaceCandidates = true
        }
        let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        let candidates = await MapPlaceLookupService.candidates(near: coordinate)
        mapPlaceCandidates = candidates
    }

    // MARK: - ライフサイクル

    private func onAppear() async {
        hasAudioPermission = await recorder.requestPermission()
        if case .edit(let pinId) = mode {
            let descriptor = FetchDescriptor<Pin>(predicate: #Predicate { $0.id == pinId })
            if let pin = try? context.fetch(descriptor).first {
                editingPin = pin
                comment = pin.comment
                // 既存写真の編集 UI は次ステップ。今回は新規記録の写真追加が主。
            }
        }
    }

    private func cancel() {
        recorder.discard()
        for clip in draftAudioClips {
            MediaStore.delete(clip.fileName)
        }
        draftAudioClips.removeAll()
        finishAndDismiss()
    }

    // MARK: - 保存

    private func save() {
        isSaving = true
        switch mode {
        case .new(let latitude, let longitude):
            saveNew(latitude: latitude, longitude: longitude)
        case .edit:
            saveEdit()
        }
        finishAndDismiss()
    }

    private func finishAndDismiss() {
        if let onDismiss {
            onDismiss()
        } else {
            dismiss()
        }
    }

    private func saveNew(latitude: Double, longitude: Double) {
        // ② 元写真にGPS/日時があれば、それをピンの位置・記録日に採用(街歩き後のまとめ記録で正確に)
        var coord = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        if let withGPS = draftPhotos.first(where: { $0.exifCoordinate != nil })?.exifCoordinate {
            coord = withGPS
        }
        let createdDate = draftPhotos.compactMap { $0.exifDate }.min() ?? Date()

        let location = PlaceLocation(coordinate: coord)
        let pin = Pin(location: location, authorId: LocalIdentity.current, comment: comment)
        pin.createdAt = createdDate

        // 写真を保存して Photo を作成(① EXIFを保持/注入して互換に)
        var coverPhotoModelId: UUID?
        var aiImageEntries: [(draftId: UUID, data: Data)] = []
        for (index, draft) in draftPhotos.enumerated() {
            let result: (data: Data, size: CGSize)?
            if let original = draft.originalData {
                result = ImageMetadata.jpeg(fromData: original, coordinate: draft.exifCoordinate ?? coord, date: draft.exifDate ?? createdDate)
            } else {
                result = ImageMetadata.jpeg(fromImage: draft.image, coordinate: coord, date: createdDate)
            }
            guard let (data, size) = result,
                  let fileName = try? MediaStore.save(data, ext: "jpg") else { continue }
            let photo = Photo(fileName: fileName, width: Int(size.width), height: Int(size.height), order: index)
            photo.captureStyle = draft.captureStyle
            photo.pairId = draft.pairId
            photo.isDithered = draft.isDithered
            photo.pin = pin
            context.insert(photo)
            aiImageEntries.append((draft.id, data))
            if draft.id == coverPhotoId {
                coverPhotoModelId = photo.id
            }
        }
        pin.coverPhotoId = coverPhotoModelId

        // 音声を保存して AudioClip を作成
        for (index, draftAudio) in draftAudioClips.enumerated() {
            let clip = AudioClip(fileName: draftAudio.fileName, duration: draftAudio.duration, order: index)
            clip.pin = pin
            context.insert(clip)
        }

        // 人物名をタグに(AIラベリングはこれにマージする)
        pin.tags = personNames
        if !personNames.isEmpty { pin.tagsSource = .userEdited }

        context.insert(pin)

        // 近接まとめ(ユーザーが選んだ場合)
        applyGrouping(to: pin)
        try? context.save()

        // バックグラウンドで AI ラベリング + 逆ジオコーディング
        let aiImageDataList: [Data]
        if let coverPhotoId,
           let coverIndex = aiImageEntries.firstIndex(where: { $0.draftId == coverPhotoId }) {
            var orderedEntries = aiImageEntries
            let coverEntry = orderedEntries.remove(at: coverIndex)
            aiImageDataList = [coverEntry.data] + orderedEntries.map(\.data)
        } else {
            aiImageDataList = aiImageEntries.map(\.data)
        }
        runBackgroundEnrichment(for: pin, imageDataList: aiImageDataList, comment: aiContext(comment: comment, place: pin.place))
    }

    private func saveEdit() {
        guard let pin = editingPin else { return }
        pin.comment = comment
        pin.updatedAt = Date()
        try? context.save()
    }

    /// 保存後の付加処理(街歩きを止めないため非同期)。
    private func runBackgroundEnrichment(for pin: Pin, imageDataList: [Data], comment: String) {
        // AI ラベリング(独立タスク)
        Task {
            let labeler = LabelerFactory.make()
            if let suggestion = try? await labeler.suggestLabels(imageDataList: imageDataList, comment: comment) {
                pin.category = suggestion.category
                pin.categorySource = .ai
                pin.tags = TagMerge.merge(pin.tags, suggestion.tags)   // 人物名を保持しつつAIタグ追加
                pin.aiTitle = suggestion.title
                pin.flowerMeaning = suggestion.flowerMeaning
                pin.updatedAt = Date()
                try? context.save()
            }
        }
        // 逆ジオコーディング(独立タスク・AIに依存しない)
        Task {
            let filled = await GeocodingService.filledLocation(from: pin.location)
            pin.location = filled
            pin.updatedAt = Date()
            try? context.save()
        }
    }

    private func aiContext(comment: String, place: Place?) -> String {
        guard let place else { return comment }

        var facts: [String] = []
        if !place.name.isEmpty { facts.append("確定した場所: \(place.name)") }
        if let category = place.category { facts.append("場所カテゴリ: \(category.rawValue)") }
        if let poi = place.pointOfInterestCategory { facts.append("MapKitカテゴリ: \(poi)") }
        if let address = place.location.formattedAddress { facts.append("住所: \(address)") }
        guard !facts.isEmpty else { return comment }

        let trimmed = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return facts.joined(separator: "\n") }
        return ([trimmed] + facts).joined(separator: "\n")
    }
}

private struct FilmPreviewModifier: ViewModifier {
    let preset: FilmPreset

    func body(content: Content) -> some View {
        content
            .saturation(saturation)
            .contrast(contrast)
            .brightness(brightness)
            .overlay {
                tint
                    .opacity(tintOpacity)
                    .blendMode(tintBlendMode)
            }
            .overlay {
                GeometryReader { proxy in
                    RadialGradient(
                        colors: [.clear, .black.opacity(vignetteOpacity)],
                        center: .center,
                        startRadius: max(proxy.size.width, proxy.size.height) * 0.28,
                        endRadius: max(proxy.size.width, proxy.size.height) * 0.76
                    )
                    .blendMode(.multiply)
                }
            }
            .compositingGroup()
    }

    private var saturation: Double {
        switch preset {
        case .standard: 1.0
        case .color400: 1.14
        case .chrome: 0.84
        case .mono: 0.0
        case .ascii: 0.0
        case .ditherMono: 0.0
        case .ditherPostcard: 0.90
        case .ditherSepia: 0.55
        case .ditherRiso: 1.10
        case .ditherMuted: 0.78
        case .ditherGame: 0.30
        }
    }

    private var contrast: Double {
        switch preset {
        case .standard: 1.0
        case .color400: 1.08
        case .chrome: 1.22
        case .mono: 1.17
        case .ascii: 1.32
        case .ditherMono: 1.30
        case .ditherPostcard: 1.12
        case .ditherSepia: 1.18
        case .ditherRiso: 1.20
        case .ditherMuted: 1.10
        case .ditherGame: 1.25
        }
    }

    private var brightness: Double {
        switch preset {
        case .standard: 0
        case .color400: 0.012
        case .chrome: -0.012
        case .mono: 0.01
        case .ascii: -0.08
        case .ditherMono: 0.02
        case .ditherPostcard: 0.01
        case .ditherSepia: 0.0
        case .ditherRiso: 0.0
        case .ditherMuted: 0.0
        case .ditherGame: 0.0
        }
    }

    private var tint: Color {
        switch preset {
        case .standard: .clear
        case .color400: Color(red: 1.0, green: 0.62, blue: 0.24)
        case .chrome: Color(red: 0.34, green: 0.54, blue: 1.0)
        case .mono: Color(red: 0.96, green: 0.92, blue: 0.84)
        case .ascii: Color(red: 0.48, green: 1.0, blue: 0.34)
        case .ditherMono: Color(red: 0.96, green: 0.96, blue: 0.96)
        case .ditherPostcard: Color(red: 1.0, green: 0.70, blue: 0.40)
        case .ditherSepia: Color(red: 0.85, green: 0.60, blue: 0.35)
        case .ditherRiso: Color(red: 0.30, green: 0.45, blue: 1.0)
        case .ditherMuted: Color(red: 0.45, green: 0.62, blue: 0.60)
        case .ditherGame: Color(red: 0.50, green: 0.85, blue: 0.30)
        }
    }

    private var tintOpacity: Double {
        switch preset {
        case .standard: 0
        case .color400: 0.16
        case .chrome: 0.13
        case .mono: 0.06
        case .ascii: 0.16
        case .ditherMono: 0.05
        case .ditherPostcard: 0.12
        case .ditherSepia: 0.20
        case .ditherRiso: 0.10
        case .ditherMuted: 0.12
        case .ditherGame: 0.22
        }
    }

    private var tintBlendMode: BlendMode {
        switch preset {
        case .chrome: .softLight
        case .ascii: .screen
        case .ditherGame: .screen
        default: .overlay
        }
    }

    private var vignetteOpacity: Double {
        switch preset {
        case .standard: 0
        case .color400: 0.17
        case .chrome: 0.18
        case .mono: 0.22
        case .ascii: 0.30
        case .ditherMono: 0.20
        case .ditherPostcard: 0.18
        case .ditherSepia: 0.22
        case .ditherRiso: 0.12
        case .ditherMuted: 0.16
        case .ditherGame: 0.18
        }
    }
}

private struct AsciiPreviewOverlay: View {
    let text: String

    var body: some View {
        GeometryReader { proxy in
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            let rows = max(lines.count, 1)
            let columns = max(lines.map(\.count).max() ?? 1, 1)
            let sizeByWidth = proxy.size.width / CGFloat(columns) * 1.48
            let sizeByHeight = proxy.size.height / CGFloat(rows) * 0.9
            let fontSize = min(7.2, max(3.2, min(sizeByWidth, sizeByHeight)))

            Color.black
                .overlay {
                    if !text.isEmpty {
                        Text(verbatim: text)
                            .font(.kakutto(fontSize))
                            .lineSpacing(0)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Color(red: 0.78, green: 1.0, blue: 0.55))
                            .padding(.horizontal, 2)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    }
                }

        }
        .compositingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct FilmNoisePreviewOverlay: View {
    let amount: Double

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 0.12)) { timeline in
            Canvas { context, size in
                let grain = min(1, max(0, amount))
                guard grain > 0.01, size.width > 1, size.height > 1 else { return }

                var seed = UInt64(timeline.date.timeIntervalSinceReferenceDate * 10_000)
                seed ^= 0xA24BAED4963EE407
                let count = Int((size.width * size.height / 88) * (0.35 + grain * 1.35))
                let dotSize = CGFloat(1.0 + grain * 0.8)
                let lightOpacity = 0.014 + grain * 0.034
                let darkOpacity = lightOpacity * 0.82

                for _ in 0..<count {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    let x = CGFloat(seed & 0xffff) / 65_535 * size.width
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    let y = CGFloat(seed & 0xffff) / 65_535 * size.height
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    let color = (seed & 1) == 0
                        ? Color.white.opacity(lightOpacity)
                        : Color.black.opacity(darkOpacity)
                    var path = Path()
                    path.addRect(CGRect(x: x, y: y, width: dotSize, height: dotSize))
                    context.fill(path, with: .color(color))
                }
            }
            .blendMode(.overlay)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct DitherPreviewOverlay: View {
    let image: UIImage?

    var body: some View {
        GeometryReader { proxy in
            Color.black
                .overlay {
                    if let image {
                        Image(uiImage: image)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipped()
                    }
                }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct InstantPrintCard<Content: View>: View {
    var date: Date? = nil
    var caption: String? = nil
    private let content: Content

    init(date: Date? = nil, caption: String? = nil, @ViewBuilder content: () -> Content) {
        self.date = date
        self.caption = caption
        self.content = content()
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let sideInset = max(8, width * 0.055)
            let topInset = max(8, width * 0.055)
            let bottomInset = max(22, width * 0.19)
            let photoHeight = max(10, height - topInset - bottomInset)

            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.white)
                .overlay(alignment: .top) {
                    content
                        .frame(width: width - sideInset * 2, height: photoHeight)
                        .clipped()
                        // フィルムカメラ風の日付スタンプ(オレンジ)
                        .overlay(alignment: .bottomTrailing) {
                            if let date {
                                Text(Self.filmStamp(date))
                                    .font(.az(max(9, width * 0.042), .bold))
                                    .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.12))
                                    .shadow(color: .black.opacity(0.45), radius: 0.5)
                                    .padding(7)
                            }
                        }
                        .padding(.top, topInset)
                }
                // 下の白フチ:手書き風キャプション + ブランド
                .overlay(alignment: .bottom) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let caption, !caption.isEmpty {
                            Text(caption)
                                .font(.kakutto(max(14, width * 0.06)))
                                .foregroundStyle(.black.opacity(0.74))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                        Spacer(minLength: 0)
                        Text("TOCHIKAN")
                            .font(.az(max(7, width * 0.028), .semibold))
                            .tracking(1.6)
                            .foregroundStyle(.black.opacity(0.38))
                    }
                    .padding(.horizontal, sideInset)
                    .padding(.bottom, max(8, bottomInset * 0.3))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(.black.opacity(0.06), lineWidth: 1)
                }
                .frame(width: width, height: height)
        }
    }

    private static func filmStamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "''yy MM dd"
        return f.string(from: date)
    }
}
