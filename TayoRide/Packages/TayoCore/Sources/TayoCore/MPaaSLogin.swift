import Foundation
import Security
import CommonCrypto
import Compression

/// mPaaS `mgw.htm` 登录（协议抄自 `com.tayo.msbox` 的解密样本）。
///
/// 链路：
/// 1. 组 JSON：`[{"_requestBody":{lang,deviceSign,password,grant_type,usercode,brand,sys}}]`
/// 2. `requestData` 的 base64 + 固定 secret 做 MD5，得到 `sign`
/// 3. gzip(JSON) → AES-128-CBC(IV=0, PKCS#7) → 16B key 用 RSA-4096 PKCS#1 包裹
/// 4. 信封：`01 | u24(rsaLen) | RSA | 0x0F | u24(aesLen) | AES`
/// 5. 响应是同一把 AES key 的 CBC 密文（可能 gzip）
///
/// 关键点（已用 `proxypin_export_2026-12-08.har` 的成功登录校准）：
/// - 明文是 **JSON**，不是 form；
/// - `deviceSign = "01:" + MD5(去掉 TEMP- 的 deviceId + deviceModel + appVersion)`；
/// - `signType: 0` + 固定 secret 的 MD5 可以过官方 mgw，实测 `result-status: 1000`，
///   返回 `sys=209` 的 accessToken（车辆接口可用）。
/// 默认启用；失败回退到 `ifino` / H5 明文通道。
public final class MPaaSLoginClient {

    public struct Configuration: Sendable {
        public var mgwURL = URL(string: "https://mgw.mpaas.cn-hangzhou.aliyuncs.com/mgw.htm")!
        public var appId = "ALIPUBF8E25C4190939"
        public var productId = "ALIPUBF8E25C4190939_ANDROID"
        public var platform = "ANDROID"
        public var appVersion = "v1.60"
        public var productVersion = "10.2.3.1"
        public var workspaceId = "dev"
        /// msbox 的签名密钥（不带结尾的 `&`）。
        public var signSecret = "94bd6c898efe5876923c5d0daf6c6ee6"
        public var deviceModel = "Xiaomi 25067PYE3C;17"
        public var timeout: TimeInterval = 20

        public init() {}
    }

    public var configuration: Configuration
    private let session: URLSession
    private var cachedKey: SecKey?

    /// RSA-4096 公钥（PKCS#1 DER，base64）。与官方 `mPaaSCrypt/PubKey` 相同。
    public static let publicKeyBase64 = "MIICCgKCAgEAokdHkk+FNCeKljsSNRCRlnTvPQyrAUduWKwFI/GZpkn3QQSVGFT3PENx59wUyNRsqj3FAoJB6cVy/Zwho9XKeQCQgI+bzm93FH/XI4+oaXdlKv3FNlJ3qkv3NmbiFxTgVfZPWQECHnLG28r0YqqOpOsv6qdRtGYiCiP/va1g8LT1x/EyDu8E1MV0sDsTMnN6Vyt9fElFxkiNtaMi3G48dkFz6Z0xpD/3LbbzuNBiBYHtSvEc1I/n/2g36g8M78sZjp2ggMKNeOpWu6eG7Re/8TNnOI7JYoCfBprOGCbyPzsjSTS6K+4zBAcPx/mv/KY32+KGfGNq4sBJH7l9Lg94zn5bM6GWPc1KbLYqBieEhW4SABaKWB+Zbh+/PaPay4U5VoRkKy8ClGKxv8Ubx0ysb1G2UorEQ8Hp99C8ZxNsLviykBgI3mHHxBC4qhoQzFjbleJLaaWJQJCaVFTenzr2OanXz7P/a+cbWhh8SGk9shXKLJvwop1nvQWR8tluLiz/erymdW6UN87XMjysN7XcTRpNx/0B2wiKEZ9pttb+f/6NBVduyGjmoRxpDOcaorFbmpMVqW2MH0Obh1bSI3/iQCQpnkOt96nPc9f0VnsMmt7wnk2hHc7+8sP6ItQyjrSKIXbDe6mmgPNB9ZAeBIwXZ02nwcqJOP3z4h5PVCJVTIECAwEAAQ=="

    public init(configuration: Configuration = .init(), session: URLSession = .shared) {
        self.configuration = configuration
        self.session = session
    }

    // MARK: - 登录

    public func login(account: String, password: String) async throws -> LoginSession {
        let fullDeviceID = Self.deviceID()
        let strippedID = fullDeviceID.hasPrefix("TEMP-")
            ? String(fullDeviceID.dropFirst(5))
            : fullDeviceID
        // 与 msbox 一致：deviceSign = "01:" + MD5(deviceId + deviceModel + appVersion)
        let deviceSign = "01:" + MD5.hex(strippedID + configuration.deviceModel + configuration.appVersion)

        // msbox 的 JSON key 顺序（服务端按收到的 base64 验签，顺序固定即可）。
        let jsonBody = "[{\"_requestBody\":{"
            + "\"lang\":\"CH\","
            + "\"deviceSign\":\"\(deviceSign)\","
            + "\"password\":\"\(Self.jsonEscape(password))\","
            + "\"grant_type\":\"password\","
            + "\"usercode\":\"\(Self.jsonEscape(account))\","
            + "\"brand\":\"升仕\","
            + "\"sys\":209"
            + "}}]"
        let requestData = Data(jsonBody.utf8)

        let ts = Self.encodeTimestamp(Int(Date().timeIntervalSince1970 * 1000))
        let signContent = configuration.signSecret + "&"
            + "Operation-Type=com.tayo.msbox.login&Request-Data="
            + requestData.base64EncodedString()
            + "&Ts=" + ts
        let sign = MD5.hex(signContent)

        let aesKey = Self.randomAlphabet(16).data(using: .utf8) ?? Data()
        let gzipped = try Self.gzip(requestData)
        let aesCipher = try Self.aesCBC(gzipped, key: aesKey, encrypt: true)
        let rsaCipher = try rsaEncrypt(aesKey)

        var body = Data([0x01])
        body.append(Self.u24(rsaCipher.count))
        body.append(rsaCipher)
        body.append(0x0F)
        body.append(Self.u24(aesCipher.count))
        body.append(aesCipher)

        var request = URLRequest(url: configuration.mgwURL)
        request.httpMethod = "POST"
        request.timeoutInterval = configuration.timeout
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue(
            "msbox/114 CFNetwork/3896.100.1.2.1 Darwin/27.0.0",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue(fullDeviceID, forHTTPHeaderField: "did")
        request.setValue(strippedID, forHTTPHeaderField: "x-request-deviceid")
        request.setValue(configuration.deviceModel, forHTTPHeaderField: "x-request-devicemodel")
        request.setValue(configuration.appVersion, forHTTPHeaderField: "x-request-appversion")
        request.setValue(configuration.appId, forHTTPHeaderField: "appid")
        request.setValue(configuration.platform, forHTTPHeaderField: "platform")
        request.setValue(configuration.workspaceId, forHTTPHeaderField: "workspaceid")
        request.setValue(configuration.productId, forHTTPHeaderField: "productid")
        request.setValue(configuration.productVersion, forHTTPHeaderField: "productversion")
        request.setValue("2", forHTTPHeaderField: "version")
        request.setValue("com.tayo.msbox.login", forHTTPHeaderField: "operation-type")
        request.setValue(ts, forHTTPHeaderField: "ts")
        request.setValue(sign, forHTTPHeaderField: "sign")
        request.setValue("0", forHTTPHeaderField: "signtype")
        request.setValue("com.tayo.msbox", forHTTPHeaderField: "x-app-sys-id")
        request.setValue("1", forHTTPHeaderField: "x-mgs-encryption")
        request.setValue("mgss", forHTTPHeaderField: "x-content-encoding")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw MPaaSLoginError.invalidResponse
        }
        let status = http.value(forHTTPHeaderField: "Result-Status")
            ?? http.value(forHTTPHeaderField: "result-status")
        let memo = (http.value(forHTTPHeaderField: "Memo") ?? "").removingPercentEncoding ?? ""
        if let status, status != "1000" {
            throw MPaaSLoginError.server(Int(status) ?? -1, memo)
        }
        guard !data.isEmpty else { throw MPaaSLoginError.invalidResponse }

        let plain = try Self.aesCBC(data, key: aesKey, encrypt: false)
        let jsonData = plain.first == 0x1F ? try Self.gunzip(plain) : plain
        let object = try JSONSerialization.jsonObject(with: jsonData)
        let json = JSONObject(any: object)
        guard let token = json?.string("accessToken", "access_token", "token")
                ?? json?.object("data")?.string("accessToken", "access_token", "token") else {
            let message = json?.string("msg", "message") ?? "mgw 登录未返回 accessToken"
            throw MPaaSLoginError.noToken(message)
        }
        let user = json?.object("data")?.object("user") ?? json?.object("user")
        return LoginSession(
            accessToken: token,
            refreshToken: json?.string("refreshToken", "refresh_token")
                ?? json?.object("data")?.string("refreshToken", "refresh_token"),
            expiresIn: json?.int("expiresIn", "expires_in"),
            tokenType: "Bearer",
            userId: user?.string("code", "userId") ?? json?.string("userId"),
            userName: user?.string("nickName", "name") ?? json?.string("userName"),
            channel: "209"
        )
    }

    // MARK: - 设备 ID

    private static let deviceIDKey = "com.tayo.msbox.device-id"

    static func deviceID() -> String {
        if let saved = UserDefaults.standard.string(forKey: deviceIDKey), !saved.isEmpty {
            return saved.hasPrefix("TEMP-") ? saved : "TEMP-" + saved
        }
        // 与原版一致：存 "TEMP-" + 24 位随机串；请求头用去掉前缀的值。
        let generated = "TEMP-" + randomAlphabet(24)
        UserDefaults.standard.set(generated, forKey: deviceIDKey)
        return generated
    }

    // MARK: - RSA

    private func rsaEncrypt(_ data: Data) throws -> Data {
        let key = try publicKey()
        var error: Unmanaged<CFError>?
        guard let cipher = SecKeyCreateEncryptedData(
            key,
            .rsaEncryptionPKCS1,
            data as CFData,
            &error
        ) else {
            throw MPaaSLoginError.rsaFailed
        }
        return cipher as Data
    }

    private func publicKey() throws -> SecKey {
        if let cachedKey { return cachedKey }
        guard let der = Data(base64Encoded: Self.publicKeyBase64) else {
            throw MPaaSLoginError.badPublicKey
        }
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPublic
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(der as CFData, attributes as CFDictionary, &error) else {
            throw MPaaSLoginError.badPublicKey
        }
        cachedKey = key
        return key
    }

    // MARK: - AES-CBC

    static func aesCBC(_ input: Data, key: Data, encrypt: Bool) throws -> Data {
        var output = Data(count: input.count + kCCBlockSizeAES128)
        var moved = 0
        let iv = [UInt8](repeating: 0, count: kCCBlockSizeAES128)
        let status = output.withUnsafeMutableBytes { outRaw in
            input.withUnsafeBytes { inRaw in
                key.withUnsafeBytes { keyRaw in
                    iv.withUnsafeBytes { ivRaw in
                        CCCrypt(
                            CCOperation(encrypt ? kCCEncrypt : kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyRaw.baseAddress,
                            key.count,
                            ivRaw.baseAddress,
                            inRaw.baseAddress,
                            input.count,
                            outRaw.baseAddress,
                            outRaw.count,
                            &moved
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess else {
            throw MPaaSLoginError.aesFailed(status)
        }
        return output.prefix(moved)
    }

    // MARK: - gzip

    static func gzip(_ data: Data) throws -> Data {
        var out = Data([0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03])
        out.append(try rawDeflate(data))
        appendLE(crc32(data), to: &out)
        appendLE(UInt32(truncatingIfNeeded: data.count), to: &out)
        return out
    }

    static func gunzip(_ data: Data) throws -> Data {
        guard data.count > 18, data[0] == 0x1F, data[1] == 0x8B else { return data }
        let flags = data[3]
        var offset = 10
        if flags & 0x04 != 0 { // FEXTRA
            guard offset + 2 <= data.count else { throw MPaaSLoginError.gzipFailed }
            let xlen = Int(data[offset]) | (Int(data[offset + 1]) << 8)
            offset += 2 + xlen
        }
        if flags & 0x08 != 0 { // FNAME
            while offset < data.count, data[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 0x10 != 0 { // FCOMMENT
            while offset < data.count, data[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 0x02 != 0 { offset += 2 } // FHCRC
        let end = data.count - 8
        guard offset < end else { throw MPaaSLoginError.gzipFailed }
        let deflated = data.subdata(in: offset..<end)
        let capacity = max(64 * 1024, deflated.count * 16)
        var output = [UInt8](repeating: 0, count: capacity)
        let written = deflated.withUnsafeBytes { src in
            compression_decode_buffer(
                &output, capacity,
                src.bindMemory(to: UInt8.self).baseAddress!, deflated.count,
                nil, COMPRESSION_ZLIB
            )
        }
        guard written > 0 else { throw MPaaSLoginError.gzipFailed }
        return Data(output.prefix(written))
    }

    private static func rawDeflate(_ data: Data) throws -> Data {
        let capacity = max(64 * 1024, data.count + 64 * 1024)
        var output = [UInt8](repeating: 0, count: capacity)
        let scratchSize = compression_encode_scratch_buffer_size(COMPRESSION_ZLIB)
        var scratch = [UInt8](repeating: 0, count: scratchSize)
        let written = data.withUnsafeBytes { src in
            compression_encode_buffer(
                &output, capacity,
                src.bindMemory(to: UInt8.self).baseAddress!, data.count,
                &scratch, COMPRESSION_ZLIB
            )
        }
        guard written > 0 else { throw MPaaSLoginError.gzipFailed }
        return Data(output.prefix(written))
    }

    // MARK: - 工具

    private static let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+/")

    static func encodeTimestamp(_ milliseconds: Int) -> String {
        guard milliseconds > 0 else { return "0" }
        var value = milliseconds
        var chars: [Character] = []
        while value > 0 {
            chars.append(alphabet[value & 0x3F])
            value >>= 6
        }
        return String(chars.reversed())
    }

    static func randomAlphabet(_ count: Int) -> String {
        String((0..<count).map { _ in alphabet[Int.random(in: 0..<alphabet.count)] })
    }

    static func u24(_ value: Int) -> Data {
        Data([
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF)
        ])
    }

    static func jsonEscape(_ value: String) -> String {
        var out = ""
        out.reserveCapacity(value.count)
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out
    }

    private static let crcTable: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = (value & 1) != 0 ? (0xEDB88320 ^ (value >> 1)) : (value >> 1)
        }
        return value
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var value: UInt32 = 0xFFFFFFFF
        for byte in data {
            value = crcTable[Int((value ^ UInt32(byte)) & 0xFF)] ^ (value >> 8)
        }
        return value ^ 0xFFFFFFFF
    }

    private static func appendLE(_ value: UInt32, to data: inout Data) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }
}

public enum MPaaSLoginError: Error, LocalizedError {
    case badPublicKey
    case rsaFailed
    case gzipFailed
    case aesFailed(Int32)
    case invalidResponse
    case server(Int, String)
    case noToken(String)

    public var errorDescription: String? {
        switch self {
        case .badPublicKey: return "mgw 公钥无效"
        case .rsaFailed: return "RSA 加密失败"
        case .gzipFailed: return "gzip 处理失败"
        case .aesFailed(let status): return "AES 处理失败（\(status)）"
        case .invalidResponse: return "mgw 响应格式异常"
        case .server(let code, let memo):
            return "mgw 拒绝（\(code)）：\(memo.isEmpty ? "未知原因" : memo)"
        case .noToken(let message): return message
        }
    }
}
