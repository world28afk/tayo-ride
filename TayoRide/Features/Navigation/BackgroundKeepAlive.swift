import Foundation
import AVFoundation
import CoreLocation
import UIKit

/// 后台保活。
///
/// iOS 在锁屏后默认会挂起 App，原版投屏因此中断。这里用两条互补的通道保活：
/// 1. `audio` 后台模式：循环播放一段静音 WAV（`AVAudioSession.playback`），
///    系统会认为 App 仍在放音频而保持运行；
/// 2. `location` 后台模式：导航期间持续定位，系统持续唤醒 App。
///
/// 两者都已在 Info.plist 的 `UIBackgroundModes` 中声明，属于 App Store 允许的用途
/// （导航类 App 的持续定位 + 语音播报）。
@MainActor
public final class BackgroundKeepAlive {

    public enum KeepAliveError: LocalizedError {
        case audioSessionFailed(String)

        public var errorDescription: String? {
            switch self {
            case .audioSessionFailed(let message): return "后台音频启动失败：\(message)"
            }
        }
    }

    private var player: AVAudioPlayer?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private(set) var isRunning = false

    public init() {}

    /// 启动静音循环播放 + 后台任务。
    public func start() throws {
        guard !isRunning else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            // 某些机型/被其他 App 占用时 playback 会失败，退回 ambient 再试一次。
            do {
                try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
                try session.setActive(true)
            } catch {
                throw KeepAliveError.audioSessionFailed(error.localizedDescription)
            }
        }
        do {
            let data = SilentAudio.wav(seconds: 2)
            let player = try AVAudioPlayer(data: data)
            player.numberOfLoops = -1
            player.volume = 0
            player.prepareToPlay()
            player.play()
            self.player = player
            isRunning = true
        } catch {
            throw KeepAliveError.audioSessionFailed(error.localizedDescription)
        }

        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "TayoNavigation") { [weak self] in
            self?.endBackgroundTask()
        }
    }

    /// 续期后台任务（系统单次最长约 30 秒，需要循环续）。
    public func renewBackgroundTask() {
        endBackgroundTask()
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "TayoNavigation") { [weak self] in
            self?.endBackgroundTask()
        }
    }

    public func stop() {
        player?.stop()
        player = nil
        isRunning = false
        endBackgroundTask()
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}

/// 生成静音 WAV，避免把音频文件塞进包里。
enum SilentAudio {

    static func wav(seconds: Int, sampleRate: Int = 8000) -> Data {
        let channels = 1
        let bitsPerSample = 16
        let frames = sampleRate * seconds
        let dataSize = frames * channels * bitsPerSample / 8
        let byteRate = sampleRate * channels * bitsPerSample / 8
        let blockAlign = channels * bitsPerSample / 8

        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        data.append(littleEndian: UInt32(36 + dataSize))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        data.append(littleEndian: UInt32(16))
        data.append(littleEndian: UInt16(1))                      // PCM
        data.append(littleEndian: UInt16(channels))
        data.append(littleEndian: UInt32(sampleRate))
        data.append(littleEndian: UInt32(byteRate))
        data.append(littleEndian: UInt16(blockAlign))
        data.append(littleEndian: UInt16(bitsPerSample))
        data.append(contentsOf: Array("data".utf8))
        data.append(littleEndian: UInt32(dataSize))
        data.append(Data(count: dataSize))
        return data
    }
}

private extension Data {
    mutating func append(littleEndian value: UInt32) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }

    mutating func append(littleEndian value: UInt16) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }
}
