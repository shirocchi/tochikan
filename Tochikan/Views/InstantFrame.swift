import UIKit

/// インスタント写真のフォーマット(mini / SQUARE / WIDE)。
enum InstantFormat: String, CaseIterable, Identifiable {
    case mini, square, wide
    var id: String { rawValue }
    var label: String {
        switch self { case .mini: "mini"; case .square: "SQUARE"; case .wide: "WIDE" }
    }
    /// 写真部分の縦横比(幅/高さ)。
    var photoAspect: CGFloat {
        switch self { case .mini: 1.0; case .square: 1.0; case .wide: 3.0 / 2.0 }
    }
    /// 枠(横)と下フチの比率(写真幅に対する割合)。
    var sideBorder: CGFloat {
        switch self { case .mini: 0.08; case .square: 0.06; case .wide: 0.05 }
    }
    var bottomExtra: CGFloat {
        switch self { case .mini: 0.22; case .square: 0.10; case .wide: 0.10 }
    }
}

/// 白フチのインスタント風に仕上げる。
enum InstantFrame {
    static func compose(_ image: UIImage, format: InstantFormat) -> UIImage {
        let photo = centerCrop(image, aspect: format.photoAspect)
        let pw = photo.size.width
        let ph = photo.size.height
        let border = pw * format.sideBorder
        let canvas = CGSize(width: pw + border * 2,
                            height: ph + border * 2 + pw * format.bottomExtra)
        let renderer = UIGraphicsImageRenderer(size: canvas)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: canvas))
            photo.draw(in: CGRect(x: border, y: border, width: pw, height: ph))
        }
    }

    private static func centerCrop(_ image: UIImage, aspect: CGFloat) -> UIImage {
        let img = normalized(image)
        guard let cg = img.cgImage else { return img }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        var cropW = w, cropH = w / aspect
        if cropH > h { cropH = h; cropW = h * aspect }
        let x = (w - cropW) / 2, y = (h - cropH) / 2
        guard let cropped = cg.cropping(to: CGRect(x: x, y: y, width: cropW, height: cropH)) else { return img }
        return UIImage(cgImage: cropped)
    }

    /// 向きを焼き込んで upright にする。
    private static func normalized(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up { return image }
        let renderer = UIGraphicsImageRenderer(size: image.size)
        return renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: image.size)) }
    }
}
