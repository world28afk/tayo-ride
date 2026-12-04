import Foundation

/// 仪表（TFT）固件刷写帧构造。
///
/// 逆向得到的流程（详见 docs/05-固件与升级流程.md）：
/// 1. 手机发 `*BT,<pke>,10,011,<文件名>,<字节数>,<crc32>#`
/// 2. 车机回 `*AT,<pke>,10,011,<分片大小>#`
/// 3. 手机按分片大小切片，逐片发 `*BT,<pke>,10,012,<序号>,<长度>,<hex数据>#`
/// 4. 车机回 `*AT,<pke>,10,012,<序号>,<状态>#`
public enum FirmwareFrames {

    public static func start(pkeCode: String, fileName: String, byteCount: Int, crc32: String) -> String {
        BLEProtocol.requestFrame(
            pkeCode: pkeCode,
            channel: BLEProtocol.channelPackSize,
            mark: fileName,
            payload: "\(byteCount),\(crc32)"
        )
    }

    public static func chunk(pkeCode: String, sequence: Int, data: Data) -> String {
        BLEProtocol.requestFrame(
            pkeCode: pkeCode,
            channel: BLEProtocol.channelPackCount,
            mark: "\(sequence)",
            payload: "\(data.count),\(Hex.encode(data))"
        )
    }

    /// 按分片大小切分固件。
    public static func slices(_ data: Data, packSize: Int) -> [Data] {
        guard packSize > 0 else { return [] }
        var result: [Data] = []
        var offset = 0
        while offset < data.count {
            let end = Swift.min(offset + packSize, data.count)
            result.append(data.subdata(in: offset..<end))
            offset = end
        }
        return result
    }
}

/// CRC32（IEEE 802.3，与 zlib `crc32` 一致）。
public enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index -> UInt32 in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = (value & 1) == 1 ? (0xEDB88320 ^ (value >> 1)) : (value >> 1)
        }
        return value
    }

    public static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }

    public static func hexString(_ data: Data) -> String {
        String(format: "%08x", checksum(data))
    }
}

/// 刷写进度。
public struct FlashProgress: Equatable, Sendable {
    public enum Stage: String, Sendable {
        case preparing = "准备"
        case handshaking = "握手"
        case transferring = "传输"
        case verifying = "校验"
        case finished = "完成"
        case failed = "失败"
    }

    public let stage: Stage
    /// 0...1
    public let fraction: Double
    public let message: String

    public init(stage: Stage, fraction: Double, message: String) {
        self.stage = stage
        self.fraction = fraction
        self.message = message
    }

    public static func preparing(_ message: String = "正在准备固件") -> FlashProgress {
        .init(stage: .preparing, fraction: 0, message: message)
    }

    public static func failed(_ message: String) -> FlashProgress {
        .init(stage: .failed, fraction: 0, message: message)
    }
}
