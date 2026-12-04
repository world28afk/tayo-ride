import Foundation
import CommonCrypto

/// MD5 十六进制摘要（小写），与原 App 的 `-[NSString stringFromMD5]` 一致。
public enum MD5 {
    public static func hex(_ string: String) -> String {
        let data = Data(string.utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_MD5_DIGEST_LENGTH))
        data.withUnsafeBytes { raw in
            _ = CC_MD5(raw.baseAddress, CC_LONG(data.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
