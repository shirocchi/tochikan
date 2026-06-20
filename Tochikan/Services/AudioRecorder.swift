import Foundation
import AVFoundation
import Observation

/// 環境音の録音。録音した音声は MediaStore に .m4a で保存する。
@MainActor
@Observable
final class AudioRecorder: NSObject {
    private var recorder: AVAudioRecorder?
    private var startedAt: Date?

    var isRecording = false
    /// 録音完了したクリップ(下書き)。fileName と長さ。
    var recordedFileName: String?
    var recordedDuration: Double = 0

    /// マイク権限を要求。
    func requestPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    func start() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default)
            try session.setActive(true)

            let fileName = "\(UUID().uuidString).m4a"
            guard let url = MediaStore.url(for: fileName) else { return }
            // ディレクトリ作成を保証
            _ = try? MediaStore.directory()

            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
            recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder?.record()
            startedAt = Date()
            recordedFileName = fileName
            isRecording = true
        } catch {
            isRecording = false
        }
    }

    func stop() {
        recorder?.stop()
        if let startedAt {
            recordedDuration = Date().timeIntervalSince(startedAt)
        }
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false)
    }

    func consumeRecording() -> (fileName: String, duration: Double)? {
        guard !isRecording, let recordedFileName else { return nil }
        let result = (fileName: recordedFileName, duration: recordedDuration)
        self.recordedFileName = nil
        recordedDuration = 0
        return result
    }

    /// 下書きの録音を破棄(ファイルも削除)。
    func discard() {
        if isRecording { recorder?.stop(); isRecording = false }
        if let name = recordedFileName { MediaStore.delete(name) }
        recordedFileName = nil
        recordedDuration = 0
    }
}
