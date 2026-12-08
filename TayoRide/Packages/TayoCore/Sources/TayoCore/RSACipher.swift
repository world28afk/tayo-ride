import Foundation
import Security

/// 4G 远控 socket 的 RSA 加密。
///
/// 原 App `DYEncryptor` 使用内置公钥做 `SecKeyEncrypt(..., kSecPaddingPKCS1, ...)`，
/// 输出固定 256 字节，直接写入 TCP。公钥是 SubjectPublicKeyInfo（SPKI）格式，
/// `SecKeyCreateWithData` 需要 PKCS#1，因此先去掉 SPKI 头。
public enum RSACipher {

    public enum CipherError: Error {
        case invalidKey
        case encryptFailed
        case tooLong
    }

    /// 从官方 1.67 二进制恢复的公钥（SPKI DER，294 字节，RSA-2048，e=65537）。
    ///
    /// 官方 `DYEncryptor` 在 `__DATA` 里存的是一段被拼接/污染过的 base64，
    /// 这里保存的是去噪后重新编码的完整 DER，模数为
    /// `a36cccda8f76fa79…`（见 `analysis/4g_rsa_public.der`）。
    public static let publicKeyBase64 = "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAo2zM2o92+nnaCrBpst+uscIpU9n6eiBIFu6131I+rCu6edcBptmKUCtXL8yKtVDKRgbawO4F7E03YFy6+IbKxpZrtZueptSSxwxqFUD5065BDjxqu7m+jbUvgljsCjeqE6jg17vmdNy2HOi8mfLzH+ERnlHJCgw/Yeae75BpwQzFFBqr/VXQ4VNjokjpPLDxQOWWaXsJ2nY/v2U6FsD1d1zikyzajon+E68gisjP4nNhSjE2c99J3bpN43EVK/9anvLat1yGfhipCalqf6EuF0j0fM73vHC29KzotFIGYQlGYfO60mEYJUPFOA+vXUiOdBirD20s6kj+f/1FKTi5cwIDAQAB"

    /// PKCS#1 最大明文长度：blockSize - 11（2048 位 = 245）。
    public static let maxPlaintext = 245

    private static var cachedKey: SecKey?

    public static func publicKey() throws -> SecKey {
        if let cachedKey { return cachedKey }
        guard let der = Data(base64Encoded: publicKeyBase64) else {
            throw CipherError.invalidKey
        }
        let pkcs1 = trimDER(stripSPKI(der))
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPublic
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(
            pkcs1 as CFData,
            attributes as CFDictionary,
            &error
        ) else {
            throw CipherError.invalidKey
        }
        cachedKey = key
        return key
    }

    public static func encrypt(_ plaintext: Data) throws -> Data {
        guard plaintext.count <= maxPlaintext else { throw CipherError.tooLong }
        let key = try publicKey()
        var error: Unmanaged<CFError>?
        guard let cipher = SecKeyCreateEncryptedData(
            key,
            .rsaEncryptionPKCS1,
            plaintext as CFData,
            &error
        ) else {
            throw CipherError.encryptFailed
        }
        return cipher as Data
    }

    /// 去掉 SPKI 的 AlgorithmIdentifier，保留 PKCS#1 RSAPublicKey。
    ///
    /// SPKI 头固定 24 字节：`30 82 01 22 30 0d 06 09 2a 86 48 86 f7 0d 01 01 01 05 00 03 82 01 0f 00`
    static func stripSPKI(_ der: Data) -> Data {
        let header: [UInt8] = [
            0x30, 0x82, 0x01, 0x22, 0x30, 0x0d, 0x06, 0x09,
            0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01,
            0x01, 0x05, 0x00, 0x03, 0x82, 0x01, 0x0f, 0x00
        ]
        guard der.count > header.count, Array(der.prefix(header.count)) == header else {
            return der
        }
        return der.subdata(in: header.count..<der.count)
    }

    /// 按 DER 外层 SEQUENCE 的长度裁剪，去掉字符串拼接带来的尾随字节。
    static func trimDER(_ data: Data) -> Data {
        guard data.count >= 4, data[0] == 0x30 else { return data }
        let first = Int(data[1])
        var length = 0
        var header = 2
        if first & 0x80 == 0 {
            length = first
        } else {
            let count = first & 0x7f
            guard count > 0, count <= 3, data.count >= 2 + count else { return data }
            for index in 0..<count {
                length = (length << 8) | Int(data[2 + index])
            }
            header = 2 + count
        }
        let total = header + length
        guard total >= 8, total <= data.count else { return data }
        return data.prefix(total)
    }
}
