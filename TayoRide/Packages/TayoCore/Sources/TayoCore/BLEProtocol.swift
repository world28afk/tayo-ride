import Foundation

/// 车机 BLE 协议常量与帧编解码。
///
/// 逆向结论（详见 docs/03-BLE协议规范.md）：
/// - 使用 Nordic UART Service：`6E400001` 服务、`6E400002` 写、`6E400003` 通知。
/// - 广播名包含 `PKE`；`mcuid` 取自广播包 manufacturer data 的十六进制串。
/// - 手机 → 车：`*BT,<pke>,10,<channel>,<mark>[,<payload>]#`
/// - 车 → 手机：`*AT,<pke>,10,<channel>,<a>[,<b>]#`
public enum BLEProtocol {

    // MARK: - GATT

    public static let serviceUUID = "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
    public static let writeCharacteristicUUID = "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"
    public static let notifyCharacteristicUUID = "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"

    /// 车机广播名固定包含该关键字（原 App 用 `[name containsString:@"PKE"]` 过滤）。
    public static let deviceNameKeyword = "PKE"

    // MARK: - 帧结构

    public static let requestPrefix = "*BT"
    public static let responsePrefix = "*AT"
    public static let terminator = "#"

    /// 命令通道：携带加密载荷。
    public static let channelCommand = "001"
    /// 记录/参数通道：明文参数。
    public static let channelRecord = "007"

    /// 车 → 手机推送的随机码通道。
    public static let channelRandomCode = "008"
    /// 固件分片大小。
    public static let channelPackSize = "011"
    /// 固件分片数量。
    public static let channelPackCount = "012"

    // MARK: - 帧构造

    /// 握手：`*BT,<pke>,10,001,7#`，车机回 `*AT,<pke>,10,008,<randomCode>#`。
    public static func handshake(pkeCode: String) -> String {
        requestFrame(pkeCode: pkeCode, channel: channelCommand, mark: BikeMark.handshake.rawValue)
    }

    /// 控制命令：`*BT,<pke>,10,001,<mark>,<encryptedPayload>#`。
    public static func command(pkeCode: String, mark: BikeMark, encryptedPayload: String) -> String {
        requestFrame(pkeCode: pkeCode, channel: channelCommand, mark: mark.rawValue, payload: encryptedPayload)
    }

    /// 记录命令：`*BT,<pke>,10,007,<mark>,<param>#`（参数为明文）。
    public static func record(pkeCode: String, mark: String, param: String) -> String {
        requestFrame(pkeCode: pkeCode, channel: channelRecord, mark: mark, payload: param)
    }

    public static func requestFrame(pkeCode: String, channel: String, mark: String, payload: String? = nil) -> String {
        var frame = "\(requestPrefix),\(pkeCode),10,\(channel),\(mark)"
        if let payload, !payload.isEmpty {
            frame += ",\(payload)"
        }
        return frame + terminator
    }

    // MARK: - 帧解析

    /// 解析车机回包。允许多个包粘在一起，取第一个完整帧。
    public static func parse(_ raw: String) -> BikeResponse? {
        guard let startRange = raw.range(of: responsePrefix),
              startRange.upperBound < raw.endIndex,
              let endRange = raw.range(of: terminator, range: startRange.upperBound..<raw.endIndex) else {
            return nil
        }

        var body = String(raw[startRange.lowerBound..<endRange.upperBound])
        body = body.replacingOccurrences(of: responsePrefix, with: "")
        body = body.replacingOccurrences(of: terminator, with: "")

        let parts = body.components(separatedBy: ",")
        // ["", pke, "10", channel, args...]
        guard parts.count >= 5 else { return nil }

        return BikeResponse(
            pkeCode: parts[1],
            length: parts[2],
            channel: parts[3],
            args: Array(parts[4...])
        )
    }

    /// 从广播 manufacturer data 中提取 mcuid。
    ///
    /// 原 App 直接把 manufacturer data 转成十六进制串后按固定区间截取，
    /// 这里保留原始十六进制串并把截取规则做成可配置，便于适配新车型。
    public static func mcuid(fromManufacturerData data: Data, range: Range<Int>? = nil) -> String {
        let hex = Hex.encode(data)
        guard let range else { return hex }
        let lower = max(0, range.lowerBound)
        let upper = min(hex.count, range.upperBound)
        guard lower < upper else { return hex }
        let start = hex.index(hex.startIndex, offsetBy: lower)
        let end = hex.index(hex.startIndex, offsetBy: upper)
        return String(hex[start..<end])
    }
}

/// 手机 → 车的控制指令标记（`mark`）。
public enum BikeMark: String, CaseIterable, Sendable {
    case lock = "1"
    case unlock = "2"
    case fuelTank = "5"
    case seat = "6"
    /// 握手 / 刷新随机码
    case handshake = "7"

    public var displayName: String {
        switch self {
        case .lock: return "上锁"
        case .unlock: return "解锁"
        case .fuelTank: return "开启油箱盖"
        case .seat: return "开启座垫"
        case .handshake: return "握手"
        }
    }
}

/// 车 → 手机的响应帧。
public struct BikeResponse: Equatable, Sendable {
    public let pkeCode: String
    public let length: String
    public let channel: String
    public let args: [String]

    public init(pkeCode: String, length: String, channel: String, args: [String]) {
        self.pkeCode = pkeCode
        self.length = length
        self.channel = channel
        self.args = args
    }

    /// 随机码（channel 008）
    public var randomCode: String? {
        channel == BLEProtocol.channelRandomCode ? args.first : nil
    }

    /// 固件分片大小（channel 011）
    public var packSize: Int? {
        channel == BLEProtocol.channelPackSize ? args.first.flatMap(Int.init) : nil
    }

    /// 固件分片数量（channel 012）
    public var packCount: Int? {
        channel == BLEProtocol.channelPackCount ? args.first.flatMap(Int.init) : nil
    }

    /// 控制命令应答：args[0] = mark，args[1] = "1" 成功 / "0" 失败
    public var commandAck: (mark: String, success: Bool)? {
        guard channel == BLEProtocol.channelCommand, args.count >= 2 else { return nil }
        return (args[0], args[1] == "1")
    }

    /// 记录命令应答：args[0] = 子命令，args[1] = 应答值
    public var recordAck: (command: String, ack: String)? {
        guard channel == BLEProtocol.channelRecord, args.count >= 2 else { return nil }
        return (args[0], args[1])
    }

    /// 车况推送（11 段帧，具体字段含义随车型不同，见 TelemetrySchema）。
    public var telemetryFields: [String]? {
        args.count >= 7 ? args : nil
    }
}
