import Foundation
import AVFoundation
import MediaPlayer
import UIKit

final class KeepAliveManager: NSObject {
    static let shared = KeepAliveManager()

    private var audioPlayer: AVAudioPlayer?
    private var isKeepAliveActive: Bool = false
    private var currentMixWithMusic: Bool = true

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
        setupRemoteCommands()
    }

    func update(keepAlive: Bool, mixWithMusic: Bool) {
        isKeepAliveActive = keepAlive
        currentMixWithMusic = mixWithMusic

        if !keepAlive {
            stop()
            return
        }

        let session = AVAudioSession.sharedInstance()
        do {
            let options: AVAudioSession.CategoryOptions = mixWithMusic ? [.mixWithOthers] : []
            try session.setCategory(.playback, mode: .default, options: options)
            try session.setActive(true)
        } catch {
            print("[KeepAlive] AudioSession error: \(error)")
        }

        if audioPlayer == nil {
            let wavData = generateSubAudibleWAVData()
            do {
                let player = try AVAudioPlayer(data: wavData)
                player.numberOfLoops = -1
                player.volume = 0.002
                player.prepareToPlay()
                audioPlayer = player
            } catch {
                print("[KeepAlive] AVAudioPlayer error: \(error)")
            }
        }

        if audioPlayer?.isPlaying != true {
            audioPlayer?.play()
        }

        if mixWithMusic {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        } else {
            updateNowPlayingInfo()
        }
    }

    func ensureActiveIfNeeded() {
        guard isKeepAliveActive else { return }
        if audioPlayer?.isPlaying != true {
            update(keepAlive: true, mixWithMusic: currentMixWithMusic)
        }
    }

    func stop() {
        isKeepAliveActive = false
        audioPlayer?.stop()
        audioPlayer = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            // ignore deactivation failure if other audio is active
        }
    }

    private func setupRemoteCommands() {
        let commandCenter = MPRemoteCommandCenter.shared()
        commandCenter.playCommand.isEnabled = true
        commandCenter.pauseCommand.isEnabled = true

        commandCenter.playCommand.addTarget { [weak self] _ in
            guard let self = self, self.isKeepAliveActive else { return .commandFailed }
            self.audioPlayer?.play()
            self.updateNowPlayingInfo()
            return .success
        }

        commandCenter.pauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            self.audioPlayer?.pause()
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: "柏宝阁 · 后台保活中",
            MPMediaItemPropertyArtist: "酒馆长连接运行中，支持后台生成提醒",
            MPNowPlayingInfoPropertyPlaybackRate: 1.0,
            MPMediaItemPropertyPlaybackDuration: 60.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: 0.0
        ]
        if let appIcon = UIImage(named: "AppIcon") {
            let artwork = MPMediaItemArtwork(boundsSize: appIcon.size) { _ in appIcon }
            info[MPMediaItemPropertyArtwork] = artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    @objc private func handleInterruption(_ notification: Notification) {
        guard isKeepAliveActive,
              let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }
        if type == .ended {
            update(keepAlive: isKeepAliveActive, mixWithMusic: currentMixWithMusic)
        }
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        guard isKeepAliveActive else { return }
        if audioPlayer?.isPlaying == false {
            update(keepAlive: isKeepAliveActive, mixWithMusic: currentMixWithMusic)
        }
    }

    /// 生成极微弱 (±1) 超低频 PCM 波形，人耳完全不可闻，同时避免 iOS 将纯零静音识别为空闲而挂起进程
    private func generateSubAudibleWAVData() -> Data {
        let sampleRate: UInt32 = 8000
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let numSamples: UInt32 = sampleRate * 2
        let subchunk2Size: UInt32 = numSamples * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let chunkSize: UInt32 = 36 + subchunk2Size
        let byteRate: UInt32 = sampleRate * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let blockAlign: UInt16 = numChannels * (bitsPerSample / 8)

        var data = Data()
        data.append("RIFF".data(using: .ascii)!)
        data.append(littleEndian: chunkSize)
        data.append("WAVE".data(using: .ascii)!)
        data.append("fmt ".data(using: .ascii)!)
        data.append(littleEndian: UInt32(16))
        data.append(littleEndian: UInt16(1))
        data.append(littleEndian: numChannels)
        data.append(littleEndian: sampleRate)
        data.append(littleEndian: byteRate)
        data.append(littleEndian: blockAlign)
        data.append(littleEndian: bitsPerSample)
        data.append("data".data(using: .ascii)!)
        data.append(littleEndian: subchunk2Size)

        var pcm = Data(capacity: Int(subchunk2Size))
        for i in 0..<Int(numSamples) {
            let sample: Int16 = (i % 400 < 200) ? 1 : -1
            pcm.append(littleEndian: sample)
        }
        data.append(pcm)
        return data
    }
}

private extension Data {
    mutating func append<T: FixedWidthInteger>(littleEndian value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { bytes in
            append(contentsOf: bytes)
        }
    }
}
