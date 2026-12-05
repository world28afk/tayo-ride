import Foundation

/// 升仕云端接口定义（逆向自 1.67 版）。
///
/// 基址：`https://tbox.zontesmotor.com/zontespkeapp/api`
/// 鉴权：登录接口用 Basic + 表单；业务接口用响应里的 token 放入 `X-Token`。
public enum APIEndpoint {

    public static let productionBaseURL = URL(string: "https://tbox.zontesmotor.com/zontespkeapp/api")!
    public static let stagingBaseURL = URL(string: "https://www.ifino.com:8081/zontespkeapp/api")!
    /// 商城/服务网点走独立域名，但同样接受业务 token。
    public static let mallBaseURL = URL(string: "https://m.zontes.com/zontespkeapp/api")!
    /// 商城 Web 登录通道（sys=212，仅需账号密码，无需 SecurityGuard 签名）。
    public static let mallWebBaseURL = URL(string: "https://m.zontes.com/zontesapp/api")!

    /// 登录（OAuth2 password grant）
    public static let token = "/auth/oauth2/token"

    // 车辆
    public static let myMotorList = "/pkeapp/motor/getMyMotorList"
    public static let changeMotor = "/pkeapp/motor/changeMotor"
    public static let homeData = "/pkeapp/gx/pke/carData/getHomeData"
    public static let userCenterData = "/pkeapp/gx/pke/carData/getUserCenterData"
    public static let menu = "/pkeapp/gx/pke/carData/getMenu"
    public static let authMenuList = "/pkeapp/gx/pke/carData/getAuthMenuList"
    public static let dataService = "/pkeapp/gx/pke/carData/getDataService"
    public static let motorRemarkName = "/pkeapp/gx/pke/carData/motorRemarkName"
    public static let pkeFaultJson = "/pkeapp/gx/pke/carData/pkeFaultJson"
    public static let appVersion = "/pkeapp/gx/pke/carData/getAppVersion"

    // 固件
    public static let firmwareHistory = "/pkeapp/gx/pke/version/getFirmWareHistory"
    public static let firmwareList = "/pkeapp/gx/pke/version/getFirmWareList/redis"
    public static let firmwareByID = "/pkeapp/gx/pke/version/getFirmwareByID"
    public static let instrumentList = "/pkeapp/gx/pke/version/getInstrumentList"
    public static let fileBaseURL = "/pkeapp/file/baseUrl"

    /// 固件列表/历史都是路径参数：`.../getFirmWareList/redis/{pkeCode}`。
    public static func firmwareListPath(pkeCode: String) -> String {
        "\(firmwareList)/\(pkeCode)"
    }

    public static func firmwareHistoryPath(pkeCode: String) -> String {
        "\(firmwareHistory)/\(pkeCode)"
    }    // 升级预约
    public static let bookUpgradeTime = "/pkeapp/gx/pke/version/pushtime/bookUpgradeTime"
    public static let cancelBookUpgradeTime = "/pkeapp/gx/pke/version/pushtime/cancelBookUpgradeTime"
    public static let getBookUpgradeTime = "/pkeapp/gx/pke/version/pushtime/getBookUpgradeTime"

    // 授权 / 钥匙
    public static let authorizationList = "/pkeapp/gx/pke/authorization/getList"
    public static let addAuthorization = "/pkeapp/gx/pke/authorization/addAuthorization"
    public static let cancelAuthorization = "/pkeapp/gx/pke/authorization/cancelAuthorization"
    public static let authHistoryList = "/pkeapp/gx/pke/authorization/getAuthHistoryList"
    public static let authorizedHistoryList = "/pkeapp/gx/pke/authorization/getAuthorizedHistoryList"
    public static let applyClearKey = "/pkeapp/gx/pke/replacePart/applyClearKey"

    /// 取消授权是路径参数：`.../cancelAuthorization/{authId}`。
    public static func cancelAuthorizationPath(authId: String) -> String {
        "\(cancelAuthorization)/\(authId)"
    }

    // 消息
    public static let alertMessage = "/pkeapp/message/getAlertMessage"
    public static let notice = "/pkeapp/message/getNotice"
    public static let hideNotification = "/pkeapp/message/hideNotification"
    public static let notificationList = "/pkeapp/message/getNotificationList"
    public static let alarmRecordList = "/pkeapp/message/getAlarmRecordList"

    /// 官方通知/异常记录都是路径参数：`.../getNotificationList/{page}/{size}`。
    public static func notificationListPath(page: Int, size: Int) -> String {
        "\(notificationList)/\(page)/\(size)"
    }

    public static func alarmRecordListPath(page: Int, size: Int) -> String {
        "\(alarmRecordList)/\(page)/\(size)"
    }

    // 服务网点
    public static let nearestShops = "/ma/sh/DRPShopComments/nearestShops"

    public static func nearestShopsPath(page: Int, size: Int) -> String {
        "\(nearestShops)/\(page)/\(size)"
    }

    // 轨迹
    public static let selectLocation = "/pkeapp/hbaseLocation/selectByCarCodeHbase"
    public static let deleteLocation = "/pkeapp/hbaseLocation/deleteByCarCodeHbase"

    /// 轨迹查询路径带 pkeCode（官方 1.67 的写法）。
    public static func trackPath(pkeCode: String) -> String {
        "\(selectLocation)/\(pkeCode)"
    }
}

/// 登录结果。
public struct LoginSession: Codable, Equatable, Sendable {
    public let accessToken: String
    public let refreshToken: String?
    public let expiresIn: Int?
    public let tokenType: String?
    public let userId: String?
    public let userName: String?
    /// 登录通道：`209` = App 通道（有车辆权限），`212` = Web 通道（仅消息权限）。
    public let channel: String?

    public init(
        accessToken: String,
        refreshToken: String? = nil,
        expiresIn: Int? = nil,
        tokenType: String? = nil,
        userId: String? = nil,
        userName: String? = nil,
        channel: String? = nil
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresIn = expiresIn
        self.tokenType = tokenType
        self.userId = userId
        self.userName = userName
        self.channel = channel
    }

    /// 是否拿到了 App 通道令牌（决定能否访问车辆接口）。
    public var hasVehicleScope: Bool {
        if channel == "209" { return true }
        return JWT.hasVehicleScope(accessToken)
    }
}

public enum APIError: Error, LocalizedError {
    case notLoggedIn
    case invalidResponse
    case server(String)
    case http(Int)
    case decoding(String)

    public var errorDescription: String? {
        switch self {
        case .notLoggedIn: return "请先登录"
        case .invalidResponse: return "服务器返回格式异常"
        case .server(let message): return message
        case .http(let code): return "请求失败（HTTP \(code)）"
        case .decoding(let detail): return "数据解析失败：\(detail)"
        }
    }
}

/// 轻量 API 客户端。
///
/// 只依赖 Foundation，方便在单元测试里注入 `URLSession` 与固定 token。
public final class APIClient {

    public struct Configuration: Sendable {
        public var baseURL: URL
        public var basicAuthorization: String
        public var brand: String
        public var language: String
        public var timeout: TimeInterval
        /// App 版本号，随 `X-Request-AppVersion` 发送。
        public var appVersion: String
        /// 设备唯一标识，随 `X-Request-DeviceId` 发送（缺失会被网关判定为非法请求）。
        public var deviceId: String
        /// 设备型号，随 `X-Request-DeviceModel` 发送。
        public var deviceModel: String

        public init(
            baseURL: URL = APIEndpoint.productionBaseURL,
            basicAuthorization: String = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u",
            brand: String = "升仕",
            language: String = "CH",
            timeout: TimeInterval = 20,
            appVersion: String = "1.67",
            deviceId: String = "",
            deviceModel: String = "iPhone"
        ) {
            self.baseURL = baseURL
            self.basicAuthorization = basicAuthorization
            self.brand = brand
            self.language = language
            self.timeout = timeout
            self.appVersion = appVersion
            self.deviceId = deviceId
            self.deviceModel = deviceModel
        }
    }

    public var configuration: Configuration
    public var token: String?
    private let session: URLSession

    public init(configuration: Configuration = .init(), session: URLSession = .shared) {
        self.configuration = configuration
        self.session = session
    }

    // MARK: - 登录

    public func login(account: String, password: String) async throws -> LoginSession {
        // 官方 App 登录走 mPaaS RPC（sys=209），普通 HTTP 会被网关拒绝；
        // Web 通道（sys=212）只给 message 权限。这里枚举通道，优先拿车辆权限。
        let previousToken = token
        var best: LoginSession?
        var lastError: Error?
        // sys=212（商城 Web 通道）只需账号密码，优先尝试；sys=209 车辆通道需要 App 签名。
        let systems = ["212", "209", "210", "211", "213", "208", "214", "215", "216", "217", "218", "200", "201"]
        for sys in systems {
            let forms: [LoginCredential] = sys == "209" ? [.md5, .plain] : [.plain, .md5]
            for form in forms {
                do {
                    let session = try await performLogin(account: account, password: password, sys: sys, credential: form)
                    if session.hasVehicleScope {
                        token = session.accessToken
                        return session
                    }
                    if best == nil { best = session }
                    break
                } catch APIError.server(let message) {
                    lastError = APIError.server(message)
                    // 账号/密码错误时停止，避免继续撞库触发风控。
                    if message.contains("密码") || message.contains("账号") || message.contains("用户不存在") {
                        throw APIError.server(message)
                    }
                } catch {
                    lastError = error
                }
            }
        }
        if let best {
            // 没有车辆权限时，不要覆盖已有的可用会话。
            if previousToken == nil {
                token = best.accessToken
            } else {
                token = previousToken
            }
            return best
        }
        token = previousToken
        throw lastError ?? APIError.server("登录失败")
    }

    /// 登录凭据形式。
    public enum LoginCredential: String, Sendable {
        case plain
        case md5
    }

    private func performLogin(
        account: String,
        password: String,
        sys: String,
        credential: LoginCredential
    ) async throws -> LoginSession {
        // sys=212 走商城 Web 通道（仅账号密码即可，无需 SecurityGuard 签名）。
        let loginBase: URL? = sys == "212" ? APIEndpoint.mallWebBaseURL : nil
        var request = URLRequest(url: url(for: APIEndpoint.token, baseURL: loginBase))
        request.httpMethod = "POST"
        request.timeoutInterval = configuration.timeout
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue(configuration.basicAuthorization, forHTTPHeaderField: "Authorization")
        applyCommonHeaders(to: &request)

        var form = [
            "grant_type": "password",
            "usercode": account,
            "brand": configuration.brand,
            "lang": configuration.language,
            "sys": sys
        ]
        switch credential {
        case .plain:
            form["credential"] = password
            if sys == "209" { form["deviceSign"] = deviceSign() }
        case .md5:
            form["credential"] = MD5.hex(password)
            form["deviceSign"] = deviceSign()
        }
        request.httpBody = Self.formEncode(form).data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        try Self.validate(data: data, response: response)
        let json = JSONObject(any: try JSONSerialization.jsonObject(with: data))
        guard let token = json?.string("access_token", "accessToken", "token")
                ?? json?.object("data")?.string("accessToken", "access_token", "token") else {
            throw APIError.server(json?.string("msg", "message", "error_description") ?? "登录失败")
        }

        let userObject = json?.object("data")?.object("user") ?? json?.object("user")
        let sessionResult = LoginSession(
            accessToken: token,
            refreshToken: json?.string("refresh_token", "refreshToken")
                ?? json?.object("data")?.string("refreshToken", "refresh_token"),
            expiresIn: json?.int("expires_in", "expiresIn"),
            tokenType: json?.string("token_type", "tokenType"),
            userId: userObject?.string("code", "userId", "user_id") ?? json?.string("userId", "user_id"),
            userName: userObject?.string("nickName", "name", "userName") ?? json?.string("userName", "username", "name"),
            channel: sys
        )
        return sessionResult
    }

    /// 设备签名：`01:` + MD5(设备号 + 机型 + 版本)。
    private func deviceSign() -> String {
        let raw = configuration.deviceId + configuration.deviceModel + configuration.appVersion
        return "01:" + MD5.hex(raw)
    }

    // MARK: - 通用请求

    @discardableResult
    public func post(
        path: String,
        form: [String: String] = [:],
        extraHeaders: [String: String] = [:]
    ) async throws -> JSONObject {
        guard let token else { throw APIError.notLoggedIn }

        var request = URLRequest(url: url(for: path))
        request.httpMethod = "POST"
        request.timeoutInterval = configuration.timeout
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue(token, forHTTPHeaderField: "X-Token")
        applyCommonHeaders(to: &request)
        for (key, value) in extraHeaders {
            request.setValue(value, forHTTPHeaderField: key)
        }
        request.httpBody = Self.formEncode(form).data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        try Self.validate(data: data, response: response)
        guard let json = JSONObject(any: try JSONSerialization.jsonObject(with: data)) else {
            throw APIError.invalidResponse
        }
        if let code = json.int("code", "status", "resultCode"), code != 0, code != 200 {
            throw APIError.server(json.string("msg", "message", "error") ?? "请求失败（\(code)）")
        }
        return json
    }

    public func get(
        path: String,
        query: [String: String] = [:],
        baseURL: URL? = nil
    ) async throws -> JSONObject {
        guard let token else { throw APIError.notLoggedIn }
        var components = URLComponents(
            url: url(for: path, baseURL: baseURL),
            resolvingAgainstBaseURL: false
        )
        if !query.isEmpty {
            components?.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components?.url else { throw APIError.invalidResponse }

        var request = URLRequest(url: url)
        request.timeoutInterval = configuration.timeout
        request.setValue(token, forHTTPHeaderField: "X-Token")
        applyCommonHeaders(to: &request)

        let (data, response) = try await session.data(for: request)
        try Self.validate(data: data, response: response)
        guard let json = JSONObject(any: try JSONSerialization.jsonObject(with: data)) else {
            throw APIError.invalidResponse
        }
        return json
    }

    // MARK: - Helpers

    /// JSON 请求体（部分接口如 `pkeFaultJson` 只接受 JSON）。
    public func postJSON(path: String, body: [String: Any], baseURL: URL? = nil) async throws -> JSONObject {
        try await postBody(path: path, body: body, contentType: "application/json", baseURL: baseURL)
    }

    /// 原 App 的授权接口用 `application/raw` + JSON 正文。
    public func postRawJSON(path: String, body: [String: Any], baseURL: URL? = nil) async throws -> JSONObject {
        try await postBody(path: path, body: body, contentType: "application/raw", baseURL: baseURL)
    }

    private func postBody(
        path: String,
        body: [String: Any],
        contentType: String,
        baseURL: URL? = nil
    ) async throws -> JSONObject {
        guard let token else { throw APIError.notLoggedIn }
        var request = URLRequest(url: url(for: path, baseURL: baseURL))
        request.httpMethod = "POST"
        request.timeoutInterval = configuration.timeout
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(token, forHTTPHeaderField: "X-Token")
        applyCommonHeaders(to: &request)
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        try Self.validate(data: data, response: response)
        guard let json = JSONObject(any: try JSONSerialization.jsonObject(with: data)) else {
            throw APIError.invalidResponse
        }
        return json
    }

    /// 网关要求的设备头。缺少 `X-Request-DeviceId` 会被判为「非法请求」并返回 400。
    private func applyCommonHeaders(to request: inout URLRequest) {
        request.setValue(configuration.appVersion, forHTTPHeaderField: "X-Request-AppVersion")
        request.setValue(configuration.deviceModel, forHTTPHeaderField: "X-Request-DeviceModel")
        if !configuration.deviceId.isEmpty {
            request.setValue(configuration.deviceId, forHTTPHeaderField: "X-Request-DeviceId")
        }
        // 新版登录（magi/UAC）使用的头，一并带上以兼容不同网关版本。
        request.setValue(configuration.appVersion, forHTTPHeaderField: "app-version")
        request.setValue("iOS", forHTTPHeaderField: "clientType")
        if !configuration.deviceId.isEmpty {
            request.setValue(configuration.deviceId, forHTTPHeaderField: "deviceId")
        }
    }

    /// 拼接基址与路径，避免 `appendingPathComponent` 对前导斜杠的重复处理。
    public func url(for path: String, baseURL: URL? = nil) -> URL {
        var base = (baseURL ?? configuration.baseURL).absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        let suffix = path.hasPrefix("/") ? path : "/" + path
        return URL(string: base + suffix) ?? (baseURL ?? configuration.baseURL)
    }

    public static func formEncode(_ form: [String: String]) -> String {
        // 只保留 RFC 3986 的 unreserved 字符，避免 `&`、`=`、`+`、空格等破坏表单。
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return form
            .map { key, value in
                let encodedKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
                let encodedValue = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
                return "\(encodedKey)=\(encodedValue)"
            }
            .joined(separator: "&")
    }

    private static func validate(data: Data, response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                let message = (json["msg"] as? String) ?? (json["message"] as? String) ?? (json["error"] as? String)
                if let message, !message.isEmpty {
                    throw APIError.server("\(message)（HTTP \(http.statusCode)）")
                }
            }
            throw APIError.http(http.statusCode)
        }
    }
}
