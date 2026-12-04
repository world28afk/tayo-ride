import Foundation

/// 车况推送（11 段帧）字段映射。
///
/// 原 App 对 11 段帧逐位解析，但字段顺序随车型/固件版本变化，
/// 因此这里把「下标 → 字段名」做成可下发的 schema（`Resources/telemetry_schema.json`），
/// 新增车型只需更新 JSON，不必改代码。
public struct TelemetrySchema: Codable, Equatable, Sendable {

    /// 车型标识，例如 `zt703-f`。
    public let model: String
    /// 字段名 → 数组下标。
    public let fields: [String: Int]
    /// 字段单位，例如 `battery: "%"`。
    public let units: [String: String]

    public init(model: String, fields: [String: Int], units: [String: String] = [:]) {
        self.model = model
        self.fields = fields
        self.units = units
    }

    public static let empty = TelemetrySchema(model: "unknown", fields: [:], units: [:])

    public static func load(from url: URL) throws -> TelemetrySchema {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(TelemetrySchema.self, from: data)
    }

    /// 按 schema 把原始字段解析成「字段名 → 数值」。
    public func decode(_ raw: [String]) -> [String: Double] {
        var result: [String: Double] = [:]
        for (name, index) in fields where index < raw.count {
            let token = raw[index].trimmingCharacters(in: .whitespaces)
            if let value = Double(token) {
                result[name] = value
            }
        }
        return result
    }
}

/// 一帧车况数据。
public struct TelemetrySnapshot: Equatable, Sendable {
    public let timestamp: Date
    public let rawFields: [String]
    public let decoded: [String: Double]
    public let schema: TelemetrySchema

    public init(timestamp: Date = Date(), rawFields: [String], schema: TelemetrySchema) {
        self.timestamp = timestamp
        self.rawFields = rawFields
        self.schema = schema
        self.decoded = schema.decode(rawFields)
    }

    public func value(_ key: String) -> Double? { decoded[key] }

    /// 常用字段的便捷访问；schema 未配置时返回 nil，界面应显示「待校准」。
    public var batteryPercent: Double? { decoded["battery"] }
    public var rangeKm: Double? { decoded["range"] }
    public var speedKmh: Double? { decoded["speed"] }
    public var odometerKm: Double? { decoded["odometer"] }
    public var isLocked: Bool? { decoded["locked"].map { $0 >= 1 } }
}
