import Foundation

/// 控制命令的鉴权签名，复刻 `-[BLEViewModel sendMarkWithPkeCode:mcuid:mark:WithBlock:fail:]`。
///
/// 原实现步骤（注意：被加密的明文是 `pkeCode` 本身，不是业务参数；
/// 业务参数由 `mark` 明文表达）：
/// 1. `enc1 = AES128Encrypt(mcuid, key: "TAYOBTa1YCWc2gTS")` —— ECB，无 PKCS7
/// 2. `enc2 = AES128Encrypt2(enc1, key: randomCode)` —— 用 randomCode 前 4 字节
///    异或 enc1 密文的第 12..16 字节
/// 3. `pkeHex = hex(pkeCode)`，长度 ≤ 15 时右补 "00" 到 16 字符
/// 4. `enc3 = AES128Encrypt(pkeHex, key: enc2)`
/// 5. 帧载荷 = `hex(enc3)`
///
/// 前提：`pkeCode` 长度需为 16（十六进制后 16 字节），否则与原实现不对齐。
public enum BLEPayloadCipher {

    /// 传输层固定密钥（原 App 硬编码字符串）。
    public static let transportKey = "TAYOBTa1YCWc2gTS"

    public enum CipherError: Swift.Error, Equatable {
        case invalidMCUID
        case invalidRandomCode
        case invalidPkeCode
        case encryptionFailed
    }

    /// 生成 `*BT,...,001,<mark>,<signature>#` 中的 signature。
    public static func signature(
        pkeCode: String,
        mcuid: String,
        randomCode: String
    ) throws -> String {
        guard let mcuidData = Hex.decode(mcuid), !mcuidData.isEmpty else {
            throw CipherError.invalidMCUID
        }
        guard let randomData = Hex.decode(randomCode), randomData.count >= 4 else {
            throw CipherError.invalidRandomCode
        }

        // 1. enc1
        let enc1: Data
        do {
            enc1 = try AESECB.encrypt(mcuidData, key: Data(transportKey.utf8))
        } catch {
            throw CipherError.encryptionFailed
        }

        // 2. enc2：randomCode 前 4 字节异或密文 12..16
        var mixed = [UInt8](enc1)
        for offset in 0..<4 where 12 + offset < mixed.count {
            mixed[12 + offset] ^= randomData[offset]
        }
        let enc2 = Data(mixed)

        // 3. pkeCode -> hex，不足 16 字符右补 "00"
        var pkeHex = Hex.encode(Data(pkeCode.utf8))
        guard !pkeHex.isEmpty else { throw CipherError.invalidPkeCode }
        if pkeHex.count <= 15 {
            while pkeHex.count < 16 { pkeHex += "00" }
        }
        guard let plain = Hex.decode(pkeHex) else { throw CipherError.invalidPkeCode }

        // 4. enc3
        do {
            return Hex.encode(try AESECB.encrypt(plain, key: enc2))
        } catch {
            throw CipherError.encryptionFailed
        }
    }
}
