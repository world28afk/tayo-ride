import Foundation
import Combine
import SwiftUI
import UIKit
import TayoCore

/// 依赖容器：全局单例式注入，便于测试时替换。
///
/// 说明：SwiftUI 只观察 `AppEnvironment` 本身，因此这里把各个子 Store 的
/// `objectWillChange` 转发上来，避免视图里到处写 `@ObservedObject`。
@MainActor
public final class AppEnvironment: ObservableObject {

    public let session: SessionStore
    public let api: APIService
    public let fuel: FuelStore
    public let ble: BLEManager
    public let proximity: ProximityKeyManager
    public let downloader: FirmwareDownloader
    public let flasher: DashboardFlasher
    public let wifiOTA: WiFiOTAClient
    public let navigation: NavigationSession
    let carSocket: CarSocketService
    let projection = ProjectionLink()
    let tft = TFTProjectionController()

    @Published public var isBootstrapping = false
    @Published public var toast: String?

    private var cancellables = Set<AnyCancellable>()

    public init() {
        let session = SessionStore()
        self.session = session
        let client = APIClient(
            configuration: APIClient.Configuration(
                appVersion: DeviceIdentity.appVersion,
                deviceId: DeviceIdentity.deviceId,
                deviceModel: DeviceIdentity.deviceModel,
                useMPaaSLogin: (UserDefaults.standard.object(forKey: "login.useMPaaS") as? Bool) ?? true
            )
        )
        self.api = APIService(client: client, session: session)
        self.fuel = FuelStore()
        self.ble = BLEManager()
        self.proximity = ProximityKeyManager(ble: ble)
        self.downloader = FirmwareDownloader()
        self.flasher = DashboardFlasher(ble: ble)
        self.wifiOTA = WiFiOTAClient()
        self.navigation = NavigationSession()
        self.carSocket = CarSocketService()

        #if canImport(AMapNaviKit)
        AMapBootstrap.setupIfNeeded()
        #endif

        proximity.onApproach = { [weak self] in
            guard let self else { return }
            try? await self.sendControl(.unlock)
        }
        proximity.onLeave = { [weak self] in
            guard let self else { return }
            try? await self.sendControl(.lock)
        }

        if let token = session.session?.accessToken {
            api.restoreToken(token)
        } else if let seed = TokenSeed.loadBundledToken(), TokenSeed.isValid(seed) {
            // 用构建时注入的官方令牌种子先跑起来（mPaaS RPC 未打通前的过渡方案）。
            let claims = TokenSeed.claims(from: seed)
            let seeded = LoginSession(
                accessToken: seed,
                refreshToken: nil,
                expiresIn: nil,
                tokenType: "Bearer",
                userId: claims.userId,
                userName: nil,
                channel: "209"
            )
            session.save(seeded)
            api.restoreToken(seed)
        }
        ble.telemetrySchema = Self.loadTelemetrySchema()
        forwardChildChanges()

        // 回到前台时自动扫一次，靠近车辆即连接。
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.startAutoConnectScanIfNeeded()
            }
        }
    }

    /// 冷启动：恢复登录态 → 拉车辆列表。
    public func bootstrap() async {
        // token 过期或没有登录时，用保存的账号密码自动重登。
        let expired = api.currentToken.flatMap(JWT.expiresAt).map { $0 < Date() } ?? false
        if !session.isLoggedIn || expired {
            // 先用 refreshToken 静默续期；失败再回退账号密码重登。
            if (try? await api.refreshSession()) != nil {
                // 续期成功
            } else if (try? await api.autoLoginIfPossible()) != nil {
                // 自动登录成功
            } else if !session.isLoggedIn {
                return
            }
        }
        guard session.isLoggedIn else { return }
        isBootstrapping = true
        defer { isBootstrapping = false }
        do {
            try await api.loadVehicles()
            syncBLECredentials()
            startAutoConnectScanIfNeeded()
        } catch {
            toast = error.localizedDescription
        }
    }

    /// 靠近自动连接：已登录且有当前车辆时，前台自动扫描，靠近即连。
    public func startAutoConnectScanIfNeeded() {
        guard session.currentVehicle != nil, !ble.state.isConnected else { return }
        syncBLECredentials()
        ble.startScanning()
    }

    public func syncBLECredentials() {
        guard let vehicle = session.currentVehicle else { return }
        ble.pkeCode = vehicle.pkeCode
        ble.expectedPkeCode = vehicle.pkeCode
        ble.expectedMCUID = vehicle.mcuid
    }

    /// 准备 4G 远控通道，返回 (userCode, pkeCode, mcuid)。
    public func prepareSocket() async throws -> (userCode: String, pkeCode: String, mcuid: String) {
        guard let vehicle = session.currentVehicle else {
            throw CarSocketService.SocketError.noVehicle
        }
        guard let mcuid = vehicle.mcuid, !mcuid.isEmpty else {
            throw CarSocketService.SocketError.noVehicle
        }
        var userCode = vehicle.userCode ?? ""
        if userCode.isEmpty,
           let json = try? await api.loadUserCenter() {
            userCode = json.object("data")?.object("myCarData")?.string("userCode", "userID") ?? ""
        }
        if userCode.isEmpty,
           let token = api.currentToken,
           let sub = JWT.payload(token)?["sub"] as? String {
            userCode = sub
        }
        try await carSocket.connectIfNeeded(
            userCode: userCode,
            uuid: DeviceIdentity.deviceId,
            mcuid: mcuid,
            appVersion: DeviceIdentity.appVersion
        )
        return (userCode, vehicle.pkeCode, mcuid)
    }

    public func connect(to device: DiscoveredBike) {
        syncBLECredentials()
        ble.connect(device)
    }

    /// 统一控制入口：BLE 就绪走 BLE，否则锁车/解锁走 4G 远控。
    /// 供首页按钮与无感钥匙共用。
    public func sendControl(_ mark: BikeMark) async throws {
        if ble.state == .ready {
            try await ble.send(mark)
            return
        }
        switch mark {
        case .lock, .unlock:
            let target = try await prepareSocket()
            if mark == .lock {
                try await carSocket.lock(userCode: target.userCode, pkeCode: target.pkeCode, mcuid: target.mcuid)
            } else {
                try await carSocket.unlock(userCode: target.userCode, pkeCode: target.pkeCode, mcuid: target.mcuid)
            }
        default:
            throw BLEManager.BLEError.notReady
        }
    }

    /// 闪灯鸣笛（不是“寻车”）：4G 用实测可用的 `*UF,`；4G 不可用时回退 BLE AT 通道。
    public func flashAndHorn() async throws {
        do {
            let target = try await prepareSocket()
            try await carSocket.chase(
                userCode: target.userCode,
                pkeCode: target.pkeCode,
                mcuid: target.mcuid
            )
            return
        } catch {
            guard ble.state.isReady else { throw error }
            var userCode = session.currentVehicle?.userCode ?? ""
            if userCode.isEmpty, let json = try? await api.loadUserCenter() {
                userCode = json.object("data")?.object("myCarData")?.string("userCode", "userID") ?? ""
            }
            let pkeCode = session.currentVehicle?.pkeCode ?? ""
            let stamp = Int(Date().timeIntervalSince1970)
            try ble.sendAT("*UChase,\(userCode),\(pkeCode),\(stamp)")
        }
    }

    public func signOut() {
        ble.disconnect()
        navigation.stop()
        api.signOut()
    }

    // MARK: - Private

    private func forwardChildChanges() {
        let publishers: [ObservableObjectPublisher] = [
            session.objectWillChange,
            api.objectWillChange,
            fuel.objectWillChange,
            proximity.objectWillChange,
            navigation.objectWillChange,
            projection.objectWillChange,
            tft.objectWillChange,
            flasher.objectWillChange,
            wifiOTA.objectWillChange,
            downloader.objectWillChange
        ]
        for publisher in publishers {
            publisher
                .sink { [weak self] _ in self?.objectWillChange.send() }
                .store(in: &cancellables)
        }
        // BLE / 4G 日志帧很密，节流到 3Hz，避免每一帧都触发全树刷新。
        ble.objectWillChange
            .throttle(for: .milliseconds(320), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        carSocket.objectWillChange
            .throttle(for: .milliseconds(320), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    private static func loadTelemetrySchema() -> TelemetrySchema {
        guard let url = Bundle.main.url(forResource: "telemetry_schema", withExtension: "json"),
              let schema = try? TelemetrySchema.load(from: url) else {
            return .empty
        }
        return schema
    }
}
