import Foundation

/// 一把已配对的实体钥匙。
public struct VehicleKey: Identifiable, Equatable, Sendable, Codable {
    public let id: String
    public let keyID: String
    public let isActive: Bool
    public let memo: String?
    public let createdAt: Date?

    public init(id: String, keyID: String, isActive: Bool, memo: String?, createdAt: Date?) {
        self.id = id
        self.keyID = keyID
        self.isActive = isActive
        self.memo = memo
        self.createdAt = createdAt
    }
}

/// 车辆档案（对应原 App 的 `CarNewModel`）。
public struct Vehicle: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var pkeCode: String
    public var mcuid: String?
    public var modelCode: String?
    public var modelName: String
    public var nickname: String
    public var plateNumber: String?
    public var vin: String?
    public var imageURL: URL?
    public var isCurrent: Bool
    public var firmwareVersion: String?
    public var serviceValidUntil: Date?
    /// 车型图片（原 App 用 `indexImg` / `smallImg` / `nameImg` 拼 URL）
    public var imageName: String?
    public var topViewImageName: String?
    /// 数字钥匙数量（云端 `newKeysCount`）
    public var keysCount: Int?
    /// 车主用户编号（4G 指令里的 `userCode`）
    public var userCode: String?
    /// 已配对钥匙（云端 `gxPKEFactoryEntryUKeyList`）
    public var keys: [VehicleKey]?
    /// 额定胎压（云端 `ratedFrontPressure` / `ratedRearPressure`，单位与胎压字段一致）
    public var ratedFrontPressure: Double?
    public var ratedRearPressure: Double?

    public init(
        id: String,
        pkeCode: String,
        mcuid: String? = nil,
        modelCode: String? = nil,
        modelName: String,
        nickname: String,
        plateNumber: String? = nil,
        vin: String? = nil,
        imageURL: URL? = nil,
        isCurrent: Bool = false,
        firmwareVersion: String? = nil,
        serviceValidUntil: Date? = nil,
        imageName: String? = nil,
        topViewImageName: String? = nil,
        keysCount: Int? = nil,
        userCode: String? = nil,
        keys: [VehicleKey] = [],
        ratedFrontPressure: Double? = nil,
        ratedRearPressure: Double? = nil
    ) {
        self.id = id
        self.pkeCode = pkeCode
        self.mcuid = mcuid
        self.modelCode = modelCode
        self.modelName = modelName
        self.nickname = nickname
        self.plateNumber = plateNumber
        self.vin = vin
        self.imageURL = imageURL
        self.isCurrent = isCurrent
        self.firmwareVersion = firmwareVersion
        self.serviceValidUntil = serviceValidUntil
        self.imageName = imageName
        self.topViewImageName = topViewImageName
        self.keysCount = keysCount
        self.userCode = userCode
        self.keys = keys
        self.ratedFrontPressure = ratedFrontPressure
        self.ratedRearPressure = ratedRearPressure
    }

    public var displayName: String {
        nickname.isEmpty ? modelName : nickname
    }

    public static func from(_ json: JSONObject) -> Vehicle? {
        guard let pkeCode = json.string("pkeCode", "PKECode", "pkecode", "PkeCode") else { return nil }
        let id = json.string("carID", "carId", "id") ?? pkeCode
        let keyList = json.array("gxPKEFactoryEntryUKeyList")
        let keys = keyList.compactMap { item -> VehicleKey? in
            guard let keyID = item.string("keyID"), !keyID.isEmpty else { return nil }
            return VehicleKey(
                id: item.string("id") ?? keyID,
                keyID: keyID,
                isActive: item.bool("isTrue") ?? true,
                memo: item.string("cMemo", "memo"),
                createdAt: item.string("createTime").flatMap(ISO8601.date(from:))
            )
        }
        let activeKeys = keys.filter(\.isActive).count
        let declaredKeys = json.int("newKeysCount") ?? 0
        return Vehicle(
            id: id,
            pkeCode: pkeCode,
            mcuid: json.string("mcuid", "mcUid", "MCUID"),
            modelCode: json.string("itemCode", "itemcode", "modelCode"),
            modelName: json.string("itemName", "modelName", "carName") ?? "升仕摩托",
            nickname: json.string("remarkName", "nickName", "carName") ?? "",
            plateNumber: json.string("liencePlate", "plateNumber", "plate"),
            vin: json.string("vin", "VIN", "cheJia"),
            imageURL: json.string("indexImg", "smallImg", "carImage").flatMap(URL.init(string:)),
            isCurrent: json.bool("isCurrentPke", "isCurrent", "current") ?? false,
            firmwareVersion: json.string("versionCode", "firmwareVersion"),
            serviceValidUntil: json.string("serviceValidTime", "validTime").flatMap(ISO8601.date(from:)),
            imageName: json.string("indexImg", "smallImg"),
            topViewImageName: json.string("indexTopViewImg"),
            keysCount: activeKeys > 0 ? activeKeys : declaredKeys,
            userCode: json.string("userCode", "userID", "userid"),
            keys: keys,
            ratedFrontPressure: json.double("ratedFrontPressure"),
            ratedRearPressure: json.double("ratedRearPressure")
        )
    }
}

/// 车辆实时状态（来自 `getHomeData` 的 `myCarData`）。
public struct VehicleTelemetry: Equatable, Sendable {
    public var fuelPercent: Double?
    public var rangeKm: Double?
    /// 电压（V），服务端单位是 0.1V
    public var voltage: Double?
    public var waterTemp: Double?
    public var pressureFront: Double?
    public var pressureRear: Double?
    public var tripMileage: Double?
    public var odometer: Double?
    public var averageSpeed: Double?
    /// 平均油耗 L/100km
    public var averageFuel: Double?
    public var maintenanceMileage: Double?
    public var isLocked: Bool?
    /// 车辆网络在线（`getHomeData.istate`）：1 = 在线，0 = 离线。
    public var isOnline: Bool?
    public var isPowerOn: Bool?
    public var satelliteCount: Int?
    public var gsmSignal: Int?
    public var faultCode: String?
    public var maxSpeed: Double?
    public var rideTimes: Int?
    public var updateTime: Date?

    public init() {}

    /// 云端 `lock` 的语义是 **0 = 关锁（已上锁），1 = 开锁（已解锁）**。
    /// 官方 `observeValueForKeyPath` 里 `*AM,1,1#` 上锁成功会 `setLock:0`。
    ///
    /// 注意：`JSONSerialization` 的数字是 `NSNumber`，`NSNumber(0) is Bool` 在 Swift 里会
    /// 走桥接判断，不能用来区分布尔和数字；否则 `lock=0` 会被当成 `false` 显示“已解锁”。
    public static func lockState(from json: JSONObject) -> Bool? {
        guard let raw = json["lock"], !(raw is NSNull) else { return nil }
        if let number = raw as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return number.boolValue
            }
            return number.intValue == 0
        }
        if let value = raw as? String, let intValue = Int(value) {
            return intValue == 0
        }
        if let string = raw as? String {
            return ["true", "yes", "y"].contains(string.lowercased())
        }
        return nil
    }

    public static func from(_ json: JSONObject) -> VehicleTelemetry {
        var t = VehicleTelemetry()
        t.fuelPercent = json.double("oil", "fuel", "oilPercent")
        t.rangeKm = json.double("range", "endurance")
        t.voltage = json.double("voltage").map { $0 / 10 }
        t.waterTemp = json.double("waterTemp")
        t.pressureFront = json.double("pressureFront")
        t.pressureRear = json.double("pressureRear")
        t.tripMileage = json.double("tripMileage")
        t.odometer = json.double("oDOMileages", "odomileages", "mileage")
        t.averageSpeed = json.double("speedAverage")
        t.averageFuel = json.double("oilAuse")
        t.maintenanceMileage = json.double("maintenanceMileage")
        t.isLocked = Self.lockState(from: json)
        t.isOnline = json.bool("istate", "iState")
        t.isPowerOn = t.isOnline
        t.satelliteCount = json.int("satelliteNum")
        t.gsmSignal = json.int("gSMRSSI", "gsmrssi")
        t.faultCode = json.string("faultCode")
        t.maxSpeed = json.double("tripMaxSpeed")
        t.rideTimes = json.int("rideTimes")
        t.updateTime = json.string("changeTime", "updateTime").flatMap(ISO8601.date(from:))
        return t
    }
}

/// 首页聚合数据。
public struct HomeSnapshot: Equatable, Sendable {
    public var vehicle: Vehicle?
    public var telemetry: VehicleTelemetry
    public var location: Coordinate?
    public var isAuthUser: Bool
    public var needsReauth: Bool
    public var unreadMessages: Int

    public init(
        vehicle: Vehicle? = nil,
        telemetry: VehicleTelemetry = VehicleTelemetry(),
        location: Coordinate? = nil,
        isAuthUser: Bool = false,
        needsReauth: Bool = false,
        unreadMessages: Int = 0
    ) {
        self.vehicle = vehicle
        self.telemetry = telemetry
        self.location = location
        self.isAuthUser = isAuthUser
        self.needsReauth = needsReauth
        self.unreadMessages = unreadMessages
    }

    public static let empty = HomeSnapshot()

    public static func from(_ json: JSONObject) -> HomeSnapshot {
        let carJSON = json.object("myCarData", "carMessage", "carInfo") ?? json
        var telemetry = VehicleTelemetry.from(carJSON)
        // `istate` 在 `data` 顶层，不在 `myCarData` 里；缺失时补读，否则首页会显示「网络未知」。
        if telemetry.isOnline == nil {
            telemetry.isOnline = json.bool("istate", "iState")
            telemetry.isPowerOn = telemetry.isOnline
        }

        let location: Coordinate? = {
            if let loc = json.object("carLocation"),
               let lat = loc.double("latitude"), let lon = loc.double("longitude") {
                return Coordinate(latitude: lat, longitude: lon)
            }
            if let lat = carJSON.double("latitude"), let lon = carJSON.double("longitude") {
                return Coordinate(latitude: lat, longitude: lon)
            }
            return nil
        }()

        return HomeSnapshot(
            vehicle: Vehicle.from(carJSON),
            telemetry: telemetry,
            location: location,
            isAuthUser: json.bool("isAuthUser") ?? true,
            needsReauth: json.bool("isChangeAuth") ?? false,
            unreadMessages: json.int("unReadAlarmRecord", "unReadNotification") ?? 0
        )
    }
}

/// 功能开关（来自 `getMenu`）。
public struct VehicleMenuFlags: Equatable, Sendable {
    public var historyPath = false
    public var motoDiagnosis = false
    public var disableMotor = false
    public var qualityFeedback = false
    public var locationTrack = false
    public var video = false
    public var screenCasting = false
    public var ota = false
    public var tachograph = false
    public var postInstalledRecorder = false
    public var preInstalledRecorder = false
    public var otaGuideBook: URL?
    public var otaVideo: URL?
    /// 仪表升级注意事项（云端 `instrumentInformation`）。
    public var instrumentInformation: String?

    public init() {}

    public static func from(_ json: JSONObject) -> VehicleMenuFlags {
        var f = VehicleMenuFlags()
        f.historyPath = json.bool("historyPath") ?? false
        f.motoDiagnosis = json.bool("motoDiagnosis") ?? false
        f.disableMotor = json.bool("disableMotor") ?? false
        f.qualityFeedback = json.bool("qualityFeedback") ?? false
        f.locationTrack = json.bool("locationTrack") ?? false
        f.video = json.bool("video") ?? false
        f.screenCasting = json.bool("screenCasting") ?? false
        f.ota = json.bool("ota") ?? false
        f.tachograph = json.bool("tachograph") ?? false
        f.postInstalledRecorder = json.bool("postInstalledRecorder") ?? false
        f.preInstalledRecorder = json.bool("preInstalledRecorder") ?? false
        f.otaGuideBook = json.string("otaGuideBook").flatMap(URL.init(string:))
        f.otaVideo = json.string("otaVideo").flatMap(URL.init(string:))
        f.instrumentInformation = json.string("instrumentInformation")
        return f
    }
}

public struct Coordinate: Codable, Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// 轨迹点。
public struct TrackPoint: Codable, Equatable, Sendable {
    public let timestamp: Date
    public let coordinate: Coordinate
    public let speedKmh: Double?
    /// 车辆总里程（云端 `oDOMileages`），用于精确计算骑行里程。
    public let odometerKm: Double?
    /// 轨迹点的航向角（度）；有它时可用航向变化率估算压弯倾角。
    public let courseDegrees: Double?

    public init(
        timestamp: Date,
        coordinate: Coordinate,
        speedKmh: Double? = nil,
        odometerKm: Double? = nil,
        courseDegrees: Double? = nil
    ) {
        self.timestamp = timestamp
        self.coordinate = coordinate
        self.speedKmh = speedKmh
        self.odometerKm = odometerKm
        self.courseDegrees = courseDegrees
    }
}

public struct RideTrack: Identifiable, Equatable, Sendable {
    public let id: String
    public let startTime: Date
    public let endTime: Date
    public let distanceKm: Double
    public let points: [TrackPoint]

    public init(id: String, startTime: Date, endTime: Date, distanceKm: Double, points: [TrackPoint]) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.distanceKm = distanceKm
        self.points = points
    }
}

public enum ISO8601 {
    private static let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let fallback: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let dotted: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    public static func date(from string: String) -> Date? {
        formatter.date(from: string)
            ?? fallback.date(from: string)
            ?? dotted.date(from: string)
    }
}
