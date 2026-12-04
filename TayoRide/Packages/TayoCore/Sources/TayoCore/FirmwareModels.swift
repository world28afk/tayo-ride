import Foundation

/// 固件类型。
public enum FirmwareType: String, Codable, CaseIterable, Sendable {
    /// 仪表（TFT 屏）
    case dashboard
    /// ECU
    case ecu
    /// PKE（无钥匙进入）
    case pke
    /// 其他/未知
    case other

    public var displayName: String {
        switch self {
        case .dashboard: return "仪表"
        case .ecu: return "ECU"
        case .pke: return "PKE"
        case .other: return "其他"
        }
    }

    /// 原 App 用 `iType` 区分固件种类；这里保留原始值的解析入口。
    public static func from(rawType: String?) -> FirmwareType {
        guard let raw = rawType?.lowercased() else { return .other }
        if raw.contains("meter") || raw.contains("dash") || raw.contains("instrument") || raw == "1" {
            return .dashboard
        }
        if raw.contains("ecu") || raw == "2" {
            return .ecu
        }
        if raw.contains("pke") || raw == "3" {
            return .pke
        }
        return .other
    }

    /// `getInstrumentList` 的 `firmware` 参数。
    public static func from(firmware: Int) -> FirmwareType {
        switch firmware {
        case 1: return .dashboard
        case 2: return .ecu
        case 3: return .pke
        default: return .other
        }
    }
}

/// 一条固件记录（在线目录 / 历史版本通用）。
public struct FirmwareItem: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let versionName: String
    public let versionCode: Int?
    public let type: FirmwareType
    public let modelCode: String?
    public let downloadURL: URL?
    public let crc32: String?
    public let fileSize: Int64?
    public let releaseNotes: String?
    public let createdAt: Date?

    public init(
        id: String,
        name: String,
        versionName: String,
        versionCode: Int? = nil,
        type: FirmwareType,
        modelCode: String? = nil,
        downloadURL: URL? = nil,
        crc32: String? = nil,
        fileSize: Int64? = nil,
        releaseNotes: String? = nil,
        createdAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.versionName = versionName
        self.versionCode = versionCode
        self.type = type
        self.modelCode = modelCode
        self.downloadURL = downloadURL
        self.crc32 = crc32
        self.fileSize = fileSize
        self.releaseNotes = releaseNotes
        self.createdAt = createdAt
    }

    public var isDashboard: Bool { type == .dashboard }

    public var displayVersion: String {
        versionCode.map { "\(versionName) (\($0))" } ?? versionName
    }
}

/// 固件目录的筛选与分组。
public enum FirmwareCatalog {

    /// 需求 4：当前车型的全部历史仪表固件。
    public static func dashboardHistory(_ items: [FirmwareItem], modelCode: String?) -> [FirmwareItem] {
        items
            .filter { $0.type == .dashboard }
            .filter { item in
                guard let modelCode, !modelCode.isEmpty else { return true }
                return item.modelCode == nil || item.modelCode == modelCode
            }
            .sorted { lhs, rhs in
                if lhs.createdAt != rhs.createdAt {
                    return (lhs.createdAt ?? .distantPast) > (rhs.createdAt ?? .distantPast)
                }
                return (lhs.versionCode ?? 0) > (rhs.versionCode ?? 0)
            }
    }

    /// 需求 5：当前车型的全部历史固件（ECU / PKE / 仪表等）。
    public static func allHistory(_ items: [FirmwareItem], modelCode: String?) -> [FirmwareItem] {
        items
            .filter { item in
                guard let modelCode, !modelCode.isEmpty else { return true }
                return item.modelCode == nil || item.modelCode == modelCode
            }
            .sorted { lhs, rhs in
                if lhs.type != rhs.type { return lhs.type.sortIndex < rhs.type.sortIndex }
                return (lhs.createdAt ?? .distantPast) > (rhs.createdAt ?? .distantPast)
            }
    }

    /// 当前车型可升级（最新）固件。
    public static func latest(_ items: [FirmwareItem], modelCode: String?) -> [FirmwareItem] {
        var result: [FirmwareType: FirmwareItem] = [:]
        for item in allHistory(items, modelCode: modelCode) {
            if let existing = result[item.type] {
                if (item.versionCode ?? 0) > (existing.versionCode ?? 0) {
                    result[item.type] = item
                }
            } else {
                result[item.type] = item
            }
        }
        return FirmwareType.allCases.compactMap { result[$0] }
    }

    /// 按类型分组，供历史页面分节展示。
    public static func grouped(_ items: [FirmwareItem]) -> [FirmwareGroup] {
        FirmwareType.allCases.compactMap { type in
            let group = items.filter { $0.type == type }
            return group.isEmpty ? nil : FirmwareGroup(type: type, items: group)
        }
    }
}

/// 历史固件分组。
public struct FirmwareGroup: Identifiable, Equatable, Sendable {
    public let type: FirmwareType
    public let items: [FirmwareItem]

    public var id: FirmwareType { type }

    public init(type: FirmwareType, items: [FirmwareItem]) {
        self.type = type
        self.items = items
    }
}

extension FirmwareType {
    var sortIndex: Int {
        switch self {
        case .dashboard: return 0
        case .ecu: return 1
        case .pke: return 2
        case .other: return 3
        }
    }
}

/// 本地固件包（下载后落盘）。
public struct LocalFirmware: Identifiable, Equatable, Sendable {
    public let item: FirmwareItem
    public let fileURL: URL
    public let byteCount: Int64
    public let checksum: String?

    public var id: String { item.id }

    public init(item: FirmwareItem, fileURL: URL, byteCount: Int64, checksum: String?) {
        self.item = item
        self.fileURL = fileURL
        self.byteCount = byteCount
        self.checksum = checksum
    }
}
