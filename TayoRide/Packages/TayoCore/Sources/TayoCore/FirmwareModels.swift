import Foundation

/// 固件分组（对应云端 `firmWareType`）。
///
/// 官方 `getFirmWareList/redis/{pkeCode}` 返回的是分组数组：
/// `[{firmWareType:"电子固件", isShow:true, currentVersionCode:"…", firmwareVersionList:[…]}]`
public struct FirmwareGroup: Identifiable, Equatable, Sendable {
    public let typeName: String
    public let isShow: Bool
    public let currentVersion: String?
    public let versions: [FirmwareItem]

    public var id: String { typeName }

    public init(typeName: String, isShow: Bool, currentVersion: String?, versions: [FirmwareItem]) {
        self.typeName = typeName
        self.isShow = isShow
        self.currentVersion = currentVersion
        self.versions = versions
    }

    public var hasVersions: Bool { !versions.isEmpty }

    /// 展示名。云端用「电子固件」指 PKE 盒子，用户更容易理解成 PKE。
    public var displayName: String {
        switch typeName {
        case "电子固件": return "PKE 盒子固件"
        case "LCM固件": return "仪表固件"
        case "TCS固件": return "TCS 固件"
        case "SPBOX固件": return "SPBOX 固件"
        case "MSE固件": return "MSE 固件"
        case "LTE固件": return "LTE 固件"
        case "雷达固件": return "雷达固件"
        case "RGB固件": return "RGB 氛围灯固件"
        case "尾灯固件": return "尾灯固件"
        case "龙头锁固件": return "龙头锁固件"
        default: return typeName
        }
    }
}

/// 固件类型（保留给本地刷写流程使用）。
public enum FirmwareType: String, Codable, CaseIterable, Sendable {
    case dashboard
    case ecu
    case pke
    case other

    public var displayName: String {
        switch self {
        case .dashboard: return "仪表"
        case .ecu: return "ECU"
        case .pke: return "PKE"
        case .other: return "其他"
        }
    }

    public static func from(rawType: String?) -> FirmwareType {
        guard let raw = rawType?.lowercased() else { return .other }
        if raw.contains("仪表") || raw.contains("meter") || raw.contains("dash") || raw.contains("instrument") || raw == "1" {
            return .dashboard
        }
        if raw.contains("ecu") || raw.contains("tcs") || raw == "2" {
            return .ecu
        }
        if raw.contains("pke") || raw.contains("电子") || raw == "3" {
            return .pke
        }
        return .other
    }

    public static func from(firmware: Int) -> FirmwareType {
        switch firmware {
        case 1: return .dashboard
        case 2: return .ecu
        case 3: return .pke
        default: return .other
        }
    }
}

/// 一条固件记录。
public struct FirmwareItem: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let versionName: String
    public let versionCode: Int?
    public let type: FirmwareType
    /// 云端分组名，例如「电子固件」「TCS固件」
    public let typeName: String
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
        typeName: String = "",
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
        self.typeName = typeName.isEmpty ? type.displayName : typeName
        self.modelCode = modelCode
        self.downloadURL = downloadURL
        self.crc32 = crc32
        self.fileSize = fileSize
        self.releaseNotes = releaseNotes
        self.createdAt = createdAt
    }

    public var displayVersion: String {
        versionCode.map { "\(versionName) (\($0))" } ?? versionName
    }
}

/// 历史固件按分组筛选。
public enum FirmwareCatalog {

    /// 当前车型全部可下载固件（按分组顺序）。
    public static func flatten(_ groups: [FirmwareGroup]) -> [FirmwareItem] {
        groups.flatMap(\.versions)
    }

    /// 只保留有版本的分组。
    public static func nonEmpty(_ groups: [FirmwareGroup]) -> [FirmwareGroup] {
        groups.filter(\.hasVersions)
    }

    /// 仪表相关固件（分组名包含「仪表 / LCM / 屏」），只保留有可下载版本的。
    public static func dashboardGroups(_ groups: [FirmwareGroup]) -> [FirmwareGroup] {
        instrumentGroups(groups).filter(\.hasVersions)
    }

    /// 仪表相关固件（分组名包含「仪表 / LCM / 屏」）。
    /// 与 `dashboardGroups` 的区别：这里保留**没有可下载版本但带当前版本号**的分组，
    /// 用来合成「初始版本 / 出厂版本」。
    public static func instrumentGroups(_ groups: [FirmwareGroup]) -> [FirmwareGroup] {
        groups.filter { group in
            let name = group.typeName
            return name.contains("仪表") || name.contains("LCM") || name.contains("屏")
        }
    }

    /// 当前车型的仪表分组通常带 `currentVersionCode`（例如「默认出厂版本」），
    /// 但 `firmwareVersionList` 为空——这是车辆出厂自带的初始固件，云端不提供下载包。
    /// 这里把它合成为一条只读记录，保证「历史仪表固件」能看到初始版本。
    public static func withFactoryInstrumentVersion(_ groups: [FirmwareGroup]) -> [FirmwareGroup] {
        groups.map { group in
            let name = group.typeName
            let isInstrument = name.contains("仪表") || name.contains("LCM") || name.contains("屏")
            guard isInstrument,
                  group.versions.isEmpty,
                  let current = group.currentVersion?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !current.isEmpty else {
                return group
            }
            let item = FirmwareItem(
                id: "factory-\(group.typeName)-\(current)",
                name: "仪表初始版本",
                versionName: current,
                type: .dashboard,
                typeName: group.typeName,
                modelCode: nil,
                downloadURL: nil,
                crc32: nil,
                fileSize: nil,
                releaseNotes: "初始版本：车辆出厂自带的仪表固件，云端未提供下载包，无需刷写。",
                createdAt: nil
            )
            return FirmwareGroup(
                typeName: group.typeName,
                isShow: group.isShow,
                currentVersion: group.currentVersion,
                versions: [item]
            )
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
