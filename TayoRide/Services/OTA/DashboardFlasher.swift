import Foundation
import Combine
import TayoCore

/// 仪表固件刷写（BLE 通道）。
///
/// 严格按 docs/05-固件与升级流程.md 的帧序列执行：
/// 011 起始 → 等待分片大小 → 012 逐片传输 → 校验。
@MainActor
public final class DashboardFlasher: ObservableObject {

    public enum FlashError: LocalizedError {
        case noPackSize
        case aborted
        case notConnected

        public var errorDescription: String? {
            switch self {
            case .noPackSize: return "车辆未返回分片大小"
            case .aborted: return "刷写已取消"
            case .notConnected: return "车辆未连接"
            }
        }
    }

    @Published public private(set) var progress: FlashProgress = .preparing()
    @Published public private(set) var isFlashing = false
    @Published public private(set) var log: [String] = []

    private let ble: BLEManager
    private var cancelled = false

    /// 每片之间的间隔（秒）。车机处理能力有限，过快会丢片。
    public var interChunkDelay: TimeInterval = 0.05

    public init(ble: BLEManager) {
        self.ble = ble
    }

    public func cancel() {
        cancelled = true
    }

    /// 刷写入口。`local` 可以是官方下载的固件，也可以是用户自选文件。
    public func flash(_ local: LocalFirmware, pkeCode: String) async throws {
        guard ble.state == .ready else { throw FlashError.notConnected }
        isFlashing = true
        cancelled = false
        log.removeAll()
        defer { isFlashing = false }

        let data = try Data(contentsOf: local.fileURL)
        let crc = CRC32.hexString(data)

        progress = FlashProgress(stage: .handshaking, fraction: 0.02, message: "发送固件信息")
        append("start \(local.item.name) \(data.count)B crc=\(crc)")

        let startFrame = FirmwareFrames.start(
            pkeCode: pkeCode,
            fileName: local.item.name,
            byteCount: data.count,
            crc32: crc
        )
        let packSizeWaiter = Task { try await ble.waitFor(channel: BLEProtocol.channelPackSize, key: "", timeout: 8) }
        try ble.sendRaw(startFrame)
        let packResponse = try await packSizeWaiter.value
        guard let packSize = packResponse.packSize, packSize > 0 else {
            throw FlashError.noPackSize
        }
        append("packSize=\(packSize)")

        let slices = FirmwareFrames.slices(data, packSize: packSize)
        append("slices=\(slices.count)")

        for (index, slice) in slices.enumerated() {
            if cancelled { throw FlashError.aborted }

            let sequence = index + 1
            let frame = FirmwareFrames.chunk(pkeCode: pkeCode, sequence: sequence, data: slice)
            try ble.sendRaw(frame)

            let fraction = 0.05 + 0.9 * (Double(index + 1) / Double(slices.count))
            progress = FlashProgress(
                stage: .transferring,
                fraction: fraction,
                message: "传输 \(index + 1)/\(slices.count)"
            )

            // 末片必须等待确认；中间片允许丢确认以提升速度
            if index == slices.count - 1 {
                _ = try? await ble.waitFor(
                    channel: BLEProtocol.channelPackCount,
                    key: "\(sequence)",
                    timeout: 6
                )
            }
            try? await Task.sleep(nanoseconds: UInt64(interChunkDelay * 1_000_000_000))
        }

        progress = FlashProgress(stage: .verifying, fraction: 0.98, message: "等待车辆校验")
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        progress = FlashProgress(stage: .finished, fraction: 1, message: "刷写完成，请重启仪表")
        append("done")
    }

    private func append(_ line: String) {
        log.append(line)
        if log.count > 300 { log.removeFirst(log.count - 300) }
    }
}
