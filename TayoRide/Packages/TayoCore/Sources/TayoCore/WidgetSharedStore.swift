import Foundation

/// 主 App 与 WidgetKit 扩展共享的车况快照。
///
/// Widget 扩展是独立进程，不能直接访问 `AppEnvironment`；主 App 在拉取首页数据
/// 后把关键字段写进 App Group，Widget 按时间线读取。
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public var vehicleName: String
    public var isLocked: Bool?
    public var rangeKm: Double?
    public var fuelPercent: Double?
    public var voltage: Double?
    public var odometer: Double?
    public var updatedAt: Date

    public init(
        vehicleName: String,
        isLocked: Bool? = nil,
        rangeKm: Double? = nil,
        fuelPercent: Double? = nil,
        voltage: Double? = nil,
        odometer: Double? = nil,
        updatedAt: Date = Date()
    ) {
        self.vehicleName = vehicleName
        self.isLocked = isLocked
        self.rangeKm = rangeKm
        self.fuelPercent = fuelPercent
        self.voltage = voltage
        self.odometer = odometer
        self.updatedAt = updatedAt
    }

    public static let placeholder = WidgetSnapshot(
        vehicleName: "我的摩托车",
        isLocked: nil,
        rangeKm: nil,
        fuelPercent: nil,
        voltage: nil,
        odometer: nil
    )
}

public enum WidgetSharedStore {
    public static let appGroup = "group.com.world28.zontesapp"
    private static let fileName = "widget-snapshot.json"

    public static func save(_ snapshot: WidgetSnapshot) {
        guard let url = fileURL else { return }
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: url, options: .atomic)
    }

    public static func load() -> WidgetSnapshot? {
        guard let url = fileURL,
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    private static var fileURL: URL? {
        let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroup
        ) ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        return container?.appendingPathComponent(fileName)
    }
}
