import Foundation

/// 容错 JSON 读取器。
///
/// 升仕云端返回的字段名在不同版本间会变化（如 `pkeCode` / `PKECode` / `pkecode`），
/// 因此这里用「候选键名」读取，避免一处改名就让整个页面空白。
public struct JSONObject {
    public let raw: [String: Any]

    public init(raw: [String: Any] = [:]) {
        self.raw = raw
    }

    public init?(any: Any?) {
        if let dict = any as? [String: Any] {
            self.raw = dict
        } else if let array = any as? [Any], let first = array.first as? [String: Any] {
            self.raw = first
        } else {
            return nil
        }
    }

    public subscript(key: String) -> Any? { raw[key] }

    // MARK: - 基础读取

    private func firstValue(_ keys: [String]) -> Any? {
        for key in keys {
            if let value = raw[key], !(value is NSNull) { return value }
        }
        return nil
    }

    public func value(_ keys: String...) -> Any? {
        firstValue(keys)
    }

    public func string(_ keys: String...) -> String? {
        guard let value = firstValue(keys) else { return nil }
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    public func double(_ keys: String...) -> Double? {
        guard let value = firstValue(keys) else { return nil }
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }

    public func int(_ keys: String...) -> Int? {
        guard let value = firstValue(keys) else { return nil }
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    public func bool(_ keys: String...) -> Bool? {
        guard let value = firstValue(keys) else { return nil }
        if let bool = value as? Bool { return bool }
        if let number = value as? NSNumber { return number.boolValue }
        if let string = value as? String {
            return ["1", "true", "yes", "y"].contains(string.lowercased())
        }
        return nil
    }

    public func array(_ keys: String...) -> [JSONObject] {
        guard let value = firstValue(keys) else { return [] }
        if let array = value as? [Any] {
            return array.compactMap { JSONObject(any: $0) }
        }
        if let dict = value as? [String: Any], !dict.isEmpty {
            return [JSONObject(raw: dict)]
        }
        return []
    }

    public func object(_ keys: String...) -> JSONObject? {
        guard let value = firstValue(keys) else { return nil }
        return JSONObject(any: value)
    }

    /// 有些接口把列表塞在 `data` / `list` / `rows` 里，这里统一取出。
    public func list(_ keys: String...) -> [JSONObject] {
        let candidates = keys.isEmpty ? ["data", "list", "rows", "result"] : keys
        for key in candidates {
            let items = array(key)
            if !items.isEmpty { return items }
        }
        return []
    }
}
