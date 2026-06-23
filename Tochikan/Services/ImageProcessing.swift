import CoreImage
import CoreVideo
import UIKit

/// 写真の保存前処理。大きすぎる画像は縮小して容量・AI処理コストを抑える。
enum ImageProcessing {
    /// 長辺を maxDimension に収めて JPEG データ化。
    static func jpegData(from image: UIImage, maxDimension: CGFloat = 2048, quality: CGFloat = 0.8) -> (data: Data, size: CGSize)? {
        let resized = downscaled(image, maxDimension: maxDimension)
        guard let data = resized.jpegData(compressionQuality: quality) else { return nil }
        return (data, resized.size)
    }

    static func croppedToAspectFill(_ image: UIImage, aspectRatio: CGFloat) -> UIImage {
        guard aspectRatio.isFinite, aspectRatio > 0 else { return image }
        let normalized = normalizedForCrop(image)
        guard let cg = normalized.cgImage else { return image }

        let width = CGFloat(cg.width)
        let height = CGFloat(cg.height)
        guard width > 1, height > 1 else { return image }

        let imageAspectRatio = width / height
        var crop = CGRect(x: 0, y: 0, width: width, height: height)

        if imageAspectRatio > aspectRatio {
            let targetWidth = min(width, height * aspectRatio)
            crop.origin.x = (width - targetWidth) * 0.5
            crop.size.width = targetWidth
        } else if imageAspectRatio < aspectRatio {
            let targetHeight = min(height, width / aspectRatio)
            crop.origin.y = (height - targetHeight) * 0.5
            crop.size.height = targetHeight
        }

        let alignedCrop = CGRect(
            x: max(0, floor(crop.minX)),
            y: max(0, floor(crop.minY)),
            width: min(width - floor(crop.minX), floor(crop.width)),
            height: min(height - floor(crop.minY), floor(crop.height))
        )
        guard alignedCrop.width > 1, alignedCrop.height > 1,
              let cropped = cg.cropping(to: alignedCrop) else {
            return normalized
        }

        return UIImage(cgImage: cropped, scale: normalized.scale, orientation: .up)
    }

    static func downscaled(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let longSide = max(image.size.width, image.size.height)
        guard longSide > maxDimension else { return image }
        let scale = maxDimension / longSide
        let newSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }

    private static func normalizedForCrop(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up, image.cgImage != nil { return image }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = image.scale
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }
}

/// カメラ撮影に焼き込むフィルム調。
///
/// 実在ブランド名には寄せず、Tochikan 内の空気感として扱う。
enum FilmPreset: Int, CaseIterable, Identifiable, Hashable {
    case standard
    case color400
    case chrome
    case mono
    case ascii
    // ディザ・フィルム(Bayerオーダードディザ→最近傍減色)
    case ditherMono
    case ditherPostcard
    case ditherSepia
    case ditherRiso
    case ditherMuted
    case ditherGame
    case ditherVivid

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .standard: "STD"
        case .color400: "REALA ACE"
        case .chrome: "CHROME"
        case .mono: "MONO"
        case .ascii: "ASCII 851"
        case .ditherMono: "1-BIT"
        case .ditherPostcard: "POSTCARD"
        case .ditherSepia: "SEPIA"
        case .ditherRiso: "RISO"
        case .ditherMuted: "FADED"
        case .ditherGame: "POCKET"
        case .ditherVivid: "VIVID"
        }
    }

    var symbolName: String {
        switch self {
        case .standard: "circle.lefthalf.filled"
        case .color400: "sun.max.fill"
        case .chrome: "camera.filters"
        case .mono: "circle.righthalf.filled"
        case .ascii: "textformat"
        case .ditherMono: "circle.grid.3x3.fill"
        case .ditherPostcard: "sun.haze.fill"
        case .ditherSepia: "drop.fill"
        case .ditherRiso: "square.grid.3x3.fill"
        case .ditherMuted: "circle.hexagongrid.fill"
        case .ditherGame: "gamecontroller.fill"
        case .ditherVivid: "paintpalette.fill"
        }
    }

    /// ディザ・フィルムのパレット(非ディザは nil)。
    var ditherPalette: [(r: UInt8, g: UInt8, b: UInt8)]? {
        switch self {
        case .ditherMono:
            return [(245, 245, 245), (165, 165, 165), (85, 85, 85), (15, 15, 15)]
        case .ditherPostcard:
            return [(243, 233, 210), (232, 195, 158), (217, 140, 95), (166, 94, 94), (94, 110, 102), (46, 42, 51)]
        case .ditherSepia:
            return [(244, 236, 216), (201, 168, 120), (140, 106, 67), (78, 56, 38), (36, 23, 18)]
        case .ditherRiso:
            return [(244, 239, 227), (46, 91, 184), (242, 100, 158), (91, 62, 138), (36, 26, 51)]
        case .ditherMuted:
            return [(236, 231, 218), (127, 176, 166), (74, 122, 147), (201, 162, 75), (43, 49, 58)]
        case .ditherGame:
            return [(15, 56, 15), (48, 98, 48), (139, 172, 15), (155, 188, 15)]
        // ditherVivid は固定パレットを使わず、フルカラー量子化(ditherLevels)で大量の色を出す。
        default:
            return nil
        }
    }

    /// フルカラー・ディザのチャンネルあたり階調数(パレットを使わず写真の色をそのまま量子化)。
    /// 階調数^3 色になる(例: 6 → 216色)。固定パレット式は nil。
    var ditherLevels: Int? {
        switch self {
        case .ditherVivid: return 6
        default: return nil
        }
    }

    var isDithered: Bool {
        ditherPalette != nil || ditherLevels != nil
    }

    /// ディザ前にかける彩度ブースト(写真は元々低彩度なので、色を鮮やかに乗せるため強める)。
    var ditherPreSaturation: Double {
        switch self {
        case .ditherVivid: return 1.8
        default: return 1.0
        }
    }

    static var defaultGrainAmount: Double { 0.46 }

    static var cameraControlTitles: [String] {
        allCases.map(\.label)
    }

    func ditherPreviewFrame(from pixelBuffer: CVPixelBuffer, grainAmount: Double = Self.defaultGrainAmount) -> UIImage? {
        if let levels = ditherLevels {
            return Self.ditherPreviewFullColor(from: pixelBuffer, levels: levels, grainAmount: grainAmount, saturation: ditherPreSaturation)
        }
        guard let palette = ditherPalette else { return nil }
        return Self.ditherPreviewImage(from: pixelBuffer, palette: palette, grainAmount: grainAmount, saturation: ditherPreSaturation)
    }

    func render(_ image: UIImage, grainAmount: Double = Self.defaultGrainAmount) -> UIImage {
        if self == .ascii { return Self.asciiRendered(image) }
        if let levels = ditherLevels { return Self.ditheredFullColor(image, levels: levels, grainAmount: grainAmount, saturation: ditherPreSaturation) }
        if let palette = ditherPalette { return Self.dithered(image, palette: palette, grainAmount: grainAmount, saturation: ditherPreSaturation) }

        let normalized = Self.normalized(image)
        guard var output = CIImage(image: normalized) else { return image }

        switch self {
        case .standard:
            break
        case .color400:
            output = output
                .applyingFilter("CITemperatureAndTint", parameters: [
                    "inputNeutral": CIVector(x: 6500, y: 0),
                    "inputTargetNeutral": CIVector(x: 5600, y: 0)
                ])
                .applyingFilter("CIColorControls", parameters: [
                    kCIInputSaturationKey: 1.12,
                    kCIInputContrastKey: 1.10,
                    kCIInputBrightnessKey: 0.015
                ])
                .applyingFilter("CIVignette", parameters: [
                    kCIInputIntensityKey: 0.55,
                    kCIInputRadiusKey: max(normalized.size.width, normalized.size.height) * normalized.scale * 0.82
                ])
        case .chrome:
            output = output
                .applyingFilter("CITemperatureAndTint", parameters: [
                    "inputNeutral": CIVector(x: 6500, y: 0),
                    "inputTargetNeutral": CIVector(x: 7200, y: 0)
                ])
                .applyingFilter("CIColorControls", parameters: [
                    kCIInputSaturationKey: 0.82,
                    kCIInputContrastKey: 1.24,
                    kCIInputBrightnessKey: -0.012
                ])
                .applyingFilter("CIVignette", parameters: [
                    kCIInputIntensityKey: 0.45,
                    kCIInputRadiusKey: max(normalized.size.width, normalized.size.height) * normalized.scale * 0.9
                ])
        case .mono:
            output = output
                .applyingFilter("CIPhotoEffectNoir")
                .applyingFilter("CIColorControls", parameters: [
                    kCIInputContrastKey: 1.16,
                    kCIInputBrightnessKey: 0.01
                ])
                .applyingFilter("CIVignette", parameters: [
                    kCIInputIntensityKey: 0.62,
                    kCIInputRadiusKey: max(normalized.size.width, normalized.size.height) * normalized.scale * 0.84
                ])
        default:
            break
        }

        let context = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB) as Any])
        guard let cg = context.createCGImage(output, from: output.extent) else { return image }
        let rendered = UIImage(cgImage: cg, scale: normalized.scale, orientation: .up)
        return Self.grained(rendered, amount: Self.noiseAmount(for: grainAmount))
    }

    // MARK: - ディザ・フィルム

    private static let bayer: [[Int]] = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
    private static let ditherSpread: Double = 70   // ディザの強さ
    private static let ditherMinimumResolution: CGFloat = 70
    private static let ditherMaximumResolution: CGFloat = 176
    /// ニアレストネイバーで引き伸ばす最終長辺。ドット1個 ≒ outputDimension / ditherResolution px。
    private static let outputDimension: CGFloat = 1280

    /// 低解像度でBayerオーダードディザ→最近傍減色し、ニアレストネイバーで拡大して粒(ドット)を焼き付ける。
    private static func dithered(_ image: UIImage,
                                 palette: [(r: UInt8, g: UInt8, b: UInt8)],
                                 grainAmount: Double,
                                 saturation: Double = 1.0) -> UIImage {
        guard let cg = normalized(image).cgImage else { return image }

        // ① ディザ用の低解像度に落とす
        let srcW = CGFloat(cg.width), srcH = CGFloat(cg.height)
        let resolution = ditherResolution(for: grainAmount)
        let downScale = min(1, resolution / max(srcW, srcH))
        let w = max(1, Int(srcW * downScale))
        let h = max(1, Int(srcH * downScale))

        let bytesPerRow = w * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * h)
        let space = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = buffer.withUnsafeMutableBytes({ ptr in
            CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow, space: space, bitmapInfo: bitmapInfo)
        }) else { return image }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        // ② ディザ+減色
        for y in 0..<h {
            let row = y * bytesPerRow
            for x in 0..<w {
                let i = row + x * 4
                let t = (Double(bayer[y & 3][x & 3]) / 16.0 - 0.5) * ditherSpread
                let s = saturated(Double(buffer[i]), Double(buffer[i + 1]), Double(buffer[i + 2]), saturation)
                let c = nearestColor(s.r + t, s.g + t, s.b + t, palette)
                buffer[i] = c.r; buffer[i + 1] = c.g; buffer[i + 2] = c.b; buffer[i + 3] = 255
            }
        }

        guard let small = buffer.withUnsafeMutableBytes({ ptr -> CGImage? in
            guard let c = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                    bytesPerRow: bytesPerRow, space: space, bitmapInfo: bitmapInfo) else { return nil }
            return c.makeImage()
        }) else { return image }

        // ③ ニアレストネイバーで拡大 → ドットを大きいまま焼き付ける
        let upScale = outputDimension / CGFloat(max(w, h))
        let outW = Int(CGFloat(w) * upScale)
        let outH = Int(CGFloat(h) * upScale)
        guard let outCtx = CGContext(data: nil, width: outW, height: outH, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: space, bitmapInfo: bitmapInfo) else {
            return UIImage(cgImage: small, scale: 1, orientation: .up)
        }
        outCtx.interpolationQuality = .none   // ニアレストネイバー
        outCtx.draw(small, in: CGRect(x: 0, y: 0, width: outW, height: outH))
        guard let out = outCtx.makeImage() else {
            return UIImage(cgImage: small, scale: 1, orientation: .up)
        }
        return UIImage(cgImage: out, scale: 1, orientation: .up)
    }

    // MARK: - フルカラー・ディザ(固定パレットなし。写真の色を量子化して大量の色のドットに)

    /// 彩度ブースト(輝度中心にチャンネルを引き伸ばす)。
    private static func saturated(_ r: Double, _ g: Double, _ b: Double, _ f: Double) -> (r: Double, g: Double, b: Double) {
        guard f != 1.0 else { return (r, g, b) }
        let l = 0.299 * r + 0.587 * g + 0.114 * b
        return (l + (r - l) * f, l + (g - l) * f, l + (b - l) * f)
    }

    /// 1チャンネルを levels 段階に量子化(0...255)。
    private static func quantize(_ value: Double, levels: Int) -> UInt8 {
        let maxIndex = Double(max(1, levels - 1))
        let idx = min(maxIndex, max(0, (value / 255.0 * maxIndex).rounded()))
        return UInt8(idx / maxIndex * 255.0)
    }

    /// チャンネル量子化＋Bayerオーダードディザ。パレットに縛られず色数が多い。
    private static func ditheredFullColor(_ image: UIImage,
                                          levels: Int,
                                          grainAmount: Double,
                                          saturation: Double) -> UIImage {
        guard let cg = normalized(image).cgImage else { return image }

        let srcW = CGFloat(cg.width), srcH = CGFloat(cg.height)
        let resolution = ditherResolution(for: grainAmount)
        let downScale = min(1, resolution / max(srcW, srcH))
        let w = max(1, Int(srcW * downScale))
        let h = max(1, Int(srcH * downScale))

        let bytesPerRow = w * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * h)
        let space = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = buffer.withUnsafeMutableBytes({ ptr in
            CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow, space: space, bitmapInfo: bitmapInfo)
        }) else { return image }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        let step = 255.0 / Double(max(1, levels - 1))   // 1量子化ステップ分の幅でディザ
        for y in 0..<h {
            let row = y * bytesPerRow
            for x in 0..<w {
                let i = row + x * 4
                let t = (Double(bayer[y & 3][x & 3]) / 16.0 - 0.5) * step
                let s = saturated(Double(buffer[i]), Double(buffer[i + 1]), Double(buffer[i + 2]), saturation)
                buffer[i] = quantize(s.r + t, levels: levels)
                buffer[i + 1] = quantize(s.g + t, levels: levels)
                buffer[i + 2] = quantize(s.b + t, levels: levels)
                buffer[i + 3] = 255
            }
        }

        guard let small = buffer.withUnsafeMutableBytes({ ptr -> CGImage? in
            guard let c = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                    bytesPerRow: bytesPerRow, space: space, bitmapInfo: bitmapInfo) else { return nil }
            return c.makeImage()
        }) else { return image }

        let upScale = outputDimension / CGFloat(max(w, h))
        let outW = Int(CGFloat(w) * upScale)
        let outH = Int(CGFloat(h) * upScale)
        guard let outCtx = CGContext(data: nil, width: outW, height: outH, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: space, bitmapInfo: bitmapInfo) else {
            return UIImage(cgImage: small, scale: 1, orientation: .up)
        }
        outCtx.interpolationQuality = .none
        outCtx.draw(small, in: CGRect(x: 0, y: 0, width: outW, height: outH))
        guard let out = outCtx.makeImage() else {
            return UIImage(cgImage: small, scale: 1, orientation: .up)
        }
        return UIImage(cgImage: out, scale: 1, orientation: .up)
    }

    /// ファインダー用のフルカラー・ディザ(軽量)。
    private static func ditherPreviewFullColor(from pixelBuffer: CVPixelBuffer,
                                               levels: Int,
                                               grainAmount: Double,
                                               saturation: Double) -> UIImage? {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard CVPixelBufferGetPixelFormatType(pixelBuffer) == kCVPixelFormatType_32BGRA,
              let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }

        let srcW = CVPixelBufferGetWidth(pixelBuffer)
        let srcH = CVPixelBufferGetHeight(pixelBuffer)
        guard srcW > 0, srcH > 0 else { return nil }

        let previewResolution = Int(ditherResolution(for: grainAmount))
        let previewW: Int, previewH: Int
        if srcW >= srcH {
            previewW = previewResolution
            previewH = max(1, Int(Double(previewResolution) * Double(srcH) / Double(srcW)))
        } else {
            previewH = previewResolution
            previewW = max(1, Int(Double(previewResolution) * Double(srcW) / Double(srcH)))
        }

        let srcBytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let source = baseAddress.assumingMemoryBound(to: UInt8.self)
        let bytesPerRow = previewW * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * previewH)
        let step = 255.0 / Double(max(1, levels - 1))

        for y in 0..<previewH {
            let srcY = min(srcH - 1, y * srcH / previewH + srcH / previewH / 2)
            let outRow = y * bytesPerRow
            for x in 0..<previewW {
                let srcX = min(srcW - 1, x * srcW / previewW + srcW / previewW / 2)
                let srcOffset = srcY * srcBytesPerRow + srcX * 4
                let t = (Double(bayer[y & 3][x & 3]) / 16.0 - 0.5) * step
                let s = saturated(Double(source[srcOffset + 2]), Double(source[srcOffset + 1]), Double(source[srcOffset]), saturation)
                let outOffset = outRow + x * 4
                buffer[outOffset] = quantize(s.r + t, levels: levels)
                buffer[outOffset + 1] = quantize(s.g + t, levels: levels)
                buffer[outOffset + 2] = quantize(s.b + t, levels: levels)
                buffer[outOffset + 3] = 255
            }
        }

        let space = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let cgImage = buffer.withUnsafeMutableBytes({ ptr -> CGImage? in
            guard let context = CGContext(data: ptr.baseAddress, width: previewW, height: previewH,
                                          bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                          space: space, bitmapInfo: bitmapInfo) else { return nil }
            context.interpolationQuality = .none
            return context.makeImage()
        }) else { return nil }

        return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
    }

    /// ファインダー用の軽量ディザ。低解像度画像のまま渡し、SwiftUI 側で補間なし拡大する。
    private static func ditherPreviewImage(from pixelBuffer: CVPixelBuffer,
                                           palette: [(r: UInt8, g: UInt8, b: UInt8)],
                                           grainAmount: Double,
                                           saturation: Double = 1.0) -> UIImage? {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard CVPixelBufferGetPixelFormatType(pixelBuffer) == kCVPixelFormatType_32BGRA,
              let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            return nil
        }

        let srcW = CVPixelBufferGetWidth(pixelBuffer)
        let srcH = CVPixelBufferGetHeight(pixelBuffer)
        guard srcW > 0, srcH > 0 else { return nil }

        let previewW: Int
        let previewH: Int
        let previewResolution = Int(ditherResolution(for: grainAmount))
        if srcW >= srcH {
            previewW = previewResolution
            previewH = max(1, Int(Double(previewResolution) * Double(srcH) / Double(srcW)))
        } else {
            previewH = previewResolution
            previewW = max(1, Int(Double(previewResolution) * Double(srcW) / Double(srcH)))
        }

        let srcBytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let source = baseAddress.assumingMemoryBound(to: UInt8.self)
        let bytesPerRow = previewW * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * previewH)

        for y in 0..<previewH {
            let srcY = min(srcH - 1, y * srcH / previewH + srcH / previewH / 2)
            let outRow = y * bytesPerRow
            for x in 0..<previewW {
                let srcX = min(srcW - 1, x * srcW / previewW + srcW / previewW / 2)
                let srcOffset = srcY * srcBytesPerRow + srcX * 4
                let t = (Double(bayer[y & 3][x & 3]) / 16.0 - 0.5) * ditherSpread
                let s = saturated(Double(source[srcOffset + 2]), Double(source[srcOffset + 1]), Double(source[srcOffset]), saturation)
                let color = nearestColor(s.r + t, s.g + t, s.b + t, palette)
                let outOffset = outRow + x * 4
                buffer[outOffset] = color.r
                buffer[outOffset + 1] = color.g
                buffer[outOffset + 2] = color.b
                buffer[outOffset + 3] = 255
            }
        }

        let space = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let cgImage = buffer.withUnsafeMutableBytes({ ptr -> CGImage? in
            guard let context = CGContext(
                data: ptr.baseAddress,
                width: previewW,
                height: previewH,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: space,
                bitmapInfo: bitmapInfo
            ) else {
                return nil
            }
            context.interpolationQuality = .none
            return context.makeImage()
        }) else {
            return nil
        }

        return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
    }

    private static func ditherResolution(for grainAmount: Double) -> CGFloat {
        let grain = clampedGrain(grainAmount)
        return ditherMaximumResolution - (ditherMaximumResolution - ditherMinimumResolution) * CGFloat(grain)
    }

    private static func noiseAmount(for grainAmount: Double) -> Double {
        let grain = clampedGrain(grainAmount)
        return grain <= 0.01 ? 0 : 0.012 + grain * 0.038
    }

    private static func clampedGrain(_ value: Double) -> Double {
        min(1, max(0, value))
    }

    private static func grained(_ image: UIImage, amount: Double) -> UIImage {
        guard amount > 0.001, let cg = normalized(image).cgImage else { return image }

        let width = cg.width
        let height = cg.height
        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * height)
        let space = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue

        guard let context = buffer.withUnsafeMutableBytes({ ptr in
            CGContext(
                data: ptr.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: space,
                bitmapInfo: bitmapInfo
            )
        }) else {
            return image
        }

        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))

        let strength = Int(amount * 255)
        var seed: UInt64 = 0x9E3779B97F4A7C15
        for index in stride(from: 0, to: buffer.count, by: 4) {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let noise = Int((seed >> 56) & 0xff) - 128
            let delta = noise * strength / 128
            buffer[index] = clampedByte(Int(buffer[index]) + delta)
            buffer[index + 1] = clampedByte(Int(buffer[index + 1]) + delta)
            buffer[index + 2] = clampedByte(Int(buffer[index + 2]) + delta)
        }

        guard let output = buffer.withUnsafeMutableBytes({ ptr -> CGImage? in
            guard let context = CGContext(
                data: ptr.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: space,
                bitmapInfo: bitmapInfo
            ) else {
                return nil
            }
            return context.makeImage()
        }) else {
            return image
        }

        return UIImage(cgImage: output, scale: image.scale, orientation: .up)
    }

    private static func clampedByte(_ value: Int) -> UInt8 {
        UInt8(min(255, max(0, value)))
    }

    private static func nearestColor(_ r: Double, _ g: Double, _ b: Double,
                                     _ pal: [(r: UInt8, g: UInt8, b: UInt8)]) -> (r: UInt8, g: UInt8, b: UInt8) {
        var best = pal[0]
        var bestDist = Double.greatestFiniteMagnitude
        for c in pal {
            let dr = r - Double(c.r), dg = g - Double(c.g), db = b - Double(c.b)
            let d = dr * dr + dg * dg + db * db
            if d < bestDist { bestDist = d; best = c }
        }
        return best
    }

    private static let asciiPalette = Array(" .,:;irsXA253hMHGS#9B&@")

    private static func asciiRendered(_ image: UIImage) -> UIImage {
        let normalized = normalized(image)
        let display = ImageProcessing.downscaled(normalized, maxDimension: 1600)
        let columns = 116
        let rows = max(28, Int((display.size.height / max(display.size.width, 1)) * CGFloat(columns) * 0.52))
        guard let pixels = sampledPixels(from: display, columns: columns, rows: rows) else {
            return mono.render(image)
        }

        let renderer = UIGraphicsImageRenderer(size: display.size)
        let cellWidth = display.size.width / CGFloat(columns)
        let cellHeight = display.size.height / CGFloat(rows)
        let fontSize = max(7, cellHeight * 0.92)
        let font = UIFont(name: "851H-kktt", size: fontSize) ?? UIFont.monospacedSystemFont(ofSize: fontSize, weight: .bold)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center

        return renderer.image { _ in
            UIColor(red: 0.025, green: 0.03, blue: 0.025, alpha: 1).setFill()
            UIBezierPath(rect: CGRect(origin: .zero, size: display.size)).fill()

            for row in 0..<rows {
                for column in 0..<columns {
                    let offset = (row * columns + column) * 4
                    let red = Double(pixels[offset])
                    let green = Double(pixels[offset + 1])
                    let blue = Double(pixels[offset + 2])
                    let luminance = (0.2126 * red + 0.7152 * green + 0.0722 * blue) / 255
                    let adjusted = min(1, max(0, pow(luminance, 0.82) * 1.08 - 0.03))
                    let index = min(Self.asciiPalette.count - 1, max(0, Int(adjusted * Double(Self.asciiPalette.count - 1))))
                    let alpha = 0.34 + adjusted * 0.66
                    let color = UIColor(red: 0.76, green: 1.0, blue: 0.58, alpha: alpha)
                    let rect = CGRect(
                        x: CGFloat(column) * cellWidth,
                        y: CGFloat(row) * cellHeight,
                        width: cellWidth,
                        height: cellHeight
                    )
                    String(Self.asciiPalette[index]).draw(
                        in: rect,
                        withAttributes: [
                            .font: font,
                            .foregroundColor: color,
                            .paragraphStyle: paragraph
                        ]
                    )
                }
            }
        }
    }

    private static func sampledPixels(from image: UIImage, columns: Int, rows: Int) -> [UInt8]? {
        guard let cgImage = image.cgImage else { return nil }
        var pixels = [UInt8](repeating: 0, count: columns * rows * 4)
        let ok = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let baseAddress = buffer.baseAddress,
                  let context = CGContext(
                    data: baseAddress,
                    width: columns,
                    height: rows,
                    bitsPerComponent: 8,
                    bytesPerRow: columns * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }
            context.interpolationQuality = .low
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            return true
        }
        return ok ? pixels : nil
    }

    private static func normalized(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up { return image }
        let renderer = UIGraphicsImageRenderer(size: image.size)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }
}
