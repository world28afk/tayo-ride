import Foundation
import Combine
import Security
import TayoCore

/// 极简 Keychain 封装，只存登录凭证与 token。
enum Keychain {

    static func set(_ value: String, for key: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: "com.world28.zontesapp"
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: "com.world28.zontesapp",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func remove(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: "com.world28.zontesapp"
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// 登录态与车辆选择。
@MainActor
public final class SessionStore: ObservableObject {

    @Published public private(set) var session: LoginSession?
    @Published public private(set) var vehicles: [Vehicle] = []
    @Published public private(set) var localVehicles: [Vehicle] = []
    @Published public var currentVehicleID: String? {
        didSet { UserDefaults.standard.set(currentVehicleID, forKey: Keys.currentVehicle) }
    }

    private enum Keys {
        static let token = "session.token"
        static let refresh = "session.refresh"
        static let user = "session.user"
        static let channel = "session.channel"
        static let currentVehicle = "session.currentVehicle"
        static let account = "login.account"
        static let password = "login.password"
    }

    private let localStore = LocalVehicleStore()
    private var cancellables = Set<AnyCancellable>()

    public init() {
        if let token = Keychain.get(Keys.token) {
            session = LoginSession(
                accessToken: token,
                refreshToken: Keychain.get(Keys.refresh),
                userId: Keychain.get(Keys.user),
                channel: Keychain.get(Keys.channel)
            )
        }
        currentVehicleID = UserDefaults.standard.string(forKey: Keys.currentVehicle)
        localVehicles = localStore.vehicles
        localStore.objectWillChange
            .sink { [weak self] _ in
                guard let self else { return }
                self.localVehicles = self.localStore.vehicles
                if self.currentVehicleID == nil {
                    self.currentVehicleID = self.localStore.vehicles.first?.id
                }
            }
            .store(in: &cancellables)
    }

    /// 手动绑定车辆（云端不可用时仍可使用蓝牙功能）。
    public func addLocalVehicle(pkeCode: String, modelName: String, nickname: String) {
        localStore.add(pkeCode: pkeCode, modelName: modelName, nickname: nickname)
        localVehicles = localStore.vehicles
        if let added = localStore.vehicles.last, currentVehicleID == nil {
            currentVehicleID = added.id
        }
    }

    public var isLoggedIn: Bool { session != nil }

    public var currentVehicle: Vehicle? {
        let pool = vehicles + localVehicles
        if let id = currentVehicleID, let match = pool.first(where: { $0.id == id }) {
            return match
        }
        return pool.first(where: \.isCurrent) ?? pool.first
    }

    public func save(_ session: LoginSession) {
        self.session = session
        Keychain.set(session.accessToken, for: Keys.token)
        if let refresh = session.refreshToken { Keychain.set(refresh, for: Keys.refresh) }
        if let user = session.userId { Keychain.set(user, for: Keys.user) }
        if let channel = session.channel { Keychain.set(channel, for: Keys.channel) }
    }

    /// 记住账号密码，用于 token 过期后自动重登。
    public func saveCredentials(account: String, password: String) {
        Keychain.set(account, for: Keys.account)
        Keychain.set(password, for: Keys.password)
    }

    public var credentials: (account: String, password: String)? {
        guard let account = Keychain.get(Keys.account),
              let password = Keychain.get(Keys.password),
              !account.isEmpty, !password.isEmpty else { return nil }
        return (account, password)
    }

    public func update(vehicles: [Vehicle]) {
        self.vehicles = vehicles
        if currentVehicleID == nil {
            currentVehicleID = vehicles.first(where: \.isCurrent)?.id ?? vehicles.first?.id
        }
    }

    public func signOut() {
        session = nil
        vehicles = []
        currentVehicleID = nil
        Keychain.remove(Keys.token)
        Keychain.remove(Keys.refresh)
        Keychain.remove(Keys.user)
        Keychain.remove(Keys.channel)
        Keychain.remove(Keys.account)
        Keychain.remove(Keys.password)
    }
}
