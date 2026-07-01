import SwiftUI
import UIKit

/// 記録フォームとロック画面キャプチャ拡張で共有する「フィルムファインダー」一式。
/// カメラの心臓部は InstantCameraSession(共有)。ここはその上の見た目(ガワ)を担う。
/// PinFormView から抽出。モデル(SwiftData)には一切依存しない。

// MARK: - フィルムの“撮り方”モード(FILM / DOT / ASC)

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
            return [.ditherMono, .ditherPostcard, .ditherSepia, .ditherRiso, .ditherMuted, .ditherGame, .ditherVivid]
        case .ascii:
            return [.ascii]
        }
    }

    func contains(_ preset: FilmPreset) -> Bool { presets.contains(preset) }

    static func mode(for preset: FilmPreset) -> FilmMode {
        FilmMode.allCases.first(where: { $0.contains(preset) }) ?? .film
    }
}

/// ファインダー映像の縦横比をレイアウトから吸い上げる(撮影時のクロップに使う)。
struct ViewfinderAspectPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 1
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

enum VisitPhotoLayout {
    /// 一旦チェキSQUARE寄りの正方形で統一する。保存時のクロップもこの値を基準にする。
    static let photoAspectRatio: CGFloat = 1
    /// instax SQUARE の紙全体に近い幅÷高さ。写真は正方形、下余白に情報を置く。
    static let paperAspectRatio: CGFloat = 72.0 / 86.0
}

// MARK: - ファインダー映像(プレビュー + フィルム/ディザ/ASCIIオーバーレイ)

struct FilmViewfinder: View {
    let camera: InstantCameraSession
    let cameraAuthorized: Bool
    let filmPreset: FilmPreset
    let filmGrainAmount: Double
    let asciiFrame: String
    let ditherPreviewFrame: UIImage?
    var cornerRadius: CGFloat = 0

    var body: some View {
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
}

// MARK: - フィルムモード切替(FILM / DOT / ASC)

struct FilmModeBar: View {
    let filmMode: FilmMode
    let onSelect: (FilmMode) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(FilmMode.allCases) { mode in
                Button { onSelect(mode) } label: {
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
}

// MARK: - グレイン量スライダー

struct FilmGrainBar: View {
    let isDithered: Bool
    let amount: Double
    let onChange: (Double) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isDithered ? "circle.grid.3x3.fill" : "sparkles")
                .font(.az(11, .bold))
                .frame(width: 18)

            Slider(value: Binding(get: { amount }, set: { onChange($0) }), in: 0...1)

            Text(String(format: "%02d", Int(amount * 99)))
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
}

// MARK: - フィルムカートリッジ(スワイプ選択)

struct FilmCartridgeStrip: View {
    let filmMode: FilmMode
    let filmPreset: FilmPreset
    let onSelect: (FilmPreset) -> Void

    var body: some View {
        TabView(selection: Binding(get: { filmPreset }, set: { onSelect($0) })) {
            ForEach(filmMode.presets) { preset in
                FilmCartridgeCard(preset: preset)
                    .tag(preset)
                    .frame(maxWidth: .infinity)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(height: 54)
        .shadow(color: .black.opacity(0.12), radius: 14, y: 7)
    }
}

struct FilmCartridgeCard: View {
    let preset: FilmPreset

    var body: some View {
        let textColor = textColor(for: preset)

        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(color(for: preset))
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
                    Text("X-HF").font(.az(8, .bold)).tracking(0.8)
                    Text(code(for: preset)).font(.az(8, .medium))
                    Spacer(minLength: 0)
                    Text(iso(for: preset)).font(.az(8, .bold))
                    Text(process(for: preset)).font(.az(8, .medium))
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

                    Text(subtitle(for: preset))
                        .font(.az(8, .semibold))
                        .tracking(0.5)
                        .foregroundStyle(textColor.opacity(0.72))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }

                HStack(spacing: 5) {
                    ForEach(Array(chips(for: preset).enumerated()), id: \.offset) { _, color in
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

    private func color(for preset: FilmPreset) -> Color {
        switch preset {
        case .standard: Color(red: 0.18, green: 0.20, blue: 0.22)
        case .color400: Color(red: 0.16, green: 0.93, blue: 0.25)
        case .chrome: Color(red: 0.16, green: 0.24, blue: 0.86)
        case .mono: Color(red: 0.92, green: 0.92, blue: 0.88)
        case .ascii: Color(red: 0.035, green: 0.055, blue: 0.04)
        case .ditherMono: Color(red: 0.86, green: 0.86, blue: 0.84)
        case .ditherPostcard: Color(red: 0.85, green: 0.55, blue: 0.37)
        case .ditherSepia: Color(red: 0.55, green: 0.42, blue: 0.26)
        case .ditherRiso: Color(red: 0.18, green: 0.36, blue: 0.72)
        case .ditherMuted: Color(red: 0.29, green: 0.48, blue: 0.58)
        case .ditherGame: Color(red: 0.18, green: 0.30, blue: 0.12)
        case .ditherVivid: Color(red: 0.93, green: 0.16, blue: 0.50)
        }
    }

    private func textColor(for preset: FilmPreset) -> Color {
        switch preset {
        case .mono, .ditherMono: .black.opacity(0.78)
        case .ascii: Color(red: 0.76, green: 1.0, blue: 0.5)
        default: .white
        }
    }

    private func subtitle(for preset: FilmPreset) -> String {
        switch preset {
        case .standard: "DAYLIGHT"
        case .color400: "COLOR NEG"
        case .chrome: "SLIDE"
        case .mono: "B&W"
        case .ascii: "TEGAKI"
        case .ditherMono: "1-BIT"
        case .ditherPostcard: "DITHER"
        case .ditherSepia: "DITHER"
        case .ditherRiso: "RISO"
        case .ditherMuted: "DITHER"
        case .ditherGame: "DOT"
        case .ditherVivid: "POP"
        }
    }

    private func iso(for preset: FilmPreset) -> String {
        switch preset {
        case .standard: "ISO 200"
        case .color400: "ISO 400"
        case .chrome: "ISO 100"
        case .mono: "ISO 400"
        case .ascii: "ISO TXT"
        case .ditherMono: "ISO 002"
        case .ditherPostcard: "ISO 064"
        case .ditherSepia: "ISO 064"
        case .ditherRiso: "ISO 002"
        case .ditherMuted: "ISO 064"
        case .ditherGame: "ISO 004"
        case .ditherVivid: "ISO 128"
        }
    }

    private func process(for preset: FilmPreset) -> String {
        switch preset {
        case .chrome: "E-6"
        case .mono: "B&W"
        case .ascii: "TXT"
        case .ditherMono: "1BIT"
        case .ditherGame: "DMG"
        case .ditherPostcard, .ditherSepia, .ditherRiso, .ditherMuted, .ditherVivid: "DITHER"
        default: "C-41"
        }
    }

    private func code(for preset: FilmPreset) -> String {
        switch preset {
        case .standard: "TCN-200"
        case .color400: "RA-400"
        case .chrome: "CR-100"
        case .mono: "MN-400"
        case .ascii: "TK-TXT"
        case .ditherMono: "DT-1B"
        case .ditherPostcard: "DT-PC"
        case .ditherSepia: "DT-SP"
        case .ditherRiso: "DT-RS"
        case .ditherMuted: "DT-MT"
        case .ditherGame: "DT-GB"
        case .ditherVivid: "DT-PP"
        }
    }

    private func chips(for preset: FilmPreset) -> [Color] {
        switch preset {
        case .standard:
            return [Color(red: 0.92, green: 0.94, blue: 0.96), Color(red: 0.46, green: 0.56, blue: 0.62), Color(red: 0.18, green: 0.22, blue: 0.26)]
        case .color400:
            return [Color(red: 1.0, green: 0.92, blue: 0.18), Color(red: 1.0, green: 0.32, blue: 0.18), Color(red: 0.13, green: 0.75, blue: 0.26)]
        case .chrome:
            return [Color(red: 0.16, green: 0.84, blue: 1.0), Color(red: 0.94, green: 0.94, blue: 1.0), Color(red: 0.10, green: 0.17, blue: 0.62)]
        case .mono:
            return [Color.black.opacity(0.78), Color.white.opacity(0.88), Color.gray.opacity(0.58)]
        case .ascii:
            return [Color(red: 0.76, green: 1.0, blue: 0.5), Color(red: 0.98, green: 1.0, blue: 0.82), Color(red: 0.04, green: 0.06, blue: 0.04)]
        case .ditherMono:
            return [Color(red: 0.96, green: 0.96, blue: 0.96), Color(red: 0.55, green: 0.55, blue: 0.55), Color(red: 0.06, green: 0.06, blue: 0.06)]
        case .ditherPostcard:
            return [Color(red: 0.95, green: 0.91, blue: 0.82), Color(red: 0.85, green: 0.55, blue: 0.37), Color(red: 0.18, green: 0.16, blue: 0.20)]
        case .ditherSepia:
            return [Color(red: 0.96, green: 0.93, blue: 0.85), Color(red: 0.55, green: 0.42, blue: 0.26), Color(red: 0.14, green: 0.09, blue: 0.07)]
        case .ditherRiso:
            return [Color(red: 0.18, green: 0.36, blue: 0.72), Color(red: 0.95, green: 0.39, blue: 0.62), Color(red: 0.96, green: 0.94, blue: 0.89)]
        case .ditherMuted:
            return [Color(red: 0.93, green: 0.91, blue: 0.85), Color(red: 0.50, green: 0.69, blue: 0.65), Color(red: 0.79, green: 0.64, blue: 0.29)]
        case .ditherGame:
            return [Color(red: 0.61, green: 0.74, blue: 0.06), Color(red: 0.19, green: 0.38, blue: 0.19), Color(red: 0.06, green: 0.22, blue: 0.06)]
        case .ditherVivid:
            return [Color(red: 0.93, green: 0.11, blue: 0.14), Color(red: 1.0, green: 0.95, blue: 0.0), Color(red: 0.0, green: 0.45, blue: 0.93)]
        }
    }
}

// MARK: - プレビュー用オーバーレイ(PinFormView から移設)

struct FilmPreviewModifier: ViewModifier {
    let preset: FilmPreset

    func body(content: Content) -> some View {
        content
            .saturation(saturation)
            .contrast(contrast)
            .brightness(brightness)
            .overlay { tint.opacity(tintOpacity).blendMode(tintBlendMode) }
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
        case .ditherVivid: 1.45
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
        case .ditherVivid: 1.20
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
        case .ditherVivid: 0.0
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
        case .ditherVivid: .clear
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
        case .ditherVivid: 0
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
        case .ditherVivid: 0.10
        }
    }
}

struct AsciiPreviewOverlay: View {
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

struct FilmNoisePreviewOverlay: View {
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

struct DitherPreviewOverlay: View {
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
