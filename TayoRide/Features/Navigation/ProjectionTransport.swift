import Foundation
import Network
import UIKit
import TayoCore

/// 投屏传输通道抽象。
///
/// 不同车型的仪表接收方式不同：有的走 BLE 文本 HUD，有的走 WiFi 视频流，
/// 有的需要厂商 SDK（百度 eDrive / EasyConnect）。把「渲染」与「传输」解耦，
/// 后续接入新车型只需要新增一个 Transport。
@MainActor
public protocol ProjectionTransport: AnyObject {
    var displayName: String { get }
    var isExperimental: Bool { get }
    func start() async throws
    func send(update: NavigationUpdate) async throws
    func send(frame: ProjectionFrame) async throws
    func stop()
}

// MARK: - 本地回环（调试用）

@MainActor
public final class LoopbackTransport: ProjectionTransport {
    public let displayName = "本机预览"
    public let isExperimental = false
    public private(set) var lastFrame: ProjectionFrame?
    public private(set) var lastUpdate: NavigationUpdate?

    public init() {}

    public func start() async throws {}
    public func send(update: NavigationUpdate) async throws { lastUpdate = update }
    public func send(frame: ProjectionFrame) async throws { lastFrame = frame }
    public func stop() {}
}

// MARK: - TFT 投屏

/// 把导航渲染帧交给 TFT 协议栈（10922/10921/10920）。
@MainActor
final class TFTFrameTransport: ProjectionTransport {
    let displayName = "TFT 投屏"
    let isExperimental = true

    private weak var controller: TFTProjectionController?

    init(controller: TFTProjectionController) {
        self.controller = controller
    }

    func start() async throws {
        guard controller?.isRunning == true else {
            throw NSError(domain: "TayoRide.TFT", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "请先扫描仪表二维码连接投屏"
            ])
        }
    }

    func send(update: NavigationUpdate) async throws {}

    func send(frame: ProjectionFrame) async throws {
        controller?.push(image: frame.image, timestamp: frame.timestamp)
    }

    func stop() {}
}

// MARK: - BLE HUD

/// 通过 BLE 文本帧把转向信息推给仪表。
///
/// 说明：帧格式沿用 `*BT,<pke>,10,007,<mark>,<payload>#`，`mark` 默认 `9`。
/// 该 mark 尚未在实车确认，因此标记为实验性，可在设置里改。
@MainActor
public final class BLEHUDTransport: ProjectionTransport {
    public let displayName = "蓝牙 HUD"
    public let isExperimental = true

    public var mark: String = "9"

    private weak var ble: BLEManager?
    private let pkeCode: String

    public init(ble: BLEManager, pkeCode: String) {
        self.ble = ble
        self.pkeCode = pkeCode
    }

    public func start() async throws {
        guard let ble, ble.state == .ready else {
            throw NSError(domain: "TayoRide.HUD", code: 1, userInfo: [NSLocalizedDescriptionKey: "车辆未就绪"])
        }
    }

    public func send(update: NavigationUpdate) async throws {
        guard let ble else { return }
        let payload = [
            update.maneuver.rawValue,
            String(Int(update.distanceToManeuver)),
            String(Int(update.remainingDistance)),
            String(update.remainingMinutes),
            update.roadName.replacingOccurrences(of: ",", with: " ")
        ].joined(separator: ",")
        let frame = BLEProtocol.record(pkeCode: pkeCode, mark: mark, param: payload)
        try ble.sendRaw(frame)
    }

    public func send(frame: ProjectionFrame) async throws {
        // 文本通道不发图，保留接口一致性。
    }

    public func stop() {}
}

// MARK: - WiFi 视频帧

/// 通过 TCP 把 JPEG 帧推给接收端。
///
/// 适用于已经抓包确认了视频端口、或自建了接收端的场景。
/// 默认地址 `192.168.3.1:8082` 为占位，需按实车抓包结果修改。
@MainActor
public final class TCPFrameTransport: ProjectionTransport {
    public let displayName = "WiFi 视频帧"
    public let isExperimental = true

    private let host: String
    private let port: UInt16
    private let queue = DispatchQueue(label: "com.world28.zontesapp.projection")
    private var connection: NWConnection?
    private var isReady = false

    /// 帧率上限，投屏不需要 60fps，省电也很重要。
    public var maxFPS: Double = 5

    private var lastSent = Date.distantPast

    public init(host: String = "192.168.3.1", port: UInt16 = 8082) {
        self.host = host
        self.port = port
    }

    public func start() async throws {
        let connection = NWConnection(
            host: NWEndpoint.Host(host),
            port: NWEndpoint.Port(rawValue: port) ?? 8082,
            using: .tcp
        )
        self.connection = connection
        connection.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                self?.isReady = (state == .ready)
            }
        }
        connection.start(queue: queue)
    }

    public func send(update: NavigationUpdate) async throws {}

    public func send(frame: ProjectionFrame) async throws {
        guard let connection, isReady else { return }
        let now = Date()
        guard now.timeIntervalSince(lastSent) >= 1.0 / maxFPS else { return }
        lastSent = now

        let image = UIImage(cgImage: frame.image)
        guard let jpeg = image.jpegData(compressionQuality: 0.55) else { return }

        var packet = Data()
        var length = UInt32(jpeg.count).bigEndian
        withUnsafeBytes(of: &length) { packet.append(contentsOf: $0) }
        packet.append(jpeg)

        connection.send(content: packet, completion: .contentProcessed { _ in })
    }

    public func stop() {
        connection?.cancel()
        connection = nil
        isReady = false
    }
}
