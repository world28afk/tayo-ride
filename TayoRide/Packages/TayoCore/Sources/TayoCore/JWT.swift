import Foundation

/// 轻量 JWT 解析：只读 payload，用于判断登录通道的权限范围。
public enum JWT {

    public static func payload(_ token: String) -> [String: Any]? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var base64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let data = Data(base64Encoded: base64),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object
    }

    public static func scopes(_ token: String) -> [String] {
        guard let payload = payload(token) else { return [] }
        if let list = payload["scope"] as? [String] { return list }
        if let text = payload["scope"] as? String {
            return text.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        }
        return []
    }

    public static func expiresAt(_ token: String) -> Date? {
        guard let payload = payload(token), let exp = payload["exp"] as? TimeInterval else { return nil }
        return Date(timeIntervalSince1970: exp)
    }

    /// 是否具备车辆业务权限（而不是只有 message 权限）。
    public static func hasVehicleScope(_ token: String) -> Bool {
        let scopes = scopes(token).map { $0.lowercased() }
        if scopes.isEmpty { return false }
        let keywords = ["pke", "motor", "car", "vehicle", "app", "gx"]
        return scopes.contains { scope in
            keywords.contains { scope.contains($0) }
        }
    }
}
