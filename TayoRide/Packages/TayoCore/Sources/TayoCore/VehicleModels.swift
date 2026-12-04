import Foundation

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
        serviceValidUntil: Date? = nil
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
    }

    public var displayName: String {
        nickname.isEmpty ? modelName : nickname
    }

    public static func from(_ json: JSONObject) -> Vehicle? {
        guard let pkeCode = json.string("pkeCode", "PKECode", "pkecode", "PkeCode") else { return nil }
        let id = json.string("carID", "carId", "id") ?? pkeCode
        return Vehicle(
            id: id,
            pkeCode: pkeCode,
            mcuid: json.string("mcuid", "mcUid", "MCUID"),
            modelCode: json.string("itemCode", "itemcode", "modelCode"),
            modelName: json.string("itemName", "modelName", "carName") ?? "升仕摩托",
            nickname: json.string("remarkName", "nickName", "carName") ?? "",
            plateNumber: json.string("liencePlate", "plateNumber", "plate"),
            vin: json.string("vin", "VIN"),
            imageURL: json.string("indexImg", "smallImg", "carImage").flatMap(URL.init(string:)),
            isCurrent: json.bool("isCurrentPke", "isCurrent", "current") ?? false,
            firmwareVersion: json.string("versionCode", "firmwareVersion"),
            serviceValidUntil: json.string("serviceValidTime", "validTime").flatMap(ISO8601.date(from:))
        )
    }
}

/// 首页聚合数据。
public struct HomeSnapshot: Equatable, Sendable {
    public var vehicle: Vehicle?
    public var batteryPercent: Double?
    public var rangeKm: Double?
    public var odometerKm: Double?
    public var isLocked: Bool?
    public var lastLocation: Coordinate?
    public var lastUpdate: Date?
    public var unreadMessages: Int

    public init(
        vehicle: Vehicle? = nil,
        batteryPercent: Double? = nil,
        rangeKm: Double? = nil,
        odometerKm: Double? = nil,
        isLocked: Bool? = nil,
        lastLocation: Coordinate? = nil,
        lastUpdate: Date? = nil,
        unreadMessages: Int = 0
    ) {
        self.vehicle = vehicle
        self.batteryPercent = batteryPercent
        self.rangeKm = rangeKm
        self.odometerKm = odometerKm
        self.isLocked = isLocked
        self.lastLocation = lastLocation
        self.lastUpdate = lastUpdate
        self.unreadMessages = unreadMessages
    }

    public static let empty = HomeSnapshot()

    public static func from(_ json: JSONObject) -> HomeSnapshot {
        let carJSON = json.object("carMessage", "carInfo", "motor") ?? json
        let vehicle = Vehicle.from(carJSON)
        let location: Coordinate? = {
            guard let lat = json.double("latitude", "lat"), let lon = json.double("longitude", "lng") else {
                return nil
            }
            return Coordinate(latitude: lat, longitude: lon)
        }()
        return HomeSnapshot(
            vehicle: vehicle,
            batteryPercent: json.double("battery", "electric", "batteryPercent", "soc"),
            rangeKm: json.double("endurance", "range", "remainRange"),
            odometerKm: json.double("mileage", "odometer", "totalMileage"),
            isLocked: json.bool("lockState", "isLock", "locked"),
            lastLocation: location,
            lastUpdate: json.string("updateTime", "gpsTime", "lastTime").flatMap(ISO8601.date(from:)) ?? Date(),
            unreadMessages: json.int("unReadAlarmRecord", "unReadNotification") ?? 0
        )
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

    public init(timestamp: Date, coordinate: Coordinate, speedKmh: Double? = nil) {
        self.timestamp = timestamp
        self.coordinate = coordinate
        self.speedKmh = speedKmh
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
