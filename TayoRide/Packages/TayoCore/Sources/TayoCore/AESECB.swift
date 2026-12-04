import Foundation
import CommonCrypto

/// AES-128-ECB，与原 App 的 `+[AESManager AES128Encrypt:key:]` 一致。
///
/// 原实现调用 `CCCrypt(..., options: kCCOptionECBMode, ...)`，**没有开 PKCS7**，
/// 因此要求明文长度为 16 的整数倍，否则返回 `kCCAlignmentError (-4303)`。
/// 真实 PKE 码为 16 字符，十六进制后正好 16 字节，天然对齐。
///
/// 这里对非对齐输入补零到下一个块边界：与「必须对齐才能用」的原始行为等价，
/// 但不会崩溃，便于处理异常数据。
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

        var data = input
        let remainder = data.count % kCCBlockSizeAES128
        if remainder != 0 {
            data.append(Data(repeating: 0, count: kCCBlockSizeAES128 - remainder))
        }

        let outputCapacity = data.count + kCCBlockSizeAES128
        var output = [UInt8](repeating: 0, count: outputCapacity)
        var moved = 0

        let status = keyBytes.withUnsafeBufferPointer { keyPointer in
            data.withUnsafeBytes { inputRaw in
                output.withUnsafeMutableBufferPointer { outputPointer in
                    CCCrypt(
                        operation,
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionECBMode),
                        keyPointer.baseAddress,
                        kCCKeySizeAES128,
                        nil,
                        inputRaw.baseAddress,
                        data.count,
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
