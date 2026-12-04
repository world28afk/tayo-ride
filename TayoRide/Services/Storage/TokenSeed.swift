import Foundation
import TayoCore

/// 云端令牌种子。
///
/// App 通道令牌由 mPaaS 加密 RPC 下发，纯 HTTP 拿不到；在补齐 RPC 之前，
/// 可以用官方 App 抓包得到的 `X-Token` 作为种子写入 App，先让车辆/固件功能可用。
///
/// 种子来源优先级：
/// 1. 用户在「设置 → 云端令牌」里粘贴；
/// 2. 构建时注入的 `seed_token.txt`（CI 从仓库 Secret 写入，不入库）。
enum TokenSeed {

    static func loadBundledToken() -> String? {
        guard let url = Bundle.main.url(forResource: "seed_token", withExtension: "txt"),
              let raw = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }

    /// 解析 JWT 的 payload，取出 sub / exp。
    static func claims(from token: String) -> (userId: String?, expiresAt: Date?) {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return (nil, nil) }
        var payload = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while payload.count % 4 != 0 { payload += "=" }
        guard let data = Data(base64Encoded: payload),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return (nil, nil)
        }
        let userId = json["sub"] as? String
        let exp = (json["exp"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        return (userId, exp)
    }

    static func isValid(_ token: String) -> Bool {
        guard let exp = claims(from: token).expiresAt else { return true }
        return exp.timeIntervalSinceNow > 60
    }
}
