import Foundation
import AVFoundation
import Observation

/// 添付した環境音の再生(詳細画面用)。同時に1つだけ再生。
@MainActor
@Observable
final class AudioPlayer: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    var playingFileName: String?

    /// 同じファイルなら停止、違うなら再生。
    func toggle(fileName: String) {
        if playingFileName == fileName { stop(); return }
        guard let url = MediaStore.url(for: fileName) else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = self
            p.play()
            player = p
            playingFileName = fileName
        } catch {
            playingFileName = nil
        }
    }

    func stop() {
        player?.stop()
        player = nil
        playingFileName = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.playingFileName = nil }
    }
}
