import Photos
import CoreLocation

/// ピンの写真をカメラロール(写真アプリ)に書き出す。
/// 保存する JPEG には EXIF(位置・撮影日時)が入っているので、写真アプリ側でも情報が残る。
enum PhotoExporter {
    enum Result { case saved, denied, failed }

    static func saveToLibrary(_ datas: [Data], date: Date? = nil, location: CLLocationCoordinate2D? = nil, albumName: String = "Tochikan") async -> Result {
        guard !datas.isEmpty else { return .failed }
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else { return .denied }
        do {
            let album = try await getOrCreateAlbum(name: albumName)
            
            try await PHPhotoLibrary.shared().performChanges {
                var assetPlaceholders: [PHObjectPlaceholder] = []
                
                for data in datas {
                    let req = PHAssetCreationRequest.forAsset()
                    req.addResource(with: .photo, data: data, options: nil)
                    if let date {
                        req.creationDate = date
                    }
                    if let location {
                        req.location = CLLocation(latitude: location.latitude, longitude: location.longitude)
                    }
                    if let placeholder = req.placeholderForCreatedAsset {
                        assetPlaceholders.append(placeholder)
                    }
                }
                
                if !assetPlaceholders.isEmpty, let albumChangeRequest = PHAssetCollectionChangeRequest(for: album) {
                    let nsArray = assetPlaceholders as NSArray
                    albumChangeRequest.addAssets(nsArray)
                }
            }
            return .saved
        } catch {
            return .failed
        }
    }
    
    private static func getOrCreateAlbum(name: String) async throws -> PHAssetCollection {
        let fetchOptions = PHFetchOptions()
        fetchOptions.predicate = NSPredicate(format: "title = %@", name)
        let collection = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: fetchOptions)
        
        if let album = collection.firstObject {
            return album
        }
        
        var placeholder: PHObjectPlaceholder?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: name)
            placeholder = request.placeholderForCreatedAssetCollection
        }
        
        guard let id = placeholder?.localIdentifier else {
            throw NSError(domain: "PhotoExporter", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to get album identifier"])
        }
        
        let createdCollection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil)
        guard let newAlbum = createdCollection.firstObject else {
            throw NSError(domain: "PhotoExporter", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to fetch created album"])
        }
        
        return newAlbum
    }
}
