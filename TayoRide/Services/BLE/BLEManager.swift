import Foundation
import Combine
import CoreBluetooth
import TayoCore

/// 扫描到的车机。
public struct DiscoveredBike: Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let rssi: Int
    public let mcuid: String?

    public init(id: UUID, name: String, rssi: Int, mcuid: String?) {
        self.id = id
        self.name = name
        self.rssi = rssi
        self.mcuid = mcuid
    }
}

/// BLE 连接与指令通道。
///
/// 负责：扫描（名称包含 `PKE`）→ 连接 → 发现 Nordic UART 服务 →
/// 握手拿随机码 → 收发协议帧。
@MainActor
public final class BLEManager: NSObject, ObservableObject {

    public enum ConnectionState: Equatable {
        case idle
        case bluetoothOff
        case unauthorized
        case scanning
        case connecting(String)
        case connected
        case ready

        public var isConnected: Bool {
            self == .connected || self == .ready
        }

        public var isReady: Bool {
            self == .ready
        }

        public var displayText: String {
            switch self {
            case .idle: return "未连接"
            case .bluetoothOff: return "蓝牙已关闭"
            case .unauthorized: return "未授权蓝牙"
            case .scanning: return "正在搜索车辆"
            case .connecting(let name): return "正在连接 \(name)"
            case .connected: return "已连接"
            case .ready: return "已就绪"
            }
        }
    }

    public enum BLEError: LocalizedError {
        case notReady
        case missingRandomCode
        case timeout(String)
        case rejected(String)
        case writeFailed

        public var errorDescription: String? {
            switch self {
            case .notReady: return "车辆未连接"
            case .missingRandomCode: return "尚未完成握手，请重试"
            case .timeout(let what): return "\(what) 超时"
            case .rejected(let what): return "车辆拒绝了\(what)"
            case .writeFailed: return "写入失败"
            }
        }
    }

    @Published public private(set) var state: ConnectionState = .idle
    @Published public private(set) var devices: [DiscoveredBike] = []
    @Published public private(set) var connectedName: String?
    @Published public private(set) var rssi: Int = 0
    @Published public private(set) var telemetry: TelemetrySnapshot?
    @Published public private(set) var lastError: String?
    @Published public private(set) var frameLog: [String] = []
    /// 车锁状态：由控制指令结果推断；未知时为 nil。
    @Published public private(set) var lockState: Bool?

    /// 当前车辆；设置后连接时会使用其 pkeCode / mcuid。
    public var pkeCode: String = ""
    /// 当前车辆的 mcuid / PKE，用于靠近自动连接时筛选目标车。
    public var expectedMCUID: String?
    public var expectedPkeCode: String = ""
    /// 靠近自动连接：扫描到目标车且 RSSI 连续两次达标就自动连。
    public var autoConnectEnabled = true
    public var autoConnectRSSIThreshold = -72

    public var telemetrySchema: TelemetrySchema = .empty

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var notifyCharacteristic: CBCharacteristic?

    private var mcuid: String?
    private var randomCode: String?
    private var receiveBuffer = ""
    private var rssiTimer: Timer?

    private var scanWatchdog: Timer?
    private var wantsScanning = false
    private var manualDisconnect = false

    /// 自动连接候选：每次广播只更新这一条，避免拿单帧 RSSI 做判断。
    private struct AutoConnectCandidate {
        var device: DiscoveredBike
        var bestRSSI: Int
        var hits: Int
        var firstSeen: Date
        var lastSeen: Date
        var matched: Bool
    }

    private var autoConnectCandidates: [UUID: AutoConnectCandidate] = [:]
    private var autoConnectSweeper: Timer?
    private var scanStartedAt = Date()
    /// 握手失败次数 / 失败后冷却到什么时候（避免反复连同一辆连不上的车）。
    private var handshakeFailures: [UUID: Int] = [:]
    private var suppressedUntil: [UUID: Date] = [:]

    private var pendingContinuations: [String: CheckedContinuation<BikeResponse, Error>] = [:]

    public override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    // MARK: - 扫描 / 连接

    public func startScanning() {
        // 已连接 / 正在连接时不要再扫描：
        // 车机连上后通常停止广播，重启扫描只会把状态改成“搜索中”，
        // 看起来像掉线，而且会把设备列表清空。
        if state.isConnected { return }
        if case .connecting = state { return }
        wantsScanning = true
        manualDisconnect = false
        guard central.state == .poweredOn else {
            state = central.state == .unauthorized ? .unauthorized : .bluetoothOff
            return
        }
        autoConnectCandidates.removeAll()
        devices.removeAll()
        state = .scanning
        scanStartedAt = Date()
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
        startScanWatchdog()
        startAutoConnectSweeper()
    }

    public func stopScanning() {
        wantsScanning = false
        stopScanTimers()
        central.stopScan()
        if !state.isConnected { state = .idle }
    }

    private func stopScanTimers() {
        scanWatchdog?.invalidate()
        scanWatchdog = nil
        autoConnectSweeper?.invalidate()
        autoConnectSweeper = nil
    }

    public func connect(_ device: DiscoveredBike) {
        guard let target = discoveredPeripherals[device.id] else { return }
        manualDisconnect = false
        wantsScanning = false
        stopScanTimers()
        central.stopScan()
        state = .connecting(device.name)
        mcuid = device.mcuid
        central.connect(target, options: nil)
    }

    public func disconnect() {
        manualDisconnect = true
        wantsScanning = false
        if let peripheral {
            central.cancelPeripheralConnection(peripheral)
        }
        reset()
    }

    /// iOS 偶发停止上报广播：定期重启扫描，保证“车在旁边就能看到”。
    ///
    /// 同时负责两件事：
    /// - 扫描超过 `scanTimeout` 还一辆车都没看到 → 状态退回「未连接」，
    ///   但**扫描继续跑**，车一出现就能自动连（不能一直停在「搜索中」骗人）；
    /// - 清理过期候选，避免旧广播一直参与自动连接判定。
    private func startScanWatchdog() {
        scanWatchdog?.invalidate()
        let scanTimeout: TimeInterval = 25
        var ticks = 0
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.wantsScanning, self.central.state == .poweredOn else { return }
                guard !self.state.isConnected else { return }
                if case .connecting = self.state { return }
                self.pruneCandidates()

                ticks += 1
                if ticks % 2 == 0 {
                    // 每 10 秒重启一次扫描，绕开 iOS 停发广播的问题。
                    self.central.stopScan()
                    self.central.scanForPeripherals(
                        withServices: nil,
                        options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
                    )
                }

                let scanningFor = Date().timeIntervalSince(self.scanStartedAt)
                if scanningFor >= scanTimeout, self.devices.isEmpty, self.state == .scanning {
                    // 附近没有车：显示「未连接」，扫描仍在后台继续。
                    self.state = .idle
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        scanWatchdog = timer
    }

    /// 自动连接裁决器：每秒看一次候选，挑最近的连。
    private func startAutoConnectSweeper() {
        autoConnectSweeper?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.sweepAutoConnect()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        autoConnectSweeper = timer
    }

    private func pruneCandidates() {
        let now = Date()
        autoConnectCandidates = autoConnectCandidates.filter {
            now.timeIntervalSince($0.value.lastSeen) < 8
                && now.timeIntervalSince($0.value.lastSeen) >= 0
        }
    }

    /// 自动连接策略（只在扫描中生效）：
    ///
    /// 1. 精确匹配到本车（mcuid / 名称里的 PKE 码）→ 收到 2 帧就连，RSSI 门槛放的很松；
    /// 2. 匹配不上时（固件 manufacturer data 布局不同，这里的 mcuid 是整段广播 hex，
    ///    和车辆资料里的 mcuid 对不上）→ 在**已经过滤成 PKE / Nordic UART** 的候选里，
    ///    选 RSSI 最强的一辆：2 帧且 ≥ -75dBm，或者扫了 4 秒以上且 ≥ -88dBm 就连。
    ///
    /// 之前一直停在「搜索中」，就是因为只走第 1 条 + 兜底要求 -58dBm，
    /// 站在车边也到不了这个值。
    private func sweepAutoConnect() {
        guard autoConnectEnabled, wantsScanning, !state.isConnected else { return }
        if case .connecting = state { return }

        let now = Date()
        let fresh = autoConnectCandidates.values.filter {
            now.timeIntervalSince($0.lastSeen) < 6 && !isSuppressed($0.device.id)
        }
        guard let best = fresh.max(by: { $0.bestRSSI < $1.bestRSSI }) else { return }

        let age = now.timeIntervalSince(best.firstSeen)
        let shouldConnect: Bool
        if best.matched {
            // 已确认是本车：看到就连，RSSI 只做有效性过滤。
            shouldConnect = true
        } else if best.hits >= 2, best.bestRSSI >= -75 {
            shouldConnect = true
        } else {
            // 兜底：扫了 4 秒还没更近的候选，就用当前最强的一辆试握手。
            shouldConnect = age >= 4 && best.bestRSSI >= -88
        }

        if shouldConnect {
            autoConnectCandidates.removeAll()
            connect(best.device)
        }
    }

    private func isSuppressed(_ id: UUID) -> Bool {
        guard let until = suppressedUntil[id] else { return false }
        if Date() >= until {
            suppressedUntil.removeValue(forKey: id)
            handshakeFailures.removeValue(forKey: id)
            return false
        }
        return true
    }

    private var discoveredPeripherals: [UUID: CBPeripheral] = [:]

    private func reset() {
        stopRSSIPolling()
        stopScanTimers()
        peripheral = nil
        writeCharacteristic = nil
        notifyCharacteristic = nil
        randomCode = nil
        receiveBuffer = ""
        state = .idle
        connectedName = nil
        rssi = 0
        telemetry = nil
        for (_, continuation) in pendingContinuations {
            continuation.resume(throwing: BLEError.notReady)
        }
        pendingContinuations.removeAll()
    }

    // MARK: - 指令

    /// 执行控制指令（上锁 / 解锁 / 油箱盖 / 座垫）。
    public func send(_ mark: BikeMark) async throws {
        guard state == .ready, let code = randomCode, let mcuid = self.mcuid else {
            throw self.randomCode == nil ? BLEError.missingRandomCode : BLEError.notReady
        }
        let signature = try BLEPayloadCipher.signature(
            pkeCode: pkeCode,
            mcuid: mcuid,
            randomCode: code
        )
        let frame = BLEProtocol.command(pkeCode: pkeCode, mark: mark, encryptedPayload: signature)
        try await sendAndWait(frame: frame, channel: BLEProtocol.channelCommand, key: mark.rawValue, what: mark.displayName)
        switch mark {
        case .lock: lockState = true
        case .unlock: lockState = false
        default: break
        }
    }

    /// 发送自定义帧（固件刷写等场景）。
    public func sendRaw(_ frame: String) throws {
        try write(frame)
    }

    /// 发送原始 AT 指令（车辆参数 / 氛围灯 / 复位），不经 `*BT` 封装。
    public func sendAT(_ command: String) throws {
        try write(command)
    }

    /// 等待指定通道/键的应答。
    public func waitFor(channel: String, key: String, timeout: TimeInterval = 8) async throws -> BikeResponse {
        try await withCheckedThrowingContinuation { continuation in
            pendingContinuations["\(channel):\(key)"] = continuation
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                if let pending = self.pendingContinuations.removeValue(forKey: "\(channel):\(key)") {
                    pending.resume(throwing: BLEError.timeout(key))
                }
            }
        }
    }

    private func sendAndWait(frame: String, channel: String, key: String, what: String) async throws {
        let waiter = Task { try await waitFor(channel: channel, key: key) }
        try write(frame)
        let response = try await waiter.value
        if let ack = response.commandAck, ack.success == false {
            throw BLEError.rejected(what)
        }
    }

    // MARK: - 写

    private func write(_ frame: String) throws {
        guard let peripheral, let characteristic = writeCharacteristic else {
            throw BLEError.notReady
        }
        guard let data = frame.data(using: .utf8) else { throw BLEError.writeFailed }

        appendLog("TX \(frame)")

        let limit = max(peripheral.maximumWriteValueLength(for: .withResponse), 20)
        var offset = 0
        while offset < data.count {
            let end = min(offset + limit, data.count)
            let slice = data.subdata(in: offset..<end)
            peripheral.writeValue(slice, for: characteristic, type: .withResponse)
            offset = end
        }
    }

    private func appendLog(_ line: String) {
        frameLog.append(line)
        if frameLog.count > 200 { frameLog.removeFirst(frameLog.count - 200) }
    }

    // MARK: - 收

    private func handle(data: Data) {
        guard let text = String(data: data, encoding: .utf8) else { return }
        appendLog("RX \(text)")
        receiveBuffer += text
        while let response = BLEProtocol.parse(receiveBuffer) {
            consume(response)
            // 丢弃已解析部分：从第一个 "*AT" 之后找 "#"
            if let atRange = receiveBuffer.range(of: BLEProtocol.responsePrefix),
               atRange.upperBound < receiveBuffer.endIndex,
               let hashRange = receiveBuffer.range(of: BLEProtocol.terminator, range: atRange.upperBound..<receiveBuffer.endIndex) {
                receiveBuffer = String(receiveBuffer[hashRange.upperBound...])
            } else {
                receiveBuffer = ""
            }
        }
        if receiveBuffer.count > 4096 { receiveBuffer = "" }
    }

    private func consume(_ response: BikeResponse) {
        if let randomCode = response.randomCode {
            self.randomCode = randomCode
            state = .ready
            resolve(key: "\(BLEProtocol.channelRandomCode):random", value: response)
            return
        }

        if let fields = response.telemetryFields, response.channel != BLEProtocol.channelCommand {
            telemetry = TelemetrySnapshot(rawFields: fields, schema: telemetrySchema)
        }

        if let ack = response.commandAck {
            resolve(key: "\(BLEProtocol.channelCommand):\(ack.mark)", value: response)
        } else if let record = response.recordAck {
            resolve(key: "\(BLEProtocol.channelRecord):\(record.command)", value: response)
        } else {
            resolve(key: "\(response.channel):", value: response)
            resolve(key: "\(response.channel):\(response.args.first ?? "")", value: response)
        }
    }

    private func resolve(key: String, value: BikeResponse) {
        guard let continuation = pendingContinuations.removeValue(forKey: key) else { return }
        continuation.resume(returning: value)
    }

    // MARK: - 握手

    /// 发送握手并等待随机码；成功后 state 变为 `.ready`。
    ///
    /// 握手失败（不是本车 / 固件不匹配 / 超时）时主动断开并重扫，
    /// 避免停在「已连接但发不出指令」的半死状态；同一辆车连续失败 2 次
    /// 会被冷处理 90 秒，防止反复连错车。
    public func performHandshake() {
        guard !pkeCode.isEmpty else {
            lastError = "缺少 PKE 码，请先在 App 内选择车辆"
            return
        }
        let frame = BLEProtocol.handshake(pkeCode: pkeCode)
        Task { @MainActor in
            do {
                let waiter = Task { try await self.waitFor(channel: BLEProtocol.channelRandomCode, key: "random", timeout: 6) }
                try self.write(frame)
                let response = try await waiter.value
                if let code = response.randomCode {
                    self.randomCode = code
                    self.state = .ready
                    self.lastError = nil
                    if let id = self.peripheral?.identifier {
                        self.handshakeFailures.removeValue(forKey: id)
                        self.suppressedUntil.removeValue(forKey: id)
                    }
                    self.startRSSIPolling()
                } else {
                    self.handleHandshakeFailure("车辆未返回随机码")
                }
            } catch {
                self.handleHandshakeFailure(error.localizedDescription)
            }
        }
    }

    private func handleHandshakeFailure(_ reason: String) {
        lastError = reason
        guard let linked = peripheral else {
            state = .connected
            return
        }
        let id = linked.identifier
        let failures = (handshakeFailures[id] ?? 0) + 1
        if failures >= 2 {
            suppressedUntil[id] = Date().addingTimeInterval(90)
            handshakeFailures[id] = 0
        } else {
            handshakeFailures[id] = failures
        }
        manualDisconnect = false
        state = .connected
        // 断开后 didDisconnectPeripheral 会 reset + 重新扫描。
        central.cancelPeripheralConnection(linked)
    }

    // MARK: - 距离（无感钥匙）

    /// 连接就绪后每 2 秒读一次 RSSI，供 `ProximityKeyManager` 判断远近。
    public func startRSSIPolling() {
        stopRSSIPolling()
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.peripheral?.readRSSI()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        rssiTimer = timer
    }

    public func stopRSSIPolling() {
        rssiTimer?.invalidate()
        rssiTimer = nil
    }
}

// MARK: - CBCentralManagerDelegate

extension BLEManager: CBCentralManagerDelegate {

    public nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            switch central.state {
            case .poweredOn:
                // 不要覆盖已经建立/正在建立的状态，只把“未知”收敛成 idle。
                switch self.state {
                case .connected, .ready, .connecting:
                    break
                default:
                    self.state = .idle
                }
                if self.wantsScanning, !self.state.isConnected {
                    self.startScanning()
                }
            case .unauthorized:
                self.state = .unauthorized
            case .poweredOff:
                self.state = .bluetoothOff
            default:
                if !self.state.isConnected { self.state = .idle }
            }
        }
    }

    public nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let advertisedName = peripheral.name
            ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            ?? ""
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let hasOurService = services.contains {
            $0.uuidString.caseInsensitiveCompare(BLEProtocol.serviceUUID) == .orderedSame
        }
        let nameMatches = advertisedName.range(
            of: BLEProtocol.deviceNameKeyword,
            options: .caseInsensitive
        ) != nil
        // 广播里不一定每次都带名字：只要带 Nordic UART 服务也收；
        // 名字为空时给个占位，避免列表里出现空白行。
        guard nameMatches || hasOurService else { return }
        let name = advertisedName.isEmpty ? "PKE 车辆" : advertisedName

        let manufacturer = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let mcuid = manufacturer.map { BLEProtocol.mcuid(fromManufacturerData: $0) }
        let rssi = RSSI.intValue

        Task { @MainActor in
            self.discoveredPeripherals[peripheral.identifier] = peripheral
            let device = DiscoveredBike(
                id: peripheral.identifier,
                name: name,
                rssi: rssi,
                mcuid: mcuid
            )
            if let index = self.devices.firstIndex(where: { $0.id == device.id }) {
                self.devices[index] = device
            } else {
                self.devices.append(device)
            }
            self.noteDiscovery(device, rssi: rssi)
        }
    }

    /// 收到一帧广播：更新候选（累计帧数、记录最强 RSSI），随后立刻裁决一次。
    ///
    /// 之前的策略只认 mcuid / PKE 码精确匹配，匹配失败时要求 ≥ -58dBm 才连，
    /// 而固件 manufacturer data 是整段 hex（和车辆资料里的 mcuid 对不上），
    /// 站在车边也只有 -60 ~ -75dBm，所以永远连不上、一直停在「搜索中」。
    private func noteDiscovery(_ device: DiscoveredBike, rssi: Int) {
        guard autoConnectEnabled, wantsScanning, !state.isConnected else { return }
        if case .connecting = state { return }
        guard rssi != 127, rssi > -100 else { return }

        let matched = isExpectedVehicle(device)
        if var candidate = autoConnectCandidates[device.id] {
            candidate.device = device
            candidate.hits += 1
            candidate.bestRSSI = max(candidate.bestRSSI, rssi)
            candidate.lastSeen = Date()
            candidate.matched = candidate.matched || matched
            autoConnectCandidates[device.id] = candidate
        } else {
            autoConnectCandidates[device.id] = AutoConnectCandidate(
                device: device,
                bestRSSI: rssi,
                hits: 1,
                firstSeen: Date(),
                lastSeen: Date(),
                matched: matched
            )
        }

        sweepAutoConnect()
    }

    private func isExpectedVehicle(_ device: DiscoveredBike) -> Bool {
        let target = expectedMCUID?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased() ?? ""
        if !target.isEmpty, let seen = device.mcuid?.uppercased() {
            if seen == target || seen.contains(target) || target.contains(seen) {
                return true
            }
        }
        if !expectedPkeCode.isEmpty,
           device.name.range(of: expectedPkeCode, options: .caseInsensitive) != nil {
            return true
        }
        return false
    }

    public nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            self.peripheral = peripheral
            self.connectedName = peripheral.name
            self.state = .connected
            peripheral.delegate = self
            peripheral.discoverServices([CBUUID(string: BLEProtocol.serviceUUID)])
        }
    }

    public nonisolated func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        Task { @MainActor in
            self.lastError = error?.localizedDescription ?? "连接失败"
            self.state = .idle
            self.scheduleReconnectScanIfNeeded()
        }
    }

    public nonisolated func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        Task { @MainActor in
            self.lastError = error?.localizedDescription
            self.reset()
            self.scheduleReconnectScanIfNeeded()
            self.manualDisconnect = false
        }
    }

    /// 掉线 / 连接失败后，如果开着靠近自动连接，稍等再扫。
    private func scheduleReconnectScanIfNeeded() {
        guard autoConnectEnabled, !manualDisconnect else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !self.state.isConnected else { return }
            self.startScanning()
        }
    }
}

// MARK: - CBPeripheralDelegate

extension BLEManager: CBPeripheralDelegate {

    public nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil else { return }
        for service in peripheral.services ?? [] {
            peripheral.discoverCharacteristics(
                [
                    CBUUID(string: BLEProtocol.writeCharacteristicUUID),
                    CBUUID(string: BLEProtocol.notifyCharacteristicUUID)
                ],
                for: service
            )
        }
    }

    public nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        for characteristic in service.characteristics ?? [] {
            switch characteristic.uuid.uuidString.uppercased() {
            case BLEProtocol.writeCharacteristicUUID:
                Task { @MainActor in self.writeCharacteristic = characteristic }
            case BLEProtocol.notifyCharacteristicUUID:
                peripheral.setNotifyValue(true, for: characteristic)
                Task { @MainActor in self.notifyCharacteristic = characteristic }
            default:
                break
            }
        }
    }

    public nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard let data = characteristic.value else { return }
        Task { @MainActor in self.handle(data: data) }
    }

    public nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        if let error {
            Task { @MainActor in self.lastError = error.localizedDescription }
        } else {
            Task { @MainActor in self.performHandshake() }
        }
    }

    public nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didReadRSSI RSSI: NSNumber,
        error: Error?
    ) {
        guard error == nil else { return }
        Task { @MainActor in self.rssi = RSSI.intValue }
    }
}
