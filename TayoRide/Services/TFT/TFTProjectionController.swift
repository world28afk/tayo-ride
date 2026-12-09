import Foundation
import Combine
import UIKit
import CoreImage
import CoreVideo
import CoreMedia
import TayoCore

/// TFT 投屏控制器：把「手机画面」或「导航渲染帧」喂给 TFT 协议栈。
///
/// 协议实现来自 `TFTClient.swift`（逆向 ShiRide / libc9x.so）：
/// - 手机是 TCP 服务端（10922/10921/10920），仪表反向连入；
/// - 二维码里带 ssid/pwd/mac/modelid/action；
/// - 鉴权 RSA-1024 + NONEwithRSA；
/// - 视频 H.264 Annex-B，拉模式 0x0072。
@MainActor
final class TFTProjectionController: NSObject, ObservableObject, TFTProjectionSessionDelegate {

    @Published private(set) var status = "未开始"
    @Published private(set) var isRunning = false
    @Published private(set) var errorText: String?
    @Published private(set) var instrumentName: String?

    private var client: TFTClient?
    private var session: TFTProjectionSession?
    private var pump: Timer?
    private var profile: TFTVideoProfile?
    private var lastPushedFrame: Date?
    /// 防止快速重复扫码时，旧的 Wi-Fi 回调把新会话覆盖。
    private var startToken = UUID()
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    /// 手机投屏切到别的 App 后，主进程仍要持续把共享帧喂给仪表。
    private let keepAlive = BackgroundKeepAlive()

    /// 扫描仪表投屏二维码后启动。
    func start(qr: String) {
        stop()
        let token = UUID()
        startToken = token
        errorText = nil
        TFTLog.d("QR", "raw=\(qr)")
        do {
            let instrument = try TFTQRCodeParser.parse(qr)
            guard instrument.isSupported else {
                throw TFTError.qr("二维码缺少 ssid，或机型不支持投屏（开放网络可不带密码）")
            }
            instrumentName = instrument.name ?? instrument.machineType ?? instrument.sn
            status = "连接仪表 WiFi…"
            TFTWiFi.join(
                ssid: instrument.ssid,
                password: instrument.password,
                encryption: instrument.hotspotEncryption
            ) { [weak self] result in
                Task { @MainActor in
                    guard let self, self.startToken == token else { return }
                    switch result {
                    case .failure(let error):
                        self.errorText = "WiFi 连接失败：\(error.localizedDescription)。若一直失败，可到系统「设置 → 无线局域网」手动加入 \(instrument.ssid) 后回来重试"
                        self.status = "WiFi 连接失败"
                    case .success:
                        TFTWiFi.currentSSID { ssid in
                            Task { @MainActor in
                                guard self.startToken == token else { return }
                                if let ssid, !ssid.isEmpty, ssid != instrument.ssid {
                                    self.errorText = "未连接到仪表 WiFi（当前 \(ssid)），请重试或手动到系统设置里加入 \(instrument.ssid)"
                                    self.status = "WiFi 不匹配"
                                    return
                                }
                                self.launch(instrument: instrument)
                            }
                        }
                    }
                }
            }
        } catch {
            errorText = error.localizedDescription
            status = "二维码无效"
        }
    }

    /// 用户已在系统设置里手动加入仪表 Wi-Fi 时，跳过 NEHotspotConfiguration，
    /// 直接启动发现/监听。部分签名方式拿不到 HotspotConfiguration 权限，
    /// 这条路径是必要的兜底。
    func startManual(qr: String) {
        stop()
        startToken = UUID()
        errorText = nil
        do {
            let instrument = try TFTQRCodeParser.parse(qr)
            guard instrument.isSupported else {
                throw TFTError.qr("二维码缺少 ssid，或机型不支持投屏")
            }
            instrumentName = instrument.name ?? instrument.machineType ?? instrument.sn
            launch(instrument: instrument)
        } catch {
            errorText = error.localizedDescription
            status = "二维码无效"
        }
    }

    private func launch(instrument: TFTInstrument) {
        do {
            // 从发现/探测阶段就保活，避免用户切到别的 App 后协商被挂起。
            try? keepAlive.start()
            let client = try TFTClient()
            self.client = client
            let session = TFTProjectionSession(instrument: instrument, identity: client.identity)
            session.delegate = self
            self.session = session
            session.start()
            isRunning = true
            status = "等待仪表连接…"
        } catch {
            keepAlive.stop()
            errorText = error.localizedDescription
            status = "启动失败"
        }
    }

    func stop() {
        startToken = UUID()
        pump?.invalidate()
        pump = nil
        session?.close()
        session = nil
        client = nil
        profile = nil
        lastPushedFrame = nil
        keepAlive.stop()
        isRunning = false
        status = "未开始"
    }

    /// 导航投屏：直接把渲染好的 CGImage 推进 TFT 编码器。
    func push(image: CGImage, timestamp: Date = Date()) {
        guard let session, let profile else { return }
        guard let buffer = pixelBuffer(from: image, width: profile.width, height: profile.height) else { return }
        session.pushVideoFrame(buffer, pts: CMTime(
            value: CMTimeValue(timestamp.timeIntervalSince1970 * 1000),
            timescale: 1000
        ))
    }

    // MARK: - TFTProjectionSessionDelegate

    nonisolated func session(_ session: TFTProjectionSession, didChange state: TFTProjectionSession.State) {
        Task { @MainActor [weak self] in
            guard let self, self.session === session else { return }
            self.status = Self.statusText(for: state)
            if state == .closed {
                self.isRunning = false
                self.keepAlive.stop()
            }
        }
    }

    private static func statusText(for state: TFTProjectionSession.State) -> String {
        switch state {
        case .idle: return "未开始"
        case .discovering: return "正在发现仪表…"
        case .probing: return "正在探测仪表…"
        case .listening: return "等待仪表回连…"
        case .controlReady: return "控制通道已建立"
        case .videoNegotiated: return "视频参数已协商"
        case .streaming: return "正在投屏"
        case .closed: return "已断开"
        }
    }

    nonisolated func session(_ session: TFTProjectionSession, didFail error: Error) {
        Task { @MainActor [weak self] in
            guard let self, self.session === session else { return }
            self.errorText = error.localizedDescription
            self.status = "连接失败"
            self.isRunning = false
            self.keepAlive.stop()
        }
    }

    nonisolated func sessionDidRequestVideoSource(_ session: TFTProjectionSession, profile: TFTVideoProfile) {
        Task { @MainActor [weak self] in
            guard let self, self.session === session else { return }
            self.profile = profile
            self.startPump(session: session, profile: profile)
        }
    }

    // MARK: - 手机画面

    private func startPump(session: TFTProjectionSession, profile: TFTVideoProfile) {
        pump?.invalidate()
        lastPushedFrame = nil
        try? keepAlive.start()
        let interval = 1.0 / Double(max(profile.fps, 1))
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                guard let frame = MirrorFrameStore.latest() else { return }
                // 采集端没出新帧时不要重复编码同一张图，省电也省带宽。
                guard frame.date != self.lastPushedFrame else { return }
                guard let image = UIImage(data: frame.data)?.cgImage,
                      let buffer = self.pixelBuffer(from: image, width: profile.width, height: profile.height) else {
                    return
                }
                self.lastPushedFrame = frame.date
                session.pushVideoFrame(buffer, pts: CMTime(
                    value: CMTimeValue(frame.date.timeIntervalSince1970 * 1000),
                    timescale: 1000
                ))
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pump = timer
    }

    private func pixelBuffer(from image: CGImage, width: Int, height: Int) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let attributes: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:]
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attributes as CFDictionary,
            &buffer
        )
        guard status == kCVReturnSuccess, let buffer else { return nil }
        let ciImage = CIImage(cgImage: image)
        let extent = ciImage.extent
        // 保持手机画面比例，黑边填充，避免把竖屏硬拉成仪表的横屏比例。
        let scale = min(
            CGFloat(width) / max(extent.width, 1),
            CGFloat(height) / max(extent.height, 1)
        )
        let scaled = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let dx = (CGFloat(width) - scaled.extent.width) / 2 - scaled.extent.origin.x
        let dy = (CGFloat(height) - scaled.extent.height) / 2 - scaled.extent.origin.y
        let centered = scaled.transformed(by: CGAffineTransform(translationX: dx, y: dy))
        let canvas = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
        let background = CIImage(color: .black).cropped(to: canvas)
        ciContext.render(centered.composited(over: background), to: buffer)
        return buffer
    }
}
