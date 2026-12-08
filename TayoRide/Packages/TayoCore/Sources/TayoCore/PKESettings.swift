import Foundation

/// PKE（无感钥匙）车辆设置。
///
/// 字段与文案照搬官方 / 一方骑行的「车辆设置」页：
/// 钥匙检测方式、超时断电时间、ESS 紧急刹车报警、
/// 着车双击坐垫键开坐垫、手刹报警。
///
/// BLE 通道格式：
/// - 读：`AT+READ_PARAM` → `READ_PARAM=5,<mode>,<timeout>,<ess>,<seat>,<handbrake>`
/// - 写：`AT+SET_PARAM=5,<mode>,<timeout>,<ess>,<seat>,<handbrake>`
public struct PKESettings: Codable, Equatable, Sendable {

    /// 钥匙检测方式。数值与官方 3 选项一一对应。
    public enum KeyMode: Int, Codable, CaseIterable, Sendable {
        case startupOnly = 0
        case afterIdle = 1
        case immediate = 2

        /// 界面文案（与官方页面一致）。
        public var title: String {
            switch self {
            case .immediate: return "开机持续检测钥匙，钥匙离开马上断电"
            case .afterIdle: return "开机持续检测钥匙，钥匙离开后仅锁定ECU不断电，无任何操作后断电"
            case .startupOnly: return "仅开机检测一次钥匙，无任何操作超时后断电"
            }
        }

        /// 页面展示顺序：马上断电 → 锁 ECU → 仅开机检测。
        public static let displayOrder: [KeyMode] = [.immediate, .afterIdle, .startupOnly]
    }

    public var keyMode: KeyMode?
    public var timeoutMinutes: Int?
    public var ess: Bool?
    public var seatDoublePress: Bool?
    public var handbrake: Bool?

    public init(
        keyMode: KeyMode? = nil,
        timeoutMinutes: Int? = nil,
        ess: Bool? = nil,
        seatDoublePress: Bool? = nil,
        handbrake: Bool? = nil
    ) {
        self.keyMode = keyMode
        self.timeoutMinutes = timeoutMinutes
        self.ess = ess
        self.seatDoublePress = seatDoublePress
        self.handbrake = handbrake
    }

    public static let empty = PKESettings()

    /// 五项都读到才允许写回。
    public var isComplete: Bool {
        keyMode != nil && timeoutMinutes != nil && ess != nil && seatDoublePress != nil && handbrake != nil
    }

    /// `AT+SET_PARAM=5,...` 的参数部分；缺项时返回 nil。
    public var atPayload: String? {
        guard let keyMode, let timeoutMinutes, let ess, let seatDoublePress, let handbrake else {
            return nil
        }
        let values = [
            String(keyMode.rawValue),
            String(timeoutMinutes),
            ess ? "1" : "0",
            seatDoublePress ? "1" : "0",
            handbrake ? "1" : "0"
        ]
        return (["5"] + values).joined(separator: ",")
    }

    /// 从任意包含 `READ_PARAM=` 的串里解析。
    ///
    /// 兼容 `AT+READ_PARAM=5,...` / `READ_PARAM=5,...` / 带 `#`、`\r\n` 的回包。
    public static func parse(_ line: String) -> PKESettings? {
        guard let range = line.range(of: "READ_PARAM=") else { return nil }
        let tokens = line[range.upperBound...]
            .split(whereSeparator: { $0 == "," || $0 == "#" || $0 == "\r" || $0 == "\n" || $0 == " " })
            .map(String.init)
        guard let first = tokens.first, let count = Int(first), (1...12).contains(count) else { return nil }
        let values = Array(tokens.dropFirst().prefix(count)).compactMap(Int.init)
        guard values.count == count else { return nil }
        return from(values: values)
    }

    /// 从 `[mode, timeout, ess, seat, handbrake]` 构造。
    public static func from(values: [Int]) -> PKESettings? {
        guard values.count >= 3 else { return nil }
        var settings = PKESettings()
        settings.keyMode = KeyMode(rawValue: values[0])
        settings.timeoutMinutes = values.count > 1 ? values[1] : nil
        settings.ess = values.count > 2 ? values[2] != 0 : nil
        settings.seatDoublePress = values.count > 3 ? values[3] != 0 : nil
        settings.handbrake = values.count > 4 ? values[4] != 0 : nil
        return settings
    }
}
