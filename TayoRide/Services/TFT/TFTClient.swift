//
//  TFTClient.swift
//  ShiRide → 升仕 TFT 投屏协议（EasyConn）iOS 移植骨架
//
//  依据：refer/ShiRide-1.3.28.apk 反编译 + libc9x.so 反汇编
//  详细字段表/时序/证据见同目录 TFT_PROTOCOL.md
//
//  设计原则
//  - 手机是 TCP 服务端（10922 控制 / 10921 媒体控制 / 10920 视频），TFT 反向连入。
//  - 探测阶段手机主动连 TFT（mDNS `_EasyConn._tcp` 或网关 :10930）。
//  - 鉴权：RSA-1024 + NONEwithRSA（PKCS#1 v1.5，无摘要）+ Base64。
//  - 视频：H.264 Baseline，Annex-B，每帧 AUD 开头，IDR 带 SPS/PPS，拉模式（0x0072 → u32le len + AU）。
//
//  ⚠️ 标注 `UNVERIFIED` 的地方是 TFT 固件侧语义无法从 APK 证实，需要联调确认。
//
//  iOS 必配：
//  - Info.plist: NSLocalNetworkUsageDescription
//  - Info.plist: NSBonjourServices = ["_EasyConn._tcp"]
//  - Entitlement: com.apple.developer.networking.HotspotConfiguration
//  - 屏幕采集需要 ReplayKit Broadcast Upload Extension（普通 App 不能全屏采集）
//

import Foundation
import Network
import NetworkExtension
import Security
import VideoToolbox
import CoreMedia
import CoreVideo
import UIKit

// MARK: - 日志

enum TFTLog {
    static var enabled = true
    static func d(_ tag: String, _ msg: @autoclosure () -> String) {
        guard enabled else { return }
        print("[TFT/\(tag)] \(msg())")
    }
    static func e(_ tag: String, _ msg: @autoclosure () -> String) {
        print("[TFT/\(tag)] ERROR \(msg())")
    }
}

// MARK: - 错误

enum TFTError: LocalizedError {
    case qr(String)
    case wifi(String)
    case discovery(String)
    case probe(String)
    case crypto(String)
    case protocolViolation(String)
    case timeout(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .qr(let s): return "二维码错误: \(s)"
        case .wifi(let s): return "WiFi 错误: \(s)"
        case .discovery(let s): return "发现失败: \(s)"
        case .probe(let s): return "探测失败: \(s)"
        case .crypto(let s): return "鉴权错误: \(s)"
        case .protocolViolation(let s): return "协议错误: \(s)"
        case .timeout(let s): return "超时: \(s)"
        case .cancelled: return "已取消"
        }
    }
}

// MARK: - 1. 二维码解析（对应 defpackage/km2.c + wz8 + ns1.a）

/// TFT 仪表信息（二维码解析结果）
struct TFTInstrument: Equatable {
    var modelId: Int?
    var sn: String?
    var action: Int?
    var ssid: String
    var password: String?
    var auth: String?
    var name: String?
    var mac: String?
    var machineType: String?
    var unknown: [String: String]

    /// 对应 ns1.a(wz8)：扫码结果是否可用于发起投屏。
    ///
    /// 官方仪表二维码可能只带 `ssid` + `machinetype`（WiFi 为开放网络、没有密码/MAC），
    /// 所以这里只在「有密码」时才校验加密方式，不再强制要求 mac。
    var isSupported: Bool {
        if let mt = machineType, mt.hasPrefix("JD_") { return false }
        guard !ssid.isEmpty else { return false }
        guard let pwd = password, !pwd.isEmpty else { return true }
        let normalized = (auth ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let allowed: Set<String> = ["", "WPA-PSK", "WPA2-PSK", "WPA/WPA2-PSK", "WPA_PSK",
                                    "WPA2", "WPA3-SAE", "WPA3", "SAE"]
        return allowed.contains(normalized)
    }

    /// 供 NEHotspotConfiguration 使用的加密类型；没有密码就是开放网络。
    var hotspotEncryption: TFTWiFiEncryption {
        guard let pwd = password, !pwd.isEmpty else { return .open }
        let a = (auth ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        switch a {
        case "WPA3", "WPA3-SAE", "SAE": return .wpa3
        case "", "WPA-PSK", "WPA2-PSK", "WPA/WPA2-PSK", "WPA_PSK", "WPA2": return .wpa2
        case "WEP": return .wep
        default: return .wpa2
        }
    }
}

enum TFTWiFiEncryption {
    case wpa2, wpa3, wep, open
}

enum TFTQRCodeParser {
    /// 与 km2.c 逐条对齐：
    /// - trim
    /// - 非空、≤16384
    /// - 必须绝对 URI
    /// - 必须有 query，参数 ≤128
    /// - URL 解码（UTF-8），已知键小写匹配，重复键取最后一个
    /// - ssid 必须非空
    static func parse(_ raw: String) throws -> TFTInstrument {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw TFTError.qr("empty") }
        guard text.utf8.count <= 16384 else { throw TFTError.qr("too large") }

        guard let uri = URLComponents(string: text), uri.scheme != nil else {
            throw TFTError.qr("not an absolute URI")
        }
        guard let rawQuery = uri.percentEncodedQuery, !rawQuery.isEmpty else {
            throw TFTError.qr("missing query")
        }

        // 手工拆分，保留“重复键取最后一个”的语义
        var map: [String: [String]] = [:]
        var originalKeys: [String: String] = [:]
        let pairs = rawQuery.split(separator: "&", omittingEmptySubsequences: false)
        guard pairs.count <= 128 else { throw TFTError.qr("too many query parameters") }

        // Android 用 URLDecoder：'+' 解码为空格；先替换再 percent-decode
        func decode(_ s: String) -> String? {
            s.replacingOccurrences(of: "+", with: " ").removingPercentEncoding
        }

        for pair in pairs {
            if pair.isEmpty { continue }
            let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let rawKey = String(kv[0])
            let rawVal = kv.count > 1 ? String(kv[1]) : ""
            guard let key = decode(rawKey), let val = decode(rawVal) else {
                throw TFTError.qr("malformed percent encoding")
            }
            let lower = key.lowercased()
            if originalKeys[lower] == nil { originalKeys[lower] = key }
            map[lower, default: []].append(val)
        }

        func last(_ keys: [String]) -> String? {
            for k in keys {
                if let list = map[k.lowercased()], let v = list.last { return v }
            }
            return nil
        }
        func lastNonEmpty(_ keys: [String]) -> String? {
            guard let v = last(keys) else { return nil }
            return v.isEmpty ? nil : v
        }

        guard let ssid = lastNonEmpty(["ssid", "wifi", "wifi_ssid", "wifissid", "wifiname",
                                       "wifi_name", "ota_wifi"]), !ssid.isEmpty else {
            throw TFTError.qr("missing ssid")
        }

        let known: Set<String> = ["modelid", "model_id", "model-id", "sn", "action", "ssid",
                                  "wifi", "wifi_ssid", "wifissid", "wifiname", "wifi_name", "ota_wifi",
                                  "pwd", "password", "pass", "wifi_pwd", "wifipwd", "wifi_password",
                                  "wifipassword", "ota_wifi_pwd",
                                  "auth", "name", "mac", "bssid", "wifi_mac", "wifimac", "wifi_bssid",
                                  "machinetype", "machine_type", "machine-type"]

        var unknown: [String: String] = [:]
        for (lower, values) in map where !known.contains(lower) {
            unknown[originalKeys[lower] ?? lower] = values.last
        }

        return TFTInstrument(
            modelId: lastNonEmpty(["modelid", "model_id", "model-id"]).flatMap { Int($0) },
            sn: lastNonEmpty(["sn"]),
            action: lastNonEmpty(["action"]).flatMap { Int($0) },
            ssid: ssid,
            password: lastNonEmpty(["pwd", "password", "pass", "ota_wifi_pwd", "wifipwd",
                                    "wifi_pwd", "wifi_password", "wifipassword"]),
            auth: lastNonEmpty(["auth"]),
            name: lastNonEmpty(["name"]),
            mac: lastNonEmpty(["mac", "bssid", "wifimac", "wifi_mac", "wifi_bssid"]),
            machineType: lastNonEmpty(["machinetype", "machine_type", "machine-type"]),
            unknown: unknown
        )
    }
}

// MARK: - 2. 字节序工具

struct LEReader {
    private let bytes: [UInt8]
    private(set) var offset: Int = 0

    init(_ data: Data) { self.bytes = [UInt8](data) }
    init(_ bytes: [UInt8]) { self.bytes = bytes }

    var remaining: Int { bytes.count - offset }
    var isAtEnd: Bool { offset >= bytes.count }

    mutating func u8() throws -> UInt8 {
        guard remaining >= 1 else { throw TFTError.protocolViolation("u8 越界") }
        defer { offset += 1 }
        return bytes[offset]
    }
    mutating func u16() throws -> UInt16 {
        guard remaining >= 2 else { throw TFTError.protocolViolation("u16 越界") }
        let v = UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
        offset += 2
        return v
    }
    mutating func i16() throws -> Int16 { Int16(bitPattern: try u16()) }
    mutating func u32() throws -> UInt32 {
        guard remaining >= 4 else { throw TFTError.protocolViolation("u32 越界") }
        let v = UInt32(bytes[offset]) | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16) | (UInt32(bytes[offset + 3]) << 24)
        offset += 4
        return v
    }
    mutating func i32() throws -> Int32 { Int32(bitPattern: try u32()) }
    mutating func skip(_ n: Int) throws {
        guard remaining >= n else { throw TFTError.protocolViolation("skip 越界") }
        offset += n
    }
    mutating func rest() -> [UInt8] {
        defer { offset = bytes.count }
        return Array(bytes[offset...])
    }
}

extension Data {
    mutating func appendLE(_ v: UInt16) { append(UInt8(v & 0xFF)); append(UInt8(v >> 8)) }
    mutating func appendLE(_ v: UInt32) {
        append(UInt8(v & 0xFF)); append(UInt8((v >> 8) & 0xFF))
        append(UInt8((v >> 16) & 0xFF)); append(UInt8((v >> 24) & 0xFF))
    }
    mutating func appendBE(_ v: UInt32) {
        append(UInt8((v >> 24) & 0xFF)); append(UInt8((v >> 16) & 0xFF))
        append(UInt8((v >> 8) & 0xFF)); append(UInt8(v & 0xFF))
    }
}

// MARK: - 3. PXC 帧（控制通道 + 探测）

/// 16 字节头：u32 cmd | u32 totalLen | u32 (totalLen ^ cmd) | u32 0 | body
struct PXCFrame {
    static let headerSize = 16
    static let maxBody = 1 << 20

    let command: UInt32
    let body: Data

    init(command: UInt32, body: Data = Data()) {
        self.command = command
        self.body = body
    }

    func encoded() throws -> Data {
        guard body.count <= PXCFrame.maxBody else {
            throw TFTError.protocolViolation("PXC body 过大")
        }
        let total = UInt32(body.count + PXCFrame.headerSize)
        var out = Data(capacity: Int(total))
        out.appendLE(command)
        out.appendLE(total)
        out.appendLE(total ^ command)
        out.appendLE(UInt32(0))
        out.append(body)
        return out
    }

    static func decodeHeader(_ header: Data) throws -> (command: UInt32, totalLength: UInt32, bodyLength: Int) {
        guard header.count == 16 else { throw TFTError.protocolViolation("PXC 头长度错误") }
        var r = LEReader(header)
        let cmd = try r.u32()
        let total = try r.u32()
        let magic = try r.u32()
        _ = try r.u32()
        guard total >= 16 else { throw TFTError.protocolViolation("PXC totalLen < 16") }
        guard (cmd ^ total) == magic else { throw TFTError.protocolViolation("PXC magic 不匹配") }
        let bodyLen = Int(total) - 16
        guard bodyLen <= maxBody else { throw TFTError.protocolViolation("PXC body 超限") }
        return (cmd, total, bodyLen)
    }

    /// JSON body 便捷构造
    static func json(command: UInt32, object: [String: Any]) throws -> PXCFrame {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return PXCFrame(command: command, body: data)
    }
}

// MARK: - 4. Media 帧（媒体控制通道 + 视频通道请求）

/// 8 字节头：u16 cmd | u16 bodyLen | u32 0 | body
struct MediaPacket {
    static let headerSize = 8
    static let maxBody = 65535

    let command: UInt16
    let body: Data

    init(command: UInt16, body: Data = Data()) {
        self.command = command
        self.body = body
    }

    func encoded() throws -> Data {
        guard body.count <= MediaPacket.maxBody else {
            throw TFTError.protocolViolation("media body 过大")
        }
        var out = Data(capacity: body.count + 8)
        out.appendLE(command)
        out.appendLE(UInt16(body.count))
        out.appendLE(UInt32(0))
        out.append(body)
        return out
    }

    static func decodeHeader(_ header: Data) throws -> (command: UInt16, bodyLength: Int) {
        guard header.count == 8 else { throw TFTError.protocolViolation("media 头长度错误") }
        var r = LEReader(header)
        let cmd = try r.u16()
        let len = try r.u16()
        _ = try r.u32()
        return (cmd, Int(len))
    }
}

// MARK: - 5. 媒体命令常量

enum TFTControlCommand: UInt32 {
    case hello            = 0x10000
    case helloAck         = 0x10001
    case clientInfo       = 0x10010
    case clientInfoReply  = 0x10011
    case checkSn          = 0x103E0
    case checkSnAck       = 0x103E1
    case timeSyncRequest  = 0x10450
    case timeSyncReply    = 0x10451
    case reserved10690    = 0x10690
    case reserved10691    = 0x10691
    case carData          = 0x20000
    case carDataAck       = 0x20001
    case checkSnResult    = 0x201C0
    case checkSnResultAck = 0x201C1
    case reserved70000000 = 0x70000000
    case reserved70000001 = 0x70000001
    case probeRequest     = 0x70000010
    case probeResponse    = 0x70000011

    /// 兼容 ACK 集合：收到后回 cmd+1 空体
    static let compatibilityAck: Set<UInt32> = [
        0x10020, 0x10040, 0x103A0, 0x10430, 0x10460, 0x10600, 0x10750, 0x10780
    ]
}

enum TFTMediaCommand: UInt16 {
    case videoRequest     = 0x0010
    case videoConfig      = 0x0011
    case keyFrameOrPing   = 0x0020   // UNVERIFIED: 手机侧不回包
    case config30         = 0x0030
    case config31         = 0x0031
    case config40         = 0x0040
    case config41         = 0x0041
    case config60         = 0x0060
    case config61         = 0x0061
    case startCapture70   = 0x0070
    case startCapture80   = 0x0080
    case pullFrame        = 0x0072
    case unsupported      = 0x7F02
}

// MARK: - 6. EasyConnVideoRequest（0x0010）

struct TFTVideoRequest {
    var width: UInt16
    var height: UInt16
    var fps: Int32
    var wantedEncoder: Int32
    var supportedCodecs: Int32
    var minQuality: UInt16
    var maxQuality: UInt16
    var bitrate: Int32
    var captureMode: UInt8
    var touchMode: UInt8
    var orientation: UInt8
    var displayId: UInt8
    var videoType: UInt8
    var supportExtendedProtocol: UInt8
    var encryptedHuid: String

    var alignedWidth: UInt16 { width & 0xFFF0 }
    var alignedHeight: UInt16 { height & 0xFFF0 }
    var effectiveBitrate: Int32 { bitrate > 0 ? bitrate : 3_000_000 }

    static func parse(_ body: Data) throws -> TFTVideoRequest {
        guard body.count >= 24 else {
            throw TFTError.protocolViolation("Video configuration body is too short.")
        }
        var r = LEReader(body)
        let width = try r.u16()
        let height = try r.u16()
        let fps = try r.i32()
        let wanted = try r.i32()
        let codecs = try r.i32()
        let minQ = try r.u16()
        let maxQ = try r.u16()
        let bitrate = try r.i32()

        var captureMode: UInt8 = 0, touchMode: UInt8 = 0, orientation: UInt8 = 0
        var displayId: UInt8 = 0, videoType: UInt8 = 0, ext: UInt8 = 0
        if r.remaining >= 8 {
            captureMode = try r.u8()
            touchMode = try r.u8()
            orientation = try r.u8()
            displayId = try r.u8()
            videoType = try r.u8()
            ext = try r.u8()
            _ = try r.u16() // reserved
        }

        var huid = ""
        if body.count > 32 {
            let tail = Array(body[32...])
            let trimmed = tail.prefix { $0 != 0 }
            huid = String(decoding: trimmed, as: UTF8.self)
        }

        guard width >= 16, height >= 16 else {
            throw TFTError.protocolViolation("Video dimensions are smaller than one H.264 macroblock.")
        }
        guard fps >= 0 else {
            throw TFTError.protocolViolation("Video frame rate must not be negative.")
        }

        return TFTVideoRequest(width: width, height: height, fps: fps,
                               wantedEncoder: wanted, supportedCodecs: codecs,
                               minQuality: minQ, maxQuality: maxQ, bitrate: bitrate,
                               captureMode: captureMode, touchMode: touchMode,
                               orientation: orientation, displayId: displayId,
                               videoType: videoType, supportExtendedProtocol: ext,
                               encryptedHuid: huid)
    }

    /// 0x0011 回包
    func configReply() -> Data {
        var d = Data()
        d.appendLE(UInt32(2))
        d.appendLE(alignedWidth)
        d.appendLE(alignedHeight)
        if supportExtendedProtocol != 0 { d.append(supportExtendedProtocol) }
        return d
    }
}

// MARK: - 7. 鉴权（RSA-1024 + NONEwithRSA + Base64 + JSON）

enum TFTKeychain {
    static let service = "com.tayo.tft.easyconn"
    static let accountUUID = "phoneUUID"
    static let accountPrivate = "rsa_private_pkcs1"
    static let accountPublic = "rsa_public_spki"

    static func set(_ data: Data, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }
}

/// 手机端 EasyConn 身份（对应 my8/ky8）
final class TFTIdentity {
    let phoneUUID: String
    let privateKey: SecKey
    let publicKey: SecKey
    let publicKeyBase64: String   // X.509 SPKI DER → Base64

    private init(phoneUUID: String, privateKey: SecKey, publicKey: SecKey, publicKeyBase64: String) {
        self.phoneUUID = phoneUUID
        self.privateKey = privateKey
        self.publicKey = publicKey
        self.publicKeyBase64 = publicKeyBase64
    }

    /// 加载或创建 RSA-1024 身份（对应 my8.d()）
    static func loadOrCreate() throws -> TFTIdentity {
        if let uuidData = TFTKeychain.get(account: TFTKeychain.accountUUID),
           let uuid = String(data: uuidData, encoding: .utf8),
           let privData = TFTKeychain.get(account: TFTKeychain.accountPrivate),
           let pubData = TFTKeychain.get(account: TFTKeychain.accountPublic),
           let priv = SecKeyCreateWithData(privData as CFData, [
               kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
               kSecAttrKeyClass as String: kSecAttrKeyClassPrivate
           ] as CFDictionary, nil),
           let pub = SecKeyCreateWithData(pubData as CFData, [
               kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
               kSecAttrKeyClass as String: kSecAttrKeyClassPublic
           ] as CFDictionary, nil),
           SecKeyGetBlockSize(priv) == 128 {
            let spki = TFTDER.wrapSPKI(pkcs1PublicKey: pubData)
            if !TFTRSA.selfTest(privateKey: priv, publicKey: pub) {
                TFTLog.e("CRYPTO", "RSA NONEwithRSA 自检失败：投屏会因 HUID 验签失败而卡住")
            }
            return TFTIdentity(phoneUUID: uuid, privateKey: priv, publicKey: pub,
                               publicKeyBase64: spki.base64EncodedString())
        }

        // 新建：RSA-1024（对应 KeyPairGenerator.initialize(1024)）
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 1024,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: false
            ]
        ]
        var err: Unmanaged<CFError>?
        guard let priv = SecKeyCreateRandomKey(attrs as CFDictionary, &err) else {
            throw TFTError.crypto("SecKeyCreateRandomKey 失败: \(String(describing: err))")
        }
        guard let pub = SecKeyCopyPublicKey(priv) else {
            throw TFTError.crypto("无法导出公钥")
        }
        guard let privCF = SecKeyCopyExternalRepresentation(priv, &err),
              let pubCF = SecKeyCopyExternalRepresentation(pub, &err) else {
            throw TFTError.crypto("无法导出密钥数据")
        }
        let privData = privCF as Data
        let pubData = pubCF as Data

        let uuid = UUID().uuidString
        TFTKeychain.set(Data(uuid.utf8), account: TFTKeychain.accountUUID)
        TFTKeychain.set(privData, account: TFTKeychain.accountPrivate)
        TFTKeychain.set(pubData, account: TFTKeychain.accountPublic)

        let spki = TFTDER.wrapSPKI(pkcs1PublicKey: pubData)
        if !TFTRSA.selfTest(privateKey: priv, publicKey: pub) {
            TFTLog.e("CRYPTO", "RSA NONEwithRSA 自检失败：投屏会因 HUID 验签失败而卡住")
        }
        return TFTIdentity(phoneUUID: uuid, privateKey: priv, publicKey: pub,
                           publicKeyBase64: spki.base64EncodedString())
    }

    /// 对应 TftNativeAuth.b() → native a0：
    /// 对 TFT 的 HUID 原始 UTF-8 字节做 NONEwithRSA（PKCS#1 v1.5 block type 1）签名，
    /// 输出 128 字节，Base64 后放进 JSON。
    func signHUID(_ huid: String) throws -> String {
        let message = Data(huid.utf8)
        guard message.count >= 1, message.count <= 117 else {
            throw TFTError.crypto("HUID 长度必须在 1..117 字节（RSA-1024 PKCS#1 上限）")
        }
        let sig = try TFTRSA.signNoneWithRSA(message: message, privateKey: privateKey)
        guard sig.count == 128 else {
            throw TFTError.crypto("签名长度 \(sig.count) != 128")
        }
        return sig.base64EncodedString()
    }

    /// 对应 TftNativeAuth.a() → native a1：校验 TFT 回显的 encryptedHuid
    func verifyHUID(signatureBase64: String, huid: String, requireAuth: Bool) -> Bool {
        let trimmed = signatureBase64.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return !requireAuth }
        let message = Data(huid.utf8)
        guard let sig = Data(base64Encoded: trimmed) else { return false }
        if sig.isEmpty { return !requireAuth }
        guard sig.count == 128 else { return false }
        return TFTRSA.verifyNoneWithRSA(message: message, signature: sig, publicKey: publicKey)
    }

    /// 对应 CLIENT_INFO_REPLY 中 native 生成的 3 个键
    func nativeClientInfoJSON(huid: String) throws -> [String: Any] {
        let encrypted = try signHUID(huid)
        return [
            "phoneUUID": phoneUUID,
            "publicKey": publicKeyBase64,
            "encryptedHUID": encrypted
        ]
    }
}

enum TFTRSA {
    /// NONEwithRSA 签名。
    ///
    /// 关键点：`SecKeyAlgorithm.rsaSignatureRaw` 自己就会对输入做
    /// PKCS#1 v1.5（block type 1）填充，等价 Java 的
    /// `Signature("NONEwithRSA")`。这里必须传**原始 HUID 字节**；
    /// 先手工拼 `00 01 FF..FF 00 M` 再交给它会造成二次填充，
    /// 签名长度仍然对，但内容全错，仪表会直接判定 HUID 验证失败，
    /// 表现就是「投屏一直连不上」。
    static func signNoneWithRSA(message: Data, privateKey: SecKey) throws -> Data {
        let k = SecKeyGetBlockSize(privateKey)
        guard message.count <= k - 11 else {
            throw TFTError.crypto("消息过长")
        }
        var err: Unmanaged<CFError>?
        if let sigCF = SecKeyCreateSignature(privateKey, .rsaSignatureRaw, message as CFData, &err) {
            return sigCF as Data
        }
        // 个别系统版本对 .rsaSignatureRaw 的 1024 位 RSA 处理不一致时，
        // 退回「PKCS#1 v1.5 + raw digest」，对同一输入等价。
        var fallbackErr: Unmanaged<CFError>?
        guard let sigCF = SecKeyCreateSignature(privateKey, .rsaSignatureDigestPKCS1v15Raw,
                                                message as CFData, &fallbackErr) else {
            throw TFTError.crypto("SecKeyCreateSignature 失败: \(String(describing: err)) / \(String(describing: fallbackErr))")
        }
        return sigCF as Data
    }

    static func verifyNoneWithRSA(message: Data, signature: Data, publicKey: SecKey) -> Bool {
        var err: Unmanaged<CFError>?
        if SecKeyVerifySignature(publicKey, .rsaSignatureRaw, message as CFData, signature as CFData, &err) {
            return true
        }
        var fallbackErr: Unmanaged<CFError>?
        return SecKeyVerifySignature(publicKey, .rsaSignatureDigestPKCS1v15Raw,
                                     message as CFData, signature as CFData, &fallbackErr)
    }

    /// 自检：签名 → 验签（等价 my8.f 的 key check）
    static func selfTest(privateKey: SecKey, publicKey: SecKey) -> Bool {
        let msg = Data("shiride-tft-key-check-v1".utf8)
        guard let sig = try? signNoneWithRSA(message: msg, privateKey: privateKey) else { return false }
        return verifyNoneWithRSA(message: msg, signature: sig, publicKey: publicKey)
    }
}

/// 最小 DER 工具：把 PKCS#1 RSAPublicKey 包成 X.509 SubjectPublicKeyInfo
enum TFTDER {
    static func length(_ n: Int) -> Data {
        if n < 0x80 { return Data([UInt8(n)]) }
        var bytes: [UInt8] = []
        var v = n
        while v > 0 { bytes.insert(UInt8(v & 0xFF), at: 0); v >>= 8 }
        return Data([0x80 | UInt8(bytes.count)] + bytes)
    }

    static func tlv(_ tag: UInt8, _ content: Data) -> Data {
        var d = Data([tag])
        d.append(length(content.count))
        d.append(content)
        return d
    }

    static func wrapSPKI(pkcs1PublicKey: Data) -> Data {
        let rsaAlgorithmID = tlv(0x30, Data([
            0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01, // OID rsaEncryption
            0x05, 0x00                                                        // NULL
        ]))
        var bitString = Data([0x00]) // unused bits
        bitString.append(pkcs1PublicKey)
        let body = rsaAlgorithmID + tlv(0x03, bitString)
        return tlv(0x30, body)
    }
}

// MARK: - 8. WiFi 加入

enum TFTWiFi {
    /// 当前 WiFi 名称，用来确认 NEHotspotConfiguration 是否真的连上了仪表热点。
    static func currentSSID(completion: @escaping (String?) -> Void) {
        NEHotspotNetwork.fetchCurrent { network in
            completion(network?.ssid)
        }
    }

    /// 对应 s69：加入 TFT AP。iOS 只能通过 NEHotspotConfiguration 加入。
    /// 注意：需要 Hotspot Configuration entitlement；WEP 在 iOS 上不可用。
    static func join(ssid: String, password: String?, encryption: TFTWiFiEncryption,
                     completion: @escaping (Result<Void, Error>) -> Void) {
        let config: NEHotspotConfiguration
        switch encryption {
        case .open:
            config = NEHotspotConfiguration(ssid: ssid)
        case .wpa3:
            config = NEHotspotConfiguration(ssid: ssid, passphrase: password ?? "", isWEP: false)
            config.joinOnce = false
        case .wpa2:
            config = NEHotspotConfiguration(ssid: ssid, passphrase: password ?? "", isWEP: false)
        case .wep:
            config = NEHotspotConfiguration(ssid: ssid, passphrase: password ?? "", isWEP: true)
        }
        NEHotspotConfigurationManager.shared.apply(config) { error in
            if let error = error {
                let ns = error as NSError
                // 已连接同一网络时也会报 alreadyAssociated，视为成功
                if ns.domain == NEHotspotConfigurationErrorDomain,
                   ns.code == NEHotspotConfigurationError.alreadyAssociated.rawValue {
                    completion(.success(()))
                    return
                }
                completion(.failure(TFTError.wifi(ns.localizedDescription)))
                return
            }
            completion(.success(()))
        }
    }
}

// MARK: - 9. 发现（mDNS `_EasyConn._tcp` + 网关回退）

/// 兼容常量：首版尽量模拟 Android 客户端，避免 TFT 固件按包名/平台做白名单
enum TFTCompat {
    static let packageName = "com.shiride.app"
    static let bluetoothName = "ShiRide"
    static let pxcVersion = "1.0.2"
}

struct TFTEndpointCandidate: Hashable {
    enum Source: String { case nsd, gateway, phoneHotspot }
    let host: String
    let port: UInt16
    let source: Source
}

final class TFTDiscovery: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private let browser = NetServiceBrowser()
    private var services: [NetService] = []
    private var found: [TFTEndpointCandidate] = []
    private let lock = NSLock()
    private var completion: ((Result<[TFTEndpointCandidate], Error>) -> Void)?
    private var timer: DispatchSourceTimer?

    /// 与 Android 对齐：有网关 1.5s，无网关 6s（m29.java:104-136）
    func discover(window: TimeInterval = 6.0,
                 completion: @escaping (Result<[TFTEndpointCandidate], Error>) -> Void) {
        self.completion = completion
        found = []
        services = []

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.browser.delegate = self
            self.browser.schedule(in: .main, forMode: .common)
            self.browser.searchForServices(ofType: "_EasyConn._tcp.", inDomain: "local.")
        }

        // 网关回退（iOS 无公开网关 API：用本机 IPv4 推测 .1/.254）
        var seenHosts = Set<String>()
        for gw in TFTNetwork.localGatewayGuesses() + TFTNetwork.knownGatewayHosts {
            guard seenHosts.insert(gw).inserted else { continue }
            append(TFTEndpointCandidate(host: gw, port: 10930, source: .gateway))
        }

        let t = DispatchSource.makeTimerSource(queue: .global())
        t.schedule(deadline: .now() + window)
        t.setEventHandler { [weak self] in
            guard let self = self else { return }
            DispatchQueue.main.async { self.browser.stop() }
            self.finish()
        }
        t.resume()
        timer = t
    }

    func cancel() {
        DispatchQueue.main.async { [weak self] in
            self?.browser.stop()
        }
        timer?.cancel()
        timer = nil
        completion = nil
    }

    private func append(_ c: TFTEndpointCandidate) {
        lock.lock()
        if !found.contains(c) { found.append(c) }
        lock.unlock()
    }

    private func finish() {
        lock.lock()
        let result = found
        lock.unlock()
        completion?(.success(result))
        completion = nil
    }

    // MARK: NetServiceBrowserDelegate

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        services.append(service)
        service.delegate = self
        service.schedule(in: .main, forMode: .common)
        service.resolve(withTimeout: 5.0)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard let host = sender.hostName else { return }
        let cleanHost = host.hasSuffix(".") ? String(host.dropLast()) : host
        append(TFTEndpointCandidate(host: cleanHost, port: UInt16(sender.port), source: .nsd))
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        TFTLog.d("DISCOVERY", "resolve 失败: \(sender.name) \(errorDict)")
    }
}

enum TFTNetwork {
    /// 返回本机 WiFi 的 IPv4 地址（en0）
    static func wifiIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var ptr = first
        while true {
            let ifa = ptr.pointee
            if ifa.ifa_addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: ifa.ifa_name)
                if name == "en0" {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    let len = socklen_t(ifa.ifa_addr.pointee.sa_len)
                    if getnameinfo(ifa.ifa_addr, len, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                        return String(cString: host)
                    }
                }
            }
            guard let next = ifa.ifa_next else { break }
            ptr = next
        }
        return nil
    }

    /// iOS 无公开网关 API；按 /24 推测 .1 与 .254（TFT 热点通常是 Android AP）
    static func localGatewayGuesses() -> [String] {
        guard let ip = wifiIPv4() else { return [] }
        let parts = ip.split(separator: ".")
        guard parts.count == 4 else { return [] }
        let prefix = "\(parts[0]).\(parts[1]).\(parts[2])"
        return ["\(prefix).1", "\(prefix).254"]
    }

    /// 常见仪表热点网关：即使拿不到 en0 地址也兜底试一遍。
    static let knownGatewayHosts = [
        "192.168.3.1", "192.168.4.1", "192.168.1.1", "192.168.0.1", "10.0.0.1"
    ]
}

// MARK: - 10. 探测

enum TFTProbe {
    /// 对应 a49.D()/ax0.m()：
    /// 连候选 → 发 PXC 0x70000010 → 读 PXC 0x70000011 → status == true
    static func probe(_ candidate: TFTEndpointCandidate,
                      packageName: String,
                      timeout: TimeInterval = 1.5,
                      completion: @escaping (Result<Void, Error>) -> Void) {
        let host = NWEndpoint.Host(candidate.host)
        guard let port = NWEndpoint.Port(rawValue: candidate.port) else {
            completion(.failure(TFTError.probe("非法端口")))
            return
        }
        let params = NWParameters.tcp
        params.requiredInterfaceType = .wifi
        let conn = NWConnection(host: host, port: port, using: params)
        let queue = DispatchQueue(label: "tft.probe")
        var finished = false

        func finish(_ result: Result<Void, Error>) {
            guard !finished else { return }
            finished = true
            conn.cancel()
            completion(result)
        }

        conn.stateUpdateHandler = { state in
            switch state {
            case .ready:
                let body: [String: Any] = ["phoneType": "Android", "packageName": packageName]
                guard let frame = try? PXCFrame.json(command: TFTControlCommand.probeRequest.rawValue,
                                                     object: body),
                      let data = try? frame.encoded() else {
                    finish(.failure(TFTError.probe("构造探测包失败")))
                    return
                }
                conn.send(content: data, completion: .contentProcessed { error in
                    if let error = error {
                        finish(.failure(TFTError.probe(error.localizedDescription)))
                        return
                    }
                    TFTFrameReader.readPXCFrame(conn: conn, maxBody: PXCFrame.maxBody) { result in
                        switch result {
                        case .failure(let e):
                            finish(.failure(e))
                        case .success(let resp):
                            guard resp.command == TFTControlCommand.probeResponse.rawValue,
                                  let obj = try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any] else {
                                finish(.failure(TFTError.probe("响应不是 0x70000011 JSON")))
                                return
                            }
                            let status = (obj["status"] as? Bool)
                                ?? ((obj["status"] as? String)?.lowercased() == "true")
                            if status {
                                finish(.success(()))
                            } else {
                                finish(.failure(TFTError.probe("status=false")))
                            }
                        }
                    }
                })
            case .failed(let e):
                finish(.failure(TFTError.probe(e.localizedDescription)))
            case .cancelled:
                finish(.failure(TFTError.probe("连接取消")))
            default:
                break
            }
        }
        conn.start(queue: queue)

        queue.asyncAfter(deadline: .now() + timeout) {
            finish(.failure(TFTError.timeout("探测 \(candidate.host):\(candidate.port)")))
        }
    }
}

// MARK: - 11. TCP 读帧

enum TFTFrameReader {
    /// 读一个 PXC 帧（16B 头 + body）
    static func readPXCFrame(conn: NWConnection, maxBody: Int,
                             completion: @escaping (Result<PXCFrame, Error>) -> Void) {
        readExact(conn: conn, count: 16) { headerResult in
            switch headerResult {
            case .failure(let e):
                completion(.failure(e))
            case .success(let header):
                do {
                    let (cmd, _, bodyLen) = try PXCFrame.decodeHeader(header)
                    guard bodyLen <= maxBody else {
                        completion(.failure(TFTError.protocolViolation("PXC body 超限")))
                        return
                    }
                    if bodyLen == 0 {
                        completion(.success(PXCFrame(command: cmd)))
                        return
                    }
                    readExact(conn: conn, count: bodyLen) { bodyResult in
                        switch bodyResult {
                        case .failure(let e): completion(.failure(e))
                        case .success(let body): completion(.success(PXCFrame(command: cmd, body: body)))
                        }
                    }
                } catch {
                    completion(.failure(error))
                }
            }
        }
    }

    /// 读一个 Media 帧（8B 头 + body）
    static func readMediaPacket(conn: NWConnection,
                                completion: @escaping (Result<MediaPacket, Error>) -> Void) {
        readExact(conn: conn, count: 8) { headerResult in
            switch headerResult {
            case .failure(let e):
                completion(.failure(e))
            case .success(let header):
                do {
                    let (cmd, bodyLen) = try MediaPacket.decodeHeader(header)
                    if bodyLen == 0 {
                        completion(.success(MediaPacket(command: cmd)))
                        return
                    }
                    readExact(conn: conn, count: bodyLen) { bodyResult in
                        switch bodyResult {
                        case .failure(let e): completion(.failure(e))
                        case .success(let body): completion(.success(MediaPacket(command: cmd, body: body)))
                        }
                    }
                } catch {
                    completion(.failure(error))
                }
            }
        }
    }

    /// 精确读 count 字节（NWConnection 是流式的）
    static func readExact(conn: NWConnection, count: Int,
                          completion: @escaping (Result<Data, Error>) -> Void) {
        var buffer = Data()
        func loop() {
            conn.receive(minimumIncompleteLength: 1, maximumLength: max(1, count - buffer.count)) { data, _, isComplete, error in
                if let error = error {
                    completion(.failure(error))
                    return
                }
                if let data = data { buffer.append(data) }
                if buffer.count >= count {
                    completion(.success(Data(buffer.prefix(count))))
                    return
                }
                if isComplete {
                    completion(.failure(TFTError.protocolViolation("连接在包完成前关闭")))
                    return
                }
                loop()
            }
        }
        loop()
    }
}

// MARK: - 12. H.264 Annex-B 转换（AVCC → Annex-B + AUD + SPS/PPS）

/// 对应 ye3.java：起始码 00 00 00 01；AUD = 00 00 00 01 09 F0
enum H264AnnexB {
    static let startCode: [UInt8] = [0x00, 0x00, 0x00, 0x01]
    static let aud: [UInt8] = [0x00, 0x00, 0x00, 0x01, 0x09, 0xF0]

    /// 从 CMFormatDescription 取 SPS/PPS（Annex-B 形式，带起始码）
    static func parameterSets(from format: CMFormatDescription) -> (sps: [UInt8], pps: [UInt8])? {
        var count = 0
        guard CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
            format, parameterSetIndex: 0, parameterSetPointerOut: nil,
            parameterSetSizeOut: nil, parameterSetCountOut: &count,
            nalUnitHeaderLengthOut: nil) == noErr, count >= 2 else { return nil }

        func get(_ index: Int) -> [UInt8]? {
            var ptr: UnsafePointer<UInt8>?
            var size = 0
            guard CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                format, parameterSetIndex: index, parameterSetPointerOut: &ptr,
                parameterSetSizeOut: &size, parameterSetCountOut: nil,
                nalUnitHeaderLengthOut: nil) == noErr, let p = ptr else { return nil }
            return [UInt8](UnsafeBufferPointer(start: p, count: size))
        }
        guard let sps = get(0), let pps = get(1) else { return nil }
        return (sps, pps)
    }

    static func nalUnitHeaderLength(from format: CMFormatDescription) -> Int {
        var len: Int32 = 4
        CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
            format, parameterSetIndex: 0, parameterSetPointerOut: nil,
            parameterSetSizeOut: nil, parameterSetCountOut: nil,
            nalUnitHeaderLengthOut: &len)
        return Int(len)
    }

    /// 把一帧 AVCC 数据转换成 TFT 期望的 Annex-B 访问单元：
    /// AUD + (关键帧时 SPS+PPS) + 每个 NAL(00 00 00 01 + NAL)
    static func convert(sampleBuffer: CMSampleBuffer) -> Data? {
        guard let format = CMSampleBufferGetFormatDescription(sampleBuffer),
              let dataBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return nil }

        var length = 0
        var dataPtr: UnsafeMutablePointer<Int8>?
        guard CMBlockBufferGetDataPointer(dataBuffer, atOffset: 0, lengthAtOffsetOut: nil,
                                          totalLengthOut: &length, dataPointerOut: &dataPtr) == noErr,
              let ptr = dataPtr else { return nil }

        let lengthSize = nalUnitHeaderLength(from: format)
        let bytes = UnsafeRawPointer(ptr).assumingMemoryBound(to: UInt8.self)
        let isKey = isKeyFrame(sampleBuffer)

        var out = Data()
        // 若首个 NAL 已经是 AUD(type=9)，不重复插入
        var firstNalType: UInt8?
        if lengthSize <= length {
            var firstLen = 0
            for i in 0..<lengthSize { firstLen = (firstLen << 8) | Int(bytes[i]) }
            if firstLen > 0, lengthSize < length { firstNalType = bytes[lengthSize] & 0x1F }
        }
        if firstNalType != 9 { out.append(contentsOf: aud) }
        if isKey, let ps = parameterSets(from: format) {
            out.append(contentsOf: startCode); out.append(contentsOf: ps.sps)
            out.append(contentsOf: startCode); out.append(contentsOf: ps.pps)
        }

        var offset = 0
        while offset + lengthSize <= length {
            var nalLength = 0
            for i in 0..<lengthSize {
                nalLength = (nalLength << 8) | Int(bytes[offset + i])
            }
            offset += lengthSize
            guard nalLength > 0, offset + nalLength <= length else { break }
            out.append(contentsOf: startCode)
            out.append(contentsOf: UnsafeBufferPointer(start: bytes + offset, count: nalLength))
            offset += nalLength
        }
        return out.isEmpty ? nil : out
    }

    static func isKeyFrame(_ sampleBuffer: CMSampleBuffer) -> Bool {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[String: Any]],
              let first = attachments.first else { return true }
        // 没有 NotSync 标记即视为同步帧（关键帧）
        let notSync = first[kCMSampleAttachmentKey_NotSync as String] as? Bool ?? false
        return !notSync
    }
}

// MARK: - 13. VideoToolbox 编码器

protocol TFTVideoEncoderDelegate: AnyObject {
    func encoder(_ encoder: TFTVideoEncoder, didProduce accessUnit: Data, isKeyFrame: Bool)
    func encoder(_ encoder: TFTVideoEncoder, didFail error: Error)
}

final class TFTVideoEncoder {
    struct Config {
        var width: Int
        var height: Int
        var fps: Int
        var bitrate: Int
        var iFrameIntervalSeconds: Int = 5
    }

    weak var delegate: TFTVideoEncoderDelegate?
    private var session: VTCompressionSession?
    private(set) var config: Config

    init(config: Config) {
        self.config = config
    }

    func start() throws {
        let sourceAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: config.width,
            kCVPixelBufferHeightKey as String: config.height
        ]
        var s: VTCompressionSession?
        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: Int32(config.width),
            height: Int32(config.height),
            codecType: kCMVideoCodecType_H264,
            encoderSpecification: nil,
            imageBufferAttributes: sourceAttrs as CFDictionary,
            compressedDataAllocator: nil,
            outputCallback: nil,
            refcon: nil,
            compressionSessionOut: &s)
        guard status == noErr, let session = s else {
            throw TFTError.crypto("VTCompressionSessionCreate 失败: \(status)")
        }
        self.session = session

        func set(_ key: CFString, _ value: CFTypeRef) {
            VTSessionSetProperty(session, key: key, value: value)
        }
        set(kVTCompressionPropertyKey_RealTime, kCFBooleanTrue)
        set(kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_H264_Baseline_3_1)
        set(kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanFalse)
        set(kVTCompressionPropertyKey_AverageBitRate, NSNumber(value: config.bitrate))
        set(kVTCompressionPropertyKey_MaxKeyFrameInterval,
            NSNumber(value: config.fps * config.iFrameIntervalSeconds))
        set(kVTCompressionPropertyKey_ExpectedFrameRate, NSNumber(value: config.fps))
    }

    func encode(pixelBuffer: CVPixelBuffer, presentationTimeStamp: CMTime) {
        guard let session = session else { return }
        let handler: VTCompressionOutputHandler = { [weak self] status, _, sampleBuffer in
            guard let self = self else { return }
            guard status == noErr, let sb = sampleBuffer else {
                self.delegate?.encoder(self, didFail: TFTError.crypto("编码失败: \(status)"))
                return
            }
            guard let au = H264AnnexB.convert(sampleBuffer: sb) else { return }
            self.delegate?.encoder(self, didProduce: au, isKeyFrame: H264AnnexB.isKeyFrame(sb))
        }
        VTCompressionSessionEncodeFrame(
            session,
            imageBuffer: pixelBuffer,
            presentationTimeStamp: presentationTimeStamp,
            duration: .invalid,
            frameProperties: nil,
            infoFlagsOut: nil,
            outputHandler: handler)
    }

    func updateBitrate(_ bps: Int) {
        guard let session = session else { return }
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate,
                             value: NSNumber(value: bps))
    }

    func stop() {
        if let session = session {
            VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
            VTCompressionSessionInvalidate(session)
        }
        session = nil
    }
}

// MARK: - 14. 帧队列 + 码率自适应

final class TFTAccessUnitQueue {
    private let lock = NSLock()
    private var frames: [(data: Data, isKey: Bool)] = []

    func push(_ data: Data, isKey: Bool) {
        lock.lock()
        if frames.count > 8 { frames.removeFirst() }
        frames.append((data, isKey))
        lock.unlock()
    }

    func pop() -> (data: Data, isKey: Bool)? {
        lock.lock()
        defer { lock.unlock() }
        return frames.isEmpty ? nil : frames.removeFirst()
    }

    var isEmpty: Bool {
        lock.lock(); defer { lock.unlock() }
        return frames.isEmpty
    }
}

/// 对应 wu8 + a49.m0() 的简化版：1s 窗口，拥塞降 30%，恢复每窗口 +5%，30s 冷却
final class TFTBitrateController {
    private let ceiling: Int
    private let floor: Int
    private(set) var current: Int
    private var windowStart = Date()
    private var bytesInWindow = 0
    private var framesInWindow = 0
    private var lastIncrease = Date.distantPast

    init(ceiling: Int) {
        self.ceiling = ceiling
        self.floor = max(800_000, ceiling * 40 / 100)
        self.current = ceiling
    }

    func recordFrame(bytes: Int, now: Date = Date()) -> Int? {
        bytesInWindow += bytes
        framesInWindow += 1
        let elapsed = now.timeIntervalSince(windowStart)
        guard elapsed >= 1.0 else { return nil }
        let measured = Int(Double(bytesInWindow) * 8.0 / elapsed)
        var next = current
        if measured < current / 2 {
            next = max(floor, current * 70 / 100)
        } else if framesInWindow < 5, now.timeIntervalSince(lastIncrease) >= 30 {
            next = min(ceiling, current + max(1, ceiling / 20))
            lastIncrease = now
        }
        windowStart = now
        bytesInWindow = 0
        framesInWindow = 0
        guard next != current else { return nil }
        current = next
        return next
    }
}

// MARK: - 15. 会话

protocol TFTProjectionSessionDelegate: AnyObject {
    func session(_ session: TFTProjectionSession, didChange state: TFTProjectionSession.State)
    func session(_ session: TFTProjectionSession, didFail error: Error)
    /// 请求上层开始采集并喂帧（ReplayKit Broadcast Upload Extension）
    func sessionDidRequestVideoSource(_ session: TFTProjectionSession, profile: TFTVideoProfile)
}

struct TFTVideoProfile {
    let width: Int
    let height: Int
    let fps: Int
    let bitrate: Int
}

final class TFTProjectionSession {

    enum State: String {
        case idle
        case discovering
        case probing
        case listening
        case controlReady        // 0x10000/0x20000 已确认
        case videoNegotiated     // 0x0010/0x0011 完成
        case streaming
        case closed
    }

    weak var delegate: TFTProjectionSessionDelegate?
    private(set) var state: State = .idle {
        didSet {
            TFTLog.d("SESSION", "state → \(state.rawValue)")
            delegate?.session(self, didChange: state)
        }
    }

    private let instrument: TFTInstrument
    private let identity: TFTIdentity
    private let bundleId: String
    private let appVersion: String
    private let queue = DispatchQueue(label: "tft.session")

    private var controlListener: NWListener?
    private var mediaListener: NWListener?
    private var videoListener: NWListener?
    private var discovery: TFTDiscovery?

    private var controlConnections: [ObjectIdentifier: TFTControlChannel] = [:]
    private var mediaChannel: TFTMediaChannel?
    private var videoChannel: TFTVideoChannel?
    private var gotControl = false
    private var gotMedia = false
    private var gotVideo = false

    private(set) var tftHUID: String?
    private(set) var enableSockServerAuth = false
    private(set) var supportSyncCorrectTime = false
    private(set) var tftChannel = ""
    private(set) var signedHUID: String?
    private(set) var carDataConnection: TFTControlChannel?

    private(set) var encoder: TFTVideoEncoder?
    let frameQueue = TFTAccessUnitQueue()
    private(set) var bitrate: TFTBitrateController?

    private var sessionStartedAt = Date()
    private var firstFrameTimer: DispatchSourceTimer?
    private var didProduceFirstFrame = false
    private var isClosed = false

    var isStreaming: Bool { state == .streaming }

    init(instrument: TFTInstrument, identity: TFTIdentity,
         bundleId: String = Bundle.main.bundleIdentifier ?? "com.world28.zontesapp",
         appVersion: String = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0") {
        self.instrument = instrument
        self.identity = identity
        self.bundleId = bundleId
        self.appVersion = appVersion
    }

    // MARK: 启动

    func start() {
        state = .discovering
        sessionStartedAt = Date()
        TFTLog.d("SESSION", "start ssid=\(instrument.ssid) mac=\(instrument.mac ?? "-") bundle=\(bundleId)")

        let discovery = TFTDiscovery()
        self.discovery = discovery
        discovery.discover(window: 6.0) { [weak self] result in
            guard let self = self, !self.isClosed else { return }
            switch result {
            case .failure(let e):
                self.fail(e)
            case .success(let candidates):
                guard !candidates.isEmpty else {
                    self.fail(TFTError.discovery("NSD 未发现 EasyConn，且无网关候选"))
                    return
                }
                self.state = .probing
                self.probeSequentially(candidates, index: 0)
            }
        }
    }

    private func probeSequentially(_ candidates: [TFTEndpointCandidate], index: Int) {
        guard !isClosed else { return }
        guard index < candidates.count else {
            fail(TFTError.probe("没有候选通过探测"))
            return
        }
        TFTProbe.probe(candidates[index], packageName: TFTCompat.packageName, timeout: 1.5) { [weak self] result in
            guard let self = self, !self.isClosed else { return }
            switch result {
            case .success:
                TFTLog.d("PROBE", "accepted \(candidates[index].host):\(candidates[index].port)")
                self.startListeners()
            case .failure(let e):
                TFTLog.d("PROBE", "rejected \(candidates[index].host):\(candidates[index].port) \(e.localizedDescription)")
                self.probeSequentially(candidates, index: index + 1)
            }
        }
    }

    private func startListeners() {
        guard !isClosed else { return }
        do {
            controlListener = try makeListener(port: 10922, channel: "control")
            mediaListener = try makeListener(port: 10921, channel: "media-control")
            videoListener = try makeListener(port: 10920, channel: "video")
            state = .listening
            // 18s 内三条通道未全部建链 → 失败（a49.e 的 18s）
            queue.asyncAfter(deadline: .now() + 18) { [weak self] in
                guard let self = self, !self.isClosed else { return }
                if !(self.gotControl && self.gotMedia && self.gotVideo) {
                    self.fail(TFTError.timeout("TFT 未在 18s 内建立全部通道"))
                }
            }
        } catch {
            fail(error)
        }
    }

    private func makeListener(port: UInt16, channel: String) throws -> NWListener {
        let params = NWParameters.tcp
        // 只允许 WiFi 接口；若某些系统版本对 listener 限制接口导致启动失败，
        // 可去掉这一行改为监听全部接口（TFT 仍会连到本机 WiFi IP）。
        params.requiredInterfaceType = .wifi
        params.allowLocalEndpointReuse = true
        guard let p = NWEndpoint.Port(rawValue: port) else {
            throw TFTError.protocolViolation("非法监听端口 \(port)")
        }
        let listener = try NWListener(using: params, on: p)
        listener.stateUpdateHandler = { state in
            if case .failed(let e) = state {
                TFTLog.e("NETWORK", "\(channel) listener 失败: \(e)")
            }
        }
        listener.newConnectionHandler = { [weak self] conn in
            guard let self = self else { conn.cancel(); return }
            self.accept(conn, channel: channel)
        }
        listener.start(queue: queue)
        TFTLog.d("NETWORK", "\(channel) listening on \(port)")
        return listener
    }

    private func accept(_ conn: NWConnection, channel: String) {
        guard !isClosed else { conn.cancel(); return }
        conn.stateUpdateHandler = { state in
            if case .failed(let e) = state {
                TFTLog.e("NETWORK", "\(channel) 连接失败: \(e)")
            }
        }
        conn.start(queue: queue)

        switch channel {
        case "control":
            gotControl = true
            let ch = TFTControlChannel(connection: conn, session: self)
            controlConnections[ObjectIdentifier(conn)] = ch
            ch.onClose = { [weak self, weak conn] in
                guard let self = self, let conn = conn else { return }
                self.controlConnections.removeValue(forKey: ObjectIdentifier(conn))
            }
            ch.start()
        case "media-control":
            gotMedia = true
            let ch = TFTMediaChannel(connection: conn, session: self)
            mediaChannel = ch
            ch.start()
        case "video":
            gotVideo = true
            let ch = TFTVideoChannel(connection: conn, session: self)
            videoChannel = ch
            ch.start()
        default:
            conn.cancel()
        }
    }

    // MARK: 控制通道回调

    func controlDidReceiveClientInfo(_ json: [String: Any]) {
        let huid = (json["HUID"] as? String) ?? (json["huid"] as? String) ?? ""
        guard !huid.isEmpty else {
            fail(TFTError.protocolViolation("CLIENT_INFO 缺少 HUID"))
            return
        }
        guard huid.utf8.count <= 117 else {
            fail(TFTError.protocolViolation("HUID 超过 117 字节"))
            return
        }
        if let existing = tftHUID, existing != huid {
            fail(TFTError.protocolViolation("同一会话 CLIENT_INFO HUID 冲突"))
            return
        }
        tftHUID = huid
        enableSockServerAuth = (json["enableSockServerAuth"] as? Bool) ?? false
        supportSyncCorrectTime = (json["supportSyncCorrectTime"] as? Bool) ?? false
        tftChannel = (json["channel"] as? String) ?? ""
    }

    func buildClientInfoReply() throws -> [String: Any] {
        guard let huid = tftHUID else {
            throw TFTError.protocolViolation("尚未收到 TFT CLIENT_INFO")
        }
        var reply = try identity.nativeClientInfoJSON(huid: huid)
        signedHUID = reply["encryptedHUID"] as? String

        reply["pxcVersion"] = TFTCompat.pxcVersion
        reply["phoneBrand"] = "Apple"
        reply["phoneModel"] = UIDevice.current.model
        reply["phoneOsVersion"] = UIDevice.current.systemVersion
        // UNVERIFIED: TFT 可能按 phoneOs 分支；首版沿用 "Android" 以保证兼容
        reply["phoneOs"] = "Android"
        // 兼容：默认沿用 Android 包名；如需上报真实 bundle id 可改这里
        reply["package"] = TFTCompat.packageName
        reply["versionCode"] = Int(appVersion.split(separator: ".").first ?? "0") ?? 0
        reply["token"] = 0
        reply["bluetoothName"] = TFTCompat.bluetoothName
        reply["supportH264IFrame"] = true
        reply["supportFunction"] = 0
        reply["appVersionFingerPrint"] = appVersion
        return reply
    }

    func markControlReady(_ channel: TFTControlChannel) {
        carDataConnection = channel
        if state == .listening { state = .controlReady }
    }

    // MARK: 媒体通道回调

    func handleVideoRequest(_ request: TFTVideoRequest) throws -> TFTVideoProfile {
        // 1) 验签（对应 a49.v）
        let huid = tftHUID ?? ""
        guard identity.verifyHUID(signatureBase64: request.encryptedHuid,
                                  huid: huid,
                                  requireAuth: enableSockServerAuth) else {
            throw TFTError.crypto("The TFT video request failed HUID verification.")
        }

        // 2) 能力校验
        guard request.wantedEncoder == 2 else {
            throw TFTError.protocolViolation("unsupported encoder \(request.wantedEncoder)")
        }
        let w = Int(request.alignedWidth)
        let h = Int(request.alignedHeight)
        guard w > 0, h > 0, w <= 4096, h <= 4096, w * h <= 8_388_608 else {
            throw TFTError.protocolViolation("unsupported dimensions \(request.width)x\(request.height)")
        }
        guard request.fps <= 60, request.effectiveBitrate <= 20_000_000 else {
            throw TFTError.protocolViolation("unsupported fps/bitrate")
        }

        // 3) 协商（简化：直接采用请求值；上层可再按设备能力收敛）
        let fps = request.fps > 0 ? Int(request.fps) : 30
        let bitrateBps = request.effectiveBitrate > 0 ? Int(request.effectiveBitrate) : 3_000_000
        let profile = TFTVideoProfile(width: w, height: h, fps: fps, bitrate: bitrateBps)

        state = .videoNegotiated
        return profile
    }

    func startEncoder(profile: TFTVideoProfile) {
        // 仪表可能重复发 0x0070/0x0080，重复创建编码器会丢帧和泄漏。
        guard encoder == nil else { return }
        let cfg = TFTVideoEncoder.Config(width: profile.width, height: profile.height,
                                         fps: profile.fps, bitrate: profile.bitrate)
        let enc = TFTVideoEncoder(config: cfg)
        enc.delegate = self
        do {
            try enc.start()
        } catch {
            fail(error)
            return
        }
        encoder = enc
        bitrate = TFTBitrateController(ceiling: profile.bitrate)
        state = .streaming
        sessionStartedAt = Date()

        // 通知上层开始采集（ReplayKit Broadcast Upload Extension）
        delegate?.sessionDidRequestVideoSource(self, profile: profile)

        // 24s 内无首帧 → 失败（wr.java）
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 24)
        t.setEventHandler { [weak self] in
            guard let self = self else { return }
            if self.state == .streaming && !self.didProduceFirstFrame {
                self.fail(TFTError.timeout("The TFT connection did not reach its first video frame within 24s"))
            }
        }
        t.resume()
        firstFrameTimer = t
    }

    /// 上层（ReplayKit 扩展）送帧
    func pushVideoFrame(_ pixelBuffer: CVPixelBuffer, pts: CMTime) {
        encoder?.encode(pixelBuffer: pixelBuffer, presentationTimeStamp: pts)
    }

    /// 视频通道拉一帧：有帧写 u32le len + AU，无帧写 4 个 0
    func nextFramePayload() -> Data {
        var out = Data()
        if let frame = frameQueue.pop() {
            out.appendLE(UInt32(frame.data.count))
            out.append(frame.data)
            if let next = bitrate?.recordFrame(bytes: frame.data.count) {
                encoder?.updateBitrate(next)
            }
        } else {
            out.appendLE(UInt32(0))
        }
        return out
    }

    // MARK: 关闭

    func fail(_ error: Error) {
        guard !isClosed else { return }
        TFTLog.e("SESSION", error.localizedDescription)
        close()
        delegate?.session(self, didFail: error)
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        firstFrameTimer?.cancel(); firstFrameTimer = nil
        let d = discovery
        discovery = nil
        d?.cancel()
        encoder?.stop(); encoder = nil
        controlListener?.cancel(); mediaListener?.cancel(); videoListener?.cancel()
        controlListener = nil; mediaListener = nil; videoListener = nil
        let channels = Array(controlConnections.values)
        controlConnections.removeAll()
        channels.forEach { $0.close() }
        mediaChannel?.close(); mediaChannel = nil
        videoChannel?.close(); videoChannel = nil
        state = .closed
    }
}

extension TFTProjectionSession: TFTVideoEncoderDelegate {
    func encoder(_ encoder: TFTVideoEncoder, didProduce accessUnit: Data, isKeyFrame: Bool) {
        if !didProduceFirstFrame, !accessUnit.isEmpty {
            didProduceFirstFrame = true
            firstFrameTimer?.cancel(); firstFrameTimer = nil
            TFTLog.d("VIDEO", "first H.264 access unit produced (\(accessUnit.count) bytes)")
        }
        frameQueue.push(accessUnit, isKey: isKeyFrame)
    }
    func encoder(_ encoder: TFTVideoEncoder, didFail error: Error) {
        fail(error)
    }
}

// MARK: - 16. 控制通道（每条 TCP 连接一个）

final class TFTControlChannel {
    private let connection: NWConnection
    private unowned let session: TFTProjectionSession
    private let queue = DispatchQueue(label: "tft.control")
    var onClose: (() -> Void)?
    private var closed = false

    init(connection: NWConnection, session: TFTProjectionSession) {
        self.connection = connection
        self.session = session
    }

    func start() {
        loop()
    }

    private func loop() {
        TFTFrameReader.readPXCFrame(conn: connection, maxBody: PXCFrame.maxBody) { [weak self] result in
            guard let self = self, !self.closed else { return }
            switch result {
            case .failure(let e):
                TFTLog.d("CONTROL", "读失败: \(e.localizedDescription)")
                self.close()
            case .success(let frame):
                do {
                    try self.handle(frame)
                    self.loop()
                } catch {
                    TFTLog.e("CONTROL", error.localizedDescription)
                    self.close()
                }
            }
        }
    }

    private func send(_ command: UInt32, body: Data = Data()) throws {
        let frame = PXCFrame(command: command, body: body)
        let data = try frame.encoded()
        connection.send(content: data, completion: .contentProcessed { error in
            if let error = error {
                TFTLog.e("CONTROL", "发送 0x\(String(command, radix: 16)) 失败: \(error)")
            }
        })
    }

    private func sendJSON(_ command: UInt32, _ object: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [])
        try send(command, body: data)
    }

    private func handle(_ frame: PXCFrame) throws {
        let cmd = frame.command
        TFTLog.d("CONTROL", "RX 0x\(String(cmd, radix: 16)) len=\(frame.body.count)")

        switch cmd {
        case TFTControlCommand.clientInfo.rawValue:
            guard let obj = try JSONSerialization.jsonObject(with: frame.body) as? [String: Any] else {
                throw TFTError.protocolViolation("CLIENT_INFO 不是 JSON")
            }
            session.controlDidReceiveClientInfo(obj)
            let reply = try session.buildClientInfoReply()
            try sendJSON(TFTControlCommand.clientInfoReply.rawValue, reply)

        case TFTControlCommand.hello.rawValue:
            try send(TFTControlCommand.helloAck.rawValue)

        case TFTControlCommand.carData.rawValue:
            try send(TFTControlCommand.carDataAck.rawValue)
            session.markControlReady(self)

        case TFTControlCommand.timeSyncRequest.rawValue:
            let payload = TFTSyncPayload.make(supportSyncCorrectTime: session.supportSyncCorrectTime,
                                              channel: session.tftChannel)
            try send(TFTControlCommand.timeSyncReply.rawValue, body: payload)

        case TFTControlCommand.reserved10690.rawValue:
            try send(TFTControlCommand.reserved10691.rawValue)

        case TFTControlCommand.checkSn.rawValue:
            try handleCheckSN(frame.body)

        case TFTControlCommand.checkSnResultAck.rawValue:
            TFTLog.d("CONTROL", "CHECK_SN 结果已确认")

        case TFTControlCommand.reserved70000000.rawValue:
            try send(TFTControlCommand.reserved70000001.rawValue)

        case TFTControlCommand.reserved70000001.rawValue:
            break

        default:
            if TFTControlCommand.compatibilityAck.contains(cmd) {
                try send(cmd + 1)
            } else {
                TFTLog.d("CONTROL", "未处理命令 0x\(String(cmd, radix: 16))（忽略）")
            }
        }
    }

    private func handleCheckSN(_ body: Data) throws {
        var sn = ""
        var clientSet = ""
        if let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
            sn = (obj["sn"] as? String) ?? ""
            clientSet = (obj["client_set"] as? String) ?? ""
        }
        // 1) 先回 0x103E1
        try send(TFTControlCommand.checkSnAck.rawValue)

        // 2) 等 CAR_DATA 就绪（对应 a49.i 等待 this.w，最多 5s）
        let deadline = Date().addingTimeInterval(5)
        func waitCarData() {
            if let car = session.carDataConnection {
                let payload: [String: Any] = [
                    "isOk": true,
                    "errCode": 0,
                    "errMsg": "",
                    "id": sn,
                    "client_set": clientSet.isEmpty ? "easy_conn" : clientSet
                ]
                do {
                    let data = try JSONSerialization.data(withJSONObject: payload, options: [])
                    try car.send(TFTControlCommand.checkSnResult.rawValue, body: data)
                } catch {
                    TFTLog.e("CONTROL", "发送 CHECK_SN 结果失败: \(error)")
                }
                return
            }
            if Date() > deadline {
                TFTLog.e("CONTROL", "CHECK_SN 等待 CAR_DATA 超时")
                return
            }
            queue.asyncAfter(deadline: .now() + 0.05) { waitCarData() }
        }
        waitCarData()
    }

    func close() {
        guard !closed else { return }
        closed = true
        connection.cancel()
        onClose?()
    }
}

// MARK: - 17. 媒体控制通道

final class TFTMediaChannel {
    private let connection: NWConnection
    private unowned let session: TFTProjectionSession
    private let queue = DispatchQueue(label: "tft.media")
    private var closed = false
    private(set) var profile: TFTVideoProfile?

    init(connection: NWConnection, session: TFTProjectionSession) {
        self.connection = connection
        self.session = session
    }

    func start() { loop() }

    private func loop() {
        TFTFrameReader.readMediaPacket(conn: connection) { [weak self] result in
            guard let self = self, !self.closed else { return }
            switch result {
            case .failure(let e):
                TFTLog.d("MEDIA", "读失败: \(e.localizedDescription)")
                self.close()
            case .success(let packet):
                do {
                    try self.handle(packet)
                    self.loop()
                } catch {
                    TFTLog.e("MEDIA", error.localizedDescription)
                    self.close()
                }
            }
        }
    }

    private func send(_ command: UInt16, body: Data = Data()) throws {
        let data = try MediaPacket(command: command, body: body).encoded()
        connection.send(content: data, completion: .contentProcessed { error in
            if let error = error {
                TFTLog.e("MEDIA", "发送 0x\(String(command, radix: 16)) 失败: \(error)")
            }
        })
    }

    private func handle(_ packet: MediaPacket) throws {
        switch packet.command {
        case TFTMediaCommand.videoRequest.rawValue:
            let request = try TFTVideoRequest.parse(packet.body)
            let profile = try session.handleVideoRequest(request)
            self.profile = profile
            try send(TFTMediaCommand.videoConfig.rawValue, body: request.configReply())

        case TFTMediaCommand.keyFrameOrPing.rawValue:
            break // UNVERIFIED: 手机侧不回包

        case TFTMediaCommand.config30.rawValue:
            var d = Data()
            d.appendLE(UInt32(5002))
            d.appendLE(UInt32(1))
            try send(TFTMediaCommand.config31.rawValue, body: d)

        case TFTMediaCommand.config40.rawValue:
            try send(TFTMediaCommand.config41.rawValue)

        case TFTMediaCommand.config60.rawValue:
            try send(TFTMediaCommand.config61.rawValue,
                     body: Data(#"{"state":0}"#.utf8))

        case TFTMediaCommand.startCapture70.rawValue,
             TFTMediaCommand.startCapture80.rawValue:
            if let profile = profile {
                session.startEncoder(profile: profile)
            } else {
                throw TFTError.protocolViolation("The TFT requested video before sending its configuration.")
            }

        default:
            // 对应 a49.u：未知命令先回 0x7F02，再抛错断链
            try? send(TFTMediaCommand.unsupported.rawValue)
            throw TFTError.protocolViolation("Unsupported EasyConn media command 0x\(String(packet.command, radix: 16))")
        }
    }

    func close() {
        guard !closed else { return }
        closed = true
        connection.cancel()
    }
}

// MARK: - 18. 视频通道（拉模式）

final class TFTVideoChannel {
    private let connection: NWConnection
    private unowned let session: TFTProjectionSession
    private let queue = DispatchQueue(label: "tft.video")
    private var closed = false
    private var pullDeadline: Date?

    init(connection: NWConnection, session: TFTProjectionSession) {
        self.connection = connection
        self.session = session
    }

    func start() { loop() }

    private func loop() {
        TFTFrameReader.readMediaPacket(conn: connection) { [weak self] result in
            guard let self = self, !self.closed else { return }
            switch result {
            case .failure(let e):
                TFTLog.d("VIDEO", "读失败: \(e.localizedDescription)")
                self.close()
            case .success(let packet):
                guard packet.command == TFTMediaCommand.pullFrame.rawValue else {
                    TFTLog.e("VIDEO", "Unsupported command 0x\(String(packet.command, radix: 16)) on the TFT video channel.")
                    self.close()
                    return
                }
                // 对应 Android：视频通道要等编码器就绪后才回帧；未就绪时先不读/不回复
                self.pullDeadline = Date().addingTimeInterval(18)
                self.deliverFrame()
            }
        }
    }

    private func deliverFrame() {
        guard !closed else { return }
        guard session.isStreaming else {
            if let deadline = pullDeadline, Date() > deadline {
                TFTLog.e("VIDEO", "等待编码器就绪超时")
                close()
                return
            }
            queue.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.deliverFrame() }
            return
        }
        // 每个 0x0072 回一个帧包（u32le 长度 + Annex-B AU，或 4 个 0）
        let payload = session.nextFramePayload()
        connection.send(content: payload, completion: .contentProcessed { [weak self] error in
            guard let self = self else { return }
            if let error = error {
                TFTLog.e("VIDEO", "写帧失败: \(error)")
                self.close()
                return
            }
            self.loop()
        })
    }

    func close() {
        guard !closed else { return }
        closed = true
        connection.cancel()
    }
}

// MARK: - 19. 校时载荷

enum TFTSyncPayload {
    static func make(supportSyncCorrectTime: Bool, channel: String) -> Data {
        let now = Date()
        let ms = Int64(now.timeIntervalSince1970 * 1000)
        let tz = TimeZone.current
        let offsetMs = Int64(tz.secondsFromGMT(for: now)) * 1000

        var obj: [String: Any] = [
            "time": ms,
            "currentTime": ms + offsetMs,
            "currentTimeZone": tz.identifier
        ]
        if supportSyncCorrectTime {
            let fmt = DateFormatter()
            fmt.locale = Locale(identifier: "en_US_POSIX")
            fmt.timeZone = tz
            fmt.dateFormat = (channel == "21312" || channel == "21313")
                ? "dd:MM:yyyy HH:mm:ss:SSS"
                : "dd.MM.yyyy HH:mm:ss:SSS"
            obj["dateTime"] = fmt.string(from: now)
        }
        return (try? JSONSerialization.data(withJSONObject: obj, options: [])) ?? Data("{}".utf8)
    }
}

// MARK: - 20. 门面

/// 典型调用顺序：
/// 1. `TFTQRCodeParser.parse(qrString)`
/// 2. `TFTWiFi.join(...)` 加入 TFT AP
/// 3. `TFTIdentity.loadOrCreate()`
/// 4. `TFTProjectionSession(instrument:identity:).start()`
/// 5. 实现 `TFTProjectionSessionDelegate.sessionDidRequestVideoSource`，
///    用 ReplayKit Broadcast Upload Extension 采集，把 CVPixelBuffer 交给 `pushVideoFrame`
final class TFTClient {
    private(set) var session: TFTProjectionSession?
    let identity: TFTIdentity

    init() throws {
        self.identity = try TFTIdentity.loadOrCreate()
    }

    func start(instrument: TFTInstrument,
               delegate: TFTProjectionSessionDelegate) {
        session?.close()
        let s = TFTProjectionSession(instrument: instrument, identity: identity)
        s.delegate = delegate
        session = s
        s.start()
    }

    func stop() {
        session?.close()
        session = nil
    }
}
