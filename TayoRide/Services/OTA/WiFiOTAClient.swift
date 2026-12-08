import Foundation
import Combine
import Network
import TayoCore

/// ECU / PKE 固件刷写（WiFi 通道）。
///
/// 逆向结论：车辆会开一个热点 `192.168.3.1:8081`，App 通过 TCP 推送固件，
/// 每帧带序号与异或校验。原始实现见 `TY_OTA_SocketManager`。
///
/// ⚠️ 帧头与校验算法尚未在实车上抓包确认（见 docs/05 的验证步骤），
/// 因此默认 `dryRun = true`，只打印帧不真正下发；确认后再打开实刷。
@MainActor
public final class WiFiOTAClient: ObservableObject {

    public static let host = "192.168.3.1"
    public static let port: UInt16 = 8081

    public enum State: Equatable {
        case idle
        case connecting
        case connected
        case failed(String)

        public var displayText: String {
            switch self {
            case .idle: return "未连接"
            case .connecting: return "正在连接车辆热点"
            case .connected: return "已连接"
            case .failed(let message): return "连接失败：\(message)"
            }
        }
    }

    public enum OTAError: LocalizedError {
        case notConnected
        case sendFailed
        case cancelled

        public var errorDescription: String? {
            switch self {
            case .notConnected: return "未连接到车辆热点"
            case .sendFailed: return "发送失败"
            case .cancelled: return "已取消"
            }
        }
    }

    @Published public private(set) var state: State = .idle
    @Published public private(set) var progress: FlashProgress = .preparing()
    @Published public private(set) var log: [String] = []
    @Published public var dryRun = true

    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "com.world28.zontesapp.ota")

    /// 每帧负载大小，原 App 约 4KB。
    public var chunkSize = 4096

    public func connect() {
        state = .connecting
        let host = NWEndpoint.Host(Self.host)
        let port = NWEndpoint.Port(rawValue: Self.port) ?? 8081
        let connection = NWConnection(host: host, port: port, using: .tcp)
        self.connection = connection

        connection.stateUpdateHandler = { [weak self] newState in
            Task { @MainActor in
                switch newState {
                case .ready:
                    self?.state = .connected
                case .failed(let error):
                    self?.state = .failed(error.localizedDescription)
                case .cancelled:
                    self?.state = .idle
                default:
                    break
                }
            }
        }
        connection.start(queue: queue)
    }

    public func disconnect() {
        connection?.cancel()
        connection = nil
        state = .idle
    }

    /// 推送固件。
    public func flash(_ local: LocalFirmware) async throws {
        guard state == .connected, let connection else { throw OTAError.notConnected }

        let data = try Data(contentsOf: local.fileURL)
        let chunks = FirmwareFrames.slices(data, packSize: chunkSize)
        progress = FlashProgress(stage: .preparing, fraction: 0, message: "共 \(chunks.count) 帧")

        for (index, chunk) in chunks.enumerated() {
            let frame = OTAFrame.encode(type: 0x02, sequence: UInt32(index + 1), payload: chunk)
            if dryRun {
                append("DRY-RUN frame #\(index + 1) \(frame.count)B \(Hex.encode(frame.prefix(12)))…")
            } else {
                try await send(frame, on: connection)
            }
            progress = FlashProgress(
                stage: .transferring,
                fraction: Double(index + 1) / Double(chunks.count),
                message: "传输 \(index + 1)/\(chunks.count)"
            )
            try? await Task.sleep(nanoseconds: 30_000_000)
        }

        let finish = OTAFrame.encode(type: 0x03, sequence: UInt32(chunks.count + 1), payload: Data())
        if dryRun {
            append("DRY-RUN finish \(Hex.encode(finish))")
        } else {
            try await send(finish, on: connection)
        }
        progress = FlashProgress(stage: .finished, fraction: 1, message: "传输完成，等待车辆自检")
    }

    private func send(_ data: Data, on connection: NWConnection) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            })
        }
    }

    private func append(_ line: String) {
        log.append(line)
        if log.count > 300 { log.removeFirst(log.count - 300) }
    }
}

/// OTA 二进制帧。
///
/// 结构（待实车验证）：
/// `5A 5A | type(1) | seq(4, BE) | length(4, BE) | payload | xor(1)`
public enum OTAFrame {

    public static let header: [UInt8] = [0x5A, 0x5A]

    public static func encode(type: UInt8, sequence: UInt32, payload: Data) -> Data {
        var data = Data(header)
        data.append(type)
        data.append(contentsOf: withUnsafeBytes(of: sequence.bigEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: UInt32(payload.count).bigEndian) { Array($0) })
        data.append(payload)
        data.append(checksum(data))
        return data
    }

    public static func checksum(_ data: Data) -> UInt8 {
        data.reduce(0) { $0 ^ $1 }
    }
}
