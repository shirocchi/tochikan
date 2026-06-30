import ImageIO
import UniformTypeIdentifiers
import CoreLocation
import UIKit

/// 写真メタデータ(EXIF/GPS/日時)の読み取りと、縮小しつつメタデータを保持/注入した JPEG 化。
/// これにより保存写真が他アプリ・写真アプリと互換になる(位置・撮影日時が残る)。
enum ImageMetadata {

    /// EXIF から位置・撮影日時を読む(ライブラリ写真の取り込み用)。
    static func read(from data: Data) -> (coordinate: CLLocationCoordinate2D?, date: Date?) {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        else { return (nil, nil) }

        var coordinate: CLLocationCoordinate2D?
        if let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any],
           let lat = gps[kCGImagePropertyGPSLatitude] as? Double,
           let lon = gps[kCGImagePropertyGPSLongitude] as? Double {
            let latRef = gps[kCGImagePropertyGPSLatitudeRef] as? String ?? "N"
            let lonRef = gps[kCGImagePropertyGPSLongitudeRef] as? String ?? "E"
            coordinate = CLLocationCoordinate2D(latitude: latRef == "S" ? -lat : lat,
                                                longitude: lonRef == "W" ? -lon : lon)
        }

        var date: Date?
        if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
           let s = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
            date = exifFormatter.date(from: s)
        }
        return (coordinate, date)
    }

    /// 元データ(EXIF付き)を縮小しつつメタデータを保持。位置/日時が無ければ注入。
    static func jpeg(fromData data: Data, coordinate: CLLocationCoordinate2D?, date: Date?,
                     maxDimension: CGFloat = 2048, quality: CGFloat = 0.8) -> (data: Data, size: CGSize)? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let base = (CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]) ?? [:]
        return encode(source: src, base: base, coordinate: coordinate, date: date, maxDimension: maxDimension, quality: quality)
    }

    /// UIImage(カメラ撮影など、元メタ無し)に位置/日時を注入して保存。
    static func jpeg(fromImage image: UIImage, coordinate: CLLocationCoordinate2D?, date: Date?,
                     maxDimension: CGFloat = 2048, quality: CGFloat = 0.8) -> (data: Data, size: CGSize)? {
        encode(image: image, base: [:], coordinate: coordinate, date: date, maxDimension: maxDimension, quality: quality)
    }

    /// 元写真のメタデータを使いながら、表示用に加工済みの UIImage を JPEG 化する。
    static func jpeg(fromImage image: UIImage, preservingMetadataFrom data: Data?, coordinate: CLLocationCoordinate2D?, date: Date?,
                     maxDimension: CGFloat = 2048, quality: CGFloat = 0.8) -> (data: Data, size: CGSize)? {
        var base: [CFString: Any] = [:]
        if let data,
           let src = CGImageSourceCreateWithData(data as CFData, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            base = props
        }
        return encode(image: image, base: base, coordinate: coordinate, date: date, maxDimension: maxDimension, quality: quality)
    }

    // MARK: - 内部

    private static func encode(source src: CGImageSource, base: [CFString: Any],
                               coordinate: CLLocationCoordinate2D?, date: Date?,
                               maxDimension: CGFloat, quality: CGFloat) -> (Data, CGSize)? {
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) else { return nil }

        var props = base
        if let c = coordinate, props[kCGImagePropertyGPSDictionary] == nil {
            props[kCGImagePropertyGPSDictionary] = [
                kCGImagePropertyGPSLatitude: abs(c.latitude),
                kCGImagePropertyGPSLatitudeRef: c.latitude >= 0 ? "N" : "S",
                kCGImagePropertyGPSLongitude: abs(c.longitude),
                kCGImagePropertyGPSLongitudeRef: c.longitude >= 0 ? "E" : "W"
            ]
        }
        if let d = date {
            var exif = (props[kCGImagePropertyExifDictionary] as? [CFString: Any]) ?? [:]
            if exif[kCGImagePropertyExifDateTimeOriginal] == nil {
                exif[kCGImagePropertyExifDateTimeOriginal] = exifFormatter.string(from: d)
            }
            props[kCGImagePropertyExifDictionary] = exif
        }
        props[kCGImageDestinationLossyCompressionQuality] = quality

        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return (out as Data, CGSize(width: cg.width, height: cg.height))
    }

    private static func encode(image: UIImage, base: [CFString: Any],
                               coordinate: CLLocationCoordinate2D?, date: Date?,
                               maxDimension: CGFloat, quality: CGFloat) -> (Data, CGSize)? {
        let resized = ImageProcessing.downscaled(normalized(image), maxDimension: maxDimension)
        guard let cg = resized.cgImage else { return nil }

        var props = base
        props[kCGImagePropertyPixelWidth] = nil
        props[kCGImagePropertyPixelHeight] = nil
        props[kCGImagePropertyOrientation] = 1

        if let c = coordinate, props[kCGImagePropertyGPSDictionary] == nil {
            props[kCGImagePropertyGPSDictionary] = [
                kCGImagePropertyGPSLatitude: abs(c.latitude),
                kCGImagePropertyGPSLatitudeRef: c.latitude >= 0 ? "N" : "S",
                kCGImagePropertyGPSLongitude: abs(c.longitude),
                kCGImagePropertyGPSLongitudeRef: c.longitude >= 0 ? "E" : "W"
            ]
        }
        if let d = date {
            var exif = (props[kCGImagePropertyExifDictionary] as? [CFString: Any]) ?? [:]
            if exif[kCGImagePropertyExifDateTimeOriginal] == nil {
                exif[kCGImagePropertyExifDateTimeOriginal] = exifFormatter.string(from: d)
            }
            props[kCGImagePropertyExifDictionary] = exif
        }
        props[kCGImageDestinationLossyCompressionQuality] = quality

        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return (out as Data, CGSize(width: cg.width, height: cg.height))
    }

    private static func normalized(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up, image.cgImage != nil { return image }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = image.scale
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    private static let exifFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
}
