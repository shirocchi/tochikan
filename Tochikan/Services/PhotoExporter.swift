import Photos

/// ピンの写真をカメラロール(写真アプリ)に書き出す。
/// 保存する JPEG には EXIF(位置・撮影日時)が入っているので、写真アプリ側でも情報が残る。
enum PhotoExporter {
    enum Result { case saved, denied, failed }

    static func saveToLibrary(_ datas: [Data]) async -> Result {
        guard !datas.isEmpty else { return .failed }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return .denied }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                for data in datas {
                    let req = PHAssetCreationRequest.forAsset()
                    req.addResource(with: .photo, data: data, options: nil)
                }
            }
            return .saved
        } catch {
            return .failed
        }
    }
}
