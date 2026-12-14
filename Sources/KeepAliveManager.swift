import AVFoundation
import Foundation
import MediaPlayer
import UIKit

final class KeepAliveManager: ObservableObject {
    static let shared = KeepAliveManager()

    @Published private(set) var isRunning: Bool = false
    private var audioPlayer: AVAudioPlayer?
    private var shouldKeepAlive: Bool = false
    private var currentMixWithOthers: Bool = false
    private var remoteCommandsConfigured: Bool = false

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

    func start(mixWithOthers: Bool = false) {
        shouldKeepAlive = true
        currentMixWithOthers = mixWithOthers
        do {
            let session = AVAudioSession.sharedInstance()
            let options: AVAudioSession.CategoryOptions = mixWithOthers ? [.mixWithOthers] : []
            try session.setCategory(.playback, mode: .default, options: options)
            try session.setActive(true)

            if audioPlayer == nil {
                // 生成人耳听不见但非全零的极微弱超低频波形，防止新版本 iOS 识别为纯静音后强杀进程
                let wavData = Self.makeSubAudibleWAV(durationSeconds: 2.0, sampleRate: 8000)
                let player = try AVAudioPlayer(data: wavData)
                player.numberOfLoops = -1
                player.volume = 0.01
                player.prepareToPlay()
                audioPlayer = player
            }

            if audioPlayer?.isPlaying == false {
                audioPlayer?.play()
            }

            if !mixWithOthers {
                setupRemoteCommandsIfNeeded()
                updateNowPlayingInfo(isPlaying: true)
            } else {
                MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            }

            DispatchQueue.main.async {
                self.isRunning = self.audioPlayer?.isPlaying ?? false
            }
        } catch {
            print("[KeepAlive] Failed to start: \(error)")
            DispatchQueue.main.async {
                self.isRunning = false
            }
        }
    }

    func stop() {
        shouldKeepAlive = false
        audioPlayer?.stop()
        audioPlayer = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        DispatchQueue.main.async {
            self.isRunning = false
        }
    }

    private func setupRemoteCommandsIfNeeded() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true
        DispatchQueue.main.async {
            UIApplication.shared.beginReceivingRemoteControlEvents()
        }
        let commandCenter = MPRemoteCommandCenter.shared()
        commandCenter.playCommand.isEnabled = true
        commandCenter.playCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            self.start(mixWithOthers: self.currentMixWithOthers)
            return .success
        }
        commandCenter.pauseCommand.isEnabled = true
        commandCenter.pauseCommand.addTarget { [weak self] _ in
            self?.stop()
            return .success
        }
    }

    private func updateNowPlayingInfo(isPlaying: Bool) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: "柏宝阁 · 后台保活运行中",
            MPMediaItemPropertyArtist: "酒馆防断联守护",
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let appIcon = UIImage(named: "AppIcon") {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: appIcon.size) { _ in appIcon }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    @objc private func handleInterruption(_ notification: Notification) {
        guard shouldKeepAlive,
              let info = notification.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }
        if type == .ended {
            start(mixWithOthers: currentMixWithOthers)
        }
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        guard shouldKeepAlive else { return }
        if audioPlayer?.isPlaying == false {
            start(mixWithOthers: currentMixWithOthers)
        }
    }

    /// 生成极低振幅（±1）的 PCM 波形：人耳完全听不到，但不会被 iOS 判定为纯零静音而挂起
    private static func makeSubAudibleWAV(durationSeconds: Double, sampleRate: Int) -> Data {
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
        data.append(contentsOf: withUnsafeBytes(of: UInt16(1).littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: numChannels.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: UInt32(sampleRate).littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: byteRate.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: blockAlign.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: bitsPerSample.littleEndian) { Array($0) })
        data.append("data".data(using: .ascii)!)
        data.append(contentsOf: withUnsafeBytes(of: dataSize.littleEndian) { Array($0) })

        var pcm = Data(capacity: Int(dataSize))
        for i in 0..<numSamples {
            let sample: Int16 = (i % 400 < 200) ? 1 : -1
            withUnsafeBytes(of: sample.littleEndian) { pcm.append(contentsOf: $0) }
        }
        data.append(pcm)
        return data
    }
}
