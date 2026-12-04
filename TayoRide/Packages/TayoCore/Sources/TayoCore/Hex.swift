import Foundation

/// 十六进制编解码工具。
///
/// 车机协议里几乎所有载荷都是「十六进制字符串 ↔ 字节」的转换，
/// 原 App 的 `hexStringFromData:` / `dataForHexString:` 即为此处的两个函数。
public enum Hex {

    public static func encode(_ data: Data) -> String {
        var out = String()
        out.reserveCapacity(data.count * 2)
        for byte in data {
            out.append(Self.table[Int(byte >> 4)])
            out.append(Self.table[Int(byte & 0x0F)])
        }
        return out
    }

    public static func encode(_ bytes: [UInt8]) -> String {
        encode(Data(bytes))
    }

    /// 容错解码：忽略空白、`0x` 前缀与常见的分隔符，长度必须为偶数。
    public static func decode(_ string: String) -> Data? {
        var cleaned = string
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: ":", with: "")
        if cleaned.lowercased().hasPrefix("0x") {
            cleaned.removeFirst(2)
        }
        guard cleaned.count % 2 == 0, !cleaned.isEmpty else { return nil }

        var data = Data(capacity: cleaned.count / 2)
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard let byte = UInt8(cleaned[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        return data
    }

    private static let table: [Character] = [
        "0", "1", "2", "3", "4", "5", "6", "7",
        "8", "9", "a", "b", "c", "d", "e", "f"
    ]
}
