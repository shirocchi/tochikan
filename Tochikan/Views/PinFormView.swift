import SwiftUI
import SwiftData
import PhotosUI
import CoreLocation
import AVFoundation
import AudioToolbox
import UIKit

// ViewfinderAspectPreferenceKey / FilmMode / フィルムプレビュー部品は FilmFinder.swift に共通化

/// 記録/編集フォーム(new/edit 共有)。
///
/// 入力は最小・任意:写真(カメラ/ライブラリ・複数・代表写真選択)、タイトル、メモ。
/// 保存時にバックグラウンドで AI ラベリング + 逆ジオコーディングを走らせる(街歩きを止めない)。
///
/// 次の小ステップで追加予定: Place 近接まとめ提案 / AI への画像入力(iOS 27)。
@MainActor
struct PinFormView: View {
    let mode: PinFormMode
    private let startsFinderOpen: Bool
    private let preferredPlaceId: UUID?
    private let onDismiss: (() -> Void)?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(filter: #Predicate<Place> { $0.deletedAt == nil }) private var allPlaces: [Place]
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil }) private var allPins: [Pin]

    /// まとめ先の選択。既定は単独(.none)。
    enum GroupTarget: Equatable { case none, place(UUID), pin(UUID), mapPlace(String) }
    @State private var groupTarget: GroupTarget = .none

    @State private var title = ""
    @State private var comment = ""
    @State private var draftPhotos: [DraftPhoto] = []
    @State private var coverPhotoId: UUID?

    @State private var pickerItems: [PhotosPickerItem] = []

    @State private var editingPin: Pin?
    @State private var isSaving = false
    @FocusState private var titleFocused: Bool

    @State private var mapPlaceCandidates: [MapPlaceCandidate] = []
    @State private var isLoadingMapPlaceCandidates = false
    @State private var didLoadMapPlaceCandidates = false

    @State private var finderOpen: Bool
    @State private var camera = InstantCameraSession()
    @State private var cameraAuthorized = false
    @State private var cameraConfigured = false
    @State private var captureFlash = false
    @State private var processingCaptureCount = 0
    @State private var suppressFinderPreview = false
    // ファインダー展開量(0=閉, 1=開)の単一連続値。ドラッグ中は指追従、離したら1回だけアニメ。
    @State private var finderProgress: CGFloat
    @State private var cameraReveal: CGFloat        // カメラ映像の出現(黒パネルと分離)
    @State private var presentationProgress: CGFloat = 0
    @State private var controlMorphProgress: CGFloat = 0
    @State private var isFinishing = false
    @State private var dragBaseProgress: CGFloat = 0
    @State private var isFinderDragging = false
    @State private var filmMode: FilmMode = .film
    @State private var filmPreset: FilmPreset = .standard
    @State private var filmGrainAmount = FilmPreset.defaultGrainAmount
    @State private var asciiFrame = ""
    @State private var ditherPreviewFrame: UIImage?
    @State private var viewfinderAspectRatio: CGFloat = VisitPhotoLayout.photoAspectRatio
    init(
        mode: PinFormMode,
        startsFinderOpen: Bool = false,
        preferredPlaceId: UUID? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.mode = mode
        let shouldStartFinderOpen: Bool
        if case .new = mode {
            shouldStartFinderOpen = true
        } else {
            shouldStartFinderOpen = startsFinderOpen
        }

        self.startsFinderOpen = shouldStartFinderOpen
        self.preferredPlaceId = preferredPlaceId
        self.onDismiss = onDismiss
        _groupTarget = State(initialValue: preferredPlaceId.map(GroupTarget.place) ?? .none)
        _finderOpen = State(initialValue: false)
        _finderProgress = State(initialValue: 0)
        _cameraReveal = State(initialValue: 0)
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

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    private var isCaptureStage: Bool {
        !isEditing && draftPhotos.isEmpty
    }

    private var hasRecordableContent: Bool {
        !draftPhotos.isEmpty ||
        !trimmedTitle.isEmpty ||
        !comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isProcessingCapture: Bool {
        processingCaptureCount > 0
    }

    private var coverDraftPhoto: DraftPhoto? {
        if let coverPhotoId,
           let photo = draftPhotos.first(where: { $0.id == coverPhotoId }) {
            return photo
        }
        return draftPhotos.last
    }

    var body: some View {
        GeometryReader { proxy in
            let captureSafeTop = captureTopInset(from: proxy)
            let captureSafeBottom: CGFloat = 0
            let panelHeight = islandHeight(in: proxy.size, safeTop: captureSafeTop, progress: finderProgress)
            let shellProgress = eased(presentationProgress)

            ZStack(alignment: .top) {
                Color(.systemBackground)
                    .opacity(shellProgress)
                    .ignoresSafeArea()
                    .onTapGesture {
                        titleFocused = false
                    }

                cameraPanel(size: proxy.size, safeTop: captureSafeTop, progress: finderProgress)
                    .opacity(shellProgress)
                finderAttachedSurface(size: proxy.size,
                                      safeTop: captureSafeTop,
                                      safeBottom: captureSafeBottom,
                                      panelHeight: panelHeight,
                                      presentationProgress: presentationProgress,
                                      controlMorphProgress: controlMorphProgress)

                if captureFlash { Color.white.ignoresSafeArea() }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(finderDragGesture)
        }
        .ignoresSafeArea(.container, edges: .all)
        .allowsHitTesting(!isFinishing)
        .onPreferenceChange(ViewfinderAspectPreferenceKey.self) { aspectRatio in
            guard aspectRatio.isFinite, aspectRatio > 0.2 else { return }
            viewfinderAspectRatio = aspectRatio
        }
        .onAppear {
            startPresentationAnimation()
        }
        .task {
            if startsFinderOpen {
                openFinder()
            }
            await onAppear()
            Task { await refreshMapPlaceCandidates() }
            cameraAuthorized = await requestCameraPermission()
            if cameraAuthorized { prepareFinderPreview() }   // 事前起動でカメラ映像のラグを減らす
            if startsFinderOpen {
                openFinder()
            }
        }
        .onChange(of: pickerItems) { _, items in
            Task { await loadPickedPhotos(items) }
        }
        .onDisappear { camera.stop() }
        // 物理ボタン: primary=撮影
        .onCameraCaptureEvent(
            isEnabled: true,
            primaryAction: { event in if event.phase == .ended { onShutter() } },
            secondaryAction: { _ in }
        )
        .statusBarHidden(finderProgress > 0.05)
        .withGlobalKeyboardToolbar()
    }

    private func captureTopInset(from proxy: GeometryProxy) -> CGFloat {
        let windowTop = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }?
            .safeAreaInsets.top ?? 0

        return max(proxy.safeAreaInsets.top, windowTop)
    }

    private func startPresentationAnimation() {
        guard presentationProgress == 0 else { return }
        withAnimation(.spring(response: 0.52, dampingFraction: 0.88)) {
            presentationProgress = 1
        }
        withAnimation(.easeInOut(duration: 0.72).delay(0.06)) {
            controlMorphProgress = 1
        }
    }

    private func finderAttachedSurface(
        size: CGSize,
        safeTop: CGFloat,
        safeBottom: CGFloat,
        panelHeight: CGFloat,
        presentationProgress: CGFloat,
        controlMorphProgress: CGFloat
    ) -> some View {
        let top = sheetTopY(size: size,
                            safeTop: safeTop,
                            panelHeight: panelHeight,
                            presentationProgress: presentationProgress)
        let contentProgress = eased(presentationProgress)

        return VStack(spacing: 0) {
            Color.clear
                .frame(height: top)

            ZStack(alignment: .top) {
                sheetBackground(progress: contentProgress)

                if isCaptureStage || isFinishing {
                    captureSheetContent(safeBottom: safeBottom,
                                        sheetProgress: contentProgress,
                                        morphProgress: controlMorphProgress)
                        .transition(.opacity)
                } else {
                    detailSheetContent(safeBottom: safeBottom)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: size.width, height: size.height + safeBottom, alignment: .top)
        .animation(.spring(response: 0.36, dampingFraction: 0.84), value: finderProgress)
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: presentationProgress)
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: isCaptureStage)
        .ignoresSafeArea(edges: .bottom)
    }

    private func sheetBackground(progress: CGFloat) -> some View {
        let progress = min(max(progress, 0), 1)
        let radius = lerp(TochikanDesign.Radius.navigationSheet, 0, progress)
        let borderOpacity = lerp(0.08, 0, progress)
        let shadowOpacity = lerp(0.16, 0, progress)
        let shadowRadius = lerp(18, 0, progress)
        let shadowY = lerp(-4, 0, progress)
        let bottomOverlap = lerp(44, 0, progress)

        return UnevenRoundedRectangle(topLeadingRadius: radius,
                                      bottomLeadingRadius: 0,
                                      bottomTrailingRadius: 0,
                                      topTrailingRadius: radius,
                                      style: .continuous)
            .fill(Color(.systemBackground))
            .overlay {
                UnevenRoundedRectangle(topLeadingRadius: radius,
                                       bottomLeadingRadius: 0,
                                       bottomTrailingRadius: 0,
                                       topTrailingRadius: radius,
                                       style: .continuous)
                    .stroke(.primary.opacity(borderOpacity), lineWidth: 1)
            }
            .shadow(color: .black.opacity(shadowOpacity), radius: shadowRadius, x: 0, y: shadowY)
            .background(alignment: .bottom) {
                Color(.systemBackground)
                    .frame(height: bottomOverlap)
                    .offset(y: bottomOverlap)
            }
    }

    private func sheetTopY(
        size: CGSize,
        safeTop: CGFloat,
        panelHeight: CGFloat,
        presentationProgress: CGFloat
    ) -> CGFloat {
        let finderBottom = panelTopPadding(safeTop: safeTop, progress: finderProgress) + panelHeight
        let attachedTop = min(max(finderBottom - 1, max(44, safeTop * 0.45)), size.height - 160)
        let navigationSheetTop = max(attachedTop, size.height - 80)
        return lerp(navigationSheetTop, attachedTop, eased(presentationProgress))
    }

    private func captureSheetContent(safeBottom: CGFloat, sheetProgress: CGFloat, morphProgress: CGFloat) -> some View {
        let sheetProgress = min(max(sheetProgress, 0), 1)
        let morphProgress = min(max(morphProgress, 0), 1)
        let navigationPose = sheetProgress < 0.08 && morphProgress < 0.35
        let controlHeight = lerp(58, 86, morphProgress)
        let bottomPadding = lerp(max(2, safeBottom * 0.1),
                                 max(22, safeBottom + 14),
                                 sheetProgress)

        return VStack(spacing: 0) {
            if !navigationPose {
                Spacer(minLength: 18)
            }

            if isProcessingCapture {
                ProgressView()
                    .controlSize(.regular)
                    .opacity(sheetProgress)
                    .padding(.bottom, 18)
            }

            HStack(alignment: .center, spacing: 0) {
                captureControlSlot(height: controlHeight) {
                    Button { cancel() } label: {
                        CaptureMorphingSymbolIcon(from: "map",
                                                  to: "xmark",
                                                  progress: morphProgress)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("閉じる")
                    .contentShape(Rectangle())
                }

                captureControlSlot(height: controlHeight) {
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 10, matching: .images) {
                        CaptureMorphingSymbolIcon(from: "list.bullet.rectangle",
                                                  to: "photo.on.rectangle",
                                                  progress: morphProgress)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("写真を選ぶ")
                    .contentShape(Rectangle())
                }

                captureControlSlot(height: controlHeight) {
                    Button { onShutter() } label: {
                        CaptureSheetShutter(isProcessing: isProcessingCapture, morphProgress: morphProgress)
                    }
                    .buttonStyle(.plain)
                    .disabled(isProcessingCapture)
                    .accessibilityLabel("撮影")
                    .contentShape(Rectangle())
                }

                captureControlSlot(height: controlHeight) {
                    Button { camera.flip() } label: {
                        CaptureMorphingSymbolIcon(from: "clock.arrow.circlepath",
                                                  to: "arrow.triangle.2.circlepath",
                                                  progress: morphProgress)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("カメラを反転")
                    .contentShape(Rectangle())
                }

                captureControlSlot(height: controlHeight) {
                    Color.clear
                }
            }
            .frame(maxWidth: 400)
            .padding(.horizontal, 26)
            .padding(.top, navigationPose ? 6 : 0)
            .padding(.bottom, navigationPose ? 0 : bottomPadding)
        }
    }

    private func captureControlSlot<Content: View>(
        height: CGFloat,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .frame(maxWidth: .infinity)
            .frame(height: height)
    }

    private func detailSheetContent(safeBottom: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Button { cancel() } label: {
                    CaptureSheetIcon(systemImage: "xmark", compact: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("閉じる")

                if let coverDraftPhoto {
                    Image(uiImage: coverDraftPhoto.image)
                        .interpolation(coverDraftPhoto.isDithered ? .none : .high)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Text(selectedPlaceLine)
                    .font(.az(13, .bold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer(minLength: 0)

                Button { save() } label: {
                    Image(systemName: "checkmark")
                        .font(.az(17, .bold))
                        .foregroundStyle(.black)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .disabled(!hasRecordableContent || isSaving)
                .opacity(hasRecordableContent ? 1 : 0.38)
                .accessibilityLabel("保存")
            }

            VStack(alignment: .leading, spacing: 10) {
                TextField("タイトル", text: $title)
                    .focused($titleFocused)
                    .submitLabel(.done)
                    .onSubmit { titleFocused = false }
                    .font(.az(22, .bold))
                    .textInputAutocapitalization(.never)
                    .padding(.vertical, 4)

                Rectangle()
                    .fill(Color.black.opacity(0.1))
                    .frame(height: 1)
            }

            placePickerStrip

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
        .padding(.bottom, max(22, safeBottom + 14))
    }

    private var selectedPlaceLine: String {
        switch groupTarget {
        case .none:
            return "単独で記録"
        case .place(let id):
            return allPlaces.first(where: { $0.id == id })?.name.nonEmpty ?? "この場所に記録"
        case .pin(let id):
            return allPins.first(where: { $0.id == id })?.displayName ?? "近くのvisitにまとめる"
        case .mapPlace(let id):
            return mapPlaceCandidates.first(where: { $0.id == id })?.name ?? "周辺の場所に記録"
        }
    }

    private var placePickerStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label("場所", systemImage: "mappin.and.ellipse")
                    .font(.az(13, .bold))
                Spacer()
                if isLoadingMapPlaceCandidates {
                    ProgressView()
                        .controlSize(.mini)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    placeChoiceCard(
                        title: "単独",
                        subtitle: "場所に紐付けない",
                        systemImage: "mappin.slash",
                        selected: groupTarget == .none
                    ) {
                        groupTarget = .none
                    }

                    if let selectedGroupPlace,
                       groupingCandidates?.places.contains(where: { $0.id == selectedGroupPlace.id }) != true {
                        placeChoiceCard(
                            title: selectedGroupPlace.name.nonEmpty ?? "この場所",
                            subtitle: "チェックイン先",
                            systemImage: "checkmark.circle.fill",
                            selected: true
                        ) {
                            groupTarget = .place(selectedGroupPlace.id)
                        }
                    }

                    ForEach((groupingCandidates?.places ?? []).prefix(4)) { place in
                        placeChoiceCard(
                            title: place.name.nonEmpty ?? "場所",
                            subtitle: "近くの保存済み",
                            systemImage: "building.2",
                            selected: groupTarget == .place(place.id)
                        ) {
                            groupTarget = .place(place.id)
                        }
                    }

                    ForEach(visibleMapPlaceCandidates.prefix(6)) { candidate in
                        placeChoiceCard(
                            title: candidate.name,
                            subtitle: "\(Int(candidate.distanceMeters.rounded()))m ・ 周辺POI",
                            systemImage: "map",
                            selected: groupTarget == .mapPlace(candidate.id)
                        ) {
                            groupTarget = .mapPlace(candidate.id)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func placeChoiceCard(
        title: String,
        subtitle: String,
        systemImage: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.az(15, .bold))
                    .foregroundStyle(selected ? .white : .black)
                    .frame(width: 30, height: 30)
                    .background(selected ? Color.white.opacity(0.14) : Color.black.opacity(0.05), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.az(13, .bold))
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.az(11))
                        .foregroundStyle(selected ? .white.opacity(0.72) : .secondary)
                        .lineLimit(1)
                }
            }
            .foregroundStyle(selected ? .white : .black)
            .padding(.horizontal, 12)
            .frame(width: 176, height: 58, alignment: .leading)
            .background(selected ? Color.black : Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(selected ? Color.black : Color.black.opacity(0.12), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }

    private var groupingCandidates: PlaceGrouping.Candidates? {
        guard case .new(let lat, let lon) = mode else { return nil }
        let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        return PlaceGrouping.candidates(near: coord, places: allPlaces, pins: allPins)
    }

    private var visibleMapPlaceCandidates: [MapPlaceCandidate] {
        mapPlaceCandidates.filter { PlaceMatching.existingPlace(for: $0, in: allPlaces) == nil }
    }

    private var selectedGroupPlace: Place? {
        guard case .place(let id) = groupTarget else { return nil }
        return allPlaces.first { $0.id == id }
    }

    // MARK: - 島カメラUI

    private var finderDragGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard !isFinishing else { return }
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
                guard !isFinishing else { return }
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

    private var finderFrameInset: CGFloat { 14 }

    private func islandHeight(in size: CGSize, safeTop: CGFloat, progress: CGFloat) -> CGFloat {
        let compact: CGFloat = 38
        let expandedEdgeInset = panelEdgeInset(safeTop: safeTop, progress: 1)
        let expandedWidth = max(size.width - expandedEdgeInset * 2, 132)
        let finderWidth = max(expandedWidth - finderFrameInset * 2, 1)
        let islandPocketHeight = max(44, safeTop - 12)
        let targetHeight = finderWidth / VisitPhotoLayout.photoAspectRatio + islandPocketHeight + finderFrameInset
        let expanded = min(max(targetHeight, 350), max(size.height - 128, 350))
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
        let height = islandHeight(in: size, safeTop: safeTop, progress: progress)
        let topPadding = panelTopPadding(safeTop: safeTop, progress: progress)
        let width = islandWidth(in: size, safeTop: safeTop, progress: progress)
        let cornerRadius = islandCornerRadius(safeTop: safeTop, edgeInset: topPadding, progress: progress)
        let cameraFrameInset = finderFrameInset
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
                VStack(spacing: 0) {
                    cameraViewfinder(cornerRadius: cameraCornerRadius)
                        .aspectRatio(VisitPhotoLayout.photoAspectRatio, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: cameraCornerRadius, style: .continuous))
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
        FilmViewfinder(
            camera: camera,
            cameraAuthorized: cameraAuthorized,
            filmPreset: filmPreset,
            filmGrainAmount: filmGrainAmount,
            asciiFrame: asciiFrame,
            ditherPreviewFrame: ditherPreviewFrame,
            cornerRadius: cornerRadius
        )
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
        captureNormal()
    }

    private func openFinder() { setFinder(open: true) }

    private func prepareFinderPreview() {
        guard cameraAuthorized else { return }
        camera.allowsFilmControls = false
        camera.onFilmPresetChange = nil
        camera.onAsciiFrameChange = nil
        camera.onDitherPreviewFrameChange = nil
        filmMode = .film
        filmPreset = .standard
        asciiFrame = ""
        ditherPreviewFrame = nil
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
            appendRenderedPhoto(image, preset: preset, grainAmount: grainAmount, viewfinderAspectRatio: aspectRatio)
        }
    }

    private var viewfinderCaptureAspectRatio: CGFloat {
        let aspect = viewfinderAspectRatio.isFinite && viewfinderAspectRatio > 0.2
            ? viewfinderAspectRatio
            : VisitPhotoLayout.photoAspectRatio
        return min(max(aspect, 0.35), 2.5)
    }

    private func appendRenderedPhoto(_ image: UIImage, preset: FilmPreset, grainAmount: Double, viewfinderAspectRatio: CGFloat) {
        processingCaptureCount += 1
        DispatchQueue.global(qos: .userInitiated).async {
            let visibleImage = ImageProcessing.croppedToAspectFill(image, aspectRatio: viewfinderAspectRatio)
            let rendered = preset.render(visibleImage, grainAmount: grainAmount)
            Task { @MainActor in
                let draft = DraftPhoto(image: rendered, isDithered: preset.isDithered)
                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                    draftPhotos.append(draft)
                    if coverPhotoId == nil { coverPhotoId = draft.id }
                    processingCaptureCount = max(0, processingCaptureCount - 1)
                }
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

    private func loadPickedPhotos(_ items: [PhotosPickerItem]) async {
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                let (coord, date) = ImageMetadata.read(from: data)
                let normalizedImage = ImageProcessing.croppedToAspectFill(image, aspectRatio: VisitPhotoLayout.photoAspectRatio)
                let draft = DraftPhoto(image: normalizedImage, originalData: data, exifCoordinate: coord, exifDate: date)
                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                    draftPhotos.append(draft)
                    if coverPhotoId == nil { coverPhotoId = draft.id }
                }
            }
        }
        pickerItems = []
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
                let place = PlaceResolver.resolveOrCreate(from: candidate, in: allPlaces, context: context)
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
        if case .edit(let pinId) = mode {
            let descriptor = FetchDescriptor<Pin>(predicate: #Predicate { $0.id == pinId })
            if let pin = try? context.fetch(descriptor).first {
                editingPin = pin
                title = pin.aiTitle ?? ""
                comment = pin.comment
                // 既存写真の編集 UI は次ステップ。今回は新規記録の写真追加が主。
            }
        }
    }

    private func cancel() {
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
        guard !isFinishing else { return }
        isFinishing = true
        titleFocused = false

        withAnimation(.easeOut(duration: 0.12)) {
            cameraReveal = 0
        }
        withAnimation(.easeInOut(duration: 0.16)) {
            controlMorphProgress = 0
        }
        withAnimation(.easeOut(duration: 0.16)) {
            presentationProgress = 0
        }

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 170_000_000)
            camera.stop()
            if let onDismiss {
                onDismiss()
            } else {
                dismiss()
            }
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
        pin.aiTitle = trimmedTitle.isEmpty ? nil : trimmedTitle

        // 写真を保存して Photo を作成(① EXIFを保持/注入して互換に)
        var coverPhotoModelId: UUID?
        var aiImageEntries: [(draftId: UUID, data: Data)] = []
        for (index, draft) in draftPhotos.enumerated() {
            let result: (data: Data, size: CGSize)?
            if let original = draft.originalData {
                result = ImageMetadata.jpeg(
                    fromImage: draft.image,
                    preservingMetadataFrom: original,
                    coordinate: draft.exifCoordinate ?? coord,
                    date: draft.exifDate ?? createdDate
                )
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

        context.insert(pin)

        // 近接まとめ(ユーザーが選んだ場合)
        applyGrouping(to: pin)
        try? context.save()
        CloudKitSyncService.scheduleAfterLocalSave(context: context)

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
        runBackgroundEnrichment(for: pin, imageDataList: aiImageDataList, comment: aiContext(title: title, comment: comment, place: pin.place))
    }

    private func saveEdit() {
        guard let pin = editingPin else { return }
        pin.aiTitle = trimmedTitle.isEmpty ? nil : trimmedTitle
        pin.comment = comment
        pin.updatedAt = Date()
        try? context.save()
        CloudKitSyncService.scheduleAfterLocalSave(context: context)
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
                if (pin.aiTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    pin.aiTitle = suggestion.title
                }
                pin.flowerMeaning = suggestion.flowerMeaning
                pin.updatedAt = Date()
                try? context.save()
                CloudKitSyncService.scheduleAfterLocalSave(context: context)
            }
        }
        // 逆ジオコーディング(独立タスク・AIに依存しない)
        Task {
            let filled = await GeocodingService.filledLocation(from: pin.location)
            pin.location = filled
            pin.updatedAt = Date()
            try? context.save()
            CloudKitSyncService.scheduleAfterLocalSave(context: context)
        }
    }

    private func aiContext(title: String, comment: String, place: Place?) -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let comment = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        var base: [String] = []
        if !title.isEmpty { base.append("タイトル: \(title)") }
        if !comment.isEmpty { base.append(comment) }

        guard let place else { return base.joined(separator: "\n") }

        var facts: [String] = []
        if !place.name.isEmpty { facts.append("確定した場所: \(place.name)") }
        if let category = place.category { facts.append("場所カテゴリ: \(category.rawValue)") }
        if let poi = place.pointOfInterestCategory { facts.append("MapKitカテゴリ: \(poi)") }
        if let address = place.location.formattedAddress { facts.append("住所: \(address)") }
        guard !facts.isEmpty else { return base.joined(separator: "\n") }

        return (base + facts).joined(separator: "\n")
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

private struct CaptureSheetIcon: View {
    let systemImage: String
    var compact = false
    var initialSystemImage: String? = nil

    @State private var displayedSystemImage: String
    @State private var rotationDegrees: Double = 0
    @State private var verticalOffset: CGFloat = 0
    @State private var scale: CGFloat = 1
    @State private var opacity: Double = 1
    @State private var flipTask: Task<Void, Never>?

    nonisolated init(systemImage: String, compact: Bool = false, initialSystemImage: String? = nil) {
        self.systemImage = systemImage
        self.compact = compact
        self.initialSystemImage = initialSystemImage
        _displayedSystemImage = State(initialValue: initialSystemImage ?? systemImage)
    }

    var body: some View {
        Image(systemName: displayedSystemImage)
            .font(.az(compact ? 17 : 20, .semibold))
            .foregroundStyle(.black)
            .opacity(opacity)
            .scaleEffect(scale)
            .offset(y: verticalOffset)
            .rotation3DEffect(.degrees(rotationDegrees),
                              axis: (x: 0, y: 1, z: 0),
                              perspective: 0.55)
            .frame(width: compact ? 44 : 58, height: compact ? 44 : 58)
            .onAppear {
                guard initialSystemImage != nil else { return }
                scheduleFlip(to: systemImage)
            }
            .onDisappear {
                flipTask?.cancel()
            }
    }

    private func scheduleFlip(to systemImage: String) {
        flipTask?.cancel()
        flipTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 110_000_000)
            guard !Task.isCancelled else { return }
            flip(to: systemImage)
        }
    }

    private func flip(to systemImage: String) {
        withAnimation(.easeOut(duration: 0.13)) {
            rotationDegrees = 90
            verticalOffset = -7
            scale = 1.08
            opacity = 0.70
        }

        flipTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 130_000_000)
            guard !Task.isCancelled else { return }

            displayedSystemImage = systemImage
            rotationDegrees = -90

            withAnimation(.spring(response: 0.28, dampingFraction: 0.68)) {
                rotationDegrees = 0
                verticalOffset = 0
                scale = 1
                opacity = 1
            }
        }
    }
}

private struct CaptureMorphingSymbolIcon: View {
    let from: String
    let to: String
    let progress: CGFloat

    var body: some View {
        let p = eased(progress)
        let side = lerp(40, 58, p)
        let fontSize = lerp(23, 27, p)

        Canvas { context, size in
            let blurProgress = p > 0.5 ? abs(1 - p) : p
            context.addFilter(.blur(radius: blurProgress * 9))
            context.addFilter(.alphaThreshold(min: 0.24, color: .black))

            context.drawLayer { layer in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                if let fromSymbol = layer.resolveSymbol(id: 0) {
                    layer.draw(fromSymbol, at: center, anchor: .center)
                }
                if let toSymbol = layer.resolveSymbol(id: 1) {
                    layer.draw(toSymbol, at: center, anchor: .center)
                }
            }
        } symbols: {
            Image(systemName: from)
                .font(.az(fontSize, .semibold))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(.black)
                .opacity(1 - p)
                .tag(0)

            Image(systemName: to)
                .font(.az(fontSize, .semibold))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(.black)
                .opacity(p)
                .tag(1)
        }
        .frame(width: side, height: side)
        .frame(width: 58, height: lerp(58, 86, p))
    }

    private func eased(_ progress: CGFloat) -> CGFloat {
        let p = min(max(progress, 0), 1)
        return p * p * (3 - 2 * p)
    }

    private func lerp(_ start: CGFloat, _ end: CGFloat, _ progress: CGFloat) -> CGFloat {
        start + (end - start) * min(max(progress, 0), 1)
    }
}

private struct CaptureSheetShutter: View {
    let isProcessing: Bool
    let morphProgress: CGFloat

    var body: some View {
        let progress = eased(morphProgress)
        let side = lerp(58, 86, progress)

        ZStack {
            MorphingShutterGlyph(progress: progress, isProcessing: isProcessing)
                .frame(width: side, height: side)

            if isProcessing {
                ProgressView()
                    .tint(.white)
                    .opacity(progress)
            }
        }
        .frame(width: 86, height: lerp(58, 86, progress))
    }

    private func eased(_ progress: CGFloat) -> CGFloat {
        let p = min(max(progress, 0), 1)
        return p * p * (3 - 2 * p)
    }

    private func lerp(_ start: CGFloat, _ end: CGFloat, _ progress: CGFloat) -> CGFloat {
        start + (end - start) * min(max(progress, 0), 1)
    }
}

private struct MorphingShutterGlyph: View {
    let progress: CGFloat
    let isProcessing: Bool

    var body: some View {
        Canvas { context, size in
            let p = min(max(progress, 0), 1)
            let blurProgress = p > 0.5 ? abs(1 - p) : p
            context.addFilter(.blur(radius: blurProgress * 14))
            context.addFilter(.alphaThreshold(min: 0.24, color: .black))

            context.drawLayer { layer in
                drawPlus(in: &layer, size: size, opacity: 1 - p)
                drawShutter(in: &layer, size: size, opacity: p)
            }
        }
    }

    private func drawPlus(in context: inout GraphicsContext, size: CGSize, opacity: CGFloat) {
        guard opacity > 0 else { return }
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let halfLength = min(size.width, size.height) * 0.16
        let lineWidth = min(size.width, size.height) * 0.052

        var horizontal = Path()
        horizontal.move(to: CGPoint(x: center.x - halfLength, y: center.y))
        horizontal.addLine(to: CGPoint(x: center.x + halfLength, y: center.y))
        context.stroke(horizontal,
                       with: .color(.black.opacity(opacity)),
                       style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

        var vertical = Path()
        vertical.move(to: CGPoint(x: center.x, y: center.y - halfLength))
        vertical.addLine(to: CGPoint(x: center.x, y: center.y + halfLength))
        context.stroke(vertical,
                       with: .color(.black.opacity(opacity)),
                       style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
    }

    private func drawShutter(in context: inout GraphicsContext, size: CGSize, opacity: CGFloat) {
        guard opacity > 0 else { return }
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let side = min(size.width, size.height)
        let outerSide = side * 0.90
        let diskSide = side * 0.72
        let outerRect = CGRect(x: center.x - outerSide / 2,
                               y: center.y - outerSide / 2,
                               width: outerSide,
                               height: outerSide)
        let diskRect = CGRect(x: center.x - diskSide / 2,
                              y: center.y - diskSide / 2,
                              width: diskSide,
                              height: diskSide)

        context.stroke(Path(ellipseIn: outerRect),
                       with: .color(.black.opacity(opacity)),
                       style: StrokeStyle(lineWidth: side * 0.036, lineCap: .round))
        context.fill(Path(ellipseIn: diskRect),
                     with: .color(.black.opacity(isProcessing ? min(opacity, 0.26) : opacity)))
    }
}

private extension String {
    var nonEmpty: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
