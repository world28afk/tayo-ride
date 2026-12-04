import Foundation
import Combine
import TayoCore

/// 业务层 API 封装：把云端 JSON 映射成领域模型。
@MainActor
public final class APIService: ObservableObject {

    public enum ServiceError: LocalizedError {
        case missingVehicle
        case emptyResponse

        public var errorDescription: String? {
            switch self {
            case .missingVehicle: return "请先选择车辆"
            case .emptyResponse: return "没有获取到数据"
            }
        }
    }

    private let client: APIClient
    private let session: SessionStore

    public init(client: APIClient = APIClient(), session: SessionStore) {
        self.client = client
        self.session = session
    }

    public var isLoggedIn: Bool { client.token != nil }

    // MARK: - 登录

    public func login(account: String, password: String) async throws -> LoginSession {
        let result = try await client.login(account: account, password: password)
        session.save(result)
        return result
    }

    public func restoreToken(_ token: String) {
        client.token = token
    }

    public func signOut() {
        client.token = nil
        session.signOut()
    }

    // MARK: - 车辆

    @discardableResult
    public func loadVehicles() async throws -> [Vehicle] {
        let json = try await client.get(path: APIEndpoint.myMotorList, query: ["source": "myList"])
        let items = json.list("data", "list", "motorList", "rows")
        let vehicles = items.compactMap(Vehicle.from)
        session.update(vehicles: vehicles)
        return vehicles
    }

    public func loadHomeSnapshot() async throws -> HomeSnapshot {
        guard let vehicle = session.currentVehicle else { throw ServiceError.missingVehicle }
        let json = try await client.get(path: APIEndpoint.homeData, query: ["pkeCode": vehicle.pkeCode])
        return HomeSnapshot.from(json)
    }

    public func loadUserCenter() async throws -> JSONObject {
        try await client.get(path: APIEndpoint.userCenterData)
    }

    // MARK: - 固件

    /// 当前车型可升级固件列表（对应原 App 的「固件升级」页）。
    public func loadFirmwareList(pkeCode: String) async throws -> [FirmwareItem] {
        let json = try await client.get(path: APIEndpoint.firmwareList, query: ["pkeCode": pkeCode])
        return Self.mapFirmware(json)
    }

    /// 当前车型全部历史固件（需求 4 / 5 的数据源）。
    public func loadFirmwareHistory(pkeCode: String) async throws -> [FirmwareItem] {
        let json = try await client.get(path: APIEndpoint.firmwareHistory, query: ["pkeCode": pkeCode])
        return Self.mapFirmware(json)
    }

    /// 仪表固件目录（按 itemCode 查询）。
    public func loadInstrumentFirmware(itemCode: String, firmware: String = "1") async throws -> [FirmwareItem] {
        let json = try await client.get(
            path: APIEndpoint.instrumentList,
            query: ["itemCode": itemCode, "firmware": firmware]
        )
        return Self.mapFirmware(json)
    }

    public func loadFirmwareDetail(id: String) async throws -> FirmwareItem? {
        let json = try await client.get(path: APIEndpoint.firmwareByID, query: ["firmwareID": id])
        return Self.mapFirmware(json).first
    }

    /// 文件下载基址（部分版本返回 CDN 域名）。
    public func loadFileBaseURL() async throws -> URL? {
        let json = try await client.get(path: APIEndpoint.fileBaseURL)
        return json.string("baseUrl", "url", "fileBaseUrl", "path").flatMap(URL.init(string:))
    }

    // MARK: - 轨迹

    /// 历史轨迹。原 App 走 `selectByCarCodeHbase`，返回压缩后的点位串。
    public func loadTracks(pkeCode: String, days: Int = 7) async throws -> [RideTrack] {
        let end = Date()
        let start = Calendar.current.date(byAdding: .day, value: -days, to: end) ?? end
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        let json = try await client.get(
            path: APIEndpoint.selectLocation,
            query: ["carCode": pkeCode, "startTime": formatter.string(from: start), "endTime": formatter.string(from: end)]
        )
        let items = json.list("data", "list", "rows", "trackList")
        return items.compactMap(Self.mapTrack)
    }

    static func mapTrack(_ json: JSONObject) -> RideTrack? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        let start = json.string("startTime", "start", "beginTime").flatMap { ISO8601.date(from: $0) }
            ?? json.string("startTime", "start").flatMap { formatter.date(from: $0) }
            ?? Date()
        let end = json.string("endTime", "end").flatMap { ISO8601.date(from: $0) }
            ?? json.string("endTime", "end").flatMap { formatter.date(from: $0) }
            ?? start

        var points: [TrackPoint] = []
        if let raw = json.string("points", "track", "path") {
            for pair in raw.split(separator: ";") {
                let parts = pair.split(separator: ",")
                guard parts.count >= 2,
                      let lat = Double(parts[0]),
                      let lon = Double(parts[1]) else { continue }
                points.append(TrackPoint(timestamp: start, coordinate: Coordinate(latitude: lat, longitude: lon)))
            }
        }

        let distance = json.double("distance", "mileage", "totalDistance") ?? 0
        guard !points.isEmpty || distance > 0 else { return nil }
        return RideTrack(
            id: json.string("id", "trackId", "carCode") ?? UUID().uuidString,
            startTime: start,
            endTime: end,
            distanceKm: distance,
            points: points
        )
    }

    // MARK: - 映射

    static func mapFirmware(_ json: JSONObject) -> [FirmwareItem] {
        let items = json.list("data", "list", "firmwareList", "rows")
        return items.compactMap { item in
            let id = item.string("firmwareID", "id", "firmwareId")
            guard let id else { return nil }
            let urlString = item.string("firmware", "firmwarePath", "url", "downloadUrl")
            return FirmwareItem(
                id: id,
                name: item.string("name", "versionName", "firmwareName") ?? "固件",
                versionName: item.string("versionName", "version", "name") ?? "-",
                versionCode: item.int("versionCode", "version"),
                type: FirmwareType.from(rawType: item.string("iType", "type", "firmwareType")),
                modelCode: item.string("itemCode", "modelCode", "carModel"),
                downloadURL: urlString.flatMap(URL.init(string:)),
                crc32: item.string("crc32", "crcCode", "checksum"),
                fileSize: item.double("fileSize", "size").map { Int64($0) },
                releaseNotes: item.string("versionDescr", "descr", "remark", "description"),
                createdAt: item.string("createTime", "createdAt", "updateTime").flatMap(ISO8601.date(from:))
            )
        }
    }
}
