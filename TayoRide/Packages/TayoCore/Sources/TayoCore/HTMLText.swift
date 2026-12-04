import Foundation

/// 云端消息正文是 HTML 片段（含 `<p>`、`<img src="data:image/png;base64,...">`）。
///
/// 直接塞进 SwiftUI `Text` 会显示标签本身，图片的 base64 还会撑爆列表。
/// 这里把 HTML 转成可读纯文本，并单独抽出内联图片，列表只显示文字。
public enum HTMLText {

    /// 去掉标签、脚本、内联图片，保留换行与可见文字。
    public static func plain(_ html: String) -> String {
        var text = html
        // 图片整段丢弃（base64 太长，列表里没有意义）。
        text = text.replacingOccurrences(
            of: "<img[^>]*>",
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        // 块级标签转换行。
        let blockTags = ["</p>", "<br>", "<br/>", "<br />", "</div>", "</li>", "</h1>", "</h2>", "</h3>"]
        for tag in blockTags {
            text = text.replacingOccurrences(of: tag, with: "\n", options: [.caseInsensitive])
        }
        text = text.replacingOccurrences(of: "<li>", with: "• ", options: [.caseInsensitive])
        // 其余标签全部去掉。
        text = text.replacingOccurrences(
            of: "<[^>]+>",
            with: "",
            options: [.regularExpression]
        )
        text = decodeEntities(text)
        // 压缩连续空行。
        text = text.replacingOccurrences(
            of: "\n{3,}",
            with: "\n\n",
            options: [.regularExpression]
        )
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 提取 HTML 中的内联图片（`data:image/...;base64,...`）。
    public static func inlineImages(_ html: String) -> [Data] {
        let pattern = "data:image/[a-zA-Z0-9.+-]+;base64,([A-Za-z0-9+/=\\s]+)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        return regex.matches(in: html, range: range).compactMap { match in
            guard match.numberOfRanges > 1,
                  let r = Range(match.range(at: 1), in: html) else { return nil }
            let base64 = html[r].replacingOccurrences(of: "\\s", with: "", options: .regularExpression)
            return Data(base64Encoded: base64)
        }
    }

    private static func decodeEntities(_ text: String) -> String {
        var result = text
        let entities: [String: String] = [
            "&nbsp;": " ",
            "&amp;": "&",
            "&lt;": "<",
            "&gt;": ">",
            "&quot;": "\"",
            "&#39;": "'",
            "&apos;": "'"
        ]
        for (key, value) in entities {
            result = result.replacingOccurrences(of: key, with: value)
        }
        // 数字实体 &#123; / &#x1F600;
        if let regex = try? NSRegularExpression(pattern: "&#(x?[0-9a-fA-F]+);") {
            let ns = result as NSString
            let matches = regex.matches(in: result, range: NSRange(location: 0, length: ns.length))
            for match in matches.reversed() {
                guard match.numberOfRanges > 1 else { continue }
                let raw = ns.substring(with: match.range(at: 1))
                let scalarValue: UInt32?
                if raw.hasPrefix("x") || raw.hasPrefix("X") {
                    scalarValue = UInt32(raw.dropFirst(), radix: 16)
                } else {
                    scalarValue = UInt32(raw, radix: 10)
                }
                guard let value = scalarValue, let scalar = Unicode.Scalar(value) else { continue }
                result = (result as NSString).replacingCharacters(in: match.range, with: String(Character(scalar)))
            }
        }
        return result
    }
}
