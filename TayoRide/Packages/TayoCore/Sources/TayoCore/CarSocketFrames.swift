import Foundation

/// 4G 远控 socket 的帧构造。
///
/// 逆向自 `ClientSocket`：
/// - 登录：`*UL,<userCode>,<idfv>,113.114227,22.561628,<random>,<enc3>,<appVersion>#`
/// - 指令：`<mark><userCode>,<pkeCode>,<random>,<enc3>`
///   其中 mark 自带逗号，例如 `*ULoc,` / `*UClear,` / `*UChase,`
/// - `<enc3> = AES128Encrypt(hex("yyyyMMdd"+"HHmmssSS"), key: dataForHexString(enc2))`
/// - `enc2 = AES128Encrypt2(enc1, key: random)`，enc1 = AES128Encrypt(mcuid, key: "TAYOBTa1YCWc2gTS")
/// - `AES128Encrypt2` 把 enc1 的第 12..16 字节与 random 的 4 字节逐位异或
///
/// 整帧 UTF-8 后做 RSA/PKCS#1 加密，得到固定 256 字节，直接写入 TCP。
public enum CarSocketFrames {

    public static let transportKey = "TAYOBTa1YCWc2gTS"

    /// 官方写死的兜底坐标（深圳），服务端不校验。
    public static let fallbackLongitude = "113.114227"
    public static let fallbackLatitude = "22.561628"

    public enum FrameError: Error, Equatable {
        case invalidMCUID
        case invalidRandom
        case encryptionFailed
    }

    /// 8 位大写十六进制随机串（4 字节，每字节 `%x`，不足两位补 0）。
    public static func randomHex() -> String {
        (0..<4).map { _ in
            let byte = UInt8.random(in: 0...255)
            return String(format: "%02X", byte)
        }.joined()
    }

    /// `yyyyMMdd` + `HHmmssSS`，东八区。
    public static func timestamp(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        formatter.dateFormat = "yyyyMMddHHmmssSS"
        return formatter.string(from: date)
    }

    /// AES128Encrypt2：enc1 的 12..16 字节与 key 的前 4 字节异或。
    public static func mix(_ enc1Hex: String, keyHex: String) -> String? {
        guard var data = Hex.decode(enc1Hex), data.count >= 16,
              let key = Hex.decode(keyHex), key.count >= 4 else { return nil }
        for offset in 0..<4 {
            data[12 + offset] ^= key[offset]
        }
        return Hex.encode(data)
    }

    /// 生成 enc3。
    static func encryptedTimestamp(mcuid: String, random: String, date: Date) throws -> String {
        guard let mcuidData = Hex.decode(mcuid), mcuidData.count == 16 else {
            throw FrameError.invalidMCUID
        }
        guard let enc1Data = try? AESECB.encrypt(mcuidData, key: Data(transportKey.utf8)) else {
            throw FrameError.encryptionFailed
        }
        let enc1 = Hex.encode(enc1Data)
        guard let enc2 = mix(enc1, keyHex: random), let key = Hex.decode(enc2) else {
            throw FrameError.invalidRandom
        }
        let dateHex = Hex.encode(Data(timestamp(date).utf8))
        guard let plain = Hex.decode(dateHex) else { throw FrameError.encryptionFailed }
        guard let cipher = try? AESECB.encrypt(plain, key: key) else {
            throw FrameError.encryptionFailed
        }
        return Hex.encode(cipher)
    }

    /// 登录帧（官方 `-[ClientSocket sendLoginMarkWithLocation:]`）：
    /// `*UL,<userCode>,3456788,113.114227,22.561628#`
    ///
    /// 注意：官方登录帧**不带** UUID / random / enc3 / appVersion；
    /// 之前按 BLE 思路拼的登录帧虽然服务端会回 `OK#`，但不会把连接绑定到车辆，
    /// 后续 4G 指令因此全部无响应。
    public static func login(
        userCode: String,
        uuid: String = "",
        mcuid: String = "",
        appVersion: String = "",
        random: String = randomHex(),
        date: Date = Date()
    ) throws -> String {
        _ = uuid; _ = mcuid; _ = appVersion; _ = random; _ = date
        return "*UL,\(userCode),3456788,\(fallbackLongitude),\(fallbackLatitude)#"
    }

    /// 指令帧。`mark` 必须自带结尾逗号，例如 `*ULoc,`。
    ///
    /// 官方 `-[ClientSocket send4gMark:]` 先拼
    /// `"<mark><userCode>,<pkeCode>,<random>,<enc3>"`，
    /// 再由 `sendMessage:timeOut:tag:` 包成 `*AH,<payload>#`，
    /// 最后用 `DYEncryptor` RSA 加密后写 socket。
    /// 这里返回的是加密前的明文 payload（`*AH,...#`）。
    public static func command(
        mark: String,
        userCode: String,
        pkeCode: String,
        mcuid: String,
        random: String = randomHex(),
        date: Date = Date()
    ) throws -> String {
        let enc3 = try encryptedTimestamp(mcuid: mcuid, random: random, date: date)
        return "*AH,\(mark)\(userCode),\(pkeCode),\(random),\(enc3)#"
    }

    /// 从服务器明文响应判断锁状态。
    ///
    /// 官方协议：
    /// - `*AM,1,1#` 上锁成功（云端 lock = 0，即「关锁」）
    /// - `*AM,2,1#` 解锁成功（云端 lock = 1）
    /// - `*AM,x,0#` 失败
    public static func lockState(from message: String) -> Bool? {
        if message.contains("*AM,1,1#") { return true }
        if message.contains("*AM,2,1#") { return false }
        return nil
    }

    public static func succeeded(_ message: String, action: Int) -> Bool {
        if message.contains(",OK#") || message.hasSuffix("OK#") { return true }
        return message.contains("*AM,\(action),1#")
    }
}
