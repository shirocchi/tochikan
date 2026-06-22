import Foundation
import SwiftData
import LockedCameraCapture
import CoreLocation
import UIKit

/// ロック画面で撮った写真(LockedCameraCapture 拡張が session.sessionContentURL に書き出したもの)を、
/// アプリ復帰時に取り込んでピン化する。
///
/// 取り込み規則:
///   - 撮影時刻が進行中/該当する街歩きセッションの範囲なら、そのセッションに所属させる。
///   - 位置はサイドカー JSON 優先、無ければ取り込み時の現在地 → fallback。
@MainActor
enum LockedCaptureIngest {
    /// 既存ぶんを取り込み、その後の追加も購読し続ける(アプリ生存中)。
    static func run(context: ModelContext, walk: WalkSession, fallback: @escaping () -> CLLocationCoordinate2D) async {
        for url in LockedCameraCaptureManager.shared.sessionContentURLs {
            await ingest(url, context: context, walk: walk, fallback: fallback)
        }
        for await update in LockedCameraCaptureManager.shared.sessionContentUpdates {
            switch update {
            case .initial(let urls):
                for url in urls { await ingest(url, context: context, walk: walk, fallback: fallback) }
            case .added(let url):
                await ingest(url, context: context, walk: walk, fallback: fallback)
            case .removed:
                break
            @unknown default:
                break
            }
        }
    }

    private static func ingest(_ dir: URL, context: ModelContext, walk: WalkSession,
                               fallback: () -> CLLocationCoordinate2D) async {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        let jpgs = files.filter { $0.pathExtension.lowercased() == "jpg" }
        guard !jpgs.isEmpty else { return }

        for jpg in jpgs {
            guard let data = try? Data(contentsOf: jpg) else { continue }
            let meta = sidecar(for: jpg, in: files)

            // ファイル保存
            guard let fileName = try? MediaStore.save(data, ext: "jpg") else { continue }
            let size = UIImage(data: data).map { CGSize(width: $0.size.width, height: $0.size.height) } ?? .zero

            // 位置・日時
            let date = meta.date ?? Date()
            let coordinate: CLLocationCoordinate2D
            if let lat = meta.lat, let lon = meta.lon {
                coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            } else {
                coordinate = fallback()
            }

            // ピン作成
            let pin = Pin(location: PlaceLocation(coordinate: coordinate),
                          authorId: LocalIdentity.current)
            pin.createdAt = date
            let photo = Photo(fileName: fileName, width: Int(size.width), height: Int(size.height), order: 0)
            photo.pin = pin
            pin.photos = [photo]
            pin.coverPhotoId = photo.id
            context.insert(pin)
            context.insert(photo)

            // 街歩きセッションへ所属(進行中 or 撮影時刻が範囲のもの)
            if let walkRecord = matchingWalk(for: date, activeId: walk.activeWalkId, context: context) {
                pin.rememberWalk(walkRecord)
            }

            try? context.save()

            // 住所をバックグラウンド補完(セッション名・集計の粒度のため)
            let filled = await GeocodingService.filledLocation(from: pin.location)
            pin.location = filled
            try? context.save()
        }

        // 取り込んだセッションコンテンツは破棄(再取り込み防止)
        try? await LockedCameraCaptureManager.shared.invalidateSessionContent(at: dir)
    }

    private static func matchingWalk(for date: Date, activeId: UUID?, context: ModelContext) -> Walk? {
        if let activeId,
           let active = try? context.fetch(
               FetchDescriptor<Walk>(predicate: #Predicate { $0.id == activeId })
           ).first {
            return active
        }
        // 撮影時刻が [startedAt, endedAt] に入る街歩きを探す
        let walks = (try? context.fetch(
            FetchDescriptor<Walk>(predicate: #Predicate { $0.deletedAt == nil })
        )) ?? []
        return walks.first { w in
            let end = w.endedAt ?? Date()
            return w.startedAt <= date && date <= end
        }
    }

    private struct Meta {
        var date: Date?
        var lat: Double?
        var lon: Double?
    }

    private static func sidecar(for jpg: URL, in files: [URL]) -> Meta {
        let base = jpg.deletingPathExtension().lastPathComponent
        guard let json = files.first(where: {
            $0.pathExtension.lowercased() == "json" && $0.deletingPathExtension().lastPathComponent == base
        }),
        let data = try? Data(contentsOf: json),
        let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Meta()
        }
        var meta = Meta()
        if let t = obj["date"] as? TimeInterval { meta.date = Date(timeIntervalSince1970: t) }
        meta.lat = obj["lat"] as? Double
        meta.lon = obj["lon"] as? Double
        return meta
    }
}
