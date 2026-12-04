import Foundation
import CommonCrypto

/// AES-128-ECB + PKCS7，与原 App 的 `+[AESManager AES128Encrypt:key:]` 完全一致。
///
/// 原实现使用 `CCCrypt(kCCEncrypt, kCCAlgorithmAES128, kCCOptionECBMode, ...)`，
/// 密钥取字符串前 16 字节、不足补 0；此处保持同一语义以便与车机互通。
public enum AESECB {

    public enum Error: Swift.Error {
        case cryptFailed(Int32)
        case badKey
    }

    public static func encrypt(_ plaintext: Data, key: Data) throws -> Data {
        try crypt(plaintext, key: key, operation: CCOperation(kCCEncrypt))
    }

    public static func decrypt(_ cipherText: Data, key: Data) throws -> Data {
        try crypt(cipherText, key: key, operation: CCOperation(kCCDecrypt))
    }

    private static func crypt(_ input: Data, key: Data, operation: CCOperation) throws -> Data {
        guard !key.isEmpty else { throw Error.badKey }

        var keyBytes = [UInt8](repeating: 0, count: kCCKeySizeAES128)
        key.withUnsafeBytes { raw in
            let count = Swift.min(raw.count, kCCKeySizeAES128)
            for i in 0..<count { keyBytes[i] = raw[i] }
        }

        let outputCapacity = input.count + kCCBlockSizeAES128
        var output = [UInt8](repeating: 0, count: outputCapacity)
        var moved = 0

        let status = keyBytes.withUnsafeBufferPointer { keyPointer in
            input.withUnsafeBytes { inputRaw in
                output.withUnsafeMutableBufferPointer { outputPointer in
                    CCCrypt(
                        operation,
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionECBMode),
                        keyPointer.baseAddress,
                        kCCKeySizeAES128,
                        nil,
                        inputRaw.baseAddress,
                        input.count,
                        outputPointer.baseAddress,
                        outputCapacity,
                        &moved
                    )
                }
            }
        }

        guard status == kCCSuccess else { throw Error.cryptFailed(status) }
        return Data(output.prefix(moved))
    }
}
