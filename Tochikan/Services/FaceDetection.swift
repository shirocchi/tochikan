import Vision
import UIKit

/// 写真に人物(顔)が写っているかを判定する。名前はユーザーに入力してもらう。
enum FaceDetection {
    static func containsFace(_ image: UIImage) async -> Bool {
        guard let cg = image.cgImage else { return false }
        return await withCheckedContinuation { cont in
            let request = VNDetectFaceRectanglesRequest { req, _ in
                let count = (req.results as? [VNFaceObservation])?.count ?? 0
                cont.resume(returning: count > 0)
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let handler = VNImageRequestHandler(cgImage: cg, options: [:])
                do { try handler.perform([request]) }
                catch { cont.resume(returning: false) }
            }
        }
    }
}
