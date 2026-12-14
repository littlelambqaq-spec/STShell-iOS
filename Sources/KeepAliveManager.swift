import AVFoundation
import Foundation

final class KeepAliveManager: ObservableObject {
    static let shared = KeepAliveManager()

    @Published private(set) var isRunning: Bool = false
    private var audioPlayer: AVAudioPlayer?
    private var shouldKeepAlive: Bool = false

    private init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance()
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance()
        )
    }

    func start() {
        shouldKeepAlive = true
        do {
            let session = AVAudioSession.sharedInstance()
            // 使用 mixWithOthers 确保不会打断网易云音乐等其他 App 的后台播放
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            if audioPlayer == nil {
                let wavData = Self.makeSilentWAV(durationSeconds: 1.0, sampleRate: 8000)
                let player = try AVAudioPlayer(data: wavData)
                player.numberOfLoops = -1
                player.volume = 0.01
                player.prepareToPlay()
                audioPlayer = player
            }

            if audioPlayer?.isPlaying == false {
                audioPlayer?.play()
            }

            DispatchQueue.main.async {
                self.isRunning = self.audioPlayer?.isPlaying ?? false
            }
        } catch {
            print("[KeepAlive] Failed to start silent audio: \(error)")
            DispatchQueue.main.async {
                self.isRunning = false
            }
        }
    }

    func stop() {
        shouldKeepAlive = false
        audioPlayer?.stop()
        audioPlayer = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        DispatchQueue.main.async {
            self.isRunning = false
        }
    }

    @objc private func handleInterruption(_ notification: Notification) {
        guard shouldKeepAlive,
              let info = notification.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }

        if type == .ended {
            start()
        }
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        guard shouldKeepAlive else { return }
        if audioPlayer?.isPlaying == false {
            start()
        }
    }

    /// 在内存中动态生成一段 1 秒的静音 WAV，无需额外音频素材文件
    private static func makeSilentWAV(durationSeconds: Double, sampleRate: Int) -> Data {
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let numSamples = Int(Double(sampleRate) * durationSeconds)
        let dataSize = UInt32(numSamples * Int(numChannels) * Int(bitsPerSample / 8))
        let chunkSize = UInt32(36) + dataSize
        let byteRate = UInt32(sampleRate * Int(numChannels) * Int(bitsPerSample / 8))
        let blockAlign = numChannels * (bitsPerSample / 8)

        var data = Data()
        data.append("RIFF".data(using: .ascii)!)
        data.append(contentsOf: withUnsafeBytes(of: chunkSize.littleEndian) { Array($0) })
        data.append("WAVE".data(using: .ascii)!)
        data.append("fmt ".data(using: .ascii)!)
        data.append(contentsOf: withUnsafeBytes(of: UInt32(16).littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: UInt16(1).littleEndian) { Array($0) }) // PCM
        data.append(contentsOf: withUnsafeBytes(of: numChannels.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: UInt32(sampleRate).littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: byteRate.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: blockAlign.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: bitsPerSample.littleEndian) { Array($0) })
        data.append("data".data(using: .ascii)!)
        data.append(contentsOf: withUnsafeBytes(of: dataSize.littleEndian) { Array($0) })
        data.append(Data(count: Int(dataSize)))
        return data
    }
}
