import Foundation
import Combine
import CoreLocation
import TayoCore

/// 业务层 API 封装：把云端 JSON 映射成领域模型。
///
/// 注意：官方 1.67 的业务接口全部是 **GET**（POST 会返回 `Request method 'POST' is not supported`），
/// 且只带 `X-Token`，不要加 `Authorization: Basic`。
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

    /// 文件基址（图片 / 固件），登录后拉一次。
    @Published public private(set) var filePaths: FilePaths?

    public struct FilePaths: Equatable, Sendable {
        public var basePath: String
        public var firmwarePath: String
        public var imagePath: String
        public var pdfPath: String

        public static let empty = FilePaths(basePath: "", firmwarePath: "", imagePath: "", pdfPath: "")

        public func imageURL(_ name: String?) -> URL? {
            guard let name, !name.isEmpty else { return nil }
            if name.hasPrefix("http") { return URL(string: name) }
            return URL(string: imagePath + name)
        }
    }

    public init(client: APIClient = APIClient(), session: SessionStore) {
        self.client = client
        self.session = session
    }

    public var isLoggedIn: Bool { client.token != nil }

    public var currentToken: String? { client.token }

    /// msbox mgw 登录（实验性）。
    public var mpaasLoginEnabled: Bool {
        get { client.configuration.useMPaaSLogin }
        set { client.configuration.useMPaaSLogin = newValue }
    }

    // MARK: - 登录

    public func login(account: String, password: String) async throws -> LoginSession {
        let previousToken = client.token
        let result = try await client.login(account: account, password: password)
        if !result.hasVehicleScope, previousToken != nil {
            client.token = previousToken
            throw APIError.server("账号密码登录成功，但该通道没有车辆权限；已保留现有会话。")
        }
        session.save(result)
        session.saveCredentials(account: account, password: password)
        return result
    }

    /// token 失效时用已保存的账号密码自动重登。
    public func autoLoginIfPossible() async throws -> LoginSession? {
        guard let credentials = session.credentials else { return nil }
        return try await login(account: credentials.account, password: credentials.password)
    }

    /// token 失效时用 refreshToken 静默续期（15 天有效期，失败再回退账号密码）。
    public func refreshSession() async throws -> LoginSession? {
        guard let refresh = session.session?.refreshToken, !refresh.isEmpty else { return nil }
        let result = try await client.refresh(refreshToken: refresh)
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
        let items = json.array("data", "list", "motorList", "rows")
        let vehicles = items.compactMap(Vehicle.from)
        session.update(vehicles: vehicles)
        return vehicles
    }

    public func loadHomeSnapshot(pkeCode: String? = nil) async throws -> HomeSnapshot {
        var query: [String: String] = [:]
        // ifino / H5 网关要求显式带 pkeCode；生产网关带上也无副作用。
        if let pkeCode, !pkeCode.isEmpty { query["pkeCode"] = pkeCode }
        let json = try await client.get(path: APIEndpoint.homeData, query: query)
        return HomeSnapshot.from(json.object("data") ?? json)
    }

    public func loadMenu() async throws -> VehicleMenuFlags {
        let json = try await client.get(path: APIEndpoint.menu)
        return VehicleMenuFlags.from(json.object("data") ?? json)
    }

    public func loadDataService() async throws -> VehicleTelemetry {
        let json = try await client.get(path: APIEndpoint.dataService)
        return VehicleTelemetry.from(json.object("data") ?? json)
    }

    public func loadUserCenter() async throws -> JSONObject {
        try await client.get(path: APIEndpoint.userCenterData)
    }

    public func loadFilePaths() async throws -> FilePaths {
        let json = try await client.get(path: APIEndpoint.fileBaseURL)
        let data = json.object("data") ?? json
        let paths = FilePaths(
            basePath: data.string("basePath") ?? "",
            firmwarePath: data.string("firmwarePath") ?? "",
            imagePath: data.string("imagePath") ?? "",
            pdfPath: data.string("pdfPath") ?? ""
        )
        filePaths = paths
        return paths
    }

    // MARK: - 授权

    public struct Authorization: Identifiable, Equatable, Sendable {
        public let id: String
        public let name: String
        public let mobile: String
        public let startTime: Date?
        public let endTime: Date?
        public let isOutgoing: Bool
    }

    public func loadAuthorizations() async throws -> [Authorization] {
        let json = try await client.get(path: APIEndpoint.authorizationList)
        let data = json.object("data") ?? json
        var result: [Authorization] = []
        for item in data.array("authorizationList") {
            guard let id = item.string("id") else { continue }
            result.append(Authorization(
                id: id,
                name: item.string("name", "mobile") ?? "授权用户",
                mobile: item.string("mobile") ?? "",
                startTime: item.string("startTime").flatMap(ISO8601.date(from:)),
                endTime: item.string("endTime").flatMap(ISO8601.date(from:)),
                isOutgoing: true
            ))
        }
        for item in data.array("authorizedList") {
            guard let id = item.string("id") else { continue }
            result.append(Authorization(
                id: id,
                name: item.string("name", "mobile") ?? "车主",
                mobile: item.string("mobile") ?? "",
                startTime: item.string("startTime").flatMap(ISO8601.date(from:)),
                endTime: item.string("endTime").flatMap(ISO8601.date(from:)),
                isOutgoing: false
            ))
        }
        return result
    }

    /// 新增授权：POST `application/raw` + JSON。
    public func addAuthorization(
        carId: String,
        phone: String,
        start: Date,
        end: Date,
        password: String
    ) async throws {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        let json = try await client.postRawJSON(
            path: APIEndpoint.addAuthorization,
            body: [
                "id": carId,
                "byUserCode": phone,
                "startTime": formatter.string(from: start),
                "endTime": formatter.string(from: end),
                "numberPwd": password
            ]
        )
        if let code = json.int("code"), code != 200, code != 0 {
            throw APIError.server(json.string("msg") ?? "授权失败")
        }
    }

    /// 取消授权：`POST /authorization/cancelAuthorization/{authId}`。
    /// 申请清除失效钥匙。
    public func applyClearKey(pkeCode: String, reason: String) async throws {
        let json = try await client.post(
            path: APIEndpoint.applyClearKey,
            form: ["pkeCode": pkeCode, "reason": reason]
        )
        if let code = json.int("code"), code != 200, code != 0 {
            throw APIError.server(json.string("msg") ?? "提交失败")
        }
    }

    public func cancelAuthorization(id: String) async throws {
        let json = try await client.post(
            path: APIEndpoint.cancelAuthorizationPath(authId: id)
        )
        if let code = json.int("code"), code != 200, code != 0 {
            throw APIError.server(json.string("msg") ?? "取消失败")
        }
    }

    // MARK: - 固件

    /// 当前车型可升级固件（分组）。
    public func loadFirmwareGroups(pkeCode: String) async throws -> [FirmwareGroup] {
        let json = try await client.get(
            path: APIEndpoint.firmwareListPath(pkeCode: pkeCode),
            query: ["pkeCode": pkeCode]
        )
        return try await mapGroups(json)
    }

    /// 当前车型历史固件（分组）。
    public func loadFirmwareHistoryGroups(pkeCode: String) async throws -> [FirmwareGroup] {
        let json = try await client.get(
            path: APIEndpoint.firmwareHistoryPath(pkeCode: pkeCode),
            query: ["pkeCode": pkeCode]
        )
        return try await mapGroups(json)
    }

    /// 仪表固件：需要扫仪表二维码得到 `machinetype`，再按机型查询。
    public func loadInstrumentFirmware(machineType: String, itemCode: String?) async throws -> [FirmwareItem] {
        var query = ["firmware": machineType]
        if let itemCode, !itemCode.isEmpty { query["itemCode"] = itemCode }
        let json = try await client.get(path: APIEndpoint.instrumentList, query: query)
        let data = json.object("data") ?? json
        let base = try await ensureFilePaths().firmwarePath
        return data.array("firmwareVersionList", "list").enumerated().compactMap { index, item in
            Self.mapFirmwareItem(item, fallbackID: "inst-\(index)", type: .dashboard, typeName: "仪表固件", base: base)
        }
    }

    private func mapGroups(_ json: JSONObject) async throws -> [FirmwareGroup] {
        let base = try await ensureFilePaths().firmwarePath
        let groups = json.array("data", "list")
        return groups.compactMap { group in
            let typeName = group.string("firmWareType", "typeName", "type") ?? "固件"
            let versions = group.array("firmwareVersionList").enumerated().compactMap { index, item in
                Self.mapFirmwareItem(
                    item,
                    fallbackID: "\(typeName)-\(index)",
                    type: FirmwareType.from(rawType: typeName),
                    typeName: typeName,
                    base: base
                )
            }
            guard !versions.isEmpty || group.bool("isShow") == true else { return nil }
            return FirmwareGroup(
                typeName: typeName,
                isShow: group.bool("isShow") ?? false,
                currentVersion: group.string("currentVersionCode", "currentVersion"),
                versions: versions
            )
        }
    }

    private func ensureFilePaths() async throws -> FilePaths {
        if let filePaths { return filePaths }
        return try await loadFilePaths()
    }

    static func mapFirmwareItem(
        _ item: JSONObject,
        fallbackID: String,
        type: FirmwareType,
        typeName: String,
        base: String
    ) -> FirmwareItem? {
        let fileName = item.string("firmware", "firmwarePath", "url", "downloadUrl")
        guard item.string("versionName", "version", "name") != nil || fileName != nil else { return nil }
        let url: URL? = {
            guard let fileName else { return nil }
            if fileName.hasPrefix("http") { return URL(string: fileName) }
            return URL(string: base + fileName)
        }()
        return FirmwareItem(
            id: item.string("id", "firmwareID", "versionCode") ?? fallbackID,
            name: item.string("versionName", "name") ?? fileName ?? "固件",
            versionName: item.string("versionName", "version", "name") ?? "-",
            versionCode: item.int("versionCode"),
            type: type,
            typeName: typeName,
            modelCode: item.string("itemCode", "modelCode"),
            downloadURL: url,
            crc32: item.string("crc32", "crcCode", "checksum"),
            fileSize: item.double("fileSize", "size").map { Int64($0) },
            releaseNotes: item.string("versionDescr", "descr", "remark", "description"),
            createdAt: item.string("createTime", "createdAt", "updateTime").flatMap(ISO8601.date(from:))
        )
    }

    // MARK: - 轨迹

    /// 历史轨迹。路径带 pkeCode，时间范围放在 query。
    public func loadTracks(pkeCode: String, days: Int = 1) async throws -> [RideTrack] {
        let end = Date()
        let start = Calendar.current.date(byAdding: .day, value: -days, to: end) ?? end
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        let json = try await client.get(
            path: APIEndpoint.trackPath(pkeCode: pkeCode),
            query: [
                "carCode": pkeCode,
                "startTime": formatter.string(from: start),
                "endTime": formatter.string(from: end)
            ]
        )
        // 轨迹点可能上万，解析与里程计算放到后台，避免阻塞主线程。
        return await Task.detached(priority: .userInitiated) {
            Self.buildTracks(json)
        }.value
    }

    nonisolated static func buildTracks(_ json: JSONObject) -> [RideTrack] {
        let points = json.array("data", "list", "rows").compactMap(Self.mapTrackPoint)
        guard !points.isEmpty else { return [] }

        let sorted = points.sorted { $0.timestamp < $1.timestamp }

        // 按「停车间隔 > 15 分钟」切分成多段骑行。
        // 之前把整个查询窗口合成一条，导致首页“最近骑行”永远停在窗口最早那天。
        let gap: TimeInterval = 15 * 60
        var groups: [[TrackPoint]] = []
        var current: [TrackPoint] = []
        for point in sorted {
            if let last = current.last, point.timestamp.timeIntervalSince(last.timestamp) > gap {
                groups.append(current)
                current = [point]
            } else {
                current.append(point)
            }
        }
        if !current.isEmpty { groups.append(current) }

        return groups.compactMap { group in
            guard let first = group.first, let last = group.last else { return nil }
            return RideTrack(
                id: "\(first.timestamp.timeIntervalSince1970)",
                startTime: first.timestamp,
                endTime: last.timestamp,
                distanceKm: rideDistance(group),
                points: group
            )
        }
    }

    /// 单段骑行里程。
    ///
    /// 轨迹点的 `oDOMileages` 与 `getHomeData` 的单位不同（实测为 0.1 km），
    /// 所以先算经纬度里程，再用它去校验「总里程差值 × 1 / 0.1 / 0.01」哪个量级对得上；
    /// 对得上就采用总里程差值（更准），否则退回经纬度累加。
    nonisolated static func rideDistance(_ points: [TrackPoint]) -> Double {
        guard points.count >= 2 else { return 0 }

        var haversineKm: Double = 0
        for i in 1..<points.count {
            let a = CLLocationCoordinate2D(latitude: points[i - 1].coordinate.latitude,
                                           longitude: points[i - 1].coordinate.longitude)
            let b = CLLocationCoordinate2D(latitude: points[i].coordinate.latitude,
                                           longitude: points[i].coordinate.longitude)
            haversineKm += Self.haversine(a, b)
        }

        if let startOdometer = points.first?.odometerKm,
           let endOdometer = points.last?.odometerKm,
           endOdometer > startOdometer {
            let raw = endOdometer - startOdometer
            let tolerance = max(0.3, haversineKm * 0.25)
            for scale in [1.0, 0.1, 0.01] {
                let candidate = raw * scale
                if abs(candidate - haversineKm) <= tolerance {
                    return candidate
                }
            }
        }
        return haversineKm
    }

    static func mapTrackPoint(_ json: JSONObject) -> TrackPoint? {
        guard let lat = json.double("latitude", "lat"),
              let lon = json.double("longitude", "lng", "lon") else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let time = json.string("time", "createTime", "gpsTime")
            .flatMap { ISO8601.date(from: $0) ?? formatter.date(from: $0) } ?? Date()
        return TrackPoint(
            timestamp: time,
            coordinate: Coordinate(latitude: lat, longitude: lon),
            speedKmh: json.double("speed"),
            odometerKm: json.double("oDOMileages", "odomileages", "oDOMileage")
        )
    }

    nonisolated static func haversine(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let r = 6371.0
        let dLat = (b.latitude - a.latitude) * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let lat1 = a.latitude * .pi / 180
        let lat2 = b.latitude * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }

    // MARK: - 消息 / 故障

    /// 官方通知。
    ///
    /// 云端接口：`GET /pkeapp/message/getNotificationList/{page}/{size}`。
    /// 注意路径参数——用 query 会返回 `No static resource`。
    public struct Notice: Identifiable, Equatable, Sendable {
        public let id: String
        public let title: String
        public let html: String
        /// 预先转好的纯文本，避免列表滚动时反复解析 HTML。
        public let content: String
        public let time: Date?
        public let isRead: Bool

        public var images: [Data] { HTMLText.inlineImages(html) }

        public init(
            id: String,
            title: String,
            html: String,
            time: Date?,
            isRead: Bool = true
        ) {
            self.id = id
            self.title = title
            self.html = html
            self.content = HTMLText.plain(html)
            self.time = time
            self.isRead = isRead
        }
    }

    public func loadNotifications(page: Int = 1, size: Int = 20) async throws -> [Notice] {
        let json = try await client.get(
            path: APIEndpoint.notificationListPath(page: page, size: size)
        )
        let items = json.object("data")?.array("list") ?? json.array("data", "list")
        // 去重（两种取法可能拿到同一批数据）。
        var seen = Set<String>()
        return items.enumerated().compactMap { index, item in
            let id = item.string("id", "noticeId") ?? "notice-\(index)"
            guard !seen.contains(id) else { return nil }
            seen.insert(id)
            let html = item.string("iContent", "icontent", "content") ?? ""
            let title = item.string("title", "name") ?? "官方通知"
            return Notice(
                id: id,
                title: title,
                html: html,
                time: item.string("createTime", "time").flatMap(ISO8601.date(from:)),
                isRead: item.bool("isRead") ?? true
            )
        }
    }

    /// 异常记录（车辆告警）。
    ///
    /// 云端接口：`GET /pkeapp/message/getAlarmRecordList/{page}/{size}`。
    public struct AlarmRecord: Identifiable, Equatable, Sendable {
        public let id: String
        public let title: String
        public let content: String
        public let time: Date?
        public let isRead: Bool
    }

    public func loadAlarmRecords(page: Int = 1, size: Int = 20) async throws -> [AlarmRecord] {
        let json = try await client.get(
            path: APIEndpoint.alarmRecordListPath(page: page, size: size)
        )
        let items = json.object("data")?.array("list") ?? json.array("data", "list")
        var seen = Set<String>()
        return items.enumerated().compactMap { index, item in
            let id = item.string("id", "alarmId") ?? "alarm-\(index)"
            guard !seen.contains(id) else { return nil }
            seen.insert(id)
            let title = item.string("title", "alarmName", "faultName") ?? "车辆告警"
            let raw = item.string("iContent", "icontent", "content", "alarmContent", "faultDescr") ?? ""
            return AlarmRecord(
                id: id,
                title: title,
                content: HTMLText.plain(raw),
                time: item.string("createTime", "time", "alarmTime").flatMap(ISO8601.date(from:)),
                isRead: item.bool("isRead") ?? true
            )
        }
    }

    /// 旧版公告接口，保留给首页横幅；官方通知请用 `loadNotifications`。
    public func loadNotices() async throws -> [Notice] {
        try await loadNotifications()
    }

    public func loadUnreadCount() async throws -> Int {
        let json = try await client.get(path: APIEndpoint.alertMessage)
        let data = json.object("data") ?? json
        return (data.int("unReadAlarmRecord") ?? 0) + (data.int("unReadNotification") ?? 0)
    }

    public struct FaultRecord: Identifiable, Equatable, Sendable {
        public let id: String
        public let code: String
        public let desc: String
        public let time: Date?
    }

    /// 故障码：POST JSON，空数据时返回「未找到故障记录」。
    public func loadFaults(pkeCode: String) async throws -> [FaultRecord] {
        do {
            let json = try await client.postJSON(
                path: APIEndpoint.pkeFaultJson,
                body: ["pkeCode": pkeCode]
            )
            return json.array("data", "list").enumerated().compactMap { index, item in
                let code = item.string("faultCode", "code") ?? ""
                guard !code.isEmpty else { return nil }
                return FaultRecord(
                    id: item.string("id") ?? "fault-\(index)",
                    code: code,
                    desc: item.string("faultDescr", "descr", "msg") ?? "",
                    time: item.string("createTime", "time").flatMap(ISO8601.date(from:))
                )
            }
        } catch APIError.server(let message) where message.contains("未找到") {
            return []
        }
    }

    // MARK: - 服务网点

    /// 按当前位置查最近门店。
    ///
    /// 接口在商城域名下：`POST /ma/sh/DRPShopComments/nearestShops/{page}/{size}`，
    /// body 需要 `longitude` / `latitude`。
    public func loadNearestShops(
        latitude: Double,
        longitude: Double,
        page: Int = 1,
        size: Int = 10
    ) async throws -> [ServiceShop] {
        let json = try await client.postJSON(
            path: APIEndpoint.nearestShopsPath(page: page, size: size),
            body: ["latitude": latitude, "longitude": longitude],
            baseURL: APIEndpoint.mallBaseURL
        )
        let items = json.object("data")?.array("list") ?? json.array("data", "list")
        return ServiceShopParser.parse(items)
    }

    /// MARK: - 映射
}
