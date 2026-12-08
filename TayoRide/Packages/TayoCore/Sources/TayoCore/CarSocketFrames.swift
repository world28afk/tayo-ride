import Foundation

/// 4G 远控 socket 的帧构造（`www.sharpon.com:4510`）。
///
/// 全部结论来自对 `com.tayo.msbox 1.67` 的 `-[ClientSocket sendLoginMarkWithLocation:]`
/// / `-[ClientSocket send4gMark:]` / `-[ClientSocket sendMessage:timeOut:tag:]` 反汇编，
/// 并用真实账号对服务端逐帧实测通过（见 `tools/probe_4g_marks.py`）。
///
/// 加密链（与 BLE 共用一套常量）：
/// - `enc1 = AES128ECB(<mcuid 16 字节>, key: "TAYOBTa1YCWc2gTS")`
/// - `enc2 = enc1`，把第 12..16 字节与 4 字节 `random` 异或
/// - `enc3 = AES128ECB(ASCII("yyyyMMddHHmmssSS"), key: enc2)`
///
/// 帧（整帧先做 RSA/PKCS#1 v1.5，再写 256 字节原始数据）：
/// - 登录：`*UL,<userCode>,<uuid>,<lon>,<lat>,<random>,<enc3>,<appVersion>#`
/// - 指令：`<mark><userCode>,<pkeCode>,<random>,<enc3>#`
///
/// 注意：指令帧**没有** `*AH,` 前缀（那是另一类消息），mark 本身已带结尾逗号，
/// 所以指令帧是 `*ULoc,Z…,868…,A1B2C3D4,<32 hex>#` 这种形状。
public enum CarSocketFrames {

    public static let transportKey = "TAYOBTa1YCWc2gTS"

    /// 官方写死的兜底坐标（深圳），服务端不校验。
    public static let fallbackLongitude = "113.114227"
    public static let fallbackLatitude = "22.561628"

    /// 4G 指令标记与对应的 `*AM` 动作号。
    public enum Mark: String, Sendable, CaseIterable {
        case lock = "*ULoc,"
        case unlock = "*UClear,"
        case find = "*UF,"
        case refresh = "*RE,"

        /// 服务端回包 `*AM,<action>,<ok>#` 里的 action。
        public var action: Int {
            switch self {
            case .lock: return 1
            case .unlock: return 2
            case .find: return 3
            case .refresh: return 7
            }
        }

        public var displayName: String {
            switch self {
            case .lock: return "上锁"
            case .unlock: return "解锁"
            case .find: return "寻车"
            case .refresh: return "刷新"
            }
        }
    }

    public enum FrameError: Error, Equatable {
        case invalidMCUID
        case invalidRandom
        case encryptionFailed
    }

    // MARK: - 基础字段

    /// 8 位大写十六进制随机串（4 字节，每字节 `%02X`）。
    public static func randomHex() -> String {
        (0..<4).map { _ in String(format: "%02X", UInt8.random(in: 0...255)) }.joined()
    }

    /// `yyyyMMddHHmmssSS`，东八区（官方 `timeZoneForSecondsFromGMT:0x7080` = +8h）。
    public static func timestamp(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        formatter.dateFormat = "yyyyMMddHHmmssSS"
        return formatter.string(from: date)
    }

    /// AES128Encrypt2：`enc1` 的 12..16 字节与 `random` 的 4 字节异或。
    public static func mix(_ enc1Hex: String, randomHex: String) -> String? {
        guard var data = Hex.decode(enc1Hex), data.count >= 16,
              let key = Hex.decode(randomHex), key.count >= 4 else { return nil }
        for offset in 0..<4 {
            data[12 + offset] ^= key[offset]
        }
        return Hex.encode(data)
    }

    /// 生成 `enc1 / enc2 / enc3`，`enc3` 是登录帧与指令帧里真正携带的校验字段。
    public static func encryptedFields(
        mcuid: String,
        random: String,
        date: Date
    ) throws -> (enc1: String, enc2: String, enc3: String) {
        guard let mcuidData = Hex.decode(mcuid), mcuidData.count == 16 else {
            throw FrameError.invalidMCUID
        }
        guard let enc1Data = try? AESECB.encrypt(mcuidData, key: Data(transportKey.utf8)) else {
            throw FrameError.encryptionFailed
        }
        let enc1 = Hex.encode(enc1Data)
        guard let enc2 = mix(enc1, randomHex: random),
              let key = Hex.decode(enc2) else {
            throw FrameError.invalidRandom
        }
        let stamp = Data(timestamp(date).utf8)
        guard let cipher = try? AESECB.encrypt(stamp, key: key) else {
            throw FrameError.encryptionFailed
        }
        return (enc1, enc2, Hex.encode(cipher))
    }

    // MARK: - 帧

    /// 登录帧：`*UL,<userCode>,<uuid>,<lon>,<lat>,<random>,<enc3>,<appVersion>#`
    public static func login(
        userCode: String,
        uuid: String,
        mcuid: String,
        appVersion: String,
        random: String = randomHex(),
        date: Date = Date()
    ) throws -> String {
        let fields = try encryptedFields(mcuid: mcuid, random: random, date: date)
        return "*UL,\(userCode),\(uuid),\(fallbackLongitude),\(fallbackLatitude),\(random),\(fields.enc3),\(appVersion)#"
    }

    /// 指令帧：`<mark><userCode>,<pkeCode>,<random>,<enc3>#`
    public static func command(
        mark: Mark,
        userCode: String,
        pkeCode: String,
        mcuid: String,
        random: String = randomHex(),
        date: Date = Date()
    ) throws -> String {
        let fields = try encryptedFields(mcuid: mcuid, random: random, date: date)
        return "\(mark.rawValue)\(userCode),\(pkeCode),\(random),\(fields.enc3)#"
    }

    // MARK: - 回包

    /// 服务端 `*AM,<action>,<ok>#`，其中 1 上锁 / 2 解锁 / 3 寻车 / 7 刷新。
    public static func action(from message: String) -> (action: Int, success: Bool)? {
        guard let marker = message.range(of: "*AM,") else { return nil }
        let rest = message[marker.upperBound...]
        let parts = rest.split(separator: ",", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count >= 2, let action = Int(parts[0]) else { return nil }
        let ok = String(parts[1].prefix { $0 != "#" }).trimmingCharacters(in: .whitespaces) == "1"
        return (action, ok)
    }

    /// `*AM,1,1#` 上锁成功（云端 lock = 0，即「关锁」）；`*AM,2,1#` 解锁成功。
    public static func lockState(from message: String) -> Bool? {
        guard let result = Self.action(from: message), result.success else { return nil }
        switch result.action {
        case Mark.lock.action: return true
        case Mark.unlock.action: return false
        default: return nil
        }
    }

    public static func succeeded(_ message: String, action: Int) -> Bool {
        if let result = Self.action(from: message) {
            return result.action == action && result.success
        }
        return message.hasSuffix("OK")
    }

    /// 服务端拒绝：`FAIL` 或 `*AM,<action>,0#`。
    public static func failed(_ message: String, action: Int? = nil) -> Bool {
        if message.contains("FAIL") { return true }
        guard let result = Self.action(from: message) else { return false }
        if let action, result.action != action { return false }
        return !result.success
    }
}
