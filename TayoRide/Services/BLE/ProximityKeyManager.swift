import Foundation
import Combine
import CoreLocation
import TayoCore

/// 蓝牙无感钥匙（对齐 `com.tayo.msbox` 的「蓝牙钥匙 / 无感控车」）。
///
/// 逻辑：
/// - 连接就绪后由 `BLEManager` 每 2 秒读一次 RSSI；
/// - 连续多次高于阈值 → 判定「靠近」→ 自动解锁；
/// - 连续多次低于阈值（或 BLE 断开）→ 判定「离开」→ 自动锁车；
/// - 阈值按「近 / 中 / 远」三档 + 现场校准偏移量计算，带 8 dBm 回差防抖。
///
/// 真正的开锁/锁车动作由 `AppEnvironment` 注入的闭包执行（优先 BLE，断连走 4G），
/// 这样本类只负责「判断远近」，不依赖具体通道。
@MainActor
public final class ProximityKeyManager: ObservableObject {

    public enum Distance: String, CaseIterable, Identifiable, Codable, Sendable {
        case near, medium, far

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .near: return "近"
            case .medium: return "中"
            case .far: return "远"
            }
        }

        /// 判定「靠近」的 RSSI 阈值（dBm，越大越近）。
        public var rssiThreshold: Int {
            switch self {
            case .near: return -62
            case .medium: return -72
            case .far: return -82
            }
        }
    }

    public struct Settings: Codable, Equatable, Sendable {
        public var enabled = false
        public var autoUnlock = true
        public var autoLock = true
        public var distance: Distance = .medium
        /// 现场校准偏移：阈值 = distance.rssiThreshold + calibratedOffset
        public var calibratedOffset = 0
        /// 是否申请「始终定位」以维持后台扫描（对应原版「后台权限」）。
        public var backgroundLocation = false

        public init() {}
    }

    @Published public private(set) var isActive = false
    @Published public private(set) var lastEvent: String?
    @Published public var settings: Settings {
        didSet { persist() }
    }

    /// 靠近车辆（自动解锁）。
    public var onApproach: (@MainActor () async -> Void)?
    /// 离开车辆（自动锁车）。
    public var onLeave: (@MainActor () async -> Void)?

    private let ble: BLEManager
    private let locationManager = CLLocationManager()
    private var cancellables = Set<AnyCancellable>()

    private var nearStreak = 0
    private var farStreak = 0
    private var wasNear = false
    private var lastCommandAt = Date.distantPast
    private let debounceCount = 2
    private let cooldown: TimeInterval = 15

    private static let storageKey = "proximityKey.settings"

    public init(ble: BLEManager) {
        self.ble = ble
        self.settings = Self.load()
        observe()
        if settings.backgroundLocation {
            requestAlwaysLocation()
        }
    }

    // MARK: - 对外操作

    public func setEnabled(_ enabled: Bool) {
        settings.enabled = enabled
        if enabled {
            isActive = ble.state.isReady
            lastEvent = "无感钥匙已开启"
        } else {
            isActive = false
            nearStreak = 0
            farStreak = 0
            lastEvent = "无感钥匙已关闭"
        }
    }

    public func calibrate() {
        guard ble.state.isReady, ble.rssi != 0 else {
            lastEvent = "请先连接车辆蓝牙再校准"
            return
        }
        // 让「当前位置」正好落在中档阈值上。
        settings.calibratedOffset = ble.rssi - Distance.medium.rssiThreshold
        lastEvent = "已按当前距离校准（\(ble.rssi) dBm）"
    }

    public func requestAlwaysLocation() {
        locationManager.requestAlwaysAuthorization()
        locationManager.startUpdatingLocation()
        settings.backgroundLocation = true
    }

    public var currentDistanceText: String {
        guard ble.state.isReady else { return "未连接" }
        let threshold = settings.distance.rssiThreshold + settings.calibratedOffset
        if ble.rssi == 0 { return "测量中" }
        if ble.rssi >= threshold { return "已靠近（\(ble.rssi) dBm）" }
        if ble.rssi >= threshold - 12 { return "附近（\(ble.rssi) dBm）" }
        return "已远离（\(ble.rssi) dBm）"
    }

    // MARK: - 观察

    private func observe() {
        ble.$rssi
            .combineLatest(ble.$state)
            .receive(on: RunLoop.main)
            .sink { [weak self] rssi, state in
                Task { @MainActor in
                    self?.handle(rssi: rssi, state: state)
                }
            }
            .store(in: &cancellables)
    }

    private func handle(rssi: Int, state: BLEManager.ConnectionState) {
        guard settings.enabled else { return }

        guard state.isReady else {
            isActive = false
            nearStreak = 0
            farStreak = 0
            // 连接断开：如果之前判定在附近，按「离开」处理。
            if wasNear, settings.autoLock {
                wasNear = false
                triggerLeave(reason: "蓝牙断开")
            }
            return
        }

        isActive = true
        guard rssi != 0 else { return }

        let threshold = settings.distance.rssiThreshold + settings.calibratedOffset
        let hysteresis = 8

        if rssi >= threshold {
            nearStreak += 1
            farStreak = 0
            if nearStreak >= debounceCount, !wasNear {
                wasNear = true
                if settings.autoUnlock, ble.lockState != false {
                    triggerApproach(reason: "靠近车辆（\(rssi) dBm）")
                }
            }
        } else if rssi <= threshold - hysteresis {
            farStreak += 1
            nearStreak = 0
            if farStreak >= debounceCount, wasNear {
                wasNear = false
                if settings.autoLock, ble.lockState != true {
                    triggerLeave(reason: "离开车辆（\(rssi) dBm）")
                }
            }
        }
    }

    private func triggerApproach(reason: String) {
        guard Date().timeIntervalSince(lastCommandAt) > cooldown else { return }
        lastCommandAt = Date()
        lastEvent = "自动解锁：\(reason)"
        Task { await onApproach?() }
    }

    private func triggerLeave(reason: String) {
        guard Date().timeIntervalSince(lastCommandAt) > cooldown else { return }
        lastCommandAt = Date()
        lastEvent = "自动锁车：\(reason)"
        Task { await onLeave?() }
    }

    // MARK: - 持久化

    private func persist() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    private static func load() -> Settings {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let value = try? JSONDecoder().decode(Settings.self, from: data) else {
            return Settings()
        }
        return value
    }
}
